import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Renk paleti: açık ve koyu tema
class Pal {
  final Color ink;
  final Color paper;
  final Color panel;
  final Color line;
  final Color soft;
  final Color online;
  final Color offline;
  final Color lamp;
  final Color muted;
  final Color cold;

  const Pal({
    required this.ink,
    required this.paper,
    required this.panel,
    required this.line,
    required this.soft,
    required this.online,
    required this.offline,
    required this.lamp,
    required this.muted,
    required this.cold,
  });

  static const Pal light = Pal(
    ink: Color(0xFF14262B),
    paper: Color(0xFFE8ECEE),
    panel: Color(0xFFFFFFFF),
    line: Color(0xFFD3DCDF),
    soft: Color(0xFFF1F5F6),
    online: Color(0xFF1F9D6B),
    offline: Color(0xFFC2453A),
    lamp: Color(0xFFE8A21A),
    muted: Color(0xFF5F7378),
    cold: Color(0xFF2F7FC1),
  );

  static const Pal dark = Pal(
    ink: Color(0xFFE8EEF0),
    paper: Color(0xFF0E1417),
    panel: Color(0xFF172025),
    line: Color(0xFF2A373D),
    soft: Color(0xFF1D282E),
    online: Color(0xFF3CCB94),
    offline: Color(0xFFEF6B5F),
    lamp: Color(0xFFF5B83D),
    muted: Color(0xFF8FA4AA),
    cold: Color(0xFF5BA7E6),
  );

  static Pal of(BuildContext c) =>
      Theme.of(c).brightness == Brightness.dark ? dark : light;
}

const Map<String, String> kLabels = {
  'uptime': 'Çalışma süresi',
  'sicaklik': 'Sıcaklık',
  'nem': 'Nem',
  'led': 'LED',
  'role': 'Röle',
  'pil': 'Pil',
};

const Map<String, String> kUnits = {
  'sicaklik': ' °C',
  'nem': ' %',
  'pil': ' V',
};

const Map<String, String> kNames = {
  'isitici': 'Dizel ısıtıcı',
  'koysensor': 'Köy sensörü',
};

String cardTitle(String name) {
  final n = kNames[name];
  if (n != null) return n;
  if (name.isEmpty) return name;
  return name[0].toUpperCase() + name.substring(1).replaceAll('_', ' ');
}

String evreTr(String e) {
  switch (e) {
    case 'Kapali':
      return 'Kapalı';
    case 'Baslatma (1)':
      return 'Başlatılıyor';
    case 'Baslatma (2)':
      return 'Ateşleniyor';
    case 'Calisiyor':
      return 'Çalışıyor';
    case 'Sogutma':
      return 'Soğutuluyor';
    case 'Sadece fan':
      return 'Sadece fan';
    default:
      return e;
  }
}

Color tempColor(Pal p, double t) {
  if (t < 10) return p.cold;
  if (t < 18) return const Color(0xFF2BA3A3);
  if (t < 25) return p.online;
  if (t < 30) return p.lamp;
  return p.offline;
}

Color humColor(Pal p, double h) {
  if (h < 30) return p.lamp;
  if (h <= 60) return p.online;
  if (h <= 70) return const Color(0xFF2BA3A3);
  return p.cold;
}

Color bodyColor(Pal p, double t) {
  if (t < 60) return p.cold;
  if (t < 220) return p.lamp;
  return p.offline;
}

Color voltColor(Pal p, double v) {
  if (v < 11.5) return p.offline;
  if (v < 12.0) return p.lamp;
  if (v <= 14.8) return p.online;
  return p.offline;
}

ThemeData buildTheme(Pal p, Brightness b) {
  return ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: const Color(0xFF1F6F78),
      brightness: b,
    ),
    scaffoldBackgroundColor: p.paper,
    appBarTheme: AppBarTheme(
      backgroundColor: p.paper,
      surfaceTintColor: Colors.transparent,
      foregroundColor: p.ink,
      elevation: 0,
    ),
  );
}

final ValueNotifier<ThemeMode> themeNotifier =
    ValueNotifier<ThemeMode>(ThemeMode.system);

// "Teknik ayrıntılar" bölümünü ısıtıcı kartında göstermek için true yapın.
const bool kTeknikGoster = false;

void main() => runApp(const EvApp());

class EvApp extends StatelessWidget {
  const EvApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeNotifier,
      builder: (context, mode, _) {
        return MaterialApp(
          title: 'Ev Panel',
          debugShowCheckedModeBanner: false,
          themeMode: mode,
          theme: buildTheme(Pal.light, Brightness.light),
          darkTheme: buildTheme(Pal.dark, Brightness.dark),
          home: const HomePage(),
        );
      },
    );
  }
}

/// Yuvarlak gösterge (270 derecelik yay)
class _GaugePainter extends CustomPainter {
  final double fraction;
  final Color color;
  final Color track;

  _GaugePainter(this.fraction, this.color, this.track);

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * 0.11;
    final rect = Rect.fromLTWH(
      stroke / 2,
      stroke / 2,
      size.width - stroke,
      size.height - stroke,
    );
    const start = 3 * math.pi / 4;
    const sweep = 3 * math.pi / 2;
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = track;
    canvas.drawArc(rect, start, sweep, false, base);
    if (fraction > 0) {
      final fg = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..color = color;
      canvas.drawArc(rect, start, sweep * fraction, false, fg);
    }
  }

  @override
  bool shouldRepaint(_GaugePainter old) =>
      old.fraction != fraction || old.color != color || old.track != track;
}

class Gauge extends StatelessWidget {
  final double? value;
  final double min;
  final double max;
  final String unit;
  final String label;
  final Color color;
  final int decimals;
  final double size;
  final bool dim;
  final IconData? icon;

  const Gauge({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.unit,
    required this.label,
    required this.color,
    this.decimals = 0,
    this.size = 100,
    this.dim = false,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final v = value;
    final double frac =
        v == null ? 0.0 : ((v - min) / (max - min)).clamp(0.0, 1.0).toDouble();
    final shown = v == null ? '—' : v.toStringAsFixed(decimals);
    final c = v == null ? p.muted : color;
    return Opacity(
      opacity: dim ? 0.45 : 1.0,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: size,
            height: size,
            child: Stack(
              alignment: Alignment.center,
              children: [
                TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: 0.0, end: frac),
                  duration: const Duration(milliseconds: 700),
                  curve: Curves.easeOutCubic,
                  builder: (context, f, _) => CustomPaint(
                    size: Size(size, size),
                    painter: _GaugePainter(f, c, p.line),
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (icon != null) Icon(icon, size: size * 0.16, color: c),
                    Text(
                      shown,
                      style: TextStyle(
                        fontSize: size * 0.26,
                        fontWeight: FontWeight.w800,
                        color: c,
                        height: 1.0,
                      ),
                    ),
                    Text(
                      unit,
                      style: TextStyle(fontSize: size * 0.13, color: p.muted),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              color: p.muted,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// Çalışırken nabız gibi atan alev simgesi
class FlameIcon extends StatefulWidget {
  final bool active;
  final Color color;
  final double size;

  const FlameIcon({
    super.key,
    required this.active,
    required this.color,
    this.size = 26,
  });

  @override
  State<FlameIcon> createState() => _FlameIconState();
}

class _FlameIconState extends State<FlameIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void initState() {
    super.initState();
    if (widget.active) _c.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(FlameIcon old) {
    super.didUpdateWidget(old);
    if (widget.active && !_c.isAnimating) {
      _c.repeat(reverse: true);
    } else if (!widget.active && _c.isAnimating) {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, child) {
        final s = widget.active ? 1.0 + 0.14 * _c.value : 1.0;
        return Transform.scale(
          scale: s,
          child: Icon(
            Icons.local_fire_department,
            color: widget.color,
            size: widget.size,
          ),
        );
      },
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
  String? _pendingMode;
  String _lastCmd = '';
  DateTime _lastCmdAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _pendingAt = DateTime.fromMillisecondsSinceEpoch(0);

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
    final tm = p.getString('theme') ?? 'system';
    themeNotifier.value = tm == 'dark'
        ? ThemeMode.dark
        : (tm == 'light' ? ThemeMode.light : ThemeMode.system);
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
            backgroundColor: Pal.of(context).offline,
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

  // ---------- Ortak parçalar ----------
  Future<void> _setTheme(String m) async {
    themeNotifier.value = m == 'dark'
        ? ThemeMode.dark
        : (m == 'light' ? ThemeMode.light : ThemeMode.system);
    final sp = await SharedPreferences.getInstance();
    await sp.setString('theme', m);
  }

  Widget _pill(String text, Color c) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: c.withOpacity(0.14),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.circle, size: 8, color: c),
          const SizedBox(width: 6),
          Text(
            text,
            style: TextStyle(
                fontSize: 12.5, fontWeight: FontWeight.w700, color: c),
          ),
        ],
      ),
    );
  }

  Widget _shell(Pal p, Color accent, Widget child) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: p.panel,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: p.line),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.06),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(17),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(height: 4, color: accent),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              child: child,
            ),
          ],
        ),
      ),
    );
  }

  Widget _banner(Color c, IconData icon, String text) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: c.withOpacity(0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.withOpacity(0.7)),
      ),
      child: Row(
        children: [
          Icon(icon, color: c, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                  fontSize: 14, fontWeight: FontWeight.w700, color: c),
            ),
          ),
        ],
      ),
    );
  }

  Widget _chip(Pal p, String label, String value, bool on) {
    return Opacity(
      opacity: on ? 1.0 : 0.5,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: p.soft,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: p.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: TextStyle(fontSize: 12, color: p.muted)),
            Text(
              value,
              style: TextStyle(
                  fontSize: 18, fontWeight: FontWeight.w700, color: p.ink),
            ),
          ],
        ),
      ),
    );
  }

  Widget _switchTile(Pal p, String card, String k, bool isOn, bool online) {
    final icon = k.startsWith('led') ? Icons.lightbulb : Icons.power_settings_new;
    final accent = isOn ? p.lamp : p.muted;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
        decoration: BoxDecoration(
          color: isOn ? p.lamp.withOpacity(0.12) : p.soft,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
              color: isOn ? p.lamp.withOpacity(0.6) : p.line),
        ),
        child: Row(
          children: [
            Icon(icon, color: accent),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                _label(k),
                style: TextStyle(
                    fontSize: 16, fontWeight: FontWeight.w600, color: p.ink),
              ),
            ),
            Switch(
              value: isOn,
              activeTrackColor: p.lamp,
              onChanged: online ? (v) => _send(card, k, v) : null,
            ),
          ],
        ),
      ),
    );
  }

  Widget _empty() {
    final p = Pal.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.sensors, size: 56, color: p.muted),
            const SizedBox(height: 12),
            Text(
              'Henüz kart yok',
              style: TextStyle(
                  fontSize: 20, fontWeight: FontWeight.w700, color: p.ink),
            ),
            const SizedBox(height: 8),
            Text(
              'Kartlar ev/kartadi/alan konusuna veri gönderdiğinde burada görünür.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, color: p.muted),
            ),
          ],
        ),
      ),
    );
  }

  Widget _summary(Pal p, int onCount, int total) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
      child: Row(
        children: [
          Icon(Icons.home_rounded, size: 20, color: p.muted),
          const SizedBox(width: 8),
          Text(
            '$onCount / $total cihaz çevrimiçi',
            style: TextStyle(
                fontSize: 14, fontWeight: FontWeight.w600, color: p.muted),
          ),
        ],
      ),
    );
  }

  // ---------- Genel kart (sıcaklık, nem, röle, led...) ----------
  Widget _cardTile(String name, CardData c) {
    final on = _online(c);
    if (name == 'isitici') return _heaterTile(c, on);
    final p = Pal.of(context);
    final accent = on ? p.online : p.offline;
    final temp = double.tryParse(c.fields['sicaklik'] ?? '');
    final hum = double.tryParse(c.fields['nem'] ?? '');
    final others = c.fields.keys
        .where((k) =>
            k != 'durum' && k != 'sicaklik' && k != 'nem' && !_isSwitch(k))
        .toList()
      ..sort();
    final switches = c.fields.keys.where(_isSwitch).toList()..sort();
    final ago = DateTime.now().difference(c.lastSeen).inSeconds;
    final gaugeCount = (temp != null ? 1 : 0) + (hum != null ? 1 : 0);

    return _shell(
      p,
      accent,
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: accent.withOpacity(0.14),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  gaugeCount > 0 ? Icons.thermostat : Icons.memory,
                  color: accent,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  cardTitle(name),
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: p.ink),
                ),
              ),
              _pill(on ? 'Çevrimiçi' : 'Çevrimdışı', accent),
            ],
          ),
          if (!on)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Son veri: ${_ago(ago)}',
                style: TextStyle(fontSize: 13, color: p.muted),
              ),
            ),
          if (gaugeCount > 0)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: LayoutBuilder(
                builder: (ctx, cons) {
                  final size =
                      math.min(150.0, cons.maxWidth / gaugeCount - 8);
                  return Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      if (temp != null)
                        Gauge(
                          value: temp,
                          min: -10,
                          max: 45,
                          unit: '°C',
                          label: 'Sıcaklık',
                          color: tempColor(p, temp),
                          decimals: 1,
                          size: size,
                          dim: !on,
                        ),
                      if (hum != null)
                        Gauge(
                          value: hum,
                          min: 0,
                          max: 100,
                          unit: '%',
                          label: 'Nem',
                          color: humColor(p, hum),
                          decimals: 0,
                          size: size,
                          dim: !on,
                        ),
                    ],
                  );
                },
              ),
            ),
          if (others.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final k in others)
                    _chip(p, _label(k), _fmtValue(k, c.fields[k]!), on),
                ],
              ),
            ),
          for (final k in switches)
            _switchTile(p, name, k, c.fields[k] == '1', on),
        ],
      ),
    );
  }

  // ---------- Dizel ısıtıcı kartı ----------
  void _toast(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(text), duration: const Duration(seconds: 2)),
      );
  }

  void _sendCmd(String field, String msg) {
    final c = client;
    if (c == null || !connected) {
      _toast('Komut gönderilemedi: broker bağlı değil');
      return;
    }
    final b = MqttClientPayloadBuilder()..addString(msg);
    c.publishMessage(
        'ev/isitici/komut/$field', MqttQos.atLeastOnce, b.payload!);
    setState(() {
      _lastCmd = '$field = $msg';
      _lastCmdAt = DateTime.now();
      if (field == 'guc') _pendingMode = null;
    });
  }

  String _details(Map<String, String> f) {
    final keys = f.keys.where((k) => k != 'debug').toList()..sort();
    final lines = <String>[for (final k in keys) '$k: ${f[k]}'];
    final ago = DateTime.now().difference(_lastCmdAt).inSeconds;
    lines.add(_lastCmd.isEmpty
        ? 'son komut: yok'
        : 'son komut: $_lastCmd ($ago sn önce)');
    return lines.join('\n');
  }

  void _selectMode(bool termostat) {
    setState(() {
      _pendingMode = termostat ? '2' : '1';
      _pendingAt = DateTime.now();
    });
    _sendCmd('mod', termostat ? 'Termostat' : 'Manuel');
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
    final termostat = (double.tryParse(c.fields['mod'] ?? '') ?? 0).round() == 2;
    final key = termostat ? 'hedef' : 'kademe';
    final now =
        (double.tryParse(c.fields[key] ?? '') ?? (termostat ? 20 : 1)).round();
    final lo = termostat ? 10 : 1;
    final hi = termostat ? 35 : 10;
    final next = (now + diff).clamp(lo, hi);
    _sendCmd(key, next.toString());
  }

  Widget _levelBar(Pal p, int level, bool tappable) {
    return Row(
      children: [
        for (int i = 1; i <= 10; i++)
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: tappable ? () => _sendCmd('kademe', i.toString()) : null,
              child: Padding(
                padding: EdgeInsets.only(right: i == 10 ? 0 : 4),
                child: Container(
                  height: 30,
                  decoration: BoxDecoration(
                    color: i <= level
                        ? Color.lerp(p.lamp, p.offline, (i - 1) / 9.0)
                        : p.line,
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _stepper(Pal p, String label, String value, bool enabled,
      VoidCallback minus, VoidCallback plus) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                    fontSize: 13,
                    color: p.muted,
                    fontWeight: FontWeight.w600),
              ),
              Text(
                value,
                style: TextStyle(
                    fontSize: 34,
                    fontWeight: FontWeight.w800,
                    color: p.ink,
                    height: 1.1),
              ),
            ],
          ),
        ),
        IconButton.filledTonal(
          onPressed: enabled ? minus : null,
          icon: const Icon(Icons.remove),
          iconSize: 28,
        ),
        const SizedBox(width: 8),
        IconButton.filledTonal(
          onPressed: enabled ? plus : null,
          icon: const Icon(Icons.add),
          iconSize: 28,
        ),
      ],
    );
  }

  // ---------- Yakıt tahmini ----------
  Future<void> _refillDialog(Map<String, String> f) async {
    final kap = double.tryParse(f['yakit_kapasite'] ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Depo dolduruldu mu?'),
        content: Text(kap == null
            ? 'Kalan yakıt depo kapasitesine ayarlanacak.'
            : 'Kalan yakıt depo kapasitesine (${kap.toStringAsFixed(1)} L) ayarlanacak.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Evet, doldu'),
          ),
        ],
      ),
    );
    if (ok == true) _sendCmd('yakit_doldur', 'PRESS');
  }

  Future<void> _fuelSettings(Map<String, String> f) async {
    final kapC = TextEditingController(text: f['yakit_kapasite'] ?? '');
    final litC = TextEditingController();
    final katC = TextEditingController(text: f['yakit_katsayi'] ?? '');
    const kb = TextInputType.numberWithOptions(decimal: true);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Yakıt ayarları'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: kapC,
                keyboardType: kb,
                decoration:
                    const InputDecoration(labelText: 'Depo kapasitesi (L)'),
              ),
              TextField(
                controller: litC,
                keyboardType: kb,
                decoration: const InputDecoration(
                    labelText: 'Kalan yakıt (L), boşsa değişmez'),
              ),
              TextField(
                controller: katC,
                keyboardType: kb,
                decoration: const InputDecoration(
                    labelText: 'Düzeltme katsayısı (1.0 = tablo)'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Kaydet'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    double? parse(String t) => double.tryParse(t.trim().replaceAll(',', '.'));
    final kap = parse(kapC.text);
    final lit = parse(litC.text);
    final kat = parse(katC.text);
    if (kap != null && kap >= 1 && kap <= 100) {
      _sendCmd('kapasite', kap.toString());
    }
    if (lit != null && lit >= 0 && lit <= 100) {
      _sendCmd('yakit_ayar', lit.toString());
    }
    if (kat != null && kat >= 0.5 && kat <= 2.0) {
      _sendCmd('katsayi', kat.toString());
    }
  }

  Widget _fuelSection(Pal p, Map<String, String> f, bool running, bool online) {
    final litre = double.tryParse(f['yakit'] ?? '');
    final kap = double.tryParse(f['yakit_kapasite'] ?? '');
    final pct = double.tryParse(f['yakit_yuzde'] ?? '');
    final tuk = double.tryParse(f['tuketim'] ?? '');
    final known = litre != null && pct != null && litre >= 0 && pct >= 0;
    final double frac =
        (known ? pct! / 100.0 : 0.0).clamp(0.0, 1.0).toDouble();
    final Color col = !known
        ? p.muted
        : (frac > 0.5 ? p.online : (frac > 0.2 ? p.lamp : p.offline));
    final String valueText = !known
        ? '—'
        : '${litre!.toStringAsFixed(1)}${kap == null ? '' : ' / ${kap.toStringAsFixed(1)}'} L';
    String info;
    if (!known) {
      info = 'Henüz ayarlanmadı. Depoyu doldurduysanız "Depoyu doldurdum"a basın.';
    } else if (running && tuk != null && tuk > 0 && litre! > 0) {
      final mins = (litre / tuk * 60).round();
      info =
          'Tüketim ${tuk.toStringAsFixed(2)} L/sa · yaklaşık ${mins ~/ 60} sa ${mins % 60} dk yeter';
    } else {
      info = 'Tahmin, ısıtıcı çalışırken güncellenir';
    }
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: p.soft,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.local_gas_station, size: 20, color: col),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Yakıt (tahmini)',
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: p.ink),
                ),
              ),
              Text(
                valueText,
                style: TextStyle(
                    fontSize: 16, fontWeight: FontWeight.w800, color: col),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: frac,
              minHeight: 12,
              backgroundColor: p.line,
              valueColor: AlwaysStoppedAnimation<Color>(col),
            ),
          ),
          const SizedBox(height: 8),
          Text(info, style: TextStyle(fontSize: 12.5, color: p.muted)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              FilledButton.tonal(
                onPressed: online ? () => _refillDialog(f) : null,
                child: const Text('Depoyu doldurdum'),
              ),
              OutlinedButton(
                onPressed: online ? () => _fuelSettings(f) : null,
                child: const Text('Ayarlar'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _heaterTile(CardData c, bool on) {
    final p = Pal.of(context);
    final f = c.fields;
    final panelOk = f['panel'] != 'OFF';
    final canUse = on && connected && panelOk;
    final evre = f['evre'] ?? '—';
    final acik = (double.tryParse(f['acik'] ?? '') ?? 0) > 0.5;
    final sogutma = evre == 'Sogutma';
    final calisiyor = evre == 'Calisiyor';
    final baslatma = evre.startsWith('Baslatma');
    final running = acik || calisiyor || baslatma;
    final modNum = double.tryParse(f['mod'] ?? '');
    final reportedMod = modNum == null ? null : modNum.round().toString();
    final secs = DateTime.now().difference(_pendingAt).inSeconds;
    final pendingActive = running &&
        _pendingMode != null &&
        reportedMod != _pendingMode &&
        secs < 12;
    final modeTimeout = running &&
        _pendingMode != null &&
        reportedMod != _pendingMode &&
        secs >= 12 &&
        secs < 45;
    final termostat = (pendingActive ? _pendingMode : reportedMod) == '2';
    final canAdjust = canUse && !pendingActive;
    final hataKodu = (double.tryParse(f['hata_kodu'] ?? '') ?? 0).round();
    final level =
        (double.tryParse(f['kademe'] ?? '') ?? 0).round().clamp(0, 10).toInt();
    final hedef = double.tryParse(f['hedef'] ?? '');
    final oda = double.tryParse(f['oda_sicaklik'] ?? '');
    final govde = double.tryParse(f['govde_sicaklik'] ?? '');
    final volt = double.tryParse(f['voltaj'] ?? '');
    final ago = DateTime.now().difference(c.lastSeen).inSeconds;
    final dim = !on || !panelOk;

    final accent = (!on || hataKodu != 0)
        ? p.offline
        : (sogutma ? p.cold : (acik ? p.lamp : p.online));
    final stateColor = hataKodu != 0
        ? p.offline
        : (sogutma ? p.cold : ((calisiyor || baslatma) ? p.lamp : p.muted));
    final flameOn = on && panelOk && (calisiyor || baslatma);
    final flameColor = flameOn ? p.lamp : (sogutma ? p.cold : p.muted);

    return _shell(
      p,
      accent,
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: flameColor.withOpacity(0.14),
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: FlameIcon(
                      active: flameOn, color: flameColor, size: 26),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      cardTitle('isitici'),
                      style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: p.ink),
                    ),
                    Text(
                      evreTr(evre),
                      style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: stateColor),
                    ),
                  ],
                ),
              ),
              _pill(on ? 'Çevrimiçi' : 'Çevrimdışı',
                  on ? p.online : p.offline),
            ],
          ),
          if (!on)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Son veri: ${_ago(ago)}',
                style: TextStyle(fontSize: 13, color: p.muted),
              ),
            ),
          if (on && !panelOk)
            _banner(
                p.offline,
                Icons.bluetooth_disabled,
                running
                    ? 'Isıtıcı paneline bağlı değil, komutlar kapalı. Kapatmak için panelin kendi tuşunu kullanın'
                    : 'Isıtıcı paneline bağlı değil, komutlar kapalı'),
          if (hataKodu != 0)
            _banner(p.offline, Icons.warning_amber_rounded,
                'HATA (kod $hataKodu): ${f['hata_mesaji'] ?? '-'}'),
          if (sogutma)
            _banner(p.cold, Icons.ac_unit,
                'Soğutma sürüyor, bitmeden elektriği kesmeyin'),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (ctx, cons) {
              final size = math.min(118.0, cons.maxWidth / 3 - 6);
              return Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Gauge(
                    value: oda,
                    min: 0,
                    max: 40,
                    unit: '°C',
                    label: 'Oda',
                    color: oda == null ? p.muted : tempColor(p, oda),
                    decimals: 1,
                    size: size,
                    dim: dim,
                  ),
                  Gauge(
                    value: govde,
                    min: 0,
                    max: 250,
                    unit: '°C',
                    label: 'Gövde',
                    color: govde == null ? p.muted : bodyColor(p, govde),
                    decimals: 0,
                    size: size,
                    dim: dim,
                  ),
                  Gauge(
                    value: volt,
                    min: 10,
                    max: 15,
                    unit: 'V',
                    label: 'Akü',
                    color: volt == null ? p.muted : voltColor(p, volt),
                    decimals: 1,
                    size: size,
                    dim: dim,
                  ),
                ],
              );
            },
          ),
          if (f.containsKey('yakit')) ...[
            const SizedBox(height: 14),
            _fuelSection(p, f, running, on && connected),
          ],
          const SizedBox(height: 18),
          Opacity(
            opacity: canUse ? 1.0 : 0.5,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment<bool>(
                        value: false,
                        label: Text('Manuel'),
                        icon: Icon(Icons.tune),
                      ),
                      ButtonSegment<bool>(
                        value: true,
                        label: Text('Termostat'),
                        icon: Icon(Icons.thermostat),
                      ),
                    ],
                    selected: {termostat},
                    onSelectionChanged:
                        canUse ? (s) => _selectMode(s.first) : null,
                  ),
                ),
                const SizedBox(height: 12),
                if (pendingActive)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      children: [
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          'Mod değiştiriliyor...',
                          style: TextStyle(fontSize: 13, color: p.muted),
                        ),
                      ],
                    ),
                  ),
                if (modeTimeout)
                  _banner(
                    p.lamp,
                    Icons.info_outline,
                    'Panel mod değişikliğini bildirmedi (bildirilen mod: ${reportedMod == '2' ? 'Termostat' : 'Manuel'})',
                  ),
                if (!running)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      'Isıtıcı kapalıyken mod değişikliği panele yansımayabilir',
                      style: TextStyle(fontSize: 12, color: p.muted),
                    ),
                  ),
                if (!termostat && !pendingActive && running)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      'Sıcaklık ayarı için Termostat modunu seçin',
                      style: TextStyle(fontSize: 12, color: p.muted),
                    ),
                  ),
                if (termostat)
                  _stepper(
                    p,
                    'Hedef sıcaklık',
                    hedef == null ? '—' : '${hedef.round()} °C',
                    canAdjust,
                    () => _heaterAdjust(c, -1),
                    () => _heaterAdjust(c, 1),
                  )
                else
                  _stepper(
                    p,
                    'Kademe',
                    '$level / 10',
                    canAdjust,
                    () => _heaterAdjust(c, -1),
                    () => _heaterAdjust(c, 1),
                  ),
                const SizedBox(height: 12),
                _levelBar(p, level, canAdjust && !termostat),
                if (termostat)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      'Kademeyi termostat otomatik seçer',
                      style: TextStyle(fontSize: 12, color: p.muted),
                    ),
                  ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  height: 54,
                  child: running
                      ? OutlinedButton.icon(
                          onPressed:
                              canUse ? () => _sendCmd('guc', 'OFF') : null,
                          icon: const Icon(Icons.power_settings_new),
                          label: const Text(
                            'Kapat',
                            style: TextStyle(
                                fontSize: 17, fontWeight: FontWeight.w700),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: p.offline,
                            side: BorderSide(color: p.offline),
                          ),
                        )
                      : FilledButton.icon(
                          onPressed: (canUse && !sogutma)
                              ? () {
                                  _heaterOn();
                                }
                              : null,
                          icon: Icon(sogutma
                              ? Icons.ac_unit
                              : Icons.local_fire_department),
                          label: Text(
                            sogutma ? 'Soğutuluyor...' : 'Isıtıcıyı aç',
                            style: const TextStyle(
                                fontSize: 17, fontWeight: FontWeight.w700),
                          ),
                          style: FilledButton.styleFrom(
                            backgroundColor: p.lamp,
                            foregroundColor: Colors.black,
                          ),
                        ),
                ),
              ],
            ),
          ),
          if (kTeknikGoster)
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: EdgeInsets.zero,
              title: Text(
                'Teknik ayrıntılar',
                style: TextStyle(fontSize: 13, color: p.muted),
              ),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    _details(f),
                    style: TextStyle(
                      fontSize: 12.5,
                      color: p.muted,
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final names = cards.keys.toList()..sort();
    final onCount = names.where((n) => _online(cards[n]!)).length;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Ev Panel',
          style: TextStyle(fontWeight: FontWeight.w800, color: p.ink),
        ),
        actions: [
          PopupMenuButton<String>(
            icon: Icon(dark ? Icons.dark_mode : Icons.light_mode),
            tooltip: 'Tema',
            onSelected: _setTheme,
            itemBuilder: (ctx) => <PopupMenuEntry<String>>[
              const PopupMenuItem<String>(
                  value: 'system', child: Text('Sistem teması')),
              const PopupMenuItem<String>(
                  value: 'light', child: Text('Açık tema')),
              const PopupMenuItem<String>(
                  value: 'dark', child: Text('Koyu tema')),
            ],
          ),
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
                    size: 10, color: connected ? p.online : p.offline),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    status,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: p.muted),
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
              children: [
                _summary(p, onCount, names.length),
                for (final n in names) _cardTile(n, cards[n]!),
              ],
            ),
    );
  }
}
