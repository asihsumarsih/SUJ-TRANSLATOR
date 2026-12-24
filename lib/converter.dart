import 'dart:convert';
import 'package:xml/xml.dart';

class SujTranslatorEngine {
  /// Menerjemahkan file XML Alight Motion menjadi JSON Draf CapCut
  static String translateXmlToCapCut(String xmlContent) {
    final document = XmlDocument.parse(xmlContent);
    final scene = document.findAllElements('scene').firstOrNull;

    if (scene == null) {
      throw Exception("Format XML tidak valid: Tag <scene> tidak ditemukan.");
    }

    final width = int.tryParse(scene.getAttribute('width') ?? '1080') ?? 1080;
    final height = int.tryParse(scene.getAttribute('height') ?? '1920') ?? 1920;
    final totalTimeMs = int.tryParse(scene.getAttribute('totalTime') ?? '5000') ?? 5000;

    List<Map<String, dynamic>> keyframesList = [];

    final shapes = scene.findAllElements('shape');
    for (var shape in shapes) {
      final properties = shape.findAllElements('property');

      for (var prop in properties) {
        final name = prop.getAttribute('name');
        final keyframes = prop.findAllElements('kf');

        for (var kf in keyframes) {
          final timeNorm = double.tryParse(kf.getAttribute('t') ?? '0') ?? 0.0;
          final rawValue = kf.getAttribute('v') ?? '1.0';
          final timeOffsetMicros = (timeNorm * totalTimeMs * 1000).round();

          keyframesList.add(_mapToCapCutKeyframe(name, timeOffsetMicros, rawValue));
        }
      }
    }

    final Map<String, dynamic> capcutDraft = {
      "canvas_config": {
        "width": width,
        "height": height,
        "ratio": "original"
      },
      "duration": totalTimeMs * 1000,
      "id": "SUJ_${DateTime.now().millisecondsSinceEpoch}",
      "materials": {
        "videos": [],
        "audios": [],
        "effects": []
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
                "start": 0
              },
              "common_keyframes": keyframesList
            }
          ],
          "type": "video"
        }
      ],
      "version": 360000
    };

    return const JsonEncoder.withIndent('  ').convert(capcutDraft);
  }

  static Map<String, dynamic> _mapToCapCutKeyframe(
      String? propName, int timeMicros, String rawValue) {
    String capcutPropertyType = "KFTypeScaleX";
    double numericValue = 1.0;

    if (propName == 'scale') {
      capcutPropertyType = "KFTypeScaleX";
      final parts = rawValue.split(',');
      numericValue = double.tryParse(parts[0]) ?? 1.0;
    } else if (propName == 'rot') {
      capcutPropertyType = "KFTypeRotation";
      numericValue = double.tryParse(rawValue) ?? 0.0;
    } else if (propName == 'pos') {
      capcutPropertyType = "KFTypePositionX";
      final parts = rawValue.split(',');
      numericValue = double.tryParse(parts[0]) ?? 0.0;
    }

    return {
      "id": "kf_${timeMicros}_$capcutPropertyType",
      "property_type": capcutPropertyType,
      "keyframe_list": [
        {
          "id": "point_$timeMicros",
          "time_offset": timeMicros,
          "values": [numericValue],
          "curveType": "Line"
        }
      ]
    };
  }
}

