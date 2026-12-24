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
  String _status = "Siap menerjemahkan XML AM (Bezier JJ) ke CapCut.";
  String? _outputJsonPath;
  bool _isProcessing = false;

  Future<Directory> _getPublicDownloadDir() async {
    // Minta izin penyimpanan untuk Android
    if (Platform.isAndroid) {
      if (await Permission.manageExternalStorage.isDenied) {
        await Permission.manageExternalStorage.request();
      }
      if (await Permission.storage.isDenied) {
        await Permission.storage.request();
      }

      final publicDownload = Directory('/storage/emulated/0/Download/SUJ-TRANSLATOR');
      if (!await publicDownload.exists()) {
        await publicDownload.create(recursive: true);
      }
      return publicDownload;
    }
    return await getApplicationDocumentsDirectory();
  }

  Future<void> _pickAndTranslateXml() async {
    setState(() {
      _isProcessing = true;
      _status = "Memproses file XML...";
    });

    try {
      FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['xml'],
      );

      if (result != null && result.files.single.path != null) {
        File xmlFile = File(result.files.single.path!);
        String xmlContent = await xmlFile.readAsString();

        // Terjemahkan XML + Grafik Bezier JJ
        String capcutJson = SujTranslatorEngine.translateXmlToCapCut(xmlContent);

        // Simpan ke folder publik Download/SUJ-TRANSLATOR
        final targetDir = await _getPublicDownloadDir();
        final fileName = "draft_content_${DateTime.now().millisecondsSinceEpoch ~/ 1000}.json";
        final outputFile = File('${targetDir.path}/$fileName');
        await outputFile.writeAsString(capcutJson);

        setState(() {
          _status = "Berhasil! Grafik Bezier & Keyframe tersimpan.";
          _outputJsonPath = outputFile.path;
        });
      } else {
        setState(() {
          _status = "Pemilihan file dibatalkan.";
        });
      }
    } catch (e) {
      setState(() {
        _status = "Gagal memproses: $e";
        _outputJsonPath = null;
      });
    } finally {
      setState(() {
        _isProcessing = false;
      });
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
      body: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Icon(Icons.auto_graph_rounded, size: 84, color: Colors.cyanAccent),
            const SizedBox(height: 16),
            const Text(
              "AM XML (Bezier JJ) ➔ CapCut JSON",
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Colors.white70),
            ),
            const SizedBox(height: 28),
            ElevatedButton.icon(
              onPressed: _isProcessing ? null : _pickAndTranslateXml,
              icon: _isProcessing
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.file_open_rounded),
              label: Text(_isProcessing ? 'Menerjemahkan...' : 'Pilih & Konversi XML AM'),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16),
                textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(height: 24),
            Text(_status, textAlign: TextAlign.center, style: const TextStyle(fontSize: 15)),
            if (_outputJsonPath != null) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.black26,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.cyanAccent.withOpacity(0.5)),
                ),
                child: Column(
                  children: [
                    const Text(
                      "Lokasi File di ZArchiver:",
                      style: TextStyle(fontWeight: FontWeight.bold, color: Colors.cyanAccent, fontSize: 13),
                    ),
                    const SizedBox(height: 6),
                    SelectableText(
                      _outputJsonPath!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.amberAccent, fontSize: 12),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      "Ubah nama file menjadi draft_content.json saat menimpa di folder proyek CapCut.",
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white60, fontSize: 11),
                    ),
                  ],
                ),
              ),
            ]
          ],
        ),
      ),
    );
  }
}
