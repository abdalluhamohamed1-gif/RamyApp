import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

void main() => runApp(const RamyVoiceApp());

class RamyVoiceApp extends StatelessWidget {
  const RamyVoiceApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'صوتي',
        theme: ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true),
        home: const VoicePage(),
      );
}

class VoicePage extends StatefulWidget {
  const VoicePage({super.key});

  @override
  State<VoicePage> createState() => _VoicePageState();
}

class _VoicePageState extends State<VoicePage> {
  // Override with: flutter run --dart-define=VOICE_API_URL=https://your-host/api/tts/synthesize
  static const String apiUrl = String.fromEnvironment(
    'VOICE_API_URL',
    defaultValue: 'http://10.0.2.2:8080/api/tts/synthesize',
  );

  final _textController = TextEditingController();
  final _player = AudioPlayer();
  PlatformFile? _reference;
  bool _busy = false;
  String? _message;

  Future<void> _pickReference() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['wav'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return;
    setState(() {
      _reference = result.files.single;
      _message = 'تم اختيار: ${_reference!.name}';
    });
  }

  Future<void> _generateAndPlay() async {
    final text = _textController.text.trim();
    final reference = _reference;
    if (text.isEmpty || reference == null) {
      setState(() => _message = 'أدخل النص واختر عينة WAV لصوتك.');
      return;
    }

    setState(() {
      _busy = true;
      _message = 'جارٍ توليد الصوت… قد يستغرق وقتًا على المعالج CPU.';
    });

    try {
      final bytes = reference.bytes ??
          (reference.path == null ? null : await File(reference.path!).readAsBytes());
      if (bytes == null) throw Exception('تعذرت قراءة ملف العينة.');

      final request = http.MultipartRequest('POST', Uri.parse(apiUrl));
      request.fields['text'] = text;
      request.fields['language'] = 'ar';
      request.files.add(http.MultipartFile.fromBytes(
        'speaker_file',
        bytes,
        filename: reference.name.toLowerCase().endsWith('.wav')
            ? reference.name
            : 'speaker.wav',
      ));

      final streamed = await request.send().timeout(const Duration(minutes: 5));
      final response = await http.Response.fromStream(streamed);
      if (response.statusCode != 200) {
        throw Exception('الخادم أعاد ${response.statusCode}: ${response.body}');
      }

      final directory = await getTemporaryDirectory();
      final output = File('${directory.path}/my_generated_voice.wav');
      await output.writeAsBytes(response.bodyBytes, flush: true);
      await _player.play(DeviceFileSource(output.path));
      setState(() => _message = 'تم التوليد والتشغيل.');
    } catch (e) {
      setState(() => _message = 'حدث خطأ: $e');
    } finally {
      setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _textController.dispose();
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('تحويل النص إلى صوتي')),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const Text('استخدم تسجيلًا واضحًا لصوتك أنت أو تسجيلًا لديك إذن باستخدامه.'),
            const SizedBox(height: 16),
            TextField(
              controller: _textController,
              minLines: 3,
              maxLines: 6,
              maxLength: 1000,
              decoration: const InputDecoration(
                labelText: 'النص المراد نطقه',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _busy ? null : _pickReference,
              icon: const Icon(Icons.audio_file),
              label: Text(_reference == null ? 'اختر عينة صوت WAV' : _reference!.name),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _busy ? null : _generateAndPlay,
              icon: const Icon(Icons.record_voice_over),
              label: Text(_busy ? 'جارٍ العمل…' : 'ولّد الصوت وشغّله'),
            ),
            if (_message != null) ...[
              const SizedBox(height: 16),
              Text(_message!),
            ],
          ],
        ),
      );
}
