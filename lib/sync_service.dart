import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:dsrp/dsrp.dart'
    show
        AuthenticationFailure,
        Challenge,
        CryptographicException,
        InvalidParameterException,
        SaltedVerificationKey,
        Server,
        User;
import 'package:flutter/foundation.dart';

import 'pairing_parameters.dart';
import 'settings.dart';
import 'wallpaper_service.dart';

const kPort = 47820;
const kDiscoveryPort = 47821;
const _maxFrame = kMaxImage + 64 * 1024;
const _maxControl = 64 * 1024;
const _maxDevices = 8;
const _maxPending = 16;
const _authTimeout = Duration(seconds: 45);
const _requestTimeout = Duration(seconds: 90);
const _pinLifetime = Duration(minutes: 5);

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

class DiscoveredHost {
  DiscoveredHost(this.id, this.name, this.icon, this.address, this.port,
      this.room, this.seen);
  final String id, name, address, room;
  final int icon, port;
  DateTime seen;
}

class JoinRequest {
  JoinRequest(this.id, this.name, this.address, this.icon, this.usingCode);
  final String id, name, address;
  final int icon;
  final bool usingCode;
}

const _alpha = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

String encodeCode(Uint8List b) {
  var v = BigInt.zero;
  for (final x in b) {
    v = (v << 8) | BigInt.from(x);
  }
  v <<= 2;
  final out = StringBuffer();
  for (var i = 25; i >= 0; i--) {
    out.write(_alpha[((v >> (5 * i)) & BigInt.from(31)).toInt()]);
  }
  final s = out.toString();
  return [
    for (var i = 0; i < s.length; i += 5) s.substring(i, min(i + 5, s.length))
  ].join('-');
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

/// A host advertises on the LAN; new peers require host approval. A rotating
/// six-digit PIN is used only for the authenticated fallback join flow.
class Sync extends ChangeNotifier {
  Sync(this.s);
  final Settings s;
  void Function(Wallpaper)? onWallpaper;

  SyncLink link = SyncLink.off;
  String? error;
  List<Peer> peers = const [];
  List<DiscoveredHost> hosts = const [];
  List<JoinRequest> pendingRequests = const [];
  Wallpaper? current;
  String? joinCode;
  DateTime? joinCodeExpiresAt;

  String _room = '';
  ServerSocket? _server;
  RawDatagramSocket? _udp;
  Timer? _beaconTimer, _pinTimer, _hostExpiryTimer, _retryTimer;
  SaltedVerificationKey? _pinVerifier;
  final _clients = <_Conn>[];
  final _pending = <String, _Conn>{};
  _Conn? _up;
  String? _requestedPin;
  bool _dialing = false, _stopping = false, _rotatingPin = false;
  final _fails = <String, List<DateTime>>{};
  final _aes = AesGcm.with256bits();
  final _rng = Random.secure();

  Future<String> createGroup() async {
    final secret = encodeCode(_random(16));
    await s.setPairing(secret, host: true);
    await _begin();
    return joinCode!;
  }

  Future<void> discover() async {
    if (s.isHost || _udp != null) return;
    try {
      _udp = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        kDiscoveryPort,
        reuseAddress: true,
      );
      _udp!.broadcastEnabled = true;
      _udp!.listen((event) {
        if (event != RawSocketEvent.read) return;
        final socket = _udp;
        final datagram = socket?.receive();
        if (datagram != null) _onBeacon(datagram);
      }, onError: (Object e) => _setError('Network discovery failed: $e'));
      _hostExpiryTimer = Timer.periodic(const Duration(seconds: 2), (_) {
        final cutoff = DateTime.now().subtract(const Duration(seconds: 8));
        final active = hosts.where((h) => h.seen.isAfter(cutoff)).toList();
        if (active.length != hosts.length) {
          hosts = active;
          notifyListeners();
        }
      });
      notifyListeners();
    } on SocketException catch (e) {
      _setError('Could not start network discovery: ${e.message}');
      rethrow;
    }
  }

  Future<void> requestJoin(DiscoveredHost host, {String? code}) async {
    if (code != null && !RegExp(r'^\d{6}$').hasMatch(code.trim())) {
      _setError('Enter the current 6-digit host code.');
      return;
    }
    if (_up != null || _dialing) return;
    _requestedPin = code?.trim();
    link = SyncLink.connecting;
    error = null;
    notifyListeners();
    await _connect(host.address, host.port,
        mode: 'nearby', pin: _requestedPin, room: host.room);
  }

  Future<void> requestJoinAddress(String address,
      {required String code}) async {
    final host = address.trim();
    final pin = code.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(pin)) {
      _setError('Enter the current 6-digit host code.');
      return;
    }
    if (host.isEmpty) {
      _setError('Choose a nearby host or enter its address.');
      return;
    }
    _requestedPin = pin;
    link = SyncLink.connecting;
    error = null;
    notifyListeners();
    final discovered = hosts.where((h) => h.address == host).toList();
    await _connect(host, kPort,
        mode: 'nearby',
        pin: pin,
        room: discovered.isEmpty ? null : discovered.first.room);
  }

  Future<void> resume() async {
    if (s.code == null || decodeCode(s.code!) == null) return;
    await _begin();
  }

  Future<void> leave() async {
    await _stop();
    await s.setPairing(null);
    link = SyncLink.off;
    peers = const [];
    hosts = const [];
    pendingRequests = const [];
    joinCode = null;
    joinCodeExpiresAt = null;
    error = null;
    notifyListeners();
  }

  Future<void> approveRequest(String id) async {
    final c = _pending.remove(id);
    if (c == null || c.closed) return;
    pendingRequests = _requestList();
    notifyListeners();
    try {
      if (c.mode == 'nearby') {
        await _approveNearby(c);
      } else if (c.mode == 'pin' && c.key != null) {
        await _sendAccepted(c);
      } else {
        await c.sendControl({'t': 'rejected'});
        c.close();
        return;
      }
      await _rotateJoinCode();
      await _broadcastPeers();
    } on SocketException catch (e) {
      _setError('Could not approve ${c.name}: ${e.message}');
      c.close();
    } on CryptographicException catch (e) {
      _setError('Could not establish an encrypted session: $e');
      c.close();
    }
  }

  Future<void> rejectRequest(String id) async {
    final c = _pending.remove(id);
    if (c == null) return;
    pendingRequests = _requestList();
    await c.sendControl({'t': 'rejected'});
    c.close();
    notifyListeners();
  }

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

  Future<void> announce() async {
    if (s.code == null) return;
    if (s.isHost) {
      await _broadcastPeers();
    } else if (_up?.authed == true) {
      await _up!.send({'t': 'info', 'name': s.name, 'icon': s.icon});
    }
  }

  Future<void> _begin() async {
    await _stop();
    final raw = decodeCode(s.code!)!;
    await _setRoom(raw);
    error = null;
    if (s.isHost) {
      await _startHost();
    } else {
      await _startClient();
    }
  }

  Future<void> _setRoom(Uint8List raw) async {
    final hk = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
    const salt = 'syncy-v2';
    final room = await hk.deriveKey(
        secretKey: SecretKey(raw),
        nonce: utf8.encode(salt),
        info: utf8.encode('room'));
    _room = (await room.extractBytes())
        .take(8)
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
  }

  Future<void> _stop() async {
    _stopping = true;
    _beaconTimer?.cancel();
    _beaconTimer = null;
    _pinTimer?.cancel();
    _pinTimer = null;
    _hostExpiryTimer?.cancel();
    _hostExpiryTimer = null;
    _retryTimer?.cancel();
    _retryTimer = null;
    _udp?.close();
    _udp = null;
    await _server?.close();
    _server = null;
    for (final c in [..._clients, ..._pending.values, if (_up != null) _up!]) {
      c.close();
    }
    _clients.clear();
    _pending.clear();
    _up = null;
    pendingRequests = const [];
    _pinVerifier?.erase();
    _pinVerifier = null;
    _stopping = false;
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  Future<void> _startHost() async {
    try {
      _server = await ServerSocket.bind(InternetAddress.anyIPv4, kPort);
      _server!.listen(_onIncoming, onError: (Object e) {
        if (!_stopping) _setError('Host listener failed: $e');
      });
      _udp = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      _udp!.broadcastEnabled = true;
      _beaconTimer =
          Timer.periodic(const Duration(seconds: 2), (_) => _beacon());
      await _rotateJoinCode();
      _pinTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (joinCodeExpiresAt != null &&
            !DateTime.now().isBefore(joinCodeExpiresAt!)) {
          if (!_rotatingPin) unawaited(_rotateJoinCode());
        } else {
          notifyListeners();
        }
      });
      _beacon();
      link = SyncLink.hosting;
      peers = _peerList();
      notifyListeners();
    } on SocketException catch (e) {
      error = e.port == kPort
          ? 'Port $kPort is unavailable. Close the other Syncy host and try again.'
          : e.message;
      link = SyncLink.off;
      notifyListeners();
      rethrow;
    }
  }

  Future<void> _rotateJoinCode() async {
    if (_rotatingPin || !s.isHost || s.code == null) return;
    _rotatingPin = true;
    try {
      var next = _rng.nextInt(1000000).toString().padLeft(6, '0');
      while (next == joinCode) {
        next = _rng.nextInt(1000000).toString().padLeft(6, '0');
      }
      final userId = utf8.encode('syncy:$_room');
      final password = utf8.encode(next);
      final verifier = await User.createSaltedVerificationKeyFromBytes(
        userIdBytes: userId,
        passwordBytes: password,
        generator: BigInt.from(pairingSrpGenerator),
        safePrime: pairingSrpSafePrime,
      );
      userId.fillRange(0, userId.length, 0);
      password.fillRange(0, password.length, 0);
      _pinVerifier?.erase();
      _pinVerifier = verifier;
      joinCode = next;
      joinCodeExpiresAt = DateTime.now().add(_pinLifetime);
      notifyListeners();
    } finally {
      _rotatingPin = false;
    }
  }

  void _beacon() {
    final message = utf8.encode(jsonEncode({
      't': 'beacon',
      'r': _room,
      'p': kPort,
      'id': s.id,
      'name': s.name,
      'icon': s.icon,
    }));
    try {
      _udp?.send(message, InternetAddress('255.255.255.255'), kDiscoveryPort);
    } on SocketException catch (e) {
      _setError('Network discovery broadcast failed: ${e.message}');
    }
  }

  void _onBeacon(Datagram d) {
    if (d.data.length > 1024) return;
    try {
      final raw = jsonDecode(utf8.decode(d.data));
      if (raw is! Map<String, dynamic> || raw['t'] != 'beacon') return;
      final id = _str(raw['id'], 40);
      final room = _str(raw['r'], 16);
      final port = raw['p'];
      if (id.isEmpty ||
          room.length != 16 ||
          port is! int ||
          port < 1 ||
          port > 65535) {
        return;
      }
      if (s.code != null &&
          !s.isHost &&
          room == _room &&
          _up == null &&
          !_dialing) {
        _connect(d.address.address, port, mode: 'resume');
        return;
      }
      final key = '${d.address.address}:$id';
      final found = hosts.indexWhere((h) => '${h.address}:${h.id}' == key);
      final host = DiscoveredHost(
        id,
        _str(raw['name'], 32),
        _icon(raw['icon']),
        d.address.address,
        port,
        room,
        DateTime.now(),
      );
      if (found < 0) {
        hosts = [...hosts, host];
      } else {
        final updated = [...hosts];
        updated[found] = host;
        hosts = updated;
      }
      notifyListeners();
    } on FormatException {
      // Ignore malformed broadcast packets.
    } on TypeError {
      // Ignore malformed broadcast packets.
    }
  }

  void _onIncoming(Socket sock) {
    final ip = sock.remoteAddress.address;
    if (_blocked(ip) || _clients.length + _pending.length >= _maxDevices * 2) {
      sock.destroy();
      return;
    }
    sock.setOption(SocketOption.tcpNoDelay, true);
    final c = _Conn(this, sock, hostSide: true);
    _clients.add(c);
    c.start();
  }

  Future<void> _hostControl(_Conn c, _Msg m) async {
    final h = m.head;
    switch (h['t']) {
      case 'request':
        if (c.mode.isNotEmpty || _pending.length >= _maxPending) {
          await c.sendControl({'t': 'rejected'});
          c.close();
          return;
        }
        c.id = _str(h['id'], 40);
        c.name = _str(h['name'], 32);
        c.icon = _icon(h['icon']);
        c.mode = _str(h['mode'], 16);
        if (c.id.isEmpty ||
            c.name.isEmpty ||
            _clients.where((x) => x.authed).length >= _maxDevices) {
          await c.sendControl({'t': 'rejected'});
          c.close();
          return;
        }
        if (c.mode == 'nearby') {
          c.peerKey = _bytes(h['key'], 128);
          c.clientNonce = _bytes(h['nonce'], 32);
          if (c.peerKey == null || c.clientNonce?.length != 16) {
            c.close();
            return;
          }
          await _addPending(c);
        } else if (c.mode == 'pin') {
          if (_pinVerifier == null ||
              joinCodeExpiresAt == null ||
              !DateTime.now().isBefore(joinCodeExpiresAt!)) {
            await c.sendControl({'t': 'codeExpired'});
            c.close();
            return;
          }
          await _startPake(c);
        } else if (c.mode == 'resume') {
          await _resumePeer(c, h);
        } else {
          await c.sendControl({'t': 'rejected'});
          c.close();
        }
      case 'pakeProof':
        if (c.mode != 'pin' || c.pakeServer == null) return;
        final a = _bytes(h['a'], 1024);
        final proof = _bytes(h['proof'], 128);
        if (a == null || proof == null) {
          _fail(c.ip);
          c.close();
          return;
        }
        try {
          final response = await c.pakeServer!.verifySession(
            ephemeralUserPublicKey: a,
            userSessionKeyVerifier: proof,
          );
          c.key = await _deriveSessionKey(c.pakeServer!.sessionKey!);
          await c.sendControl(
              {'t': 'pakeVerified', 'proof': base64Encode(response)});
          c.pakeServer = null;
          await _addPending(c);
        } on AuthenticationFailure {
          _fail(c.ip);
          await c.sendControl({'t': 'wrongCode'});
          c.close();
        } on InvalidParameterException {
          _fail(c.ip);
          await c.sendControl({'t': 'wrongCode'});
          c.close();
        }
    }
  }

  Future<void> _startPake(_Conn c) async {
    final verifier = _pinVerifier!;
    c.pakeServer = Server(
      userId: 'syncy:$_room',
      salt: verifier.salt,
      verifierKey: verifier.key,
      generator: BigInt.from(pairingSrpGenerator),
      safePrime: pairingSrpSafePrime,
    );
    final challenge = await c.pakeServer!.createChallenge();
    await c
        .sendControl({'t': 'pakeChallenge', 'challenge': challenge.toJson()});
  }

  Future<void> _addPending(_Conn c) async {
    if (_pending.length >= _maxPending) {
      await c.sendControl({'t': 'rejected'});
      c.close();
      return;
    }
    c.timeout?.cancel();
    c.timeout = Timer(_requestTimeout, () {
      if (_pending.remove(c.requestId) != null) {
        pendingRequests = _requestList();
        notifyListeners();
      }
      c.close();
    });
    _pending[c.requestId] = c;
    pendingRequests = _requestList();
    notifyListeners();
  }

  Future<void> _resumePeer(_Conn c, Map<String, dynamic> h) async {
    if (s.code == null) {
      c.close();
      return;
    }
    final raw = decodeCode(s.code!);
    final clientNonce = _bytes(h['nonce'], 32);
    final peerKey = _bytes(h['key'], 128);
    final proof = _bytes(h['proof'], 128);
    if (raw == null ||
        clientNonce == null ||
        clientNonce.length != 16 ||
        peerKey == null ||
        proof == null) {
      c.close();
      return;
    }
    final received =
        await _mac(raw, _resumeClientTranscript(c, clientNonce, peerKey));
    if (!_constantTimeEqual(received, proof)) {
      _fail(c.ip);
      c.close();
      return;
    }
    final pair = await X25519().newKeyPair();
    final hostKey = await _x25519PublicKey(pair);
    final transcript =
        _resumeServerTranscript(c, clientNonce, peerKey, hostKey);
    final serverProof = await _mac(raw, transcript);
    final shared = await X25519().sharedSecretKey(
      keyPair: pair,
      remotePublicKey: SimplePublicKey(peerKey, type: KeyPairType.x25519),
    );
    c.key = await _deriveSessionKey(await shared.extractBytes(),
        salt: clientNonce + c.hostNonce!);
    c.id = _str(h['id'], 40);
    c.name = _str(h['name'], 32);
    c.icon = _icon(h['icon']);
    await c.sendControl({
      't': 'resumeOk',
      'key': base64Encode(hostKey),
      'proof': base64Encode(serverProof)
    });
    _authenticate(c);
    await _broadcastPeers();
    final w = current;
    if (w != null) {
      await c.send({'t': 'wp', 'ts': w.ts, 'from': w.from}, w.bytes);
    }
  }

  Future<void> _approveNearby(_Conn c) async {
    final pair = await X25519().newKeyPair();
    final hostKey = await _x25519PublicKey(pair);
    final nonce = _random(16);
    final peerKey = c.peerKey!;
    final shared = await X25519().sharedSecretKey(
      keyPair: pair,
      remotePublicKey: SimplePublicKey(peerKey, type: KeyPairType.x25519),
    );
    await c.sendControl({
      't': 'approved',
      'key': base64Encode(hostKey),
      'nonce': base64Encode(nonce)
    });
    c.key = await _deriveSessionKey(await shared.extractBytes(),
        salt: c.clientNonce! + nonce);
    await _sendAccepted(c);
  }

  Future<void> _sendAccepted(_Conn c) async {
    await c.send({'t': 'accepted', 'secret': s.code});
    _authenticate(c);
    final w = current;
    if (w != null) {
      await c.send({'t': 'wp', 'ts': w.ts, 'from': w.from}, w.bytes);
    }
  }

  void _authenticate(_Conn c) {
    c.authed = true;
    c.timeout?.cancel();
    for (final other
        in _clients.where((x) => x != c && x.authed && x.id == c.id).toList()) {
      other.close();
    }
  }

  Future<void> _hostMsg(_Conn c, _Msg m) async {
    final h = m.head;
    switch (h['t']) {
      case 'info':
        if (!c.authed) return;
        c.name = _str(h['name'], 32);
        c.icon = _icon(h['icon']);
        await _broadcastPeers();
      case 'wp':
        if (!c.authed) return;
        final now = DateTime.now();
        if (now.difference(c.lastWp) < const Duration(milliseconds: 1500)) {
          return;
        }
        c.lastWp = now;
        if (!looksLikeImage(m.body)) return;
        await _publish(m.body, c.name);
    }
  }

  Future<void> _publish(Uint8List bytes, String from) async {
    final ts =
        max(DateTime.now().millisecondsSinceEpoch, (current?.ts ?? 0) + 1);
    final w = Wallpaper(ts, bytes, from);
    _accept(w);
    for (final c in _clients.where((c) => c.authed).toList()) {
      await c.send({'t': 'wp', 'ts': ts, 'from': from}, bytes);
    }
  }

  List<Peer> _peerList() => [
        Peer(s.id, s.name, s.icon, true),
        for (final c in _clients.where((c) => c.authed))
          Peer(c.id, c.name, c.icon, false),
      ];

  List<JoinRequest> _requestList() => [
        for (final c in _pending.values)
          JoinRequest(c.requestId, c.name, c.ip, c.icon, c.mode == 'pin'),
      ];

  Future<void> _broadcastPeers() async {
    peers = _peerList();
    notifyListeners();
    final list = [
      for (final p in peers)
        {'id': p.id, 'name': p.name, 'icon': p.icon, 'host': p.host}
    ];
    for (final c in _clients.where((c) => c.authed).toList()) {
      await c.send({'t': 'devices', 'list': list});
    }
  }

  Future<void> _startClient() async {
    link = SyncLink.connecting;
    notifyListeners();
    await discover();
    _retryTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (_up == null && !_dialing && s.code != null) {
        final match = _hostForRoom();
        if (match != null) {
          unawaited(_connect(match.address, match.port, mode: 'resume'));
        }
      }
    });
  }

  DiscoveredHost? _hostForRoom() {
    for (final host in hosts) {
      if (host.room == _room) return host;
    }
    return null;
  }

  Future<void> _connect(String host, int port,
      {required String mode, String? pin, String? room}) async {
    if (_up != null || _dialing) return;
    _dialing = true;
    try {
      final sock =
          await Socket.connect(host, port, timeout: const Duration(seconds: 5));
      sock.setOption(SocketOption.tcpNoDelay, true);
      final c = _Conn(this, sock,
          hostSide: false, mode: mode, pin: pin, room: room ?? '');
      _up = c;
      c.start();
    } on SocketException catch (e) {
      _setError('Could not connect to $host: ${e.message}');
      if (mode == 'resume') link = SyncLink.connecting;
    } finally {
      _dialing = false;
    }
  }

  Future<void> _clientControl(_Conn c, _Msg m) async {
    final h = m.head;
    switch (h['t']) {
      case 'challenge':
        c.hostNonce = _bytes(h['nonce'], 32);
        c.room = _str(h['r'], 16);
        if (c.hostNonce?.length != 16) {
          c.close();
          return;
        }
        if (c.mode == 'resume') {
          await _sendResume(c);
        } else {
          await _sendJoinRequest(c);
        }
      case 'pakeChallenge':
        await _answerPakeChallenge(c, h);
      case 'pakeVerified':
        final user = c.pakeUser;
        final proof = _bytes(h['proof'], 128);
        if (user == null || proof == null) {
          c.close();
          return;
        }
        try {
          await user.verifySession(proof);
          c.key = await _deriveSessionKey(user.sessionKey);
          c.pakeUser = null;
        } on AuthenticationFailure {
          _setError(
              'The host could not be authenticated. Check the code and retry.');
          c.close();
        }
      case 'approved':
        final peerKeyPair = c.peerKeyPair;
        final hostKey = _bytes(h['key'], 128);
        final nonce = _bytes(h['nonce'], 32);
        if (peerKeyPair == null ||
            hostKey == null ||
            nonce == null ||
            nonce.length != 16) {
          c.close();
          return;
        }
        final shared = await X25519().sharedSecretKey(
          keyPair: peerKeyPair,
          remotePublicKey: SimplePublicKey(hostKey, type: KeyPairType.x25519),
        );
        c.key = await _deriveSessionKey(await shared.extractBytes(),
            salt: c.clientNonce! + nonce);
        c.authed = true;
        c.timeout?.cancel();
      case 'resumeOk':
        await _finishResume(c, h);
      case 'rejected':
        _setError('The host declined the join request.');
        c.close();
      case 'wrongCode':
        _setError('That 6-digit code is incorrect or has expired.');
        c.close();
      case 'codeExpired':
        _setError('The host code expired. Ask the host for the current code.');
        c.close();
    }
  }

  Future<void> _sendJoinRequest(_Conn c) async {
    final mode = c.pin == null ? 'nearby' : 'pin';
    c.id = s.id;
    c.name = s.name;
    c.icon = s.icon;
    if (mode == 'nearby') {
      c.peerKeyPair = await X25519().newKeyPair();
      c.clientNonce = _random(16);
      final publicKey = await _x25519PublicKey(c.peerKeyPair!);
      await c.sendControl({
        't': 'request',
        'mode': mode,
        'id': s.id,
        'name': s.name,
        'icon': s.icon,
        'key': base64Encode(publicKey),
        'nonce': base64Encode(c.clientNonce!),
      });
    } else {
      await c.sendControl({
        't': 'request',
        'mode': mode,
        'id': s.id,
        'name': s.name,
        'icon': s.icon
      });
    }
    c.timeout?.cancel();
    c.timeout = Timer(_requestTimeout, () {
      _setError('The host did not respond to the join request.');
      c.close();
    });
  }

  Future<void> _answerPakeChallenge(_Conn c, Map<String, dynamic> h) async {
    if (c.pin == null || h['challenge'] is! Map<String, dynamic>) {
      c.close();
      return;
    }
    final challenge =
        Challenge.fromJson(h['challenge'] as Map<String, dynamic>);
    if (challenge.safePrime != pairingSrpSafePrime ||
        challenge.generator != BigInt.from(pairingSrpGenerator) ||
        challenge.hashFunctionName != 'sha256' ||
        challenge.verifierKeySalt.length != 32 ||
        challenge.ephemeralServerPublicKey.length > 1024) {
      _setError('The host sent unsupported pairing parameters.');
      c.close();
      return;
    }
    final password = utf8.encode(c.pin!);
    final userId = utf8.encode('syncy:${c.room}');
    try {
      final user = await User.fromUserCredsBytesAndChallenge(
        userIdBytes: userId,
        passwordBytes: password,
        challenge: challenge,
      );
      final proof = user.getUserSessionVerifiers();
      c.pakeUser = user;
      await c.sendControl({
        't': 'pakeProof',
        'a': base64Encode(proof.ephemeralUserPublicKey),
        'proof': base64Encode(proof.sessionKeyVerifier),
      });
      proof.erase();
    } finally {
      password.fillRange(0, password.length, 0);
      userId.fillRange(0, userId.length, 0);
      challenge.erase();
    }
  }

  Future<void> _sendResume(_Conn c) async {
    final raw = decodeCode(s.code!);
    if (raw == null) {
      c.close();
      return;
    }
    c.id = s.id;
    c.name = s.name;
    c.icon = s.icon;
    c.peerKeyPair = await X25519().newKeyPair();
    c.clientNonce = _random(16);
    final publicKey = await _x25519PublicKey(c.peerKeyPair!);
    final proof =
        await _mac(raw, _resumeClientTranscript(c, c.clientNonce!, publicKey));
    await c.sendControl({
      't': 'request',
      'mode': 'resume',
      'id': s.id,
      'name': s.name,
      'icon': s.icon,
      'nonce': base64Encode(c.clientNonce!),
      'key': base64Encode(publicKey),
      'proof': base64Encode(proof),
    });
    c.timeout?.cancel();
    c.timeout = Timer(_requestTimeout, () {
      _setError('The host did not respond to the join request.');
      c.close();
    });
  }

  Future<void> _finishResume(_Conn c, Map<String, dynamic> h) async {
    final raw = decodeCode(s.code!);
    final clientNonce = c.clientNonce;
    final peerKeyPair = c.peerKeyPair;
    final hostKey = _bytes(h['key'], 128);
    final proof = _bytes(h['proof'], 128);
    if (raw == null ||
        clientNonce == null ||
        peerKeyPair == null ||
        hostKey == null ||
        proof == null) {
      c.close();
      return;
    }
    final ownKey = await _x25519PublicKey(peerKeyPair);
    final expected = await _mac(
        raw, _resumeServerTranscript(c, clientNonce, ownKey, hostKey));
    if (!_constantTimeEqual(expected, proof)) {
      _setError('Host authentication failed.');
      c.close();
      return;
    }
    final shared = await X25519().sharedSecretKey(
      keyPair: peerKeyPair,
      remotePublicKey: SimplePublicKey(hostKey, type: KeyPairType.x25519),
    );
    c.key = await _deriveSessionKey(await shared.extractBytes(),
        salt: clientNonce + c.hostNonce!);
    c.authed = true;
    c.timeout?.cancel();
  }

  Future<void> _clientMsg(_Conn c, _Msg m) async {
    final h = m.head;
    switch (h['t']) {
      case 'accepted':
        final secret = h['secret'];
        if (secret is! String || decodeCode(secret) == null) {
          _setError('The host sent an invalid group credential.');
          c.close();
          return;
        }
        await s.setPairing(secret, host: false, addr: c.ip);
        await _setRoom(decodeCode(secret)!);
        c.authed = true;
        c.timeout?.cancel();
        link = SyncLink.connecting;
        error = null;
        notifyListeners();
      case 'devices':
        final raw = h['list'];
        if (raw is! List) return;
        peers = [
          for (final e in raw.take(16))
            if (e is Map)
              Peer(_str(e['id'], 40), _str(e['name'], 32), _icon(e['icon']),
                  e['host'] == true),
        ];
        link = SyncLink.online;
        error = null;
        notifyListeners();
      case 'wp':
        final ts = h['ts'];
        if (ts is! int || ts <= (current?.ts ?? 0) || !looksLikeImage(m.body)) {
          return;
        }
        _accept(Wallpaper(ts, m.body, _str(h['from'], 32)));
    }
  }

  void _accept(Wallpaper w) {
    current = w;
    notifyListeners();
    onWallpaper?.call(w);
  }

  void _dropped(_Conn c) {
    if (_stopping) return;
    _clients.remove(c);
    if (_pending.remove(c.requestId) != null) {
      pendingRequests = _requestList();
      notifyListeners();
    }
    if (c == _up) {
      _up = null;
      peers = const [];
      if (link == SyncLink.online) link = SyncLink.connecting;
      if (!s.isHost && s.code != null) {
        link = SyncLink.connecting;
        _retryTimer ??= Timer.periodic(const Duration(seconds: 3), (_) {
          if (_up == null && !_dialing) {
            final match = _hostForRoom();
            if (match != null) {
              unawaited(_connect(match.address, match.port, mode: 'resume'));
            }
          }
        });
      }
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
    final failures = _fails[ip];
    if (failures == null) return false;
    failures.removeWhere(
        (t) => DateTime.now().difference(t) > const Duration(minutes: 1));
    return failures.length >= 5;
  }

  Uint8List _random(int n) =>
      Uint8List.fromList(List.generate(n, (_) => _rng.nextInt(256)));
  Uint8List? _bytes(Object? v, int maxLength) {
    if (v is! String || v.length > maxLength * 2) return null;
    try {
      final bytes = base64Decode(v);
      return bytes.length <= maxLength ? bytes : null;
    } on FormatException {
      return null;
    }
  }

  String _str(Object? v, int max) =>
      v is String ? (v.length > max ? v.substring(0, max) : v).trim() : '';
  int _icon(Object? v) => v is int && v >= 0 && v < deviceIcons.length ? v : 0;

  Future<SecretKey> _deriveSessionKey(List<int> secret, {List<int>? salt}) =>
      Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
        secretKey: SecretKey(secret),
        nonce: salt ?? utf8.encode('syncy-pake-v2'),
        info: utf8.encode('syncy-session-encryption'),
      );

  Future<List<int>> _mac(Uint8List key, List<int> data) async =>
      (await Hmac.sha256().calculateMac(data, secretKey: SecretKey(key))).bytes;

  Future<Uint8List> _x25519PublicKey(KeyPair pair) async {
    final key = await pair.extractPublicKey();
    if (key is! SimplePublicKey || key.type != KeyPairType.x25519) {
      throw StateError('X25519 returned an unexpected public key type.');
    }
    return Uint8List.fromList(key.bytes);
  }

  List<int> _resumeClientTranscript(
          _Conn c, Uint8List nonce, Uint8List publicKey) =>
      utf8.encode(
          'client|${base64Encode(c.hostNonce!)}|${base64Encode(nonce)}|${c.id}|${base64Encode(publicKey)}');

  List<int> _resumeServerTranscript(
          _Conn c, Uint8List nonce, Uint8List clientKey, Uint8List serverKey) =>
      utf8.encode(
          'server|${base64Encode(c.hostNonce!)}|${base64Encode(nonce)}|${c.id}|${base64Encode(clientKey)}|${base64Encode(serverKey)}');

  bool _constantTimeEqual(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }

  Future<Uint8List> _seal(
      Map<String, Object?> head, Uint8List? body, SecretKey key) async {
    final h = utf8.encode(jsonEncode(head));
    final b = body ?? Uint8List(0);
    final plain = Uint8List(4 + h.length + b.length);
    ByteData.sublistView(plain).setUint32(0, h.length);
    plain.setRange(4, 4 + h.length, h);
    plain.setRange(4 + h.length, plain.length, b);
    final box = await _aes.encrypt(plain, secretKey: key);
    final out = Uint8List(1 + 12 + box.cipherText.length + 16);
    out[0] = 1;
    out.setRange(1, 13, box.nonce);
    out.setRange(13, 13 + box.cipherText.length, box.cipherText);
    out.setRange(13 + box.cipherText.length, out.length, box.mac.bytes);
    return out;
  }

  Future<_Msg> _open(Uint8List frame, SecretKey key) async {
    final box = SecretBox(
      frame.sublist(13, frame.length - 16),
      nonce: frame.sublist(1, 13),
      mac: Mac(frame.sublist(frame.length - 16)),
    );
    final plain = Uint8List.fromList(await _aes.decrypt(box, secretKey: key));
    if (plain.length < 4) throw const FormatException('bad header');
    final hl = ByteData.sublistView(plain).getUint32(0);
    if (hl > plain.length - 4) throw const FormatException('bad header');
    final head = jsonDecode(utf8.decode(plain.sublist(4, 4 + hl)));
    if (head is! Map<String, dynamic>) {
      throw const FormatException('bad header');
    }
    return _Msg(head, plain.sublist(4 + hl));
  }
}

class _Msg {
  _Msg(this.head, this.body);
  final Map<String, dynamic> head;
  final Uint8List body;
}

class _Conn {
  _Conn(this.o, this.sock,
      {required this.hostSide, this.mode = '', this.pin, this.room = ''});
  final Sync o;
  final Socket sock;
  final bool hostSide;
  final String? pin;
  final _buf = BytesBuilder();
  int? _need;
  Future<void> _queue = Future.value(), _sendQueue = Future.value();
  bool _closed = false;
  bool authed = false;
  String id = '', name = '';
  String mode;
  String room;
  int icon = 0;
  SecretKey? key;
  Uint8List? hostNonce, clientNonce, peerKey;
  KeyPair? peerKeyPair;
  Server? pakeServer;
  User? pakeUser;
  DateTime lastWp = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? timeout;

  bool get closed => _closed;
  String get ip => sock.remoteAddress.address;
  String get requestId => '${sock.hashCode}-${sock.remotePort}';

  void start() {
    sock.listen(_onData,
        onDone: close, onError: (_) => close(), cancelOnError: true);
    timeout = Timer(_authTimeout, () {
      if (authed) return;
      if (hostSide) o._fail(ip);
      if (!hostSide) o._setError('The host did not respond.');
      close();
    });
    if (hostSide) {
      hostNonce = o._random(16);
      sendControl(
          {'t': 'challenge', 'nonce': base64Encode(hostNonce!), 'r': o._room});
    }
  }

  void _onData(Uint8List data) {
    _buf.add(data);
    while (!_closed) {
      if (_need == null) {
        if (_buf.length < 4) return;
        final first = _buf.takeBytes();
        final n = ByteData.sublistView(first).getUint32(0);
        if (n < 1 || n > _maxFrame + 64) {
          if (hostSide) o._fail(ip);
          close();
          return;
        }
        _need = n;
        _buf.add(Uint8List.sublistView(first, 4));
      }
      if (_buf.length < _need!) return;
      final all = _buf.takeBytes();
      final frame = Uint8List.fromList(Uint8List.sublistView(all, 0, _need!));
      _buf.add(Uint8List.sublistView(all, _need!));
      _need = null;
      _queue = _queue.then((_) => _handle(frame)).catchError((Object e) {
        if (!hostSide) {
          o._setError('The connection could not be authenticated.');
        }
        close();
      });
    }
  }

  Future<void> _handle(Uint8List frame) async {
    if (_closed) return;
    if (frame.isEmpty) {
      close();
      return;
    }
    if (frame[0] == 0) {
      if (frame.length - 1 > _maxControl) {
        close();
        return;
      }
      final value = jsonDecode(utf8.decode(frame.sublist(1)));
      if (value is! Map<String, dynamic>) {
        close();
        return;
      }
      final msg = _Msg(value, Uint8List(0));
      if (hostSide) {
        await o._hostControl(this, msg);
      } else {
        await o._clientControl(this, msg);
      }
    } else if (frame[0] == 1 && key != null && frame.length >= 29) {
      final msg = await o._open(frame, key!);
      if (hostSide) {
        await o._hostMsg(this, msg);
      } else {
        await o._clientMsg(this, msg);
      }
    } else {
      if (hostSide) o._fail(ip);
      close();
    }
  }

  Future<void> sendControl(Map<String, Object?> head) => _enqueue(() async {
        final payload =
            Uint8List.fromList([0, ...utf8.encode(jsonEncode(head))]);
        _sendFrame(payload);
        if (!_closed) await sock.flush();
      });

  Future<void> send(Map<String, Object?> head, [Uint8List? body]) =>
      _enqueue(() async {
        final sessionKey = key;
        if (sessionKey == null || _closed) return;
        _sendFrame(await o._seal(head, body, sessionKey));
      });

  Future<void> _enqueue(Future<void> Function() task) {
    _sendQueue =
        _sendQueue.then((_) => task()).catchError((Object _) => close());
    return _sendQueue;
  }

  void _sendFrame(Uint8List payload) {
    if (_closed) return;
    if (payload.length > _maxFrame + 64) {
      close();
      return;
    }
    final frame = Uint8List(4 + payload.length);
    ByteData.sublistView(frame).setUint32(0, payload.length);
    frame.setRange(4, frame.length, payload);
    sock.add(frame);
  }

  void close() {
    if (_closed) return;
    _closed = true;
    timeout?.cancel();
    sock.destroy();
    o._dropped(this);
  }
}
