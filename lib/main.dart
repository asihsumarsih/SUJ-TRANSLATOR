import 'dart:io';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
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
  String _status = "1. Pilih file XML AM terlebih dahulu.";
  String? _selectedXmlPath;
  String? _selectedXmlName;
  String? _savedInfoPath;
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

  /// Langkah 1: Pilih File XML AM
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
          _status = "XML siap! Pilih metode ekspor atau timpa langsung ke CapCut.";
          _savedInfoPath = null;
        });
      }
    } catch (e) {
      setState(() {
        _status = "Gagal memilih XML: $e";
      });
    }
  }

  /// Opsi A: Simpan ke Folder Download Publik
  Future<void> _exportToDownload() async {
    if (_selectedXmlPath == null) return;
    setState(() => _isProcessing = true);

    try {
      await _requestStoragePermissions();
      final xmlContent = await File(_selectedXmlPath!).readAsString();
      final capcutJson = SujTranslatorEngine.translateXmlToStandaloneJson(xmlContent);

      Directory targetDir;
      if (Platform.isAndroid) {
        targetDir = Directory('/storage/emulated/0/Download/SUJ-TRANSLATOR');
        if (!await targetDir.exists()) {
          await targetDir.create(recursive: true);
        }
      } else {
        targetDir = await getApplicationDocumentsDirectory();
      }

      final fileName = "draft_content_${DateTime.now().millisecondsSinceEpoch ~/ 1000}.json";
      final outputFile = File('${targetDir.path}/$fileName');
      await outputFile.writeAsString(capcutJson);

      setState(() {
        _status = "Berhasil disimpan ke folder Download!";
        _savedInfoPath = outputFile.path;
      });
    } catch (e) {
      setState(() {
        _status = "Gagal ekspor: $e";
      });
    } finally {
      setState(() => _isProcessing = false);
    }
  }

  /// Opsi B: Suntikkan Langsung ke Folder Draf Proyek CapCut
  Future<void> _injectDirectToCapCut() async {
    if (_selectedXmlPath == null) return;
    setState(() => _isProcessing = true);

    try {
      await _requestStoragePermissions();

      // Buka pemilih folder untuk menuju direktori proyek CapCut
      String? selectedDirectory = await FilePicker.platform.getDirectoryPath(
        dialogTitle: 'Pilih Folder Proyek CapCut (yang berisi draft_content.json)',
      );

      if (selectedDirectory == null) {
        setState(() {
          _status = "Pemilihan folder CapCut dibatalkan.";
          _isProcessing = false;
        });
        return;
      }

      final draftFile = File('$selectedDirectory/draft_content.json');
      if (!await draftFile.exists()) {
        throw Exception(
          "File draft_content.json tidak ditemukan di folder ini!\nPastikan Anda memilih folder proyek di dalam new_drafts.",
        );
      }

      // Buat cadangan otomatis sebelum menimpa
      final backupFile = File('$selectedDirectory/draft_content.json.bak');
      await draftFile.copy(backupFile.path);

      // Baca XML & gabungkan ke draf CapCut yang sudah ada
      final xmlContent = await File(_selectedXmlPath!).readAsString();
      final existingDraftContent = await draftFile.readAsString();
      final updatedDraftJson = SujTranslatorEngine.injectIntoExistingDraft(
        existingDraftContent,
        xmlContent,
      );

      // Tulis ulang draft_content.json dengan keyframe JJ baru
      await draftFile.writeAsString(updatedDraftJson);

      setState(() {
        _status = "SUKSES! Keyframe JJ telah disuntikkan ke proyek CapCut.";
        _savedInfoPath = "Target: ${draftFile.path}\n(Cadangan tersimpan sebagai draft_content.json.bak)";
      });
    } catch (e) {
      setState(() {
        _status = "Gagal Inject ke CapCut:\n$e";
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
        padding: const EdgeInsets.all(24.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Icon(Icons.auto_fix_high_rounded, size: 76, color: Colors.cyanAccent),
            const SizedBox(height: 12),
            const Text(
              "AM XML (Bezier JJ) ➔ CapCut Direct Injector",
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.white70),
            ),
            const SizedBox(height: 28),

            // Tombol Langkah 1
            ElevatedButton.icon(
              onPressed: _isProcessing ? null : _pickXmlFile,
              icon: const Icon(Icons.upload_file_rounded),
              label: Text(
                _selectedXmlName == null
                    ? '1. Pilih File Preset XML AM'
                    : 'XML Terpilih: $_selectedXmlName',
                overflow: TextOverflow.ellipsis,
              ),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
                backgroundColor: Colors.cyan.shade800,
                foregroundColor: Colors.white,
                textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
            ),

            const SizedBox(height: 16),

            // Tombol Langkah 2A (Direct Inject ke CapCut)
            ElevatedButton.icon(
              onPressed: (_selectedXmlPath == null || _isProcessing) ? null : _injectDirectToCapCut,
              icon: const Icon(Icons.bolt_rounded),
              label: const Text('2A. Suntikkan Langsung ke Draf CapCut'),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
                backgroundColor: Colors.tealAccent.shade700,
                foregroundColor: Colors.black,
                textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
            ),

            const SizedBox(height: 12),

            // Tombol Langkah 2B (Simpan ke Download)
            OutlinedButton.icon(
              onPressed: (_selectedXmlPath == null || _isProcessing) ? null : _exportToDownload,
              icon: const Icon(Icons.download_rounded),
              label: const Text('2B. Simpan JSON ke Folder Download'),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
              ),
            ),

            const SizedBox(height: 24),
            if (_isProcessing) const Center(child: CircularProgressIndicator()),
            const SizedBox(height: 12),
            Text(
              _status,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
            ),

            if (_savedInfoPath != null) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.black26,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.cyanAccent.withOpacity(0.5)),
                ),
                child: SelectableText(
                  _savedInfoPath!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.amberAccent, fontSize: 12),
                ),
              ),
            ],

            const SizedBox(height: 24),
            const Text(
              "Catatan Android 11+: Jika sistem memblokir akses folder Android/data, berikan izin 'Akses Semua File' untuk SUJ-TRANSLATOR di Pengaturan HP.",
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white54, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}
