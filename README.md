# Syncy

Keeps the real wallpaper in sync across your devices on one network. Android and Windows today; the Dart code is platform-neutral, so other platforms mostly need a wallpaper-setting function.

## Setup (once)

```
dart tool/setup.dart         # generates android/ and windows/, adds the wallpaper permission and native code
flutter pub get
flutter run                  # pick a device
```

Windows builds need Visual Studio with the "Desktop development with C++" workload and the ATL component (used by secure storage).

## Using it

1. On one device: **status pill → Create a code**.
2. Copy the code and send it to your other devices however you like.
3. On each: **status pill → Join with a code**, then paste it.
4. Press **Next** or **Upload** on any device. Every device updates and sets its wallpaper.

Rename a device and change its icon from the pencil on its row. The first device (the one that created the code) is the host and must be running for the others to sync. Windows asks for a firewall exception the first time it hosts: allow private networks.

## Security

- The code is 128 random bits. A key is derived from it (HKDF-SHA256) and every message is AES-256-GCM encrypted, so nobody on the Wi-Fi can read or inject anything without the code.
- The code is stored in secure storage (Keystore / Windows Credential Locker), hidden by default in the UI.
- Each connection starts with a fresh challenge from the host, so a recorded handshake can't be replayed.
- Frame length is checked before buffering, so a stranger can't make the host allocate more than 8 MB. Unauthenticated connections time out after 5 s. Repeated failures from an address are blocked for a minute.
- Images are accepted only as JPG or PNG (checked by header), at most 8 MB, at most one per 1.5 s per device. Devices never fetch a URL a peer sends. The only network fetch is `picsum.photos` over HTTPS.
- Discovery broadcasts only a hash of the room, never key material.

## Known limits

- Syncing runs while the app is open. Background sync on Android and a tray mode on Windows are future work.
- AES runs in pure Dart. A typical 1 MB wallpaper takes a moment; add `cryptography_flutter` if you want native speed on Android.
- If a recorded wallpaper frame is replayed to a freshly restarted client by a fake host, it can show an older wallpaper. It can't show anything new.
- Not yet compiled or tested on a device.

## Building with GitHub Actions

Push the project (without `android/` and `windows/`, which `.gitignore` already skips) to GitHub. The **Build** workflow runs `flutter analyze` and builds an APK plus the Windows release bundle (Actions tab → the run → Artifacts). Download `syncy-android` for the APK. Download and extract `syncy-windows` to get `Syncy.exe` and its required runtime files; run the executable from that extracted folder. The APK uses the debug signing key, so for Play Store distribution you'd add your own signing key later.
