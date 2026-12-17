// Generates the Android and Windows runners, then adds Syncy's native
// configuration and the Android release-lint workaround.
//   dart tool/setup.dart
import 'dart:io';

Future<void> main() async {
  final tmp = Directory.systemTemp.createTempSync('syncy_');
  final r = await Process.run(
    'flutter',
    ['create', '--org', 'app.syncy', '--project-name', 'syncy', '--platforms=android,windows', '${tmp.path}/syncy'],
    runInShell: true,
  );
  stdout.write(r.stdout);
  stderr.write(r.stderr);
  if (r.exitCode != 0) exit(r.exitCode);

  for (final d in ['android', 'windows']) {
    if (Directory(d).existsSync()) {
      stdout.writeln('$d/ already exists, leaving it alone.');
      continue;
    }
    _copy(Directory('${tmp.path}/syncy/$d'), Directory(d));
  }
  tmp.deleteSync(recursive: true);

  _disableFileSelectorReleaseLint();

  final kotlin = Directory('android/app/src/main/kotlin/app/syncy/syncy')..createSync(recursive: true);
  File('android_overlay/MainActivity.kt').copySync('${kotlin.path}/MainActivity.kt');

  final manifest = File('android/app/src/main/AndroidManifest.xml');
  var m = manifest.readAsStringSync();
  if (!m.contains('SET_WALLPAPER')) {
    m = m.replaceFirst(
      '<application',
      '<uses-permission android:name="android.permission.INTERNET"/>\n'
          '    <uses-permission android:name="android.permission.SET_WALLPAPER"/>\n'
          '    <application',
    );
    m = m.replaceFirst('android:label="syncy"', 'android:label="Syncy"');
    manifest.writeAsStringSync(m);
  }
  stdout.writeln('\nDone. Run: flutter pub get && flutter run');
}

void _disableFileSelectorReleaseLint() {
  const marker = '// Syncy: skip the crashing file_selector_android release lint task.';
  final kotlin = File('android/build.gradle.kts');
  final groovy = File('android/build.gradle');
  final config = kotlin.existsSync() ? kotlin : groovy.existsSync() ? groovy : null;
  if (config == null) {
    throw StateError('Flutter did not generate android/build.gradle or android/build.gradle.kts.');
  }

  final contents = config.readAsStringSync();
  if (contents.contains(marker)) return;

  final workaround = config.path.endsWith('.kts')
      ? '''
$marker
subprojects {
    if (name == "file_selector_android") {
        tasks.configureEach {
            if (name == "lintVitalAnalyzeRelease") {
                enabled = false
            }
        }
    }
}
'''
      : '''
$marker
subprojects {
    if (name == 'file_selector_android') {
        tasks.configureEach {
            if (name == 'lintVitalAnalyzeRelease') {
                enabled = false
            }
        }
    }
}
''';
  config.writeAsStringSync('$contents\n$workaround');
}

void _copy(Directory from, Directory to) {
  to.createSync(recursive: true);
  for (final e in from.listSync()) {
    final name = e.uri.pathSegments.where((s) => s.isNotEmpty).last;
    if (e is Directory) {
      _copy(e, Directory('${to.path}/$name'));
    } else if (e is File) {
      e.copySync('${to.path}/$name');
    }
  }
}
