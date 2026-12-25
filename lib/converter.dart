import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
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
  String _status = "Pilih file preset XML JJ, lalu tekan Simpan untuk membuat ZIP proyek CapCut.";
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

  /// Tombol 1: Pilih File Preset XML AM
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
          _status = "XML terpilih! Klik tombol Simpan di bawah untuk membuat ZIP proyek CapCut.";
          _reportText = null;
        });
      }
    } catch (e) {
      setState(() => _status = "Gagal memilih XML: $e");
    }
  }

  /// Tombol 2: Langsung Suntik ke Template Proyek CapCut Bawaan & Simpan sebagai ZIP
  Future<void> _convertAndSaveProjectZip() async {
    if (_selectedXmlPath == null) return;
    setState(() {
      _isProcessing = true;
      _status = "Menyuntikkan JJ XML ke proyek CapCut & mengemas ZIP...";
    });

    try {
      await _requestStoragePermissions();

      // Ambil template proyek CapCut lengkap yang tertanam di dalam aplikasi
      final byteData = await rootBundle.load('assets/base_project.zip');
      final templateZipBytes = byteData.buffer.asUint8List();

      final xmlContent = await File(_selectedXmlPath!).readAsString();

      final result = SujTranslatorEngine.buildInjectedProjectZip(
        templateZipBytes: templateZipBytes,
        xmlContent: xmlContent,
        xmlName: _selectedXmlName ?? 'preset_jj.xml',
        syncBeatDuration: _syncBeatDuration,
        loopPatternToAllPhotos: _loopPatternToAllPhotos,
      );

      // Simpan langsung ke folder Download/SUJ-TRANSLATOR (tanpa dialog pilih folder)
      Directory saveDir;
      if (Platform.isAndroid) {
        saveDir = Directory('/storage/emulated/0/Download/SUJ-TRANSLATOR');
        if (!await saveDir.exists()) {
          await saveDir.create(recursive: true);
        }
      } else {
        saveDir = await getApplicationDocumentsDirectory();
      }

      final cleanName = (_selectedXmlName ?? 'JJ_XML')
          .replaceAll('.xml', '')
          .replaceAll('.XML', '')
          .replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      final outZipName = "CapCut_${cleanName}.zip";
      final outFile = File('${saveDir.path}/$outZipName');
      await outFile.writeAsBytes(result['zipBytes']);

      final effects = (result['effectsList'] as List<String>);
      final effectStr = effects.isEmpty ? "Keyframe Bezier Murni" : effects.join(", ");

      setState(() {
        _status = "BERHASIL! File ZIP Proyek CapCut Telah Disimpan.";
        _reportText = """
• Nama Proyek di CapCut: ${result['projectTitle']}
• Lokasi File ZIP:
  Download/SUJ-TRANSLATOR/$outZipName
• File Internal Tersuntik: ${result['updatedFilesCount']} file (draft_content.json + Timelines + template-2.tmp)
• Pola Beat XML Terbaca: ${result['xmlBeatsCount']} beat
• Efek JJ Diterjemahkan: $effectStr

Cara Pakai:
Ekstrak $outZipName di ZArchiver, lalu salin folder proyeknya ke Android/data/com.lemon.lvoverseas/files/new_drafts/
""";
      });
    } catch (e) {
      setState(() {
        _status = "Gagal Menyimpan Proyek:\n$e";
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
            const Icon(Icons.auto_awesome_motion_rounded, size: 78, color: Colors.cyanAccent),
            const SizedBox(height: 10),
            const Text(
              "Konverter Preset XML AM ➔ ZIP Proyek CapCut",
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.white70),
            ),
            const SizedBox(height: 26),

            // Tombol 1: Pilih XML
            ElevatedButton.icon(
              onPressed: _isProcessing ? null : _pickXmlFile,
              icon: const Icon(Icons.code_rounded),
              label: Text(
                _selectedXmlName == null
                    ? '1. Pilih File Preset XML JJ'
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

            const SizedBox(height: 14),

            SwitchListTile(
              title: const Text(
                "Ikuti ketukan beat XML AM",
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
              subtitle: const Text(
                "Menyesuaikan durasi potongan klip sesuai ketukan beat XML",
                style: TextStyle(fontSize: 12, color: Colors.white60),
              ),
              value: _syncBeatDuration,
              activeColor: Colors.cyanAccent,
              onChanged: (val) => setState(() => _syncBeatDuration = val),
            ),

            SwitchListTile(
              title: const Text(
                "Ulangi gerakan JJ ke semua klip",
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
              subtitle: const Text(
                "Mengisi seluruh klip di dalam proyek hingga akhir",
                style: TextStyle(fontSize: 12, color: Colors.white60),
              ),
              value: _loopPatternToAllPhotos,
              activeColor: Colors.cyanAccent,
              onChanged: (val) => setState(() => _loopPatternToAllPhotos = val),
            ),

            const SizedBox(height: 20),

            // Tombol 2: Simpan ZIP Proyek Hasil Konversi (Langsung Simpan)
            ElevatedButton.icon(
              onPressed: (_selectedXmlPath == null || _isProcessing) ? null : _convertAndSaveProjectZip,
              icon: const Icon(Icons.save_alt_rounded),
              label: const Text('2. Simpan Proyek CapCut (.ZIP)'),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
                backgroundColor: Colors.tealAccent.shade700,
                foregroundColor: Colors.black,
                textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),

            const SizedBox(height: 22),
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
