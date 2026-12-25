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
  String _status = "Pilih file XML AM untuk memindai seluruh struktur foto, audio, beat, efek & keyframe.";
  String? _selectedXmlPath;
  String? _selectedXmlName;
  String? _previewScanInfo;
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

  /// 1. Pilih File XML AM & Langsung Pindai Jumlah Foto, Audio, & Beat di Dalamnya
  Future<void> _pickAndScanXmlFile() async {
    await _requestStoragePermissions();
    try {
      FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['xml'],
      );

      if (result != null && result.files.single.path != null) {
        final filePath = result.files.single.path!;
        final fileName = result.files.single.name;
        final xmlContent = await File(filePath).readAsString();

        // Pindai struktur XML secara otomatis
        final scan = SujTranslatorEngine.deepScanAmXml(xmlContent);
        final photos = (scan['photoSlots'] as List).length;
        final audios = (scan['audioTracks'] as List).length;
        final beats = (scan['beatMarkersMs'] as List).length;

        final autoTitle = "JJ ${fileName.replaceAll('.xml', '').replaceAll('.XML', '')}";

        setState(() {
          _selectedXmlPath = filePath;
          _selectedXmlName = fileName;
          if (_projectNameController.text.trim().isEmpty) {
            _projectNameController.text = autoTitle;
          }
          _previewScanInfo =
              "Struktur Terbaca: $photos Slot Foto • $audios Track Audio • $beats Titik Beat";
          _status = "XML berhasil dipindai! Beri nama proyek lalu klik Simpan.";
          _reportText = null;
        });
      }
    } catch (e) {
      setState(() {
        _status = "Gagal membaca XML:\n$e";
        _previewScanInfo = null;
      });
    }
  }

  /// 2. Konversi Seluruh Struktur XML Menjadi Proyek CapCut Lengkap (.ZIP) & Simpan via Dialog Android
  Future<void> _convertAndSaveProject() async {
    if (_selectedXmlPath == null) return;

    final customName = _projectNameController.text.trim().isEmpty
        ? "Proyek_JJ_${DateTime.now().millisecondsSinceEpoch ~/ 1000}"
        : _projectNameController.text.trim();

    setState(() {
      _isProcessing = true;
      _status = "Mengonversi struktur foto, audio, beat, efek & keyframe ke proyek CapCut...";
    });

    try {
      final xmlContent = await File(_selectedXmlPath!).readAsString();

      final result = await SujTranslatorEngine.convertXmlToCompleteProjectZip(
        xmlContent: xmlContent,
        customProjectName: customName,
      );

      final folderName = result['folderName'] as String;
      final defaultZipName = "$folderName.zip";

      // Munculkan jendela Save As bawaan Android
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

      final savedFile = File(outputFilePath);
      if (!await savedFile.exists() || await savedFile.length() == 0) {
        await savedFile.writeAsBytes(result['zipBytes']);
      }

      final effects = (result['effectsList'] as List<String>);
      final effectStr = effects.isEmpty ? "Keyframe Bezier Murni" : effects.join(", ");

      setState(() {
        _status = "SUKSES! Proyek CapCut Lengkap Telah Disimpan.";
        _reportText = """
• Nama Proyek CapCut: ${result['projectName']}
• File ZIP Disimpan: $defaultZipName
• Struktur Foto Terbaca: ${result['xmlPhotosCount']} slot foto (${result['embeddedPhotosCount']} file lokal terbungkus)
• Struktur Audio & Beat: ${result['xmlAudiosCount']} track audio, ${result['beatMarkersCount']} titik beat (${result['durationSec']} detik)
• Efek JJ Terpasang: $effectStr

Cara Memasang di ZArchiver:
1. Ekstrak $defaultZipName di folder tempat Anda menyimpannya (misal Documents).
2. Pindahkan folder '$folderName' ke:
   Android/data/com.lemon.lvoverseas/files/new_drafts/
3. Buka CapCut—proyek '${result['projectName']}' langsung siap digunakan!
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
            const Icon(Icons.auto_fix_high_rounded, size: 76, color: Colors.cyanAccent),
            const SizedBox(height: 8),
            const Text(
              "Auto-Scan XML AM (Foto + Audio + Beat + Efek + Keyframe) ➔ CapCut",
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.white70),
            ),
            const SizedBox(height: 24),

            // 1. Pilih & Pindai XML AM
            ElevatedButton.icon(
              onPressed: _isProcessing ? null : _pickAndScanXmlFile,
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

            if (_previewScanInfo != null) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
                decoration: BoxDecoration(
                  color: Colors.cyanAccent.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _previewScanInfo!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.cyanAccent,
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],

            const SizedBox(height: 16),

            // 2. Ketik Nama Proyek Sendiri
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

            // 3. Simpan Proyek Lengkap (.ZIP)
            ElevatedButton.icon(
              onPressed: (_selectedXmlPath == null || _isProcessing) ? null : _convertAndSaveProject,
              icon: const Icon(Icons.save_rounded),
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
              style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold),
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
                  style: const TextStyle(color: Colors.amberAccent, fontSize: 12.5, height: 1.45),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
