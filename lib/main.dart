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
  String _status = "Lengkapi XML AM, Foto-foto, & Audio JJ, lalu tekan Simpan.";
  String? _selectedXmlPath;
  String? _selectedXmlName;
  List<String> _selectedPhotoPaths = [];
  String? _selectedAudioPath;
  String? _selectedAudioName;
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

  /// 1. Pilih File Preset XML AM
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
          _status = "XML terpilih. Sekarang pilih foto-foto dari galeri Anda.";
          _reportText = null;
        });
      }
    } catch (e) {
      setState(() => _status = "Gagal memilih XML: $e");
    }
  }

  /// 2. Pilih Banyak Foto Sekaligus dari Galeri
  Future<void> _pickPhotos() async {
    await _requestStoragePermissions();
    try {
      FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.image,
        allowMultiple: true,
      );

      if (result != null && result.paths.isNotEmpty) {
        setState(() {
          _selectedPhotoPaths = result.paths.whereType<String>().toList();
          _status = "${_selectedPhotoPaths.length} foto siap dimasukkan ke proyek!";
          _reportText = null;
        });
      }
    } catch (e) {
      setState(() => _status = "Gagal memilih foto: $e");
    }
  }

  /// 3. Pilih Lagu / Audio JJ (MP3/M4A/WAV)
  Future<void> _pickAudio() async {
    await _requestStoragePermissions();
    try {
      FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.audio,
      );

      if (result != null && result.files.single.path != null) {
        setState(() {
          _selectedAudioPath = result.files.single.path!;
          _selectedAudioName = result.files.single.name;
          _status = "Audio JJ terpasang! Klik Simpan untuk membungkus proyek CapCut.";
          _reportText = null;
        });
      }
    } catch (e) {
      setState(() => _status = "Gagal memilih audio: $e");
    }
  }

  /// 4. Bangun Proyek CapCut Lengkap + Buka Dialog Save As Android
  Future<void> _buildAndSaveProject() async {
    if (_selectedXmlPath == null || _selectedPhotoPaths.isEmpty) return;

    final customName = _projectNameController.text.trim().isEmpty
        ? "Proyek_JJ_${DateTime.now().millisecondsSinceEpoch ~/ 1000}"
        : _projectNameController.text.trim();

    setState(() {
      _isProcessing = true;
      _status = "Membungkus foto, audio, beat, efek & keyframe JJ ke proyek CapCut...";
    });

    try {
      final xmlContent = await File(_selectedXmlPath!).readAsString();

      final result = await SujTranslatorEngine.buildFullCapCutProjectZip(
        xmlContent: xmlContent,
        customProjectName: customName,
        photoPaths: _selectedPhotoPaths,
        audioPath: _selectedAudioPath,
      );

      final folderName = result['folderName'] as String;
      final defaultZipName = "$folderName.zip";

      // Munculkan dialog Save As bawaan Android (bisa simpan ke Documents, Download, dll.)
      String? outputFilePath = await FilePicker.platform.saveFile(
        dialogTitle: 'Simpan Proyek CapCut Lengkap (.zip)',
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
      final audioStatus = (result['hasAudio'] as bool)
          ? "Terpasang ($_selectedAudioName)"
          : "Tidak memakai audio eksternal";

      setState(() {
        _status = "SUKSES! File ZIP Proyek CapCut Lengkap Tersimpan.";
        _reportText = """
• Nama Proyek di CapCut: ${result['projectName']}
• File ZIP Disimpan: $defaultZipName
• Isi Media: ${result['photosCount']} Foto asli dibungkus ke folder video/
• Track Audio: $audioStatus
• Potongan Beat & Keyframe: ${result['beatsCount']} beat (${result['durationSec']} detik)
• Efek CapCut Terpasang: $effectStr

Cara Memasang di ZArchiver:
1. Ekstrak $defaultZipName di folder tempat Anda menyimpannya (misal Documents).
2. Pindahkan folder '$folderName' ke:
   Android/data/com.lemon.lvoverseas/files/new_drafts/
3. Buka CapCut—proyek '${result['projectName']}' langsung siap diputar & diekspor!
""";
      });
    } catch (e) {
      setState(() {
        _status = "Gagal Membangun Proyek:\n$e";
        _reportText = null;
      });
    } finally {
      setState(() => _isProcessing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isReady = _selectedXmlPath != null && _selectedPhotoPaths.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'SUJ-TRANSLATOR',
          style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: 1.5),
        ),
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Icon(Icons.movie_creation_rounded, size: 70, color: Colors.cyanAccent),
            const SizedBox(height: 6),
            const Text(
              "XML AM (Foto + Audio + Beat + Efek + Keyframe) ➔ Proyek CapCut",
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.white70),
            ),
            const SizedBox(height: 20),

            // 1. Pilih XML AM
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
                padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
                backgroundColor: Colors.cyan.shade800,
                foregroundColor: Colors.white,
                textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
              ),
            ),

            const SizedBox(height: 10),

            // 2. Pilih Foto-foto Galeri
            ElevatedButton.icon(
              onPressed: _isProcessing ? null : _pickPhotos,
              icon: const Icon(Icons.photo_library_rounded),
              label: Text(
                _selectedPhotoPaths.isEmpty
                    ? '2. Pilih Foto-Foto dari Galeri (Bisa Banyak)'
                    : 'Foto Terpilih: ${_selectedPhotoPaths.length} Foto',
              ),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
                backgroundColor: Colors.indigo.shade700,
                foregroundColor: Colors.white,
                textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
              ),
            ),

            const SizedBox(height: 10),

            // 3. Pilih Lagu / Audio JJ
            ElevatedButton.icon(
              onPressed: _isProcessing ? null : _pickAudio,
              icon: const Icon(Icons.music_note_rounded),
              label: Text(
                _selectedAudioName == null
                    ? '3. Pilih Lagu / Audio JJ (Opsional)'
                    : 'Audio: $_selectedAudioName',
                overflow: TextOverflow.ellipsis,
              ),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
                backgroundColor: Colors.deepPurple.shade700,
                foregroundColor: Colors.white,
                textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
              ),
            ),

            const SizedBox(height: 14),

            // 4. Nama Proyek Custom
            TextField(
              controller: _projectNameController,
              decoration: InputDecoration(
                labelText: '4. Nama Proyek CapCut Anda',
                hintText: 'Contoh: JJ Viral Jedag Jedug',
                prefixIcon: const Icon(Icons.edit_rounded, color: Colors.cyanAccent),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                filled: true,
                fillColor: Colors.black26,
              ),
            ),

            const SizedBox(height: 18),

            // 5. Tombol Simpan (Save As Dialog Android)
            ElevatedButton.icon(
              onPressed: (!isReady || _isProcessing) ? null : _buildAndSaveProject,
              icon: const Icon(Icons.save_rounded),
              label: const Text('5. Simpan Proyek CapCut (.ZIP)'),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
                backgroundColor: Colors.tealAccent.shade700,
                foregroundColor: Colors.black,
                textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),

            const SizedBox(height: 18),
            if (_isProcessing) const Center(child: CircularProgressIndicator()),
            Text(
              _status,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
            ),

            if (_reportText != null) ...[
              const SizedBox(height: 12),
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
