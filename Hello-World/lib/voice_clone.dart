import 'dart:async';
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
  static const _tokenKey = 'voice_clone_owner_token';
  static const _enabledKey = 'voice_clone_enabled';
  static const maxSampleBytes = 15 * 1024 * 1024;

  String? _endpoint;
  String? _ownerToken;
  Uint8List? _sampleBytes;
  String? _sampleName;
  bool _profileConfigured = false;
  bool _enabled = false;

  String? get endpoint => _endpoint;
  String? get ownerToken => _ownerToken;
  String? get sampleName => _sampleName;
  bool get enabled => _enabled;
  bool get hasSample => _profileConfigured || _sampleBytes != null;
  bool get profileConfigured => _profileConfigured;
  bool get isReady => _endpoint != null && _profileConfigured;

  Future<void> load() async {
    final preferences = await SharedPreferences.getInstance();
    _endpoint = preferences.getString(_endpointKey);
    _ownerToken = preferences.getString(_tokenKey);
    _enabled = preferences.getBool(_enabledKey) ?? false;
    if (_endpoint != null && (_ownerToken?.isNotEmpty ?? false)) {
      try {
        await refreshProfileStatus();
      } catch (_) {
        _profileConfigured = false;
      }
    }
  }

  String endpointFromWebSocket(String serverUrl) {
    final uri = Uri.parse(serverUrl);
    final scheme = uri.scheme == 'wss' ? 'https' : 'http';
    return uri
        .replace(
          scheme: scheme,
          path: '/api/tts/voice-profile',
          query: null,
          fragment: null,
        )
        .toString();
  }

  Future<void> saveSettings(String endpoint, String ownerToken) async {
    final normalized = endpoint.trim();
    final uri = Uri.tryParse(normalized);
    if (uri == null ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        !{'http', 'https'}.contains(uri.scheme) ||
        !uri.path.endsWith('/api/tts/voice-profile')) {
      throw const FormatException(
        'أدخل رابطًا كاملًا ينتهي بـ /api/tts/voice-profile.',
      );
    }
    final token = ownerToken.trim();
    if (token.isEmpty) throw const FormatException('أدخل رمز رفع العينة الذي أُعدّ في Railway.');
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_endpointKey, normalized);
    await preferences.setString(_tokenKey, token);
    _endpoint = normalized;
    _ownerToken = token;
  }

  Future<void> saveEnabled(bool value) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool(_enabledKey, value);
    _enabled = value;
  }

  Future<String> pickSample() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['wav', 'opus'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return 'لم يتم اختيار ملف.';
    final file = result.files.single;
    final extension = (file.extension ?? '').toLowerCase();
    final bytes = file.bytes;
    if (bytes == null || bytes.isEmpty) {
      throw Exception('تعذرت قراءة ملف الصوت. اختر WAV أو OPUS محفوظًا على الجهاز.');
    }
    if (bytes.length > maxSampleBytes) throw Exception('حجم العينة يجب ألا يتجاوز 15 ميغابايت.');
    if (extension == 'wav') {
      if (bytes.length < 12 ||
          String.fromCharCodes(bytes.sublist(0, 4)) != 'RIFF' ||
          String.fromCharCodes(bytes.sublist(8, 12)) != 'WAVE') {
        throw Exception('الملف لا يبدو بصيغة WAV صحيحة.');
      }
    } else if (extension != 'opus') {
      throw Exception('امتداد غير مدعوم. اختر ملفًا بصيغة WAV أو OPUS.');
    }
    _sampleBytes = bytes;
    _sampleName = file.name;
    return 'تم اختيار ${file.name}؛ ارفعها للحفظ على الخادم.';
  }

  Future<bool> refreshProfileStatus() async {
    final endpoint = _endpoint;
    final token = _ownerToken;
    if (endpoint == null || token == null || token.isEmpty) return false;
    final response = await http
        .get(Uri.parse(endpoint), headers: {'x-owner-token': token})
        .timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw Exception(_responseDetail(response));
    }
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    _profileConfigured = body['configured'] == true;
    return _profileConfigured;
  }

  Future<bool> uploadSelectedSample() async {
    final endpoint = _endpoint;
    final token = _ownerToken;
    final sample = _sampleBytes;
    if (endpoint == null || token == null || token.isEmpty) {
      throw StateError('احفظ رابط الخدمة ورمز المالك أولًا.');
    }
    if (sample == null) return refreshProfileStatus();
    final request = http.MultipartRequest('POST', Uri.parse(endpoint))
      ..headers['x-owner-token'] = token
      ..files.add(http.MultipartFile.fromBytes(
        'speaker_file',
        sample,
        filename: _sampleName ?? 'voice.wav',
      ));
    final streamed = await request.send().timeout(
      const Duration(minutes: 5),
      onTimeout: () => throw TimeoutException(
        'انتهت مهلة رفع عينة الصوت. تأكد من أن خدمة الصوت تعمل ثم أعد المحاولة.',
      ),
    );
    final response = await http.Response.fromStream(streamed);
    if (response.statusCode != 200) throw Exception(_responseDetail(response));
    _profileConfigured = true;
    _sampleBytes = null; // لا يحتفظ التطبيق بالعينة بعد رفعها
    return true;
  }

  String _responseDetail(http.Response response) {
    try {
      final decoded = jsonDecode(response.body) as Map<String, dynamic>;
      return (decoded['detail'] ?? decoded['error'] ?? response.body).toString();
    } catch (_) {
      return response.body.isEmpty ? 'HTTP ${response.statusCode}' : response.body;
    }
  }
}

class VoiceCloneSettingsDialog extends StatefulWidget {
  final String initialEndpoint;
  final String initialToken;
  const VoiceCloneSettingsDialog({
    super.key,
    required this.initialEndpoint,
    required this.initialToken,
  });

  @override
  State<VoiceCloneSettingsDialog> createState() => _VoiceCloneSettingsDialogState();
}

class _VoiceCloneSettingsDialogState extends State<VoiceCloneSettingsDialog> {
  final _service = VoiceCloneService.instance;
  late final TextEditingController _endpointController;
  late final TextEditingController _tokenController;
  bool _busy = false;
  String? _message;
  bool _error = false;

  @override
  void initState() {
    super.initState();
    _endpointController = TextEditingController(text: widget.initialEndpoint);
    _tokenController = TextEditingController(text: widget.initialToken);
  }

  @override
  void dispose() {
    _endpointController.dispose();
    _tokenController.dispose();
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
      await _service.saveSettings(_endpointController.text, _tokenController.text);
      if (_service.sampleName != null) {
        await _service.uploadSelectedSample();
      } else {
        await _service.refreshProfileStatus();
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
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
                  hintText: 'https://…/api/tts/voice-profile',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _tokenController,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'رمز رفع العينة لصاحب العمل',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _busy ? null : _chooseSample,
                icon: const Icon(Icons.audio_file),
                label: Text(_service.sampleName ?? 'اختر عينة صوت WAV أو OPUS'),
              ),
              const SizedBox(height: 8),
              Text(
                _service.profileConfigured
                    ? 'العينة محفوظة على الخادم. اختر عينة جديدة فقط إذا أردت استبدالها.'
                    : 'اختر تسجيلًا واضحًا بصيغة WAV أو OPUS. تُرفع العينة إلى الخادم ولا تُضاف إلى GitHub.',
                style: const TextStyle(fontSize: 12),
              ),
              if (_message != null) ...[
                const SizedBox(height: 8),
                Text(_message!, style: TextStyle(color: _error ? Colors.red : Colors.green)),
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
            child: Text(_busy ? 'جارٍ الحفظ…' : 'حفظ / رفع العينة'),
          ),
        ],
      );
}
