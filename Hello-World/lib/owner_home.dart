import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'store.dart';
import 'voice_clone.dart';

/// الشاشة الرئيسية لصاحب العمل: رسائل، عملاء، تقارير
class OwnerHome extends StatefulWidget {
  final String serverUrl;
  const OwnerHome({super.key, required this.serverUrl});

  @override
  State<OwnerHome> createState() => _OwnerHomeState();
}

class _OwnerHomeState extends State<OwnerHome> {
  final Store store = Store();
  bool _loaded = false;
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    store.load().then((_) => setState(() => _loaded = true));
  }

  void _refresh() => setState(() {});

  @override
  Widget build(BuildContext context) {
    if (!_loaded) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final pages = [
      MessagesTab(serverUrl: widget.serverUrl, store: store, onChanged: _refresh),
      CustomersTab(store: store, onChanged: _refresh),
      ReportsTab(store: store),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('صاحب العمل')),
      body: pages[_tab],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.campaign), label: 'الرسائل'),
          NavigationDestination(icon: Icon(Icons.people), label: 'العملاء'),
          NavigationDestination(icon: Icon(Icons.assessment), label: 'التقارير'),
        ],
      ),
    );
  }
}

/// ---------- تبويب الرسائل: نطق الرسالة حتى الموافقة ----------
class MessagesTab extends StatefulWidget {
  final String serverUrl;
  final Store store;
  final VoidCallback onChanged;
  const MessagesTab({
    super.key,
    required this.serverUrl,
    required this.store,
    required this.onChanged,
  });

  @override
  State<MessagesTab> createState() => _MessagesTabState();
}

class _MessagesTabState extends State<MessagesTab> {
  final FlutterTts _tts = FlutterTts();
  final AudioPlayer _audioPlayer = AudioPlayer();
  final VoiceCloneService _voiceClone = VoiceCloneService.instance;
  WebSocketChannel? _channel;
  StreamSubscription? _sub;
  StreamSubscription<void>? _audioCompleteSub;
  Timer? _voiceTimeout;
  Uint8List? _currentVoiceBytes;
  bool _forceLocalFallback = false;
  String _status = 'غير متصل';
  String? _currentId;
  String? _currentText;
  String? _currentClient;
  Timer? _loopTimer;
  bool _speaking = false;
  bool _useClonedVoice = false;
  int _speechToken = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_loadVoiceSettings());
    _audioCompleteSub = _audioPlayer.onPlayerComplete.listen((_) {
      _speaking = false;
    });
    _tts.setLanguage('ar');
    _tts.setSpeechRate(0.45);
    _tts.setCompletionHandler(() => _speaking = false);
    _connect();
  }

  Future<void> _loadVoiceSettings() async {
    await _voiceClone.load();
    if (mounted) {
      setState(() => _useClonedVoice = _voiceClone.enabled && _voiceClone.isReady);
      _sendVoiceMode();
    }
  }

  Future<void> _openVoiceSettings() async {
    await _voiceClone.load();
    if (!mounted) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => VoiceCloneSettingsDialog(
        initialEndpoint: _voiceClone.endpoint ??
            _voiceClone.endpointFromWebSocket(widget.serverUrl),
        initialToken: _voiceClone.ownerToken ?? '',
      ),
    );
    if (saved == true && mounted) {
      final enable = _voiceClone.isReady;
      await _voiceClone.saveEnabled(enable);
      if (mounted) {
        setState(() => _useClonedVoice = enable);
        _sendVoiceMode();
      }
    }
  }

  Future<void> _setCloneEnabled(bool enabled) async {
    if (enabled && !_voiceClone.isReady) {
      await _openVoiceSettings();
      return;
    }
    await _voiceClone.saveEnabled(enabled);
    setState(() => _useClonedVoice = enabled);
    _sendVoiceMode();
  }

  void _sendVoiceMode() {
    _channel?.sink.add(jsonEncode({
      'type': 'voice_mode',
      'enabled': _useClonedVoice && _voiceClone.isReady,
    }));
  }

  void _connect() {
    _channel = WebSocketChannel.connect(Uri.parse(widget.serverUrl));
    _sub = _channel!.stream.listen(
      (data) {
        final msg = jsonDecode(data as String) as Map<String, dynamic>;
        if (msg['type'] == 'message') {
          _startAlert(
            msg['id'] as String,
            msg['text'] as String,
            (msg['clientName'] ?? '') as String,
          );
        } else if (msg['type'] == 'voice_audio' && msg['id'] == _currentId) {
          _voiceTimeout?.cancel();
          try {
            _currentVoiceBytes = base64Decode(msg['audioBase64'] as String);
            _forceLocalFallback = false;
            _speakOnce();
          } catch (_) {
            _fallbackToLocal('تعذر قراءة ملف الصوت المستنسخ.');
          }
        } else if (msg['type'] == 'voice_error' && msg['id'] == _currentId) {
          _fallbackToLocal('تعذر توليد الصوت المستنسخ؛ سيُستخدم الصوت الافتراضي.');
        }
      },
      onError: (_) => setState(() => _status = 'خطأ في الاتصال'),
      onDone: () => setState(() => _status = 'انقطع الاتصال'),
    );
    setState(() => _status = 'متصل');
    _channel!.sink.add(jsonEncode({'type': 'hello', 'role': 'owner'}));
    _sendVoiceMode();
  }

  /// يكرر النطق حتى يضغط صاحب العمل "موافق"
  void _startAlert(String id, String text, String client) {
    _stopLoop();
    setState(() {
      _currentId = id;
      _currentText = text;
      _currentClient = client;
      _currentVoiceBytes = null;
    });
    _forceLocalFallback = false;
    if (_useClonedVoice && _voiceClone.isReady) {
      _speaking = true;
      _voiceTimeout = Timer(const Duration(seconds: 90), () {
        _fallbackToLocal('استغرق توليد الصوت وقتًا طويلًا؛ سيُستخدم الصوت الافتراضي.');
      });
    } else {
      _speakOnce();
    }
    _loopTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!_speaking) _speakOnce();
    });
  }

  Future<void> _speakOnce() async {
    if (_currentText == null) return;
    _speaking = true;
    final prefix = (_currentClient == null || _currentClient!.isEmpty)
        ? ''
        : 'رسالة من $_currentClient. ';
    final text = '$prefix${_currentText!}';
    final token = ++_speechToken;
    if (_useClonedVoice && _voiceClone.isReady && !_forceLocalFallback) {
      final wav = _currentVoiceBytes;
      if (wav == null) return; // بانتظار الملف الصوتي الذي يولده الخادم
      await _audioPlayer.stop();
      await _audioPlayer.play(BytesSource(wav));
      return;
    }
    if (mounted && token == _speechToken) {
      await _tts.speak(text);
    }
  }

  void _fallbackToLocal(String reason) {
    _voiceTimeout?.cancel();
    _currentVoiceBytes = null;
    _forceLocalFallback = true;
    _speaking = false;
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(reason)));
    }
    _speakOnce();
  }

  void _stopLoop() {
    _speechToken++;
    _loopTimer?.cancel();
    _loopTimer = null;
    _voiceTimeout?.cancel();
    _voiceTimeout = null;
    _tts.stop();
    unawaited(_audioPlayer.stop());
    _speaking = false;
  }

  /// الموافقة: يختار صاحب العمل العميل والمبلغ المأخوذ (اختياري)
  Future<void> _approve() async {
    if (_currentId == null) return;
    final result = await showDialog<_ApproveResult>(
      context: context,
      builder: (_) => _ApproveDialog(
        store: widget.store,
        suggestedName: _currentClient ?? '',
      ),
    );
    if (result == null) return; // لم يوافق فعلياً، يبقى الصوت مستمراً

    if (result.customerId != null && result.amount != null) {
      await widget.store.addTransaction(
        customerId: result.customerId!,
        type: 'taken',
        amount: result.amount!,
        note: _currentText ?? '',
      );
      widget.onChanged();
    }

    _channel?.sink.add(jsonEncode({'type': 'approve', 'id': _currentId}));
    _stopLoop();
    setState(() {
      _currentId = null;
      _currentText = null;
      _currentClient = null;
    });
  }

  @override
  void dispose() {
    _stopLoop();
    _sub?.cancel();
    _audioCompleteSub?.cancel();
    _sendVoiceMode();
    _channel?.sink.close();
    unawaited(_audioPlayer.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasMessage = _currentId != null;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text('الحالة: $_status')),
              TextButton.icon(
                onPressed: _openVoiceSettings,
                icon: const Icon(Icons.tune),
                label: const Text('إعداد الصوت'),
              ),
            ],
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('التحدث بصوتي المستنسخ'),
            subtitle: Text(
              _voiceClone.profileConfigured
                  ? 'عينة صوت محفوظة على الخادم'
                  : _voiceClone.sampleName != null
                      ? 'العينة المختارة: ${_voiceClone.sampleName} — احفظها لرفعها'
                      : 'ارفع عينة WAV من إعداد الصوت؛ وإلا سيستخدم التطبيق الصوت المحلي.',
            ),
            value: _useClonedVoice,
            onChanged: _setCloneEnabled,
          ),
          const SizedBox(height: 20),
          Expanded(
            child: Center(
              child: hasMessage
                  ? Card(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if ((_currentClient ?? '').isNotEmpty)
                              Text('من: $_currentClient',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold)),
                            const SizedBox(height: 8),
                            Text(_currentText!,
                                style: const TextStyle(fontSize: 22),
                                textAlign: TextAlign.center),
                          ],
                        ),
                      ),
                    )
                  : const Text('لا توجد رسائل جديدة'),
            ),
          ),
          if (hasMessage)
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: Colors.green),
              icon: const Icon(Icons.check),
              label: const Text('موافق'),
              onPressed: _approve,
            ),
        ],
      ),
    );
  }
}

class _ApproveResult {
  final String? customerId;
  final double? amount;
  _ApproveResult(this.customerId, this.amount);
}

class _ApproveDialog extends StatefulWidget {
  final Store store;
  final String suggestedName;
  const _ApproveDialog({required this.store, required this.suggestedName});

  @override
  State<_ApproveDialog> createState() => _ApproveDialogState();
}

class _ApproveDialogState extends State<_ApproveDialog> {
  String? _customerId;
  final _amount = TextEditingController();

  @override
  void initState() {
    super.initState();
    for (final c in widget.store.customers) {
      if (c.name == widget.suggestedName) _customerId = c.id;
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('تأكيد الموافقة'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            value: _customerId,
            decoration: const InputDecoration(labelText: 'العميل (اختياري)'),
            items: widget.store.customers
                .map((c) => DropdownMenuItem(value: c.id, child: Text(c.name)))
                .toList(),
            onChanged: (v) => setState(() => _customerId = v),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'المبلغ المأخوذ (اختياري)'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: () {
            final amt = double.tryParse(_amount.text.trim());
            Navigator.pop(context, _ApproveResult(_customerId, amt));
          },
          child: const Text('موافق'),
        ),
      ],
    );
  }
}

/// ---------- تبويب العملاء: تسجيل العميل وتسجيل المبالغ ----------
class CustomersTab extends StatefulWidget {
  final Store store;
  final VoidCallback onChanged;
  const CustomersTab({super.key, required this.store, required this.onChanged});

  @override
  State<CustomersTab> createState() => _CustomersTabState();
}

class _CustomersTabState extends State<CustomersTab> {
  Future<void> _addCustomer() async {
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('تسجيل عميل جديد'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'اسم العميل'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(context, ctrl.text.trim()),
              child: const Text('حفظ')),
        ],
      ),
    );
    if (name != null && name.isNotEmpty) {
      await widget.store.addCustomer(name);
      widget.onChanged();
      setState(() {});
    }
  }

  Future<void> _addAmount(Customer c, String type) async {
    final ctrl = TextEditingController();
    final amount = await showDialog<double>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(type == 'taken'
            ? 'مبلغ مأخوذ من ${c.name}'
            : 'مبلغ مدفوع من ${c.name}'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'المبلغ'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () =>
                  Navigator.pop(context, double.tryParse(ctrl.text.trim())),
              child: const Text('حفظ')),
        ],
      ),
    );
    if (amount != null && amount > 0) {
      await widget.store.addTransaction(
          customerId: c.id, type: type, amount: amount);
      widget.onChanged();
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = widget.store.customers;
    return Scaffold(
      body: list.isEmpty
          ? const Center(child: Text('لا يوجد عملاء مسجلون'))
          : ListView.builder(
              itemCount: list.length,
              itemBuilder: (_, i) {
                final c = list[i];
                final r = widget.store.reportFor(c);
                return ListTile(
                  leading: const CircleAvatar(child: Icon(Icons.person)),
                  title: Text(c.name),
                  subtitle: Text(
                      'المديونية: ${r.balance.toStringAsFixed(2)}'),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => CustomerReportPage(
                          store: widget.store, customer: c),
                    ),
                  ),
                  trailing: PopupMenuButton<String>(
                    onSelected: (v) => _addAmount(c, v),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'taken', child: Text('تسجيل مبلغ مأخوذ')),
                      PopupMenuItem(value: 'paid', child: Text('تسجيل مبلغ مدفوع')),
                    ],
                  ),
                );
              },
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addCustomer,
        icon: const Icon(Icons.person_add),
        label: const Text('تسجيل عميل'),
      ),
    );
  }
}

/// ---------- تبويب التقارير: مديونية كل عميل ----------
class ReportsTab extends StatelessWidget {
  final Store store;
  const ReportsTab({super.key, required this.store});

  @override
  Widget build(BuildContext context) {
    final reports = store.allReports();
    final total = reports.fold<double>(0, (s, r) => s + r.balance);
    if (reports.isEmpty) {
      return const Center(child: Text('لا توجد بيانات بعد'));
    }
    return Column(
      children: [
        Card(
          margin: const EdgeInsets.all(12),
          child: ListTile(
            title: const Text('إجمالي المديونيات'),
            trailing: Text(total.toStringAsFixed(2),
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: reports.length,
            itemBuilder: (_, i) {
              final r = reports[i];
              return ExpansionTile(
                title: Text(r.customer.name),
                subtitle: Text(
                    'المأخوذ: ${r.taken.toStringAsFixed(2)} | المدفوع: ${r.paid.toStringAsFixed(2)}'),
                trailing: Text(r.balance.toStringAsFixed(2),
                    style: TextStyle(
                        color: r.balance > 0 ? Colors.red : Colors.green,
                        fontWeight: FontWeight.bold)),
                children: r.transactions.isEmpty
                    ? const [ListTile(title: Text('لا توجد حركات'))]
                    : r.transactions
                        .map((t) => ListTile(
                              dense: true,
                              leading: Icon(
                                  t.type == 'taken' ? Icons.arrow_upward : Icons.arrow_downward,
                                  color: t.type == 'taken' ? Colors.red : Colors.green),
                              title: Text(t.type == 'taken' ? 'مأخوذ' : 'مدفوع'),
                              subtitle: Text(
                                  '${t.date.year}-${t.date.month.toString().padLeft(2, '0')}-${t.date.day.toString().padLeft(2, '0')}'),
                              trailing: Text(t.amount.toStringAsFixed(2)),
                            ))
                            .toList(),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// ---------- تقرير عميل واحد (عند صاحب العمل) ----------
class CustomerReportPage extends StatelessWidget {
  final Store store;
  final Customer customer;
  const CustomerReportPage({super.key, required this.store, required this.customer});

  String _fmtDate(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final r = store.reportFor(customer);
    return Scaffold(
      appBar: AppBar(title: Text('تقرير: ${customer.name}')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            margin: const EdgeInsets.all(12),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  _row('إجمالي المأخوذ', r.taken),
                  _row('إجمالي المدفوع', r.paid),
                  const Divider(),
                  _row('المديونية المتبقية', r.balance,
                      color: r.balance > 0 ? Colors.red : Colors.green, bold: true),
                ],
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text('الحركات', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ),
          Expanded(
            child: r.transactions.isEmpty
                ? const Center(child: Text('لا توجد حركات'))
                : ListView.builder(
                    itemCount: r.transactions.length,
                    itemBuilder: (_, i) {
                      final t = r.transactions[i];
                      final taken = t.type == 'taken';
                      return ListTile(
                        leading: Icon(
                            taken ? Icons.arrow_upward : Icons.arrow_downward,
                            color: taken ? Colors.red : Colors.green),
                        title: Text(taken ? 'مأخوذ' : 'مدفوع'),
                        subtitle: Text(_fmtDate(t.date)),
                        trailing: Text(t.amount.toStringAsFixed(2)),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _row(String label, double value, {Color? color, bool bold = false}) {
    final style = TextStyle(
        fontSize: bold ? 18 : 16,
        fontWeight: bold ? FontWeight.bold : FontWeight.normal,
        color: color);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: style),
          Text(value.toStringAsFixed(2), style: style),
        ],
      ),
    );
  }
}
