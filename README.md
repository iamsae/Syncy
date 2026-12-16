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

1. On one device: **status pill → Host this device**.
2. On each joining device: choose **Find a nearby host** and request to join. The host must accept the request.
3. If nearby discovery does not work, choose **Join with a 6-digit code** and enter the current code shown on the host. The host still approves the request.
4. Press **Next** or **Upload** on any device. Every connected device updates and sets its wallpaper.

The host code expires after five minutes and refreshes immediately after a device is accepted. Existing devices stay connected and reconnect automatically. Rename a device and change its icon from the pencil on its row. The host must be running for the others to sync. Windows asks for a firewall exception the first time it hosts: allow private networks.

## Security

- Each host creates a random 128-bit group secret, stored in secure storage (Keystore / Windows Credential Locker). New devices receive it only after approval, protected by an ephemeral key exchange or by SRP-6a password-authenticated key exchange when joining with the six-digit code.
- The code-based flow uses the RFC 5054 2048-bit SRP group; clients reject other group parameters.
- The six-digit code is temporary, rotates every five minutes and after acceptance, and is never used directly as an encryption key. Attempts are rate-limited; established group sessions use fresh X25519 keys and AES-256-GCM encryption.
- Nearby join requests show the requesting device name and address and require host acceptance. Approve only devices you recognize; use the six-digit code when you want password-authenticated pairing.
- Frame length is checked before buffering, so a stranger can't make the host allocate more than 8 MB. Unauthenticated connections time out, pending approvals expire, and repeated failures from an address are blocked for a minute.
- Images are accepted only as JPG or PNG (checked by header), at most 8 MB, at most one per 1.5 s per device. Devices never fetch a URL a peer sends. The only network fetch is `picsum.photos` over HTTPS.
- Discovery broadcasts only a room identifier derived from the group secret, never the secret or six-digit code.

## Known limits

- Syncing runs while the app is open. Background sync on Android and a tray mode on Windows are future work.
- AES runs in pure Dart. A typical 1 MB wallpaper takes a moment; add `cryptography_flutter` if you want native speed on Android.
- If a recorded wallpaper frame is replayed to a freshly restarted client by a fake host, it can show an older wallpaper. It can't show anything new.
- Not yet tested between physical devices.

## Building with GitHub Actions

Push the project (without `android/` and `windows/`, which `.gitignore` already skips) to GitHub. The **Build** workflow runs `flutter analyze` and builds an APK plus the Windows release bundle (Actions tab → the run → Artifacts). Download `syncy-android` for the APK. Download and extract `syncy-windows` to get `Syncy.exe` and its required runtime files; run the executable from that extracted folder. The APK uses the debug signing key, so for Play Store distribution you'd add your own signing key later.
