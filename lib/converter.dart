import 'dart:convert';
import 'dart:io';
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
  static String _generateCapCutUuid([int seedOffset = 0]) {
    final rng = Random(DateTime.now().microsecondsSinceEpoch + seedOffset);
    const chars = 'ABCDEF0123456789';
    String part(int len) =>
        List.generate(len, (_) => chars[rng.nextInt(chars.length)]).join();
    return '${part(8)}-${part(4)}-${part(4)}-${part(4)}-${part(12)}';
  }

  /// 1. Membaca seluruh Beat, Keyframe Bezier, & Efek JJ dari XML Alight Motion
  static Map<String, dynamic> parseXmlScene(String xmlContent) {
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

    List<AmLayerBeatData> layersData = [];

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
          detectedEffects.add('Shake');
          _injectProceduralShakeKeyframes(groupedKeyframes, durationMs * 1000);
        }
        if (effId.contains('exposure') || effId.contains('brightness') || effId.contains('gamma')) {
          detectedEffects.add('Flash');
          _injectProceduralFlashKeyframes(groupedKeyframes, durationMs * 1000);
        }
        if (effId.contains('tile') || effId.contains('mirror')) {
          detectedEffects.add('Mirror');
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
            "id": _generateCapCutUuid(idx + propType.hashCode),
            "property_type": propType,
            "keyframe_list": points,
          });
        }
      });

      if (commonKeyframes.isNotEmpty || detectedEffects.isNotEmpty || layer.name.local == 'media') {
        layersData.add(AmLayerBeatData(
          startTimeMs: startMs,
          endTimeMs: endMs,
          durationMs: durationMs,
          keyframes: commonKeyframes,
          detectedEffects: detectedEffects.toSet().toList(),
        ));
      }
    }

    if (layersData.isEmpty) {
      throw Exception("Tidak ditemukan layer beat atau keyframe JJ di dalam XML ini.");
    }

    return {
      "width": width,
      "height": height,
      "totalTimeMs": sceneTotalMs,
      "layers": layersData,
    };
  }

  /// 2. Membangun Proyek CapCut Lengkap + Membungkus Foto & Audio Asli ke Dalam ZIP
  static Future<Map<String, dynamic>> buildFullCapCutProjectZip({
    required String xmlContent,
    required String customProjectName,
    required List<String> photoPaths,
    String? audioPath,
  }) async {
    if (photoPaths.isEmpty) {
      throw Exception("Pilih minimal 1 foto dari galeri HP Anda terlebih dahulu!");
    }

    final parsed = parseXmlScene(xmlContent);
    final int width = parsed['width'];
    final int height = parsed['height'];
    final List<AmLayerBeatData> xmlBeats = parsed['layers'];

    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final nowMicros = DateTime.now().millisecondsSinceEpoch * 1000;
    final projectUuid = _generateCapCutUuid(1);
    final timelineUuid = _generateCapCutUuid(2);
    final videoTrackUuid = _generateCapCutUuid(3);
    final effectTrackUuid = _generateCapCutUuid(4);
    final audioTrackUuid = _generateCapCutUuid(5);

    final folderName = customProjectName
        .trim()
        .replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final safeFolderName = folderName.isEmpty ? "SUJ_JJ_$nowSec" : folderName;

    final archive = Archive();
    void addTextFile(String relativePath, String content) {
      final bytes = utf8.encode(content);
      archive.addFile(ArchiveFile('$safeFolderName/$relativePath', bytes.length, bytes));
    }

    // 1. Masukkan file fisik Foto ke dalam folder video/ di dalam ZIP
    List<Map<String, dynamic>> registeredPhotos = [];
    for (int p = 0; p < photoPaths.length; p++) {
      final file = File(photoPaths[p]);
      final bytes = await file.readAsBytes();
      final ext = file.path.split('.').last.toLowerCase();
      final photoUuid = _generateCapCutUuid(200 + p);
      final internalRelPath = "video/$photoUuid.$ext";
      final capcutFullPath = "/storage/emulated/0/Android/data/com.lemon.lvoverseas/files/new_drafts/$safeFolderName/$internalRelPath";

      archive.addFile(ArchiveFile('$safeFolderName/$internalRelPath', bytes.length, bytes));

      registeredPhotos.add({
        "matId": photoUuid,
        "name": file.uri.pathSegments.last,
        "fullPath": capcutFullPath,
      });
    }

    // 2. Susun Beat Timeline, Keyframe JJ, & Efek CapCut untuk setiap potongan beat XML
    List<Map<String, dynamic>> videoMaterials = [];
    List<Map<String, dynamic>> metaMaterialsValue = [];
    List<Map<String, dynamic>> videoSegments = [];
    List<Map<String, dynamic>> effectMaterials = [];
    List<Map<String, dynamic>> effectSegments = [];
    Set<String> appliedEffectsSummary = {};

    int currentStartMicros = 0;

    for (int i = 0; i < xmlBeats.length; i++) {
      final beat = xmlBeats[i];
      final durationMicros = beat.durationMs * 1000;
      // Putar foto yang dipilih secara bergantian di setiap ketukan beat XML
      final photoInfo = registeredPhotos[i % registeredPhotos.length];
      final matId = photoInfo['matId'] as String;
      final segId = _generateCapCutUuid(600 + i);

      videoMaterials.add({
        "id": matId,
        "local_material_id": matId,
        "material_name": photoInfo['name'],
        "path": photoInfo['fullPath'],
        "type": "photo",
        "width": width,
        "height": height,
        "duration": durationMicros,
      });

      metaMaterialsValue.add({
        "create_time": nowSec,
        "duration": durationMicros,
        "extra_info": photoInfo['name'],
        "file_Path": photoInfo['fullPath'],
        "height": height,
        "id": matId,
        "import_time": nowSec,
        "import_time_ms": nowMicros,
        "md5": "",
        "metetype": "photo",
        "roughcut_time_range": {"duration": durationMicros, "start": 0},
        "sub_time_range": {"duration": -1, "start": -1},
        "type": 0,
        "width": width,
      });

      videoSegments.add({
        "id": segId,
        "material_id": matId,
        "source_timerange": {"duration": durationMicros, "start": 0},
        "target_timerange": {"duration": durationMicros, "start": currentStartMicros},
        "common_keyframes": beat.keyframes,
        "volume": 1.0,
        "speed": 1.0,
        "visible": true,
      });

      // Tambahkan Efek CapCut jika terdeteksi di beat XML ini
      for (final effName in beat.detectedEffects) {
        final effMatId = _generateCapCutUuid(900 + i + effName.hashCode);
        final effSegId = _generateCapCutUuid(1200 + i + effName.hashCode);

        String capcutEffectId = "7013426508340071685"; // Default: Shake / Guncangan
        String capcutEffectTitle = "Shake";

        if (effName == 'Mirror') {
          capcutEffectId = "6852398120987412485";
          capcutEffectTitle = "Mirror";
        } else if (effName == 'Flash') {
          capcutEffectId = "6981234098127341234";
          capcutEffectTitle = "White Flash";
        }

        effectMaterials.add({
          "id": effMatId,
          "effect_id": capcutEffectId,
          "name": capcutEffectTitle,
          "type": "video_effect",
          "value": 1.0,
        });

        effectSegments.add({
          "id": effSegId,
          "material_id": effMatId,
          "target_timerange": {"duration": durationMicros, "start": currentStartMicros},
          "visible": true,
        });

        appliedEffectsSummary.add(capcutEffectTitle);
      }

      currentStartMicros += durationMicros;
    }

    final totalDurationMicros = currentStartMicros > 0 ? currentStartMicros : 5000000;

    // 3. Masukkan File Audio/Lagu JJ jika dipilih pengguna
    List<Map<String, dynamic>> audioMaterials = [];
    List<Map<String, dynamic>> audioSegments = [];
    bool hasAudioIncluded = false;

    if (audioPath != null && audioPath.isNotEmpty) {
      final audioFile = File(audioPath);
      if (await audioFile.exists()) {
        final audioBytes = await audioFile.readAsBytes();
        final ext = audioFile.path.split('.').last.toLowerCase();
        final audioUuid = _generateCapCutUuid(400);
        final audioSegId = _generateCapCutUuid(401);
        final internalAudioRelPath = "audio/$audioUuid.$ext";
        final capcutAudioFullPath =
            "/storage/emulated/0/Android/data/com.lemon.lvoverseas/files/new_drafts/$safeFolderName/$internalAudioRelPath";

        archive.addFile(ArchiveFile('$safeFolderName/$internalAudioRelPath', audioBytes.length, audioBytes));

        audioMaterials.add({
          "id": audioUuid,
          "local_material_id": audioUuid,
          "name": audioFile.uri.pathSegments.last,
          "path": capcutAudioFullPath,
          "type": "extract_music",
          "duration": totalDurationMicros,
        });

        audioSegments.add({
          "id": audioSegId,
          "material_id": audioUuid,
          "source_timerange": {"duration": totalDurationMicros, "start": 0},
          "target_timerange": {"duration": totalDurationMicros, "start": 0},
          "volume": 1.0,
          "speed": 1.0,
          "visible": true,
        });

        hasAudioIncluded = true;
      }
    }

    // 4. Susun Tracks Lengkap (Video + Effect + Audio)
    List<Map<String, dynamic>> tracks = [
      {
        "attribute": 0,
        "flag": 0,
        "id": videoTrackUuid,
        "is_default_name": true,
        "name": "",
        "segments": videoSegments,
        "type": "video",
      }
    ];

    if (effectSegments.isNotEmpty) {
      tracks.add({
        "attribute": 0,
        "flag": 0,
        "id": effectTrackUuid,
        "is_default_name": true,
        "name": "",
        "segments": effectSegments,
        "type": "effect",
      });
    }

    if (audioSegments.isNotEmpty) {
      tracks.add({
        "attribute": 0,
        "flag": 0,
        "id": audioTrackUuid,
        "is_default_name": true,
        "name": "",
        "segments": audioSegments,
        "type": "audio",
      });
    }

    // 5. Bangun draft_content.json Utama
    final Map<String, dynamic> draftContent = {
      "canvas_config": {"width": width, "height": height, "ratio": "original"},
      "color_space": 0,
      "config": {
        "adjust_max_index": 1,
        "attachment_info": [],
        "combination_max_index": 1,
        "export_range": null,
        "extract_audio_last_index": 1,
        "lyrics_recognition_id": "",
        "lyrics_sync": true,
        "maintrack_adsorb": true,
        "material_save_mode": 0,
        "original_sound_last_index": 1,
        "record_audio_last_index": 1,
        "sticker_max_index": 1,
        "subtitle_sync": true,
        "system_font_list": [],
        "video_mute": false,
        "zoom_info_params": null
      },
      "create_time": nowSec,
      "duration": totalDurationMicros,
      "fps": 30.0,
      "id": projectUuid,
      "materials": {
        "videos": videoMaterials,
        "audios": audioMaterials,
        "effects": effectMaterials,
        "canvases": [],
        "speeds": [],
        "stickers": [],
        "texts": [],
        "transitions": [],
      },
      "name": customProjectName.trim(),
      "new_version": "110.0.0",
      "platform": {
        "app_id": 359289,
        "app_source": "cc",
        "app_version": "12.8.0",
        "os": "android"
      },
      "tracks": tracks,
      "update_time": nowSec,
      "version": 360000,
    };

    final draftContentString = jsonEncode(draftContent);

    // 6. Bangun draft_meta_info.json
    final Map<String, dynamic> draftMetaInfo = {
      "draft_cloud_capcut_purchase_info": "",
      "draft_cloud_last_action_download": false,
      "draft_cloud_materials": [],
      "draft_cloud_purchase_info": "",
      "draft_cloud_template_id": "",
      "draft_cloud_tutorial_info": "",
      "draft_cloud_videocut_purchase_info": "",
      "draft_cover": registeredPhotos.first['fullPath'],
      "draft_deeplink_url": "",
      "draft_enterprise_info": {
        "draft_enterprise_extra": "",
        "draft_enterprise_id": "",
        "draft_enterprise_name": "",
        "enterprise_material": []
      },
      "draft_fold_path": "/storage/emulated/0/Android/data/com.lemon.lvoverseas/files/new_drafts/$safeFolderName",
      "draft_id": projectUuid,
      "draft_is_ae_produce": false,
      "draft_is_ai_packaging_used": false,
      "draft_is_ai_shorts": false,
      "draft_is_ai_translate": false,
      "draft_is_article_video_draft": false,
      "draft_is_from_deeplink": "false",
      "draft_is_invisible": false,
      "draft_materials": [
        {"type": 0, "value": metaMaterialsValue}
      ],
      "draft_materials_copied_info": [],
      "draft_name": customProjectName.trim(),
      "draft_new_version": "110.0.0",
      "draft_removable_storage_device": "",
      "draft_root_path": "/storage/emulated/0/Android/data/com.lemon.lvoverseas/files/new_drafts",
      "draft_segment_extra_info": [],
      "draft_timeline_materials_size_": 0,
      "draft_type": "",
      "tm_draft_cloud_completed": "",
      "tm_draft_cloud_modified": 0,
      "tm_draft_create": nowMicros,
      "tm_draft_modified": nowMicros,
      "tm_draft_removed": 0,
      "tm_duration": totalDurationMicros,
    };

    final draftSettings = """[General]
cloud_last_modify_platform=android
draft_create_time=$nowSec
draft_last_modify_time=$nowSec
real_edit_seconds=1
real_edit_wf_seconds=1
""";

    final timelinesProjectJson = jsonEncode({
      "config": {"color_space": 0},
      "create_time": nowSec,
      "id": projectUuid,
      "main_timeline_id": timelineUuid,
      "timelines": [
        {
          "create_time": nowSec,
          "id": timelineUuid,
          "name": "Main Timeline",
          "update_time": nowSec
        }
      ],
      "update_time": nowSec,
      "version": 1
    });

    // 7. Tulis seluruh struktur folder proyek CapCut ke dalam ZIP
    addTextFile('draft_content.json', draftContentString);
    addTextFile('draft_content.json.bak', draftContentString);
    addTextFile('template-2.tmp', draftContentString);
    addTextFile('template.tmp', '{"version":1}');
    addTextFile('draft_meta_info.json', const JsonEncoder.withIndent('  ').convert(draftMetaInfo));
    addTextFile('draft_settings', draftSettings);
    addTextFile('draft_agency_config.json', '{"is_auto_agency_enabled":false}');
    addTextFile('draft_biz_config.json', '');
    addTextFile('draft.extra', '{"version":1}');
    addTextFile('key_value.json', '{}');
    addTextFile('timeline_layout.json', '{"dockItems":[],"layout":[]}');
    addTextFile('attachment_editing.json', '{"editing":{}}');
    addTextFile('attachment_pc_common.json', '{}');

    addTextFile('Timelines/project.json', timelinesProjectJson);
    addTextFile('Timelines/project.json.bak', timelinesProjectJson);
    addTextFile('Timelines/$timelineUuid/draft_content.json', draftContentString);
    addTextFile('Timelines/$timelineUuid/draft_content.json.bak', draftContentString);
    addTextFile('Timelines/$timelineUuid/template-2.tmp', draftContentString);
    addTextFile('Timelines/$timelineUuid/template.tmp', '{"version":1}');

    final zipBytes = ZipEncoder().encode(archive);
    if (zipBytes == null) {
      throw Exception("Gagal mengemas proyek ke dalam file ZIP.");
    }

    return {
      "zipBytes": Uint8List.fromList(zipBytes),
      "folderName": safeFolderName,
      "projectName": customProjectName.trim(),
      "beatsCount": xmlBeats.length,
      "photosCount": photoPaths.length,
      "hasAudio": hasAudioIncluded,
      "durationSec": (totalDurationMicros / 1000000).toStringAsFixed(2),
      "effectsList": appliedEffectsSummary.toList(),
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
      "id": _generateCapCutUuid(timeMicros + value.hashCode),
      "time_offset": timeMicros,
      "values": [value],
      "curveType": bezierData["curveType"],
      "left_control": bezierData["left_control"],
      "right_control": bezierData["right_control"],
    };
  }
}
