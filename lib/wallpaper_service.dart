import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';

const kMaxImage = 8 * 1024 * 1024;

/// JPEG or PNG, judged by magic bytes rather than file name.
bool looksLikeImage(Uint8List b) {
  if (b.length < 8 || b.length > kMaxImage) return false;
  final jpeg = b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF;
  final png = b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47;
  return jpeg || png;
}

class WallpaperService {
  static const _channel = MethodChannel('syncy/wallpaper');

  /// Random photo from a fixed host (never a URL chosen by a peer).
  static Future<Uint8List> fetchRandom() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.getUrl(Uri.parse('https://picsum.photos/2400/2400'));
      final res = await req.close().timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) throw Exception('Photo service returned ${res.statusCode}.');
      final out = BytesBuilder(copy: false);
      await for (final chunk in res) {
        out.add(chunk);
        if (out.length > kMaxImage) throw Exception('Image is too large.');
      }
      final bytes = out.takeBytes();
      if (!looksLikeImage(bytes)) throw Exception('Unexpected data from photo service.');
      return bytes;
    } on IOException {
      throw Exception('Couldn’t reach the photo service. Check your connection.');
    } on TimeoutException {
      throw Exception('The photo service took too long to respond.');
    } finally {
      client.close(force: true);
    }
  }

  static Future<Uint8List?> pick() async {
    final file = await openFile(acceptedTypeGroups: [
      const XTypeGroup(
        label: 'Images',
        extensions: ['jpg', 'jpeg', 'png'],
        mimeTypes: ['image/jpeg', 'image/png'],
      ),
    ]);
    if (file == null) return null;
    if (await file.length() > kMaxImage) throw Exception('Please pick an image under 8 MB.');
    final bytes = await file.readAsBytes();
    if (!looksLikeImage(bytes)) throw Exception('Only JPG and PNG images are supported.');
    return bytes;
  }

  /// Sets the real device wallpaper. [target] is Android only: 0 both, 1 home, 2 lock.
  static Future<void> apply(Uint8List bytes, int target) async {
    if (Platform.isAndroid) {
      await _channel.invokeMethod('set', {'bytes': bytes, 'target': target});
    } else if (Platform.isWindows) {
      _applyWindows(bytes);
    } else {
      throw Exception('Setting the wallpaper isn’t supported on this platform yet.');
    }
  }

  static void _applyWindows(Uint8List bytes) {
    final base = Platform.environment['LOCALAPPDATA'] ?? Directory.systemTemp.path;
    final dir = Directory('$base\\Syncy')..createSync(recursive: true);
    for (final f in dir.listSync().whereType<File>()) {
      if (f.path.contains('wallpaper_')) {
        try {
          f.deleteSync();
        } catch (_) {}
      }
    }
    final ext = bytes[0] == 0x89 ? 'png' : 'jpg';
    final file = File('${dir.path}\\wallpaper_${DateTime.now().millisecondsSinceEpoch}.$ext')
      ..writeAsBytesSync(bytes, flush: true);

    final spi = DynamicLibrary.open('user32.dll').lookupFunction<
        Int32 Function(Uint32, Uint32, Pointer<Utf16>, Uint32),
        int Function(int, int, Pointer<Utf16>, int)>('SystemParametersInfoW');
    final path = file.path.toNativeUtf16();
    try {
      // SPI_SETDESKWALLPAPER, SPIF_UPDATEINIFILE | SPIF_SENDCHANGE
      if (spi(0x0014, 0, path, 0x03) == 0) throw Exception('Windows refused to set the wallpaper.');
    } finally {
      calloc.free(path);
    }
  }
}
