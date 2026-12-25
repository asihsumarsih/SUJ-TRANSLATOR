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
  final TextEditingController _projectNameController = TextEditingController();
  String _status = "Pilih file XML AM, ketik nama proyek, lalu tekan Simpan.";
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
      if (await Permission.storage.isDenied) {
        await Permission.storage.request();
      }
    }
  }

  /// Langkah 1: Pilih Preset XML Alight Motion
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

  /// Langkah 2: Konversi XML AM & Buka Dialog "Simpan Sebagai (Save As)" Bawaan Android
  Future<void> _convertAndSaveWithDialog() async {
    if (_selectedXmlPath == null) return;

    final customName = _projectNameController.text.trim().isEmpty
        ? "Proyek_JJ_${DateTime.now().millisecondsSinceEpoch ~/ 1000}"
        : _projectNameController.text.trim();

    setState(() {
      _isProcessing = true;
      _status = "Menyiapkan proyek CapCut '$customName'...";
    });

    try {
      final xmlContent = await File(_selectedXmlPath!).readAsString();

      // Bangun seluruh struktur proyek CapCut (.zip) di memori
      final result = SujTranslatorEngine.generateStandaloneCapCutZip(
        xmlContent: xmlContent,
        customProjectName: customName,
      );

      final folderName = result['folderName'] as String;
      final defaultZipName = "$folderName.zip";

      // Munculkan jendela "Simpan / Save As" sistem Android (bisa simpan ke Documents, Download, dll.)
      String? outputFilePath = await FilePicker.platform.saveFile(
        dialogTitle: 'Simpan File Proyek CapCut (.zip)',
        fileName: defaultZipName,
        type: FileType.custom,
        allowedExtensions: ['zip'],
        bytes: result['zipBytes'],
      );

      if (outputFilePath == null) {
        setState(() {
          _status = "Penyimpanan dibatalkan.";
          _isProcessing = false;
        });
        return;
      }

      // Pada beberapa versi Android, saveFile hanya mengembalikan path tanpa menulis bytes otomatis
      final savedFile = File(outputFilePath);
      if (!await savedFile.exists() || await savedFile.length() == 0) {
        await savedFile.writeAsBytes(result['zipBytes']);
      }

      final effects = (result['effectsList'] as List<String>);
      final effectStr = effects.isEmpty ? "Keyframe Bezier Murni" : effects.join(", ");

      setState(() {
        _status = "BERHASIL DISIMPAN!";
        _reportText = """
• Nama Proyek di CapCut: ${result['projectName']}
• File ZIP Disimpan: $defaultZipName
• Jumlah Klip / Beat JJ: ${result['clipsCount']} klip (${result['durationSec']} detik)
• Efek JJ Diterjemahkan: $effectStr

Langkah Selanjutnya di ZArchiver:
1. Buka lokasi tempat Anda menyimpan $defaultZipName (misal folder Documents).
2. Ekstrak folder '$folderName' lalu pindahkan ke:
   Android/data/com.lemon.lvoverseas/files/new_drafts/
""";
      });
    } catch (e) {
      setState(() {
        _status = "Gagal Menyimpan:\n$e";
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
                hintText: 'Contoh: JJ Jedag Jedug',
                prefixIcon: const Icon(Icons.edit_rounded, color: Colors.cyanAccent),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                filled: true,
                fillColor: Colors.black26,
              ),
            ),

            const SizedBox(height: 20),

            // Langkah 3: Tombol Simpan (Memunculkan Dialog Save As Bawaan Android)
            ElevatedButton.icon(
              onPressed: (_selectedXmlPath == null || _isProcessing) ? null : _convertAndSaveWithDialog,
              icon: const Icon(Icons.save_rounded),
              label: const Text('3. Simpan Proyek (.ZIP)'),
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
