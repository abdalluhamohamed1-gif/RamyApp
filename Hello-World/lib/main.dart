import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'owner_home.dart';

// للإنتاج مرّر رابط Railway عبر --dart-define=VOICE_SERVER_WS_URL=wss://HOST.
// رابط الخادم الإنتاجي مخفي داخل التطبيق ويمكن تغييره وقت البناء عبر dart-define.
const String kServerUrl = String.fromEnvironment(
  'VOICE_SERVER_WS_URL',
  defaultValue: 'wss://my-voice-server-production.up.railway.app',
);

void main() => runApp(const VoiceOrderApp());

class VoiceOrderApp extends StatelessWidget {
  const VoiceOrderApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'رسائل العمل',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true),
      home: const WelcomePage(),
    );
  }
}

class WelcomePage extends StatelessWidget {
  const WelcomePage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(28),
                    child: Image.asset(
                      'assets/images/owner_photo.png',
                      width: 220,
                      height: 220,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(height: 28),
                  const Text(
                    'مصنع السعيد للثلج',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 30, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'مصنع متخصص في إنتاج وتوفير الثلج بجودة عالية، مع خدمة موثوقة وسريعة للعملاء.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 17, height: 1.6),
                  ),
                  const SizedBox(height: 30),
                  FilledButton.icon(
                    onPressed: () => Navigator.pushReplacement(
                      context,
                      MaterialPageRoute(builder: (_) => const DemoLoginPage()),
                    ),
                    icon: const Icon(Icons.login),
                    label: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 18, vertical: 4),
                      child: Text('الانتقال إلى تسجيل الدخول'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

class DemoLoginPage extends StatefulWidget {
  const DemoLoginPage({super.key});

  @override
  State<DemoLoginPage> createState() => _DemoLoginPageState();
}

class _DemoLoginPageState extends State<DemoLoginPage> {
  final _passwordController = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  void _login() {
    final password = _passwordController.text.trim();
    if (password == 'Ramy1234') {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => OwnerHome(serverUrl: kServerUrl)),
      );
    } else if (password == 'Customer1234') {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const ClientPage()),
      );
    } else {
      setState(() => _error = 'رمز الدخول غير صحيح.');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('تسجيل الدخول التجريبي')),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(Icons.lock_person, size: 72),
                  const SizedBox(height: 20),
                  const Text('أدخل رمز الدخول للمتابعة', textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 24),
                  TextField(
                    controller: _passwordController,
                    obscureText: true,
                    onSubmitted: (_) => _login(),
                    decoration: const InputDecoration(
                      labelText: 'رمز الدخول', border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _login,
                    icon: const Icon(Icons.login),
                    label: const Text('دخول'),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(_error!, style: const TextStyle(color: Colors.red)),
                  ],
                  const SizedBox(height: 24),
                  const Text('تجريبيًا: Ramy1234 لصاحب العمل، Customer1234 للعميل.',
                      textAlign: TextAlign.center),
                ],
              ),
            ),
          ),
        ),
      );
}

class RoleSelectPage extends StatelessWidget {
  const RoleSelectPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('اختر الدور')),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FilledButton.icon(
              icon: const Icon(Icons.person),
              label: const Text('أنا العميل'),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ClientPage()),
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              icon: const Icon(Icons.business_center),
              label: const Text('أنا صاحب العمل'),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => OwnerHome(serverUrl: kServerUrl)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// ---------- واجهة العميل ----------
class ClientPage extends StatefulWidget {
  const ClientPage({super.key});

  @override
  State<ClientPage> createState() => _ClientPageState();
}

class _ClientPageState extends State<ClientPage> {
  final _nameCtrl = TextEditingController();
  final _msgCtrl = TextEditingController();
  WebSocketChannel? _channel;
  StreamSubscription? _sub;
  String _status = 'غير متصل';
  String? _pendingId;
  String? _lastResult;

  @override
  void initState() {
    super.initState();
    _connect();
  }

  void _connect() {
    _channel = WebSocketChannel.connect(Uri.parse(kServerUrl));
    _sub = _channel!.stream.listen(
      (data) {
        final msg = jsonDecode(data as String) as Map<String, dynamic>;
        if (msg['type'] == 'approved' && msg['id'] == _pendingId) {
          setState(() {
            _lastResult = 'تمت الموافقة على رسالتك ✅';
            _pendingId = null;
          });
        }
      },
      onError: (_) => setState(() => _status = 'خطأ في الاتصال'),
      onDone: () => setState(() => _status = 'انقطع الاتصال'),
    );
    setState(() => _status = 'متصل');
    _channel!.sink.add(jsonEncode({'type': 'hello', 'role': 'client'}));
  }

  void _send() {
    final text = _msgCtrl.text.trim();
    if (text.isEmpty || _channel == null) return;
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    _channel!.sink.add(jsonEncode({
      'type': 'message',
      'id': id,
      'text': text,
      'clientName': _nameCtrl.text.trim(),
    }));
    setState(() {
      _pendingId = id;
      _lastResult = 'تم الإرسال، بانتظار موافقة صاحب العمل...';
    });
    _msgCtrl.clear();
  }

  @override
  void dispose() {
    _sub?.cancel();
    _channel?.sink.close();
    _nameCtrl.dispose();
    _msgCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('العميل')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('الحالة: $_status'),
            const SizedBox(height: 12),
            TextField(
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: 'اسمك (كما سجله صاحب العمل)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _msgCtrl,
              maxLines: 5,
              decoration: const InputDecoration(
                labelText: 'اكتب رسالتك',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              icon: const Icon(Icons.send),
              label: const Text('إرسال'),
              onPressed: _pendingId == null ? _send : null,
            ),
            const SizedBox(height: 20),
            if (_lastResult != null)
              Text(_lastResult!, style: const TextStyle(fontSize: 16)),
          ],
        ),
      ),
    );
  }
}
