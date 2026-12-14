import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'home_page.dart';
import 'settings.dart';
import 'sync_service.dart';
import 'wallpaper_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(App(await Settings.load()));
}

class App extends StatefulWidget {
  const App(this.settings, {super.key});
  final Settings settings;

  @override
  State<App> createState() => _AppState();
}

class _AppState extends State<App> {
  static const _seed = Color(0xFF6E6E80);

  late final Sync sync = Sync(widget.settings);
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  Wallpaper? wallpaper;
  ColorScheme? _light, _dark;
  bool _busy = false;
  Timer? _auto;
  int _autoMin = -1;

  @override
  void initState() {
    super.initState();
    sync.onWallpaper = _onWallpaper;
    widget.settings.addListener(_settingsChanged);
    _settingsChanged();
    sync.resume();
  }

  @override
  void dispose() {
    widget.settings.removeListener(_settingsChanged);
    _auto?.cancel();
    sync.dispose();
    super.dispose();
  }

  void _settingsChanged() {
    final m = widget.settings.intervalMin;
    if (m == _autoMin) return;
    _autoMin = m;
    _auto?.cancel();
    _auto = m > 0 ? Timer.periodic(Duration(minutes: m), (_) => _next(silent: true)) : null;
  }

  Future<void> _onWallpaper(Wallpaper w) async {
    if (!mounted) return;
    setState(() => wallpaper = w);
    _updatePalette(w.bytes);
    if (widget.settings.autoApply) await _apply(w.bytes);
  }

  /// The whole UI is tinted from the current wallpaper.
  Future<void> _updatePalette(Uint8List bytes) async {
    try {
      final img = MemoryImage(bytes);
      final light = await ColorScheme.fromImageProvider(provider: img, brightness: Brightness.light);
      final dark = await ColorScheme.fromImageProvider(provider: img, brightness: Brightness.dark);
      if (mounted && wallpaper?.bytes == bytes) {
        setState(() {
          _light = light;
          _dark = dark;
        });
      }
    } catch (_) {} // keep the neutral palette
  }

  Future<void> _apply(Uint8List bytes, {bool announce = false}) async {
    try {
      await WallpaperService.apply(bytes, widget.settings.target);
      if (announce) _toast('Wallpaper set');
    } catch (e) {
      _toast(_clean(e));
    }
  }

  Future<void> _next({bool silent = false}) => _run(() async => sync.push(await WallpaperService.fetchRandom()), silent);

  Future<void> _upload() => _run(() async {
        final b = await WallpaperService.pick();
        if (b != null) await sync.push(b);
      }, false);

  Future<void> _run(Future<void> Function() job, bool silent) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await job();
    } catch (e) {
      if (!silent) _toast(_clean(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _clean(Object e) => e.toString().replaceFirst('Exception: ', '');

  void _toast(String msg) => _messenger.currentState
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg)));

  ThemeData _theme(ColorScheme cs) => ThemeData(
        useMaterial3: true,
        colorScheme: cs,
        scaffoldBackgroundColor: cs.surface,
        snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
      );

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Syncy',
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: _messenger,
      themeMode: ThemeMode.system,
      theme: _theme(_light ?? ColorScheme.fromSeed(seedColor: _seed)),
      darkTheme: _theme(_dark ?? ColorScheme.fromSeed(seedColor: _seed, brightness: Brightness.dark)),
      home: HomePage(
        settings: widget.settings,
        sync: sync,
        wallpaper: wallpaper,
        busy: _busy,
        onNext: _next,
        onUpload: _upload,
        onApply: wallpaper == null ? null : () => _apply(wallpaper!.bytes, announce: true),
      ),
    );
  }
}
