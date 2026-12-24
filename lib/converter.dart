import 'dart:convert';
import 'package:xml/xml.dart';

class SujTranslatorEngine {
  /// Menerjemahkan XML Alight Motion (termasuk grafik Bezier JJ) ke JSON CapCut
  static String translateXmlToCapCut(String xmlContent) {
    final document = XmlDocument.parse(xmlContent);
    final scene = document.findAllElements('scene').firstOrNull;

    if (scene == null) {
      throw Exception("Format XML tidak valid: Tag <scene> tidak ditemukan.");
    }

    final width = int.tryParse(scene.getAttribute('width') ?? '1080') ?? 1080;
    final height = int.tryParse(scene.getAttribute('height') ?? '1920') ?? 1920;
    final totalTimeMs = int.tryParse(scene.getAttribute('totalTime') ?? '5000') ?? 5000;

    // Penampung list titik keyframe per tipe properti CapCut
    Map<String, List<Map<String, dynamic>>> groupedKeyframes = {
      "KFTypeScaleX": [],
      "KFTypeScaleY": [],
      "KFTypePositionX": [],
      "KFTypePositionY": [],
      "KFTypeRotation": [],
    };

    final shapes = scene.findAllElements('shape');
    for (var shape in shapes) {
      final properties = shape.findAllElements('property');

      for (var prop in properties) {
        final name = prop.getAttribute('name');
        final keyframes = prop.findAllElements('kf');

        for (var kf in keyframes) {
          final timeNorm = double.tryParse(kf.getAttribute('t') ?? '0') ?? 0.0;
          final rawValue = kf.getAttribute('v') ?? '1.0';
          final easingAttr = kf.getAttribute('e') ?? '';
          final timeOffsetMicros = (timeNorm * totalTimeMs * 1000).round();

          // Ekstrak kurva Bezier dari AM (Contoh: "cubicBezier 0.25 0.1 0.25 1.0")
          final bezierData = _parseBezierCurve(easingAttr);

          if (name == 'scale') {
            final parts = rawValue.split(',');
            final sx = double.tryParse(parts[0]) ?? 1.0;
            final sy = parts.length > 1 ? (double.tryParse(parts[1]) ?? sx) : sx;

            groupedKeyframes["KFTypeScaleX"]!.add(
              _createKeyframePoint(timeOffsetMicros, sx, bezierData),
            );
            groupedKeyframes["KFTypeScaleY"]!.add(
              _createKeyframePoint(timeOffsetMicros, sy, bezierData),
            );
          } else if (name == 'pos') {
            final parts = rawValue.split(',');
            // Normalisasi posisi AM ke koordinat relatif kanvas CapCut (-1.0 s/d 1.0)
            final px = ((double.tryParse(parts[0]) ?? (width / 2)) - (width / 2)) / (width / 2);
            final py = parts.length > 1
                ? (((double.tryParse(parts[1]) ?? (height / 2)) - (height / 2)) / (height / 2))
                : 0.0;

            groupedKeyframes["KFTypePositionX"]!.add(
              _createKeyframePoint(timeOffsetMicros, px, bezierData),
            );
            groupedKeyframes["KFTypePositionY"]!.add(
              _createKeyframePoint(timeOffsetMicros, py, bezierData),
            );
          } else if (name == 'rot') {
            final rot = double.tryParse(rawValue) ?? 0.0;
            groupedKeyframes["KFTypeRotation"]!.add(
              _createKeyframePoint(timeOffsetMicros, rot, bezierData),
            );
          }
        }
      }
    }

    // Susun format common_keyframes CapCut
    List<Map<String, dynamic>> commonKeyframes = [];
    groupedKeyframes.forEach((propType, points) {
      if (points.isNotEmpty) {
        // Urutkan titik berdasarkan waktu agar grafik tidak error di CapCut
        points.sort((a, b) => (a['time_offset'] as int).compareTo(b['time_offset'] as int));
        commonKeyframes.add({
          "id": "group_$propType",
          "property_type": propType,
          "keyframe_list": points,
        });
      }
    });

    final Map<String, dynamic> capcutDraft = {
      "canvas_config": {
        "width": width,
        "height": height,
        "ratio": "original",
      },
      "duration": totalTimeMs * 1000,
      "id": "SUJ_${DateTime.now().millisecondsSinceEpoch}",
      "materials": {
        "videos": [],
        "audios": [],
        "effects": [],
      },
      "tracks": [
        {
          "attribute": 0,
          "flag": 0,
          "id": "track_video_main",
          "segments": [
            {
              "id": "segment_01",
              "target_timerange": {
                "duration": totalTimeMs * 1000,
                "start": 0,
              },
              "common_keyframes": commonKeyframes,
            }
          ],
          "type": "video",
        }
      ],
      "version": 360000,
    };

    return const JsonEncoder.withIndent('  ').convert(capcutDraft);
  }

  /// Parsing atribut e="cubicBezier x1 y1 x2 y2" dari AM
  static Map<String, dynamic> _parseBezierCurve(String easingAttr) {
    if (easingAttr.startsWith('cubicBezier')) {
      final nums = easingAttr
          .replaceAll('cubicBezier', '')
          .trim()
          .split(RegExp(r'\s+'))
          .map((e) => double.tryParse(e))
          .whereType<double>()
          .toList();

      if (nums.length >= 4) {
        return {
          "curveType": "Bezier",
          "left_control": {"x": nums[0], "y": nums[1]},
          "right_control": {"x": nums[2], "y": nums[3]},
        };
      }
    }
    return {
      "curveType": "Line",
      "left_control": {"x": 0.0, "y": 0.0},
      "right_control": {"x": 1.0, "y": 1.0},
    };
  }

  /// Membuat satu objek titik keyframe CapCut lengkap dengan handle Bezier
  static Map<String, dynamic> _createKeyframePoint(
      int timeMicros, double value, Map<String, dynamic> bezierData) {
    return {
      "id": "kf_${timeMicros}_${value.toStringAsFixed(3)}",
      "time_offset": timeMicros,
      "values": [value],
      "curveType": bezierData["curveType"],
      "left_control": bezierData["left_control"],
      "right_control": bezierData["right_control"],
    };
  }
}
