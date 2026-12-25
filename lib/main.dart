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
  final TextEditingController _projectNameController = TextEditingController();
  String _status = "Pilih file XML AM, beri nama proyek, lalu tekan Simpan.";
  String? _selectedXmlPath;
  String? _selectedXmlName;
  String? _reportText;
  bool _isProcessing = false;

  @override
  void dispose() {
    _projectNameController.dispose();
    super.dispose();
  }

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

  /// Tombol 1: Pilih Preset XML Alight Motion
  Future<void> _pickXmlFile() async {
    await _requestStoragePermissions();
    try {
      FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['xml'],
      );

      if (result != null && result.files.single.path != null) {
        final fileName = result.files.single.name;
        final autoTitle = "JJ ${fileName.replaceAll('.xml', '').replaceAll('.XML', '')}";
        setState(() {
          _selectedXmlPath = result.files.single.path!;
          _selectedXmlName = fileName;
          if (_projectNameController.text.trim().isEmpty) {
            _projectNameController.text = autoTitle;
          }
          _status = "XML siap dikonversi! Atur nama proyek lalu tekan Simpan.";
          _reportText = null;
        });
      }
    } catch (e) {
      setState(() => _status = "Gagal memilih XML: $e");
    }
  }

  /// Tombol 2: Konversi XML AM menjadi Proyek CapCut Lengkap (.ZIP)
  Future<void> _convertAndSaveProject() async {
    if (_selectedXmlPath == null) return;

    final customName = _projectNameController.text.trim().isEmpty
        ? "Proyek_JJ_${DateTime.now().millisecondsSinceEpoch ~/ 1000}"
        : _projectNameController.text.trim();

    setState(() {
      _isProcessing = true;
      _status = "Membangun proyek CapCut '$customName' dari XML AM...";
    });

    try {
      await _requestStoragePermissions();
      final xmlContent = await File(_selectedXmlPath!).readAsString();

      final result = SujTranslatorEngine.generateStandaloneCapCutZip(
        xmlContent: xmlContent,
        customProjectName: customName,
      );

      // Simpan otomatis ke folder Download/SUJ-TRANSLATOR (tanpa pop-up pilih folder)
      Directory saveDir;
      if (Platform.isAndroid) {
        saveDir = Directory('/storage/emulated/0/Download/SUJ-TRANSLATOR');
        if (!await saveDir.exists()) {
          await saveDir.create(recursive: true);
        }
      } else {
        saveDir = await getApplicationDocumentsDirectory();
      }

      final folderName = result['folderName'] as String;
      final zipFileName = "$folderName.zip";
      final outFile = File('${saveDir.path}/$zipFileName');
      await outFile.writeAsBytes(result['zipBytes']);

      final effects = (result['effectsList'] as List<String>);
      final effectStr = effects.isEmpty ? "Keyframe Bezier Murni" : effects.join(", ");

      setState(() {
        _status = "BERHASIL! Proyek CapCut Siap Ekstrak.";
        _reportText = """
• Nama Proyek di CapCut: ${result['projectName']}
• File ZIP Tersimpan di:
  Download/SUJ-TRANSLATOR/$zipFileName
• Jumlah Klip / Beat JJ: ${result['clipsCount']} klip (${result['durationSec']} detik)
• Efek JJ Diterjemahkan: $effectStr

Cara Pakai di ZArchiver:
1. Buka Download/SUJ-TRANSLATOR/$zipFileName
2. Ekstrak folder '$folderName' ke:
   Android/data/com.lemon.lvoverseas/files/new_drafts/
3. Buka CapCut, klik tiap klip lalu pilih 'Ganti (Replace)' dengan foto Anda & masukkan audio JJ.
""";
      });
    } catch (e) {
      setState(() {
        _status = "Gagal Konversi:\n$e";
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
            const Icon(Icons.movie_filter_rounded, size: 78, color: Colors.cyanAccent),
            const SizedBox(height: 8),
            const Text(
              "Alight Motion XML JJ ➔ Proyek CapCut Utuh (.ZIP)",
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.white70),
            ),
            const SizedBox(height: 24),

            // Langkah 1: Pilih XML AM
            ElevatedButton.icon(
              onPressed: _isProcessing ? null : _pickXmlFile,
              icon: const Icon(Icons.code_rounded),
              label: Text(
                _selectedXmlName == null
                    ? '1. Pilih File Preset XML AM'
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

            const SizedBox(height: 16),

            // Langkah 2: Kolom Nama Proyek Custom
            TextField(
              controller: _projectNameController,
              decoration: InputDecoration(
                labelText: '2. Nama Proyek CapCut Anda',
                hintText: 'Contoh: JJ Viral Jedag Jedug',
                prefixIcon: const Icon(Icons.edit_rounded, color: Colors.cyanAccent),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                filled: true,
                fillColor: Colors.black26,
              ),
            ),

            const SizedBox(height: 20),

            // Langkah 3: Tombol Simpan Hasil Proyek
            ElevatedButton.icon(
              onPressed: (_selectedXmlPath == null || _isProcessing) ? null : _convertAndSaveProject,
              icon: const Icon(Icons.save_alt_rounded),
              label: const Text('3. Simpan Proyek CapCut (.ZIP)'),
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
                  style: const TextStyle(color: Colors.amberAccent, fontSize: 13, height: 1.45),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
