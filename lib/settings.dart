import 'dart:io';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

const deviceIcons = <IconData>[
  Icons.smartphone,
  Icons.tablet_mac,
  Icons.laptop,
  Icons.desktop_windows,
  Icons.monitor,
  Icons.tv,
];

/// Device identity, preferences and the pairing code.
/// The code is a secret, so it lives in secure storage, not in preferences.
class Settings extends ChangeNotifier {
  Settings._(this._p);
  final SharedPreferences _p;
  final _secure = const FlutterSecureStorage();

  String id = '';
  String name = '';
  int icon = 0;
  bool autoApply = true;
  int target = 0; // Android only: 0 both, 1 home, 2 lock
  int intervalMin = 0; // 0 = off

  String? code;
  bool isHost = false;
  String? hostAddr;

  static Future<Settings> load() async {
    final p = await SharedPreferences.getInstance();
    final s = Settings._(p);
    s.id = p.getString('id') ?? _randomId();
    if (!p.containsKey('id')) await p.setString('id', s.id);
    s.name = p.getString('name') ?? (Platform.isAndroid ? 'My phone' : Platform.localHostname);
    s.icon = p.getInt('icon') ?? (Platform.isAndroid ? 0 : 3);
    s.autoApply = p.getBool('autoApply') ?? true;
    s.target = p.getInt('target') ?? 0;
    s.intervalMin = p.getInt('interval') ?? 0;
    s.isHost = p.getBool('host') ?? false;
    s.hostAddr = p.getString('addr');
    try {
      s.code = await s._secure.read(key: 'code');
    } catch (_) {}
    return s;
  }

  void update({String? name, int? icon, bool? autoApply, int? target, int? intervalMin}) {
    if (name != null) {
      this.name = name.trim().isEmpty ? this.name : name.trim();
      _p.setString('name', this.name);
    }
    if (icon != null) {
      this.icon = icon;
      _p.setInt('icon', icon);
    }
    if (autoApply != null) {
      this.autoApply = autoApply;
      _p.setBool('autoApply', autoApply);
    }
    if (target != null) {
      this.target = target;
      _p.setInt('target', target);
    }
    if (intervalMin != null) {
      this.intervalMin = intervalMin;
      _p.setInt('interval', intervalMin);
    }
    notifyListeners();
  }

  Future<void> setPairing(String? code, {bool host = false, String? addr}) async {
    this.code = code;
    isHost = host;
    hostAddr = (addr == null || addr.trim().isEmpty) ? null : addr.trim();
    await _p.setBool('host', host);
    if (hostAddr == null) {
      await _p.remove('addr');
    } else {
      await _p.setString('addr', hostAddr!);
    }
    try {
      if (code == null) {
        await _secure.delete(key: 'code');
      } else {
        await _secure.write(key: 'code', value: code);
      }
    } catch (_) {}
    notifyListeners();
  }

  static String _randomId() {
    final r = Random.secure();
    return List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }
}
