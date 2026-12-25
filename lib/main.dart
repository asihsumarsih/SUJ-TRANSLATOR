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
  String _status = "Pilih file XML JJ dan file ZIP proyek CapCut Anda.";
  String? _selectedXmlPath;
  String? _selectedXmlName;
  String? _selectedZipPath;
  String? _selectedZipName;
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

  /// Langkah 1: Pilih File Preset XML AM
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
          _status = "XML siap! Sekarang pilih file ZIP proyek CapCut Anda.";
          _reportText = null;
        });
      }
    } catch (e) {
      setState(() => _status = "Gagal memilih XML: $e");
    }
  }

  /// Langkah 2: Pilih File ZIP Proyek CapCut (hasil kompres dari ZArchiver)
  Future<void> _pickZipFile() async {
    await _requestStoragePermissions();
    try {
      FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['zip'],
      );

      if (result != null && result.files.single.path != null) {
        setState(() {
          _selectedZipPath = result.files.single.path!;
          _selectedZipName = result.files.single.name;
          _status = "Siap suntik! Tekan tombol Langkah 3 di bawah.";
          _reportText = null;
        });
      }
    } catch (e) {
      setState(() => _status = "Gagal memilih ZIP: $e");
    }
  }

  /// Langkah 3: Suntik JJ ke ZIP & Simpan ZIP Baru di Download/SUJ-TRANSLATOR
  Future<void> _injectAndExportZip() async {
    if (_selectedXmlPath == null || _selectedZipPath == null) return;
    setState(() {
      _isProcessing = true;
      _status = "Membongkar ZIP, menyuntik JJ ke semua JSON & Timelines...";
    });

    try {
      await _requestStoragePermissions();

      final xmlContent = await File(_selectedXmlPath!).readAsString();
      final zipBytes = await File(_selectedZipPath!).readAsBytes();

      final result = SujTranslatorEngine.processCapCutZipBundle(
        zipBytes: zipBytes,
        xmlContent: xmlContent,
        syncBeatDuration: _syncBeatDuration,
        loopPatternToAllPhotos: _loopPatternToAllPhotos,
      );

      Directory outDir;
      if (Platform.isAndroid) {
        outDir = Directory('/storage/emulated/0/Download/SUJ-TRANSLATOR');
        if (!await outDir.exists()) {
          await outDir.create(recursive: true);
        }
      } else {
        outDir = await getApplicationDocumentsDirectory();
      }

      final cleanZipBase = (_selectedZipName ?? 'proyek_capcut.zip').replaceAll('.zip', '');
      final outFileName = "${cleanZipBase}_JJ_READY.zip";
      final outFile = File('${outDir.path}/$outFileName');
      await outFile.writeAsBytes(result['zipBytes']);

      final effects = (result['effectsList'] as List<String>);
      final effectStr = effects.isEmpty ? "Keyframe Bezier Murni" : effects.join(", ");
      final audioStr = (result['hasAudio'] as bool) ? "Aman & Terpasang" : "Belum ada track audio";

      setState(() {
        _status = "BERHASIL! File ZIP Proyek CapCut Siap Ekstrak.";
        _reportText = """
• Lokasi Hasil ZIP:
  Download/SUJ-TRANSLATOR/$outFileName
• File Internal Tersuntik: ${result['updatedFilesCount']} file (draft_content.json + Timelines + template-2.tmp)
• Foto Terisi JJ: ${result['clipsInjected']} dari ${result['totalPhotos']} foto
• Pola Beat XML Terbaca: ${result['xmlBeatsCount']} beat
• Efek JJ Diterjemahkan: $effectStr
• Track Audio/Lagu: $audioStr
""";
      });
    } catch (e) {
      setState(() {
        _status = "Gagal Proses ZIP:\n$e";
        _reportText = null;
      });
    } finally {
      setState(() => _isProcessing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isReady = _selectedXmlPath != null && _selectedZipPath != null;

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
            const Icon(Icons.folder_zip_rounded, size: 76, color: Colors.cyanAccent),
            const SizedBox(height: 8),
            const Text(
              "Suntik JJ XML AM ke ZIP Proyek CapCut Lengkap",
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.white70),
            ),
            const SizedBox(height: 22),

            // Tombol 1: Pilih XML AM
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

            // Tombol 2: Pilih ZIP Proyek CapCut
            ElevatedButton.icon(
              onPressed: _isProcessing ? null : _pickZipFile,
              icon: const Icon(Icons.archive_rounded),
              label: Text(
                _selectedZipName == null
                    ? '2. Pilih File ZIP Proyek CapCut'
                    : 'ZIP: $_selectedZipName',
                overflow: TextOverflow.ellipsis,
              ),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
                backgroundColor: Colors.indigo.shade700,
                foregroundColor: Colors.white,
                textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
            ),

            const SizedBox(height: 12),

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

            // Tombol 3: Proses & Simpan ZIP
            ElevatedButton.icon(
              onPressed: (!isReady || _isProcessing) ? null : _injectAndExportZip,
              icon: const Icon(Icons.bolt_rounded),
              label: const Text('3. Suntik JJ & Simpan ZIP ke Download'),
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
