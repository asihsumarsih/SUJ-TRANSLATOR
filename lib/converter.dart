import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

class AmLayerBeatData {
  final int startTimeMs;
  final int endTimeMs;
  final int durationMs;
  final List<Map<String, dynamic>> keyframes;
  final List<String> detectedEffects;

  AmLayerBeatData({
    required this.startTimeMs,
    required this.endTimeMs,
    required this.durationMs,
    required this.keyframes,
    required this.detectedEffects,
  });
}

class SujTranslatorEngine {
  /// 1. Parsing seluruh layer XML AM (Beat timing, multi-foto, Bezier JJ, & efek)
  static List<AmLayerBeatData> parseCompleteAmXml(String xmlContent) {
    final document = XmlDocument.parse(xmlContent);
    final scene = document.findAllElements('scene').firstOrNull;

    if (scene == null) {
      throw Exception("Format XML tidak valid: Tag <scene> tidak ditemukan.");
    }

    final width = int.tryParse(scene.getAttribute('width') ?? '1080') ?? 1080;
    final height = int.tryParse(scene.getAttribute('height') ?? '1920') ?? 1920;
    final sceneTotalMs = int.tryParse(scene.getAttribute('totalTime') ?? '5000') ?? 5000;

    final allLayers = scene.children.whereType<XmlElement>().where(
          (el) => ['shape', 'media', 'null', 'group'].contains(el.name.local),
        ).toList();

    allLayers.sort((a, b) {
      final startA = int.tryParse(a.getAttribute('startTime') ?? '0') ?? 0;
      final startB = int.tryParse(b.getAttribute('startTime') ?? '0') ?? 0;
      return startA.compareTo(startB);
    });

    List<AmLayerBeatData> parsedBeats = [];

    for (int idx = 0; idx < allLayers.length; idx++) {
      final layer = allLayers[idx];
      final startMs = int.tryParse(layer.getAttribute('startTime') ?? '0') ?? 0;
      final endMs = int.tryParse(layer.getAttribute('endTime') ?? '$sceneTotalMs') ?? sceneTotalMs;
      final durationMs = (endMs - startMs) > 50 ? (endMs - startMs) : 500;

      Map<String, List<Map<String, dynamic>>> groupedKeyframes = {
        "KFTypeScaleX": [],
        "KFTypeScaleY": [],
        "KFTypePositionX": [],
        "KFTypePositionY": [],
        "KFTypeRotation": [],
        "KFTypeAlpha": [],
      };

      final properties = layer.findAllElements('property');
      for (var prop in properties) {
        final name = prop.getAttribute('name');
        final keyframes = prop.findAllElements('kf');

        for (var kf in keyframes) {
          final timeNorm = double.tryParse(kf.getAttribute('t') ?? '0') ?? 0.0;
          final rawValue = kf.getAttribute('v') ?? '1.0';
          final easingAttr = kf.getAttribute('e') ?? '';
          final timeOffsetMicros = (timeNorm * durationMs * 1000).round();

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
          } else if (name == 'opacity') {
            final alpha = double.tryParse(rawValue) ?? 1.0;
            groupedKeyframes["KFTypeAlpha"]!.add(
              _createKeyframePoint(timeOffsetMicros, alpha, bezierData),
            );
          }
        }
      }

      List<String> detectedEffects = [];
      final effects = layer.findAllElements('effect');
      for (var eff in effects) {
        final effId = (eff.getAttribute('id') ?? '').toLowerCase();

        if (effId.contains('oscillate') || effId.contains('shake') || effId.contains('swing')) {
          detectedEffects.add('Shake/Ayun JJ');
          _injectProceduralShakeKeyframes(groupedKeyframes, durationMs * 1000);
        }
        if (effId.contains('exposure') || effId.contains('brightness') || effId.contains('gamma')) {
          detectedEffects.add('Kedip/Flash JJ');
          _injectProceduralFlashKeyframes(groupedKeyframes, durationMs * 1000);
        }
        if (effId.contains('tile') || effId.contains('mirror')) {
          detectedEffects.add('Ubin/Mirror (Zoom)');
          if (groupedKeyframes["KFTypeScaleX"]!.isEmpty) {
            groupedKeyframes["KFTypeScaleX"]!.add(_createKeyframePoint(0, 1.08, _defaultBezier()));
            groupedKeyframes["KFTypeScaleY"]!.add(_createKeyframePoint(0, 1.08, _defaultBezier()));
          }
        }
      }

      List<Map<String, dynamic>> commonKeyframes = [];
      groupedKeyframes.forEach((propType, points) {
        if (points.isNotEmpty) {
          points.sort((a, b) => (a['time_offset'] as int).compareTo(b['time_offset'] as int));
          commonKeyframes.add({
            "id": "group_${propType}_$idx",
            "property_type": propType,
            "keyframe_list": points,
          });
        }
      });

      if (commonKeyframes.isNotEmpty || detectedEffects.isNotEmpty) {
        parsedBeats.add(AmLayerBeatData(
          startTimeMs: startMs,
          endTimeMs: endMs,
          durationMs: durationMs,
          keyframes: commonKeyframes,
          detectedEffects: detectedEffects.toSet().toList(),
        ));
      }
    }

    if (parsedBeats.isEmpty) {
      throw Exception("Tidak ditemukan data keyframe atau efek JJ pada XML ini.");
    }

    return parsedBeats;
  }

  /// 2. Proses Bongkar ZIP Proyek CapCut -> Suntik Semua JSON & Timelines -> Bungkus Ulang ke ZIP Baru
  static Map<String, dynamic> processCapCutZipBundle({
    required Uint8List zipBytes,
    required String xmlContent,
    required bool syncBeatDuration,
    required bool loopPatternToAllPhotos,
  }) {
    final beatLayers = parseCompleteAmXml(xmlContent);
    final inputArchive = ZipDecoder().decodeBytes(zipBytes);
    final outputArchive = Archive();

    int updatedJsonFilesCount = 0;
    int clipsInjected = 0;
    int totalPhotos = 0;
    bool hasAudio = false;
    Set<String> allEffects = {};

    for (final file in inputArchive) {
      if (!file.isFile) {
        outputArchive.addFile(ArchiveFile(file.name, 0, Uint8List(0)));
        continue;
      }

      final fileNameLower = file.name.toLowerCase();

      // Targetkan semua draft_content.json (termasuk di dalam subfolder Timelines/) dan template-2.tmp
      final isTargetDraftJson = fileNameLower.endsWith('draft_content.json') ||
          fileNameLower.endsWith('template-2.tmp');

      if (isTargetDraftJson) {
        try {
          final rawString = utf8.decode(file.content as List<int>);
          final jsonResult = _injectIntoSingleDraftString(
            existingDraftJson: rawString,
            beatLayers: beatLayers,
            syncBeatDuration: syncBeatDuration,
            loopPatternToAllPhotos: loopPatternToAllPhotos,
          );

          final encodedBytes = utf8.encode(jsonResult['updatedJson'] as String);
          outputArchive.addFile(ArchiveFile(file.name, encodedBytes.length, encodedBytes));

          updatedJsonFilesCount++;
          clipsInjected = jsonResult['clipsInjected'] as int;
          totalPhotos = jsonResult['totalPhotosInCapCut'] as int;
          hasAudio = jsonResult['hasAudio'] as bool;
          allEffects.addAll(jsonResult['effectsList'] as List<String>);
          continue;
        } catch (_) {
          // Jika file .tmp bukan JSON valid, salin apa adanya tanpa merusak arsip
        }
      }

      // Salin semua file lain (video/, Resources/, draft_meta_info.json, draft_settings, dll.) secara utuh
      outputArchive.addFile(ArchiveFile(file.name, file.size, file.content));
    }

    if (updatedJsonFilesCount == 0) {
      throw Exception("File draft_content.json tidak ditemukan di dalam ZIP ini! Pastikan Anda mengompres folder proyek CapCut (misalnya 1216-01).");
    }

    final outputZipBytes = ZipEncoder().encode(outputArchive);
    if (outputZipBytes == null) {
      throw Exception("Gagal mengemas ulang file ZIP.");
    }

    return {
      "zipBytes": Uint8List.fromList(outputZipBytes),
      "updatedFilesCount": updatedJsonFilesCount,
      "clipsInjected": clipsInjected,
      "totalPhotos": totalPhotos,
      "xmlBeatsCount": beatLayers.length,
      "effectsList": allEffects.toList(),
      "hasAudio": hasAudio,
    };
  }

  /// Suntik keyframe & beat ke satu string JSON draf CapCut
  static Map<String, dynamic> _injectIntoSingleDraftString({
    required String existingDraftJson,
    required List<AmLayerBeatData> beatLayers,
    required bool syncBeatDuration,
    required bool loopPatternToAllPhotos,
  }) {
    final Map<String, dynamic> draftData = jsonDecode(existingDraftJson);

    if (draftData['tracks'] is! List || (draftData['tracks'] as List).isEmpty) {
      throw Exception("Timeline proyek CapCut tidak ditemukan.");
    }

    final tracks = draftData['tracks'] as List;
    final videoTrack = tracks.firstWhere(
      (t) => t['type'] == 'video',
      orElse: () => null,
    );

    if (videoTrack == null || videoTrack['segments'] is! List || (videoTrack['segments'] as List).isEmpty) {
      throw Exception("Proyek CapCut kosong! Masukkan semua foto & lagu di CapCut dulu sebelum di-ZIP.");
    }

    final segments = videoTrack['segments'] as List;
    int currentTimelineStartMicros = 0;
    int injectedCount = 0;
    Set<String> allEffects = {};

    for (int i = 0; i < segments.length; i++) {
      if (!loopPatternToAllPhotos && i >= beatLayers.length) break;

      final beatData = beatLayers[i % beatLayers.length];
      final seg = segments[i];

      int finalSegDurationMicros;
      if (syncBeatDuration) {
        finalSegDurationMicros = beatData.durationMs * 1000;
        seg['target_timerange'] = {
          "start": currentTimelineStartMicros,
          "duration": finalSegDurationMicros,
        };
        if (seg['source_timerange'] != null) {
          seg['source_timerange']['duration'] = finalSegDurationMicros;
        }
        currentTimelineStartMicros += finalSegDurationMicros;
      } else {
        finalSegDurationMicros = seg['target_timerange']?['duration'] ?? (beatData.durationMs * 1000);
      }

      seg['common_keyframes'] = _rescaleKeyframesToSegment(beatData.keyframes, finalSegDurationMicros);
      allEffects.addAll(beatData.detectedEffects);
      injectedCount++;
    }

    if (syncBeatDuration && currentTimelineStartMicros > 0) {
      draftData['duration'] = currentTimelineStartMicros;
    }

    final hasAudio = tracks.any((t) => t['type'] == 'audio' && (t['segments'] as List?)?.isNotEmpty == true);

    return {
      "updatedJson": jsonEncode(draftData),
      "clipsInjected": injectedCount,
      "totalPhotosInCapCut": segments.length,
      "effectsList": allEffects.toList(),
      "hasAudio": hasAudio,
    };
  }

  static void _injectProceduralShakeKeyframes(
      Map<String, List<Map<String, dynamic>>> grouped, int durationMicros) {
    const int steps = 6;
    final rng = Random(42);
    for (int s = 0; s <= steps; s++) {
      final t = ((s / steps) * durationMicros).round();
      final decay = 1.0 - (s / steps);
      final offsetX = (s == steps) ? 0.0 : ((s % 2 == 0 ? 1 : -1) * 0.035 * decay);
      final offsetY = (s == steps) ? 0.0 : ((rng.nextBool() ? 1 : -1) * 0.025 * decay);
      final rot = (s == steps) ? 0.0 : ((s % 2 == 0 ? -1 : 1) * 2.5 * decay);

      grouped["KFTypePositionX"]!.add(_createKeyframePoint(t, offsetX, _defaultBezier()));
      grouped["KFTypePositionY"]!.add(_createKeyframePoint(t, offsetY, _defaultBezier()));
      grouped["KFTypeRotation"]!.add(_createKeyframePoint(t, rot, _defaultBezier()));
    }
  }

  static void _injectProceduralFlashKeyframes(
      Map<String, List<Map<String, dynamic>>> grouped, int durationMicros) {
    grouped["KFTypeAlpha"]!.addAll([
      _createKeyframePoint(0, 0.35, _defaultBezier()),
      _createKeyframePoint((durationMicros * 0.25).round(), 1.0, _defaultBezier()),
    ]);
  }

  static List<Map<String, dynamic>> _rescaleKeyframesToSegment(
      List<Map<String, dynamic>> originalGroups, int targetDurationMicros) {
    int maxTime = 1;
    for (var grp in originalGroups) {
      for (var pt in (grp['keyframe_list'] as List)) {
        final t = pt['time_offset'] as int;
        if (t > maxTime) maxTime = t;
      }
    }

    List<Map<String, dynamic>> clonedGroups = [];
    for (var grp in originalGroups) {
      List<Map<String, dynamic>> newPoints = [];
      for (var pt in (grp['keyframe_list'] as List)) {
        final origT = pt['time_offset'] as int;
        final mappedT = ((origT / maxTime) * targetDurationMicros).round();
        newPoints.add({
          "id": "kf_${mappedT}_${pt['id']}",
          "time_offset": mappedT,
          "values": List.from(pt['values']),
          "curveType": pt['curveType'],
          "left_control": Map.from(pt['left_control']),
          "right_control": Map.from(pt['right_control']),
        });
      }
      clonedGroups.add({
        "id": "${grp['id']}_$targetDurationMicros",
        "property_type": grp['property_type'],
        "keyframe_list": newPoints,
      });
    }
    return clonedGroups;
  }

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
    return _defaultBezier();
  }

  static Map<String, dynamic> _defaultBezier() {
    return {
      "curveType": "Bezier",
      "left_control": {"x": 0.25, "y": 0.1},
      "right_control": {"x": 0.25, "y": 1.0},
    };
  }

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
