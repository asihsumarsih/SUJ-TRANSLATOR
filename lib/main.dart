import 'dart:io';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import 'converter.dart';

void main() {
  runApp(const SujTranslatorApp());
}

class SujTranslatorApp extends StatelessWidget {
  const SujTranslatorApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SUJ-TRANSLATOR',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true),
      home: const TranslatorHomePage(),
    );
  }
}

class TranslatorHomePage extends StatefulWidget {
  const TranslatorHomePage({super.key});

  @override
  State<TranslatorHomePage> createState() => _TranslatorHomePageState();
}

class _TranslatorHomePageState extends State<TranslatorHomePage> {
  String _status = "Masukkan semua foto & lagu di CapCut dulu, lalu pilih preset XML JJ di sini.";
  String? _selectedXmlPath;
  String? _selectedXmlName;
  String? _reportText;
  bool _syncBeatDuration = true;
  bool _loopPatternToAllPhotos = true;
  bool _isProcessing = false;

  Future<void> _requestStoragePermissions() async {
    if (Platform.isAndroid) {
      if (await Permission.manageExternalStorage.isDenied) {
        await Permission.manageExternalStorage.request();
      }
      if (await Permission.storage.isDenied) {
        await Permission.storage.request();
      }
    }
  }

  Future<void> _pickXmlFile() async {
    await _requestStoragePermissions();
    try {
      FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['xml'],
      );

      if (result != null && result.files.single.path != null) {
        setState(() {
          _selectedXmlPath = result.files.single.path!;
          _selectedXmlName = result.files.single.name;
          _status = "Preset XML siap! Klik tombol Langkah 2 untuk menyuntik ke proyek CapCut.";
          _reportText = null;
        });
      }
    } catch (e) {
      setState(() => _status = "Gagal memilih XML: $e");
    }
  }

  Future<void> _injectToCapCutFolder() async {
    if (_selectedXmlPath == null) return;
    setState(() => _isProcessing = true);

    try {
      await _requestStoragePermissions();

      String? selectedDirectory = await FilePicker.platform.getDirectoryPath(
        dialogTitle: 'Pilih Folder Proyek CapCut (di dalam new_drafts)',
      );

      if (selectedDirectory == null) {
        setState(() {
          _status = "Pemilihan folder dibatalkan.";
          _isProcessing = false;
        });
        return;
      }

      final draftFile = File('$selectedDirectory/draft_content.json');
      if (!await draftFile.exists()) {
        throw Exception(
          "File draft_content.json tidak ditemukan di folder ini!\nPastikan Anda memilih folder kode proyek di dalam Android/data/com.lemon.lvoverseas/files/new_drafts/",
        );
      }

      // Simpan backup otomatis sebelum menimpa
      await draftFile.copy('$selectedDirectory/draft_content.json.bak');

      final xmlContent = await File(_selectedXmlPath!).readAsString();
      final existingDraft = await draftFile.readAsString();

      final result = SujTranslatorEngine.injectCompleteJjToCapCut(
        existingDraftJson: existingDraft,
        xmlContent: xmlContent,
        syncBeatDuration: _syncBeatDuration,
        loopPatternToAllPhotos: _loopPatternToAllPhotos,
      );

      await draftFile.writeAsString(result['updatedJson'] as String);

      // Simpan juga salinan di Download/SUJ-TRANSLATOR sebagai cadangan
      final backupDir = Directory('/storage/emulated/0/Download/SUJ-TRANSLATOR');
      if (!await backupDir.exists()) {
        await backupDir.create(recursive: true);
      }
      await File('${backupDir.path}/draft_content.json').writeAsString(result['updatedJson'] as String);

      final effects = (result['effectsList'] as List<String>);
      final effectStr = effects.isEmpty ? "Keyframe Bezier Murni" : effects.join(", ");
      final audioStr = (result['hasAudio'] as bool) ? "Aman & Terpasang" : "Belum ada track audio";

      setState(() {
        _status = "SUKSES! Preset JJ XML berhasil disuntikkan ke CapCut.";
        _reportText = """
• Foto Terisi JJ: ${result['clipsInjected']} dari ${result['totalPhotosInCapCut']} foto
• Pola Beat XML Terbaca: ${result['xmlBeatsCount']} beat
• Efek JJ Diterjemahkan: $effectStr
• Track Audio/Lagu: $audioStr
• Cadangan File: Download/SUJ-TRANSLATOR/draft_content.json
""";
      });
    } catch (e) {
      setState(() {
        _status = "Gagal Suntik JJ:\n$e";
        _reportText = null;
      });
    } finally {
      setState(() => _isProcessing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'SUJ-TRANSLATOR',
          style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: 1.5),
        ),
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(22.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Icon(Icons.graphic_eq_rounded, size: 74, color: Colors.cyanAccent),
            const SizedBox(height: 8),
            const Text(
              "AM XML JJ (Beat + Semua Foto + Efek + Audio) ➔ CapCut",
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.white70),
            ),
            const SizedBox(height: 22),

            // Tombol 1: Pilih XML
            ElevatedButton.icon(
              onPressed: _isProcessing ? null : _pickXmlFile,
              icon: const Icon(Icons.code_rounded),
              label: Text(
                _selectedXmlName == null
                    ? '1. Pilih Preset XML JJ (Alight Motion)'
                    : 'XML: $_selectedXmlName',
                overflow: TextOverflow.ellipsis,
              ),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
                backgroundColor: Colors.cyan.shade800,
                foregroundColor: Colors.white,
                textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
            ),

            const SizedBox(height: 12),

            // Sakelar 1: Sinkronisasi Durasi Beat XML
            SwitchListTile(
              title: const Text(
                "Ikuti ketukan beat XML AM",
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
              subtitle: const Text(
                "Otomatis mengatur panjang durasi tiap foto sesuai beat XML",
                style: TextStyle(fontSize: 12, color: Colors.white60),
              ),
              value: _syncBeatDuration,
              activeColor: Colors.cyanAccent,
              onChanged: (val) => setState(() => _syncBeatDuration = val),
            ),

            // Sakelar 2: Ulangi Pola ke Semua Foto
            SwitchListTile(
              title: const Text(
                "Suntik ke semua foto (Loop pola)",
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
              subtitle: const Text(
                "Mengisi seluruh foto di timeline hingga akhir lagu",
                style: TextStyle(fontSize: 12, color: Colors.white60),
              ),
              value: _loopPatternToAllPhotos,
              activeColor: Colors.cyanAccent,
              onChanged: (val) => setState(() => _loopPatternToAllPhotos = val),
            ),

            const SizedBox(height: 16),

            // Tombol 2: Suntik ke Proyek CapCut
            ElevatedButton.icon(
              onPressed: (_selectedXmlPath == null || _isProcessing) ? null : _injectToCapCutFolder,
              icon: const Icon(Icons.bolt_rounded),
              label: const Text('2. Suntik JJ ke Folder Proyek CapCut'),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
                backgroundColor: Colors.tealAccent.shade700,
                foregroundColor: Colors.black,
                textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
            ),

            const SizedBox(height: 20),
            if (_isProcessing) const Center(child: CircularProgressIndicator()),
            Text(
              _status,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
            ),

            if (_reportText != null) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.black26,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.cyanAccent.withOpacity(0.5)),
                ),
                child: SelectableText(
                  _reportText!,
                  style: const TextStyle(color: Colors.amberAccent, fontSize: 13, height: 1.4),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
