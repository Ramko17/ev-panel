import 'dart:async';
import 'package:flutter/material.dart';
import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

const kInk = Color(0xFF14262B);
const kPaper = Color(0xFFE8ECEE);
const kPanel = Color(0xFFF8FAFA);
const kLine = Color(0xFFCBD5D8);
const kOnline = Color(0xFF1F9D6B);
const kOffline = Color(0xFFC2453A);
const kLamp = Color(0xFFE8A21A);
const kMuted = Color(0xFF5F7378);

const Map<String, String> kLabels = {
  'uptime': 'Çalışma süresi',
  'sicaklik': 'Sıcaklık',
  'nem': 'Nem',
  'led': 'LED',
  'role': 'Röle',
};

const Map<String, String> kUnits = {
  'sicaklik': ' °C',
  'nem': ' %',
};

void main() => runApp(const EvApp());

class EvApp extends StatelessWidget {
  const EvApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Ev Panel',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF1F6F78)),
        scaffoldBackgroundColor: kPaper,
      ),
      home: const HomePage(),
    );
  }
}

class CardData {
  final Map<String, String> fields = {};
  DateTime lastSeen = DateTime.now();
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final Map<String, CardData> cards = {};
  final Set<String> warned = {};
  MqttServerClient? client;
  Timer? ticker;
  String status = 'Bağlanmadı';
  bool connected = false;
  String host = '';
  int port = 1883;
  String user = '';
  String pass = '';

  @override
  void initState() {
    super.initState();
    ticker = Timer.periodic(const Duration(seconds: 3), (_) {
      if (!mounted) return;
      setState(() {});
      _checkOffline();
    });
    _load();
  }

  @override
  void dispose() {
    ticker?.cancel();
    try {
      client?.disconnect();
    } catch (_) {}
    super.dispose();
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    host = p.getString('host') ?? '';
    port = p.getInt('port') ?? 1883;
    user = p.getString('user') ?? '';
    pass = p.getString('pass') ?? '';
    if (host.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _openSettings());
    } else {
      _connect();
    }
  }

  Future<void> _connect() async {
    try {
      client?.disconnect();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      status = 'Bağlanıyor...';
      connected = false;
    });
    final id = 'evpanel_${DateTime.now().millisecondsSinceEpoch}';
    final c = MqttServerClient(host, id);
    c.port = port;
    c.keepAlivePeriod = 30;
    c.autoReconnect = true;
    c.logging(on: false);
    c.setProtocolV311();
    c.onConnected = () {
      if (mounted) {
        setState(() {
          connected = true;
          status = 'Bağlı: $host';
        });
      }
    };
    c.onDisconnected = () {
      if (mounted) {
        setState(() {
          connected = false;
          status = 'Bağlantı koptu';
        });
      }
    };
    c.onAutoReconnect = () {
      if (mounted) setState(() => status = 'Yeniden bağlanıyor...');
    };
    c.onAutoReconnected = () {
      if (mounted) {
        setState(() {
          connected = true;
          status = 'Bağlı: $host';
        });
      }
    };
    c.connectionMessage =
        MqttConnectMessage().withClientIdentifier(id).startClean();
    try {
      await c.connect(user.isEmpty ? null : user, user.isEmpty ? null : pass);
    } catch (e) {
      c.disconnect();
      if (mounted) setState(() => status = 'Bağlanamadı: adres ve ağı kontrol et');
      return;
    }
    if (c.connectionStatus?.state != MqttConnectionState.connected) {
      c.disconnect();
      if (mounted) setState(() => status = 'Bağlanamadı: kullanıcı adı veya şifre yanlış');
      return;
    }
    client = c;
    c.subscribe('ev/#', MqttQos.atMostOnce);
    c.updates?.listen(_onMessages);
  }

  void _onMessages(List<MqttReceivedMessage<MqttMessage>> msgs) {
    for (final m in msgs) {
      final rec = m.payload as MqttPublishMessage;
      final text = MqttPublishPayload.bytesToStringAsString(rec.payload.message);
      final parts = m.topic.split('/');
      if (parts.length != 3 || parts[0] != 'ev') continue;
      final card = cards.putIfAbsent(parts[1], () => CardData());
      card.fields[parts[2]] = text;
      card.lastSeen = DateTime.now();
    }
    if (mounted) setState(() {});
  }

  bool _online(CardData c) {
    final d = c.fields['durum'];
    if (d != null) return d == 'online';
    return DateTime.now().difference(c.lastSeen).inSeconds < 20;
  }

  bool _isSwitch(String f) =>
      f.startsWith('role') || f.startsWith('led') || f.startsWith('anahtar');

  void _checkOffline() {
    cards.forEach((name, c) {
      final on = _online(c);
      if (!on && !warned.contains(name)) {
        warned.add(name);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('$name çevrimdışı'),
            backgroundColor: kOffline,
          ),
        );
      } else if (on) {
        warned.remove(name);
      }
    });
  }

  void _send(String card, String field, bool on) {
    final c = client;
    if (c == null || !connected) return;
    final b = MqttClientPayloadBuilder()..addString(on ? '1' : '0');
    c.publishMessage('ev/$card/$field/set', MqttQos.atLeastOnce, b.payload!);
    setState(() => cards[card]?.fields[field] = on ? '1' : '0');
  }

  String _label(String k) =>
      kLabels[k] ?? (k[0].toUpperCase() + k.substring(1));

  String _fmtValue(String k, String v) {
    if (k == 'uptime') {
      final s = int.tryParse(v);
      if (s != null) {
        final d = s ~/ 86400;
        final h = (s % 86400) ~/ 3600;
        final m = (s % 3600) ~/ 60;
        if (d > 0) return '$d g $h sa';
        if (h > 0) return '$h sa $m dk';
        if (m > 0) return '$m dk ${s % 60} sn';
        return '$s sn';
      }
    }
    return v + (kUnits[k] ?? '');
  }

  String _ago(int s) {
    if (s < 60) return '$s sn önce';
    if (s < 3600) return '${s ~/ 60} dk önce';
    if (s < 86400) return '${s ~/ 3600} sa önce';
    return '${s ~/ 86400} gün önce';
  }

  Future<void> _openSettings() async {
    final h = TextEditingController(text: host);
    final po = TextEditingController(text: port.toString());
    final u = TextEditingController(text: user);
    final pw = TextEditingController(text: pass);
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Bağlantı ayarları'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: h,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'Broker adresi',
                  hintText: '100.x.x.x',
                ),
              ),
              TextField(
                controller: po,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Port'),
              ),
              TextField(
                controller: u,
                decoration: const InputDecoration(labelText: 'Kullanıcı adı'),
              ),
              TextField(
                controller: pw,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Şifre'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('İptal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Kaydet'),
          ),
        ],
      ),
    );
    if (ok == true) {
      host = h.text.trim();
      port = int.tryParse(po.text.trim()) ?? 1883;
      user = u.text.trim();
      pass = pw.text;
      final p = await SharedPreferences.getInstance();
      await p.setString('host', host);
      await p.setInt('port', port);
      await p.setString('user', user);
      await p.setString('pass', pass);
      if (host.isNotEmpty) _connect();
    }
  }

  Widget _empty() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.sensors, size: 48, color: kMuted),
            const SizedBox(height: 12),
            const Text(
              'Henüz kart yok',
              style: TextStyle(
                  fontSize: 20, fontWeight: FontWeight.w700, color: kInk),
            ),
            const SizedBox(height: 8),
            Text(
              'Kartlar ev/kartadi/alan konusuna veri gönderdiğinde burada görünür.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 15, color: kMuted),
            ),
          ],
        ),
      ),
    );
  }

  // ---------- Dizel ısıtıcı kartı ----------
  void _sendCmd(String field, String msg) {
    final c = client;
    if (c == null || !connected) return;
    final b = MqttClientPayloadBuilder()..addString(msg);
    c.publishMessage(
        'ev/isitici/komut/$field', MqttQos.atLeastOnce, b.payload!);
  }

  Future<void> _heaterOn() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Isıtıcı açılsın mı?'),
        content: const Text(
            'Dizel ısıtıcı çalışacak. Ortamın havalandığından ve egzozun dışarıya verildiğinden emin ol.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Aç'),
          ),
        ],
      ),
    );
    if (ok == true) _sendCmd('guc', 'ON');
  }

  void _heaterAdjust(CardData c, int diff) {
    final termostat = c.fields['mod'] == '2';
    final key = termostat ? 'hedef' : 'kademe';
    final now =
        (double.tryParse(c.fields[key] ?? '') ?? (termostat ? 20 : 1)).round();
    final lo = termostat ? 10 : 1;
    final hi = termostat ? 35 : 10;
    final next = (now + diff).clamp(lo, hi);
    _sendCmd(key, next.toString());
  }

  Widget _heaterBanner(String text) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: kOffline.withOpacity(0.12),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: kOffline),
      ),
      child: Text(
        text,
        style: const TextStyle(
            fontSize: 14, fontWeight: FontWeight.w700, color: kOffline),
      ),
    );
  }

  Widget _heaterTile(CardData c, bool on) {
    final f = c.fields;
    final panelOk = f['panel'] != 'OFF';
    final canUse = on && connected && panelOk;
    final evre = f['evre'] ?? '—';
    final acik = f['acik'] == '1';
    final sogutma = evre == 'Sogutma';
    final termostat = f['mod'] == '2';
    final hataKodu = (double.tryParse(f['hata_kodu'] ?? '') ?? 0).round();
    final stripColor =
        (!on || hataKodu != 0) ? kOffline : (acik ? kLamp : kOnline);
    final ago = DateTime.now().difference(c.lastSeen).inSeconds;

    String nv(String k, {int d = 0, String unit = ''}) {
      final v = double.tryParse(f[k] ?? '');
      return v == null ? '—' : '${v.toStringAsFixed(d)}$unit';
    }

    Widget metric(String label, String value) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontSize: 12, color: kMuted)),
            Text(
              value,
              style: const TextStyle(
                  fontSize: 24, fontWeight: FontWeight.w600, color: kInk),
            ),
          ],
        );

    VoidCallback? onPower;
    String powerLabel;
    if (acik) {
      powerLabel = 'Kapat';
      onPower = () => _sendCmd('guc', 'OFF');
    } else if (sogutma) {
      powerLabel = 'Soğutuyor, bekle';
      onPower = null;
    } else {
      powerLabel = 'Aç';
      onPower = () {
        _heaterOn();
      };
    }
    if (!canUse) onPower = null;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: kPanel,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: kLine),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(5),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(width: 6, color: stripColor),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'Dizel ısıtıcı',
                              style: TextStyle(
                                  fontSize: 19,
                                  fontWeight: FontWeight.w700,
                                  color: kInk),
                            ),
                          ),
                          Text(
                            on ? 'Çevrimiçi' : 'Çevrimdışı',
                            style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: on ? kOnline : kOffline),
                          ),
                        ],
                      ),
                      if (!on)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            'Son veri: ${_ago(ago)}',
                            style:
                                const TextStyle(fontSize: 13, color: kMuted),
                          ),
                        ),
                      const SizedBox(height: 6),
                      Text(
                        evre,
                        style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            color: acik ? kLamp : kInk),
                      ),
                      if (on && !panelOk)
                        _heaterBanner(
                            'Isıtıcı paneline bağlı değil, komutlar kapalı'),
                      if (hataKodu != 0)
                        _heaterBanner(
                            'HATA: ${f['hata_mesaji'] ?? 'kod $hataKodu'}'),
                      const SizedBox(height: 12),
                      Opacity(
                        opacity: on ? 1 : 0.45,
                        child: Wrap(
                          spacing: 28,
                          runSpacing: 10,
                          children: [
                            metric('Oda', nv('oda_sicaklik', d: 1, unit: ' °C')),
                            metric('Gövde', nv('govde_sicaklik', unit: ' °C')),
                            metric('Gerilim', nv('voltaj', d: 1, unit: ' V')),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Opacity(
                        opacity: canUse ? 1 : 0.45,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SegmentedButton<bool>(
                              segments: const [
                                ButtonSegment(
                                    value: false, label: Text('Manuel')),
                                ButtonSegment(
                                    value: true, label: Text('Termostat')),
                              ],
                              selected: {termostat},
                              onSelectionChanged: canUse
                                  ? (s) => _sendCmd(
                                      'mod', s.first ? 'Termostat' : 'Manuel')
                                  : null,
                            ),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  termostat ? 'Hedef sıcaklık' : 'Kademe',
                                  style: const TextStyle(
                                      fontSize: 17, color: kInk),
                                ),
                                Row(
                                  children: [
                                    IconButton(
                                      icon: const Icon(
                                          Icons.remove_circle_outline),
                                      onPressed: canUse
                                          ? () => _heaterAdjust(c, -1)
                                          : null,
                                    ),
                                    Text(
                                      termostat
                                          ? nv('hedef', unit: ' °C')
                                          : nv('kademe'),
                                      style: const TextStyle(
                                          fontSize: 20,
                                          fontWeight: FontWeight.w700,
                                          color: kInk),
                                    ),
                                    IconButton(
                                      icon: const Icon(
                                          Icons.add_circle_outline),
                                      onPressed: canUse
                                          ? () => _heaterAdjust(c, 1)
                                          : null,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            SizedBox(
                              width: double.infinity,
                              child: FilledButton(
                                onPressed: onPower,
                                child: Text(powerLabel),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _cardTile(String name, CardData c) {
    final on = _online(c);
    if (name == 'isitici') return _heaterTile(c, on);
    final stripColor = on ? kOnline : kOffline;
    final values = c.fields.keys
        .where((k) => k != 'durum' && !_isSwitch(k))
        .toList()
      ..sort();
    final switches = c.fields.keys.where(_isSwitch).toList()..sort();
    final ago = DateTime.now().difference(c.lastSeen).inSeconds;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: kPanel,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: kLine),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(5),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(width: 6, color: stripColor),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              name,
                              style: const TextStyle(
                                  fontSize: 19,
                                  fontWeight: FontWeight.w700,
                                  color: kInk),
                            ),
                          ),
                          Text(
                            on ? 'Çevrimiçi' : 'Çevrimdışı',
                            style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: stripColor),
                          ),
                        ],
                      ),
                      if (!on)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            'Son veri: ${_ago(ago)}',
                            style: const TextStyle(
                                fontSize: 13, color: kMuted),
                          ),
                        ),
                      if (values.isNotEmpty) const SizedBox(height: 12),
                      Wrap(
                        spacing: 28,
                        runSpacing: 10,
                        children: [
                          for (final k in values)
                            Opacity(
                              opacity: on ? 1 : 0.45,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _label(k),
                                    style: const TextStyle(
                                        fontSize: 12, color: kMuted),
                                  ),
                                  Text(
                                    _fmtValue(k, c.fields[k]!),
                                    style: const TextStyle(
                                        fontSize: 24,
                                        fontWeight: FontWeight.w600,
                                        color: kInk),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                      for (final k in switches)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _label(k),
                                  style: const TextStyle(
                                      fontSize: 17, color: kInk),
                                ),
                              ),
                              Switch(
                                value: c.fields[k] == '1',
                                activeTrackColor: kLamp,
                                onChanged:
                                    on ? (v) => _send(name, k, v) : null,
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final names = cards.keys.toList()..sort();
    return Scaffold(
      appBar: AppBar(
        backgroundColor: kPaper,
        surfaceTintColor: Colors.transparent,
        title: const Text(
          'Ev Panel',
          style: TextStyle(fontWeight: FontWeight.w700, color: kInk),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Yeniden bağlan',
            onPressed: host.isEmpty ? null : _connect,
          ),
          IconButton(
            icon: const Icon(Icons.settings),
            tooltip: 'Ayarlar',
            onPressed: _openSettings,
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(26),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(
              children: [
                Icon(Icons.circle,
                    size: 10, color: connected ? kOnline : kOffline),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    status,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, color: kMuted),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      body: names.isEmpty
          ? _empty()
          : ListView(
              padding: const EdgeInsets.all(14),
              children: [for (final n in names) _cardTile(n, cards[n]!)],
            ),
    );
  }
}
