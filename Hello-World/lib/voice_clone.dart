import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class VoiceCloneService {
  VoiceCloneService._();
  static final VoiceCloneService instance = VoiceCloneService._();

  static const _endpointKey = 'voice_clone_api_endpoint';
  static const _enabledKey = 'voice_clone_enabled';
  static const maxSampleBytes = 15 * 1024 * 1024;

  String? _endpoint;
  Uint8List? _sampleBytes;
  String? _sampleName;
  bool _enabled = false;

  String? get endpoint => _endpoint;
  String? get sampleName => _sampleName;
  bool get enabled => _enabled;
  bool get hasSample => _sampleBytes != null;
  bool get isReady => _endpoint != null && _sampleBytes != null;

  Future<void> load() async {
    final preferences = await SharedPreferences.getInstance();
    _endpoint = preferences.getString(_endpointKey);
    _enabled = preferences.getBool(_enabledKey) ?? false;
  }

  String endpointFromWebSocket(String serverUrl) {
    final uri = Uri.parse(serverUrl);
    final scheme = uri.scheme == 'wss' ? 'https' : 'http';
    return uri
        .replace(
          scheme: scheme,
          path: '/api/tts/synthesize',
          query: null,
          fragment: null,
        )
        .toString();
  }

  Future<void> saveEndpoint(String value) async {
    final normalized = value.trim();
    final uri = Uri.tryParse(normalized);
    if (uri == null ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        !{'http', 'https'}.contains(uri.scheme) ||
        !uri.path.endsWith('/api/tts/synthesize')) {
      throw const FormatException(
        'أدخل رابط HTTP أو HTTPS كاملًا ينتهي بـ /api/tts/synthesize.',
      );
    }
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_endpointKey, normalized);
    _endpoint = normalized;
  }

  Future<void> saveEnabled(bool value) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool(_enabledKey, value);
    _enabled = value;
  }

  Future<String> pickSample() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['wav'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) {
      return 'لم يتم اختيار ملف.';
    }
    final file = result.files.single;
    final bytes = file.bytes;
    if (bytes == null || bytes.isEmpty) {
      throw Exception('تعذرت قراءة ملف الصوت. اختر WAV محفوظًا على الجهاز.');
    }
    if (bytes.length > maxSampleBytes) {
      throw Exception('حجم العينة يجب ألا يتجاوز 15 ميغابايت.');
    }
    if (bytes.length < 12 ||
        String.fromCharCodes(bytes.sublist(0, 4)) != 'RIFF' ||
        String.fromCharCodes(bytes.sublist(8, 12)) != 'WAVE') {
      throw Exception('الملف لا يبدو بصيغة WAV صحيحة.');
    }
    _sampleBytes = bytes;
    _sampleName = file.name;
    return 'تم اختيار ${file.name}';
  }

  Future<Uint8List> synthesize(String text) async {
    final endpoint = _endpoint;
    final sample = _sampleBytes;
    if (endpoint == null || sample == null) {
      throw StateError('اضبط رابط الخدمة واختر عينة صوت WAV أولًا.');
    }

    final request = http.MultipartRequest('POST', Uri.parse(endpoint))
      ..fields['text'] = text
      ..fields['language'] = 'ar'
      ..files.add(http.MultipartFile.fromBytes(
        'speaker_file',
        sample,
        filename: _sampleName ?? 'my_voice.wav',
      ));

    final streamed = await request.send().timeout(const Duration(minutes: 5));
    final response = await http.Response.fromStream(streamed);
    if (response.statusCode != 200) {
      var detail = response.body;
      try {
        detail =
            (jsonDecode(response.body) as Map<String, dynamic>)['detail']?.toString() ??
                detail;
      } catch (_) {}
      throw Exception('الخادم أعاد ${response.statusCode}: $detail');
    }
    if (response.bodyBytes.length < 12 ||
        String.fromCharCodes(response.bodyBytes.sublist(0, 4)) != 'RIFF' ||
        String.fromCharCodes(response.bodyBytes.sublist(8, 12)) != 'WAVE') {
      throw Exception('استجابة الخادم ليست ملف WAV صالحًا.');
    }
    return response.bodyBytes;
  }
}

class VoiceCloneSettingsDialog extends StatefulWidget {
  final String initialEndpoint;
  const VoiceCloneSettingsDialog({super.key, required this.initialEndpoint});

  @override
  State<VoiceCloneSettingsDialog> createState() => _VoiceCloneSettingsDialogState();
}

class _VoiceCloneSettingsDialogState extends State<VoiceCloneSettingsDialog> {
  final _service = VoiceCloneService.instance;
  late final TextEditingController _endpointController;
  bool _busy = false;
  String? _message;
  bool _error = false;

  @override
  void initState() {
    super.initState();
    _endpointController = TextEditingController(text: widget.initialEndpoint);
  }

  @override
  void dispose() {
    _endpointController.dispose();
    super.dispose();
  }

  Future<void> _chooseSample() async {
    setState(() => _busy = true);
    try {
      final message = await _service.pickSample();
      if (!mounted) return;
      setState(() {
        _message = message;
        _error = message.startsWith('لم يتم');
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _message = error.toString().replaceFirst('Exception: ', '');
        _error = true;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      await _service.saveEndpoint(_endpointController.text);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _message = error.toString().replaceFirst('FormatException: ', '');
        _error = true;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('إعداد الصوت المستنسخ'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _endpointController,
                keyboardType: TextInputType.url,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'رابط خدمة الصوت',
                  hintText: 'https://…/api/tts/synthesize',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _busy ? null : _chooseSample,
                icon: const Icon(Icons.audio_file),
                label: Text(_service.sampleName ?? 'اختر عينة صوت WAV'),
              ),
              const SizedBox(height: 8),
              const Text(
                'اختر تسجيلًا واضحًا لصوتك. لا تُرفع العينة إلى GitHub؛ تُرسل إلى الخادم عند توليد الكلام وتبقى في ذاكرة التطبيق لهذه الجلسة.',
                style: TextStyle(fontSize: 12),
              ),
              if (_message != null) ...[
                const SizedBox(height: 8),
                Text(
                  _message!,
                  style: TextStyle(color: _error ? Colors.red : Colors.green),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: _busy ? null : _save,
            child: Text(_busy ? 'جارٍ الحفظ…' : 'حفظ'),
          ),
        ],
      );
}
