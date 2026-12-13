import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';

import 'settings.dart';
import 'wallpaper_service.dart';

const kPort = 47820; // TCP, host listens
const kDiscoveryPort = 47821; // UDP, host announces
const _maxFrame = kMaxImage + 64 * 1024;
const _maxDevices = 8;
const _authTimeout = Duration(seconds: 5);

enum SyncLink { off, hosting, connecting, online }

class Wallpaper {
  Wallpaper(this.ts, this.bytes, this.from);
  final int ts;
  final Uint8List bytes;
  final String from;
}

class Peer {
  Peer(this.id, this.name, this.icon, this.host);
  final String id, name;
  final int icon;
  final bool host;
}

// ---- Pairing code: 128 random bits, shown as 26 Crockford base32 characters.

const _alpha = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

String encodeCode(Uint8List b) {
  var v = BigInt.zero;
  for (final x in b) {
    v = (v << 8) | BigInt.from(x);
  }
  v <<= 2; // 128 bits -> 130 bits = 26 symbols
  final out = StringBuffer();
  for (var i = 25; i >= 0; i--) {
    out.write(_alpha[((v >> (5 * i)) & BigInt.from(31)).toInt()]);
  }
  final s = out.toString();
  return [for (var i = 0; i < s.length; i += 5) s.substring(i, min(i + 5, s.length))].join('-');
}

Uint8List? decodeCode(String code) {
  final c = code
      .toUpperCase()
      .replaceAll(RegExp('[^0-9A-Z]'), '')
      .replaceAll('O', '0')
      .replaceAll('I', '1')
      .replaceAll('L', '1');
  if (c.length != 26) return null;
  var v = BigInt.zero;
  for (final ch in c.split('')) {
    final i = _alpha.indexOf(ch);
    if (i < 0) return null;
    v = (v << 5) | BigInt.from(i);
  }
  v >>= 2;
  final out = Uint8List(16);
  for (var i = 15; i >= 0; i--) {
    out[i] = (v & BigInt.from(255)).toInt();
    v >>= 8;
  }
  return out;
}

// ---- Sync

/// One device hosts (the one that created the code); the others connect to it.
/// Every frame is AES-256-GCM encrypted with a key derived from the pairing code,
/// so anyone without the code can neither read nor inject anything.
class Sync extends ChangeNotifier {
  Sync(this.s);
  final Settings s;
  void Function(Wallpaper)? onWallpaper;

  SyncLink link = SyncLink.off;
  String? error;
  List<Peer> peers = const [];
  Wallpaper? current;

  SecretKey? _key;
  String _room = '';
  ServerSocket? _server;
  RawDatagramSocket? _udp;
  Timer? _timer;
  final _clients = <_Conn>[]; // host side
  _Conn? _up; // client side
  bool _dialing = false, _stopping = false;
  final _fails = <String, List<DateTime>>{};
  final _aes = AesGcm.with256bits();
  final _rng = Random.secure();

  // -- public API

  Future<String> createGroup() async {
    final code = encodeCode(_random(16));
    await s.setPairing(code, host: true);
    await _begin();
    return code;
  }

  Future<void> join(String code, {String? addr}) async {
    if (decodeCode(code) == null) {
      error = 'That code isn’t valid.';
      notifyListeners();
      return;
    }
    await s.setPairing(code, host: false, addr: addr);
    await _begin();
  }

  Future<void> resume() async {
    if (s.code != null && decodeCode(s.code!) != null) await _begin();
  }

  Future<void> leave() async {
    await _stop();
    await s.setPairing(null);
    link = SyncLink.off;
    peers = const [];
    error = null;
    notifyListeners();
  }

  /// Sends a wallpaper to the group, or applies it locally when not paired.
  Future<void> push(Uint8List bytes) async {
    if (!looksLikeImage(bytes)) throw Exception('That isn’t a valid image.');
    if (s.code == null) {
      _accept(Wallpaper(DateTime.now().millisecondsSinceEpoch, bytes, s.name));
    } else if (s.isHost) {
      await _publish(bytes, s.name);
    } else if (_up?.authed == true) {
      await _up!.send({'t': 'wp'}, bytes);
    } else {
      throw Exception('Not connected to the host yet.');
    }
  }

  /// Call after this device is renamed or its icon changes.
  Future<void> announce() async {
    if (s.code == null) return;
    if (s.isHost) {
      await _broadcastPeers();
    } else if (_up?.authed == true) {
      await _up!.send({'t': 'info', 'name': s.name, 'icon': s.icon});
    }
  }

  // -- lifecycle

  Future<void> _begin() async {
    await _stop();
    final raw = decodeCode(s.code!)!;
    final hk = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
    final salt = utf8.encode('syncy-v1');
    _key = await hk.deriveKey(secretKey: SecretKey(raw), nonce: salt, info: utf8.encode('enc'));
    final room = await hk.deriveKey(secretKey: SecretKey(raw), nonce: salt, info: utf8.encode('room'));
    _room = (await room.extractBytes()).take(8).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    error = null;
    if (s.isHost) {
      await _startHost();
    } else {
      await _startClient();
    }
  }

  Future<void> _stop() async {
    _stopping = true;
    _timer?.cancel();
    _timer = null;
    _udp?.close();
    _udp = null;
    await _server?.close();
    _server = null;
    for (final c in [..._clients, if (_up != null) _up!]) {
      c.close();
    }
    _clients.clear();
    _up = null;
    _stopping = false;
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  // -- host

  Future<void> _startHost() async {
    try {
      _server = await ServerSocket.bind(InternetAddress.anyIPv4, kPort);
    } catch (_) {
      error = 'Port $kPort is already in use.';
      link = SyncLink.off;
      notifyListeners();
      return;
    }
    _server!.listen(_onIncoming, onError: (_) {});
    try {
      _udp = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      _udp!.broadcastEnabled = true;
      _timer = Timer.periodic(const Duration(seconds: 2), (_) => _beacon());
      _beacon();
    } catch (_) {} // discovery is optional; joining by address still works
    link = SyncLink.hosting;
    peers = _peerList();
    notifyListeners();
  }

  void _beacon() {
    // Only a hash of the room goes out, never anything that reveals the key.
    final msg = utf8.encode(jsonEncode({'r': _room, 'p': kPort}));
    _udp?.send(msg, InternetAddress('255.255.255.255'), kDiscoveryPort);
  }

  void _onIncoming(Socket sock) {
    final ip = sock.remoteAddress.address;
    if (_blocked(ip) || _clients.length >= _maxDevices * 2) {
      sock.destroy();
      return;
    }
    sock.setOption(SocketOption.tcpNoDelay, true);
    final c = _Conn(this, sock, hostSide: true);
    _clients.add(c);
    c.start();
  }

  Future<void> _hostMsg(_Conn c, _Msg m) async {
    final h = m.head;
    switch (h['t']) {
      case 'hello':
        if (c.authed) return;
        if (h['n'] != base64Encode(c.nonce!)) {
          _fail(c.ip);
          c.close();
          return;
        }
        final id = _str(h['id'], 40);
        if (id.isEmpty || _clients.where((x) => x.authed).length >= _maxDevices) {
          c.close();
          return;
        }
        for (final o in _clients.toList()) {
          if (o != c && o.authed && o.id == id) o.close();
        }
        c.id = id;
        c.name = _str(h['name'], 32);
        c.icon = _icon(h['icon']);
        c.authed = true;
        c.timeout?.cancel();
        await _broadcastPeers();
        final w = current;
        if (w != null) await c.send({'t': 'wp', 'ts': w.ts, 'from': w.from}, w.bytes);
      case 'info':
        if (!c.authed) return;
        c.name = _str(h['name'], 32);
        c.icon = _icon(h['icon']);
        await _broadcastPeers();
      case 'wp':
        if (!c.authed) return;
        final now = DateTime.now();
        if (now.difference(c.lastWp) < const Duration(milliseconds: 1500)) return; // rate limit
        c.lastWp = now;
        if (!looksLikeImage(m.body)) return;
        await _publish(m.body, c.name);
    }
  }

  /// The host assigns the timestamp, so ordering never depends on device clocks.
  Future<void> _publish(Uint8List bytes, String from) async {
    final ts = max(DateTime.now().millisecondsSinceEpoch, (current?.ts ?? 0) + 1);
    final w = Wallpaper(ts, bytes, from);
    _accept(w);
    for (final c in _clients.where((c) => c.authed).toList()) {
      await c.send({'t': 'wp', 'ts': ts, 'from': from}, bytes);
    }
  }

  List<Peer> _peerList() => [
        Peer(s.id, s.name, s.icon, true),
        for (final c in _clients.where((c) => c.authed)) Peer(c.id, c.name, c.icon, false),
      ];

  Future<void> _broadcastPeers() async {
    peers = _peerList();
    notifyListeners();
    final list = [
      for (final p in peers) {'id': p.id, 'name': p.name, 'icon': p.icon, 'host': p.host}
    ];
    for (final c in _clients.where((c) => c.authed).toList()) {
      await c.send({'t': 'devices', 'list': list});
    }
  }

  // -- client

  Future<void> _startClient() async {
    link = SyncLink.connecting;
    notifyListeners();
    try {
      _udp = await RawDatagramSocket.bind(InternetAddress.anyIPv4, kDiscoveryPort, reuseAddress: true);
      _udp!.listen((e) {
        if (e != RawSocketEvent.read) return;
        final d = _udp?.receive();
        if (d != null) _onBeacon(d);
      });
    } catch (_) {} // discovery is optional
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _dialManual());
    _dialManual();
  }

  void _dialManual() {
    final a = s.hostAddr;
    if (a != null && a.isNotEmpty) _connect(a);
  }

  void _onBeacon(Datagram d) {
    if (_up != null || _dialing || d.data.length > 200) return;
    try {
      final m = jsonDecode(utf8.decode(d.data));
      if (m is Map && m['r'] == _room && m['p'] is int) _connect(d.address.address, m['p'] as int);
    } catch (_) {}
  }

  Future<void> _connect(String host, [int port = kPort]) async {
    if (_up != null || _dialing) return;
    _dialing = true;
    try {
      final sock = await Socket.connect(host, port, timeout: const Duration(seconds: 4));
      sock.setOption(SocketOption.tcpNoDelay, true);
      final c = _Conn(this, sock, hostSide: false);
      _up = c;
      c.start();
    } catch (_) {
    } finally {
      _dialing = false;
    }
  }

  Future<void> _clientMsg(_Conn c, _Msg m) async {
    final h = m.head;
    switch (h['t']) {
      case 'chal':
        final n = h['n'];
        if (n is String && n.length < 64) {
          await c.send({'t': 'hello', 'n': n, 'id': s.id, 'name': s.name, 'icon': s.icon});
        }
      case 'devices':
        final raw = h['list'];
        if (raw is! List) return;
        peers = [
          for (final e in raw.take(16))
            if (e is Map) Peer(_str(e['id'], 40), _str(e['name'], 32), _icon(e['icon']), e['host'] == true),
        ];
        link = SyncLink.online;
        error = null;
        notifyListeners();
      case 'wp':
        final ts = h['ts'];
        if (ts is! int || ts <= (current?.ts ?? 0) || !looksLikeImage(m.body)) return;
        _accept(Wallpaper(ts, m.body, _str(h['from'], 32)));
    }
  }

  // -- shared

  void _accept(Wallpaper w) {
    current = w;
    notifyListeners();
    onWallpaper?.call(w);
  }

  void _dropped(_Conn c) {
    if (_stopping) return;
    _clients.remove(c);
    if (c == _up) {
      _up = null;
      peers = const [];
      if (link == SyncLink.online) link = SyncLink.connecting;
      notifyListeners();
    } else if (c.authed && s.isHost) {
      _broadcastPeers();
    }
  }

  void _setError(String e) {
    error = e;
    notifyListeners();
  }

  void _fail(String ip) => _fails.putIfAbsent(ip, () => []).add(DateTime.now());

  bool _blocked(String ip) {
    final l = _fails[ip];
    if (l == null) return false;
    l.removeWhere((t) => DateTime.now().difference(t) > const Duration(minutes: 1));
    return l.length >= 5;
  }

  Uint8List _random(int n) => Uint8List.fromList(List.generate(n, (_) => _rng.nextInt(256)));
  String _str(Object? v, int max) => v is String ? (v.length > max ? v.substring(0, max) : v).trim() : '';
  int _icon(Object? v) => v is int && v >= 0 && v < deviceIcons.length ? v : 0;

  // -- framing: [u32 length][12-byte nonce][ciphertext][16-byte tag]
  // plaintext: [u32 header length][JSON header][binary body]

  Future<Uint8List> _seal(Map<String, Object?> head, Uint8List? body) async {
    final h = utf8.encode(jsonEncode(head));
    final b = body ?? Uint8List(0);
    final plain = Uint8List(4 + h.length + b.length);
    ByteData.sublistView(plain).setUint32(0, h.length);
    plain.setRange(4, 4 + h.length, h);
    plain.setRange(4 + h.length, plain.length, b);
    final box = await _aes.encrypt(plain, secretKey: _key!);
    final len = 12 + box.cipherText.length + 16;
    final out = Uint8List(4 + len);
    ByteData.sublistView(out).setUint32(0, len);
    out.setRange(4, 16, box.nonce);
    out.setRange(16, 16 + box.cipherText.length, box.cipherText);
    out.setRange(16 + box.cipherText.length, out.length, box.mac.bytes);
    return out;
  }

  Future<_Msg> _open(Uint8List frame) async {
    final box = SecretBox(
      frame.sublist(12, frame.length - 16),
      nonce: frame.sublist(0, 12),
      mac: Mac(frame.sublist(frame.length - 16)),
    );
    final plain = Uint8List.fromList(await _aes.decrypt(box, secretKey: _key!));
    final hl = ByteData.sublistView(plain).getUint32(0);
    if (hl > plain.length - 4) throw const FormatException('bad header');
    final head = jsonDecode(utf8.decode(plain.sublist(4, 4 + hl)));
    if (head is! Map<String, dynamic>) throw const FormatException('bad header');
    return _Msg(head, plain.sublist(4 + hl));
  }
}

class _Msg {
  _Msg(this.head, this.body);
  final Map<String, dynamic> head;
  final Uint8List body;
}

/// One TCP connection with length-prefixed frames. The length is checked
/// before anything is buffered, so a stranger can't make us allocate more
/// than the maximum image size.
class _Conn {
  _Conn(this.o, this.sock, {required this.hostSide});
  final Sync o;
  final Socket sock;
  final bool hostSide;

  final _buf = BytesBuilder();
  int? _need;
  Future<void> _queue = Future.value();
  bool _closed = false;

  bool authed = false;
  String id = '', name = '';
  int icon = 0;
  Uint8List? nonce;
  DateTime lastWp = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? timeout;

  String get ip => sock.remoteAddress.address;

  void start() {
    sock.listen(_onData, onDone: close, onError: (_) => close(), cancelOnError: true);
    timeout = Timer(_authTimeout, () {
      if (authed) return;
      if (hostSide) {
        o._fail(ip);
      } else {
        o._setError('The host didn’t respond.');
      }
      close();
    });
    if (hostSide) {
      nonce = o._random(16);
      send({'t': 'chal', 'n': base64Encode(nonce!)});
    }
  }

  void _onData(Uint8List d) {
    _buf.add(d);
    while (!_closed) {
      if (_need == null) {
        if (_buf.length < 4) return;
        final first = _buf.takeBytes();
        final n = ByteData.sublistView(first).getUint32(0);
        if (n < 12 + 16 + 4 || n > _maxFrame) {
          if (hostSide) o._fail(ip);
          close();
          return;
        }
        _need = n;
        _buf.add(Uint8List.sublistView(first, 4));
      }
      if (_buf.length < _need!) return;
      final all = _buf.takeBytes();
      final frame = Uint8List.sublistView(all, 0, _need!);
      _buf.add(Uint8List.sublistView(all, _need!));
      _need = null;
      _queue = _queue.then((_) => _handle(frame)).catchError((_) => close());
    }
  }

  Future<void> _handle(Uint8List frame) async {
    if (_closed) return;
    final _Msg msg;
    try {
      msg = await o._open(frame);
    } catch (_) {
      if (hostSide) {
        o._fail(ip);
      } else {
        o._setError('Wrong code, or that device isn’t a Syncy host.');
      }
      close();
      return;
    }
    if (!hostSide && !authed) {
      authed = true; // the host just proved it knows the code
      timeout?.cancel();
    }
    if (hostSide) {
      await o._hostMsg(this, msg);
    } else {
      await o._clientMsg(this, msg);
    }
  }

  Future<void> send(Map<String, Object?> head, [Uint8List? body]) async {
    if (_closed) return;
    try {
      sock.add(await o._seal(head, body));
    } catch (_) {
      close();
    }
  }

  void close() {
    if (_closed) return;
    _closed = true;
    timeout?.cancel();
    sock.destroy();
    o._dropped(this);
  }
}
