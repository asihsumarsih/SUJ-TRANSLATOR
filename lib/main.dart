import 'dart:io';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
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
  String _status = "Siap menerjemahkan XML AM ke CapCut.";
  String? _outputJsonPath;

  Future<void> _pickAndTranslateXml() async {
    try {
      FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['xml'],
      );

      if (result != null && result.files.single.path != null) {
        File xmlFile = File(result.files.single.path!);
        String xmlContent = await xmlFile.readAsString();

        // Proses konversi menggunakan engine SUJ-TRANSLATOR
        String capcutJson = SujTranslatorEngine.translateXmlToCapCut(xmlContent);

        final directory = await getExternalStorageDirectory() ?? await getApplicationDocumentsDirectory();
        final outputFile = File('${directory.path}/draft_content.json');
        await outputFile.writeAsString(capcutJson);

        setState(() {
          _status = "SUJ-TRANSLATOR: Berhasil diterjemahkan!";
          _outputJsonPath = outputFile.path;
        });
      }
    } catch (e) {
      setState(() {
        _status = "Gagal memproses file: $e";
        _outputJsonPath = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'SUJ-TRANSLATOR',
          style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: 1.2),
        ),
        centerTitle: true,
      ),
      body: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Icon(Icons.sync_alt_rounded, size: 84, color: Colors.cyanAccent),
            const SizedBox(height: 16),
            const Text(
              "Alight Motion XML ➔ CapCut JSON",
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: Colors.white70),
            ),
            const SizedBox(height: 28),
            ElevatedButton.icon(
              onPressed: _pickAndTranslateXml,
              icon: const Icon(Icons.folder_open),
              label: const Text('Pilih File Preset XML'),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16),
                textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(height: 24),
            Text(_status, textAlign: TextAlign.center, style: const TextStyle(fontSize: 15)),
            if (_outputJsonPath != null) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.black26,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.cyanAccent.withOpacity(0.4)),
                ),
                child: SelectableText(
                  "Hasil tersimpan di:\n$_outputJsonPath",
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.amberAccent, fontSize: 12),
                ),
              ),
            ]
          ],
        ),
      ),
    );
  }
}

