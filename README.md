# anttila_updater

Update check and in-app install for Anttila.dev apps (ChapterAI, Firelit,
and the others as they get releases). Each app keeps its own dialogs; this
package reads the feed, downloads the file and starts the installer.

## The feed

An app's Release workflow publishes `update-feed.json` on anttila.dev
(`https://anttila.dev/releases/<app>/update-feed.json`) and, beside it,
`update-feed.json.sig`: base64 of the Ed25519 signature of the feed's exact
bytes, made with OpenSSL:

```
openssl pkeyutl -sign -rawin -inkey feed-signing-key.pem -in update-feed.json | base64 -w0
```

The feed lists each file's size and SHA-256, so the signature covers the
files too. The public key is in `lib/src/feed_signature.dart`
(`anttilaFeedKeys`); the private key is the releases' `FEED_SIGNING_KEY`
secret.

- A signature that matches: the update can be installed from inside the app.
- No signature: the update is still shown, as a download link.
- A signature that doesn't match: the feed is ignored.

## Use

```dart
final info = await UpdateChecker(feedUrl: profile.updateFeedUrl).check(
  currentVersion: version,
  platform: UpdatePlatform.current,
  arch: UpdatePlatform.buildArch,
  packageType: await UpdatePlatform.linuxPackageType(),
);
final installer = UpdateInstaller();
if (info != null && info.updateAvailable && installer.canInstall(info)) {
  final file = await installer.download(info.artifact!, onProgress: ...);
  switch (await installer.install(file, info.artifact!)) {
    case InstallOutcome.quitToFinish: exit(0); // Windows
    case InstallOutcome.restartToFinish: await installer.relaunch(); // Linux
    default: break; // Android and macOS take it from here
  }
} else {
  // launchUrl(info.downloadUrl)
}
```

## Per platform

| Platform | File | What happens |
|---|---|---|
| Android | apk | Android's install screen. The first time, the user allows installs from the app. Needs `REQUEST_INSTALL_PACKAGES`, which this plugin's manifest adds: leave it out of a Google Play build. |
| Windows | Inno Setup installer | Runs `/SILENT /SP- /NOCANCEL /RELAUNCH=1`; the app quits. The app's setup script must start the app when `/RELAUNCH=1` is given (its `[Run]` entry is `skipifsilent`). |
| macOS | pkg | Saved to Downloads (needs the `com.apple.security.files.downloads.read-write` entitlement in a sandboxed app) and opened in Installer. An unnotarized pkg still needs "Open Anyway" the first time. |
| Linux | deb, rpm, pkg.tar.zst | `pkexec` with apt-get, dnf, zypper, rpm or pacman, after the password dialog. A tarball install gets the download link. |
| iOS | — | The download link; sideloaded apps are updated through their sideloading tool. |

## Checks

`dart format lib test`, `flutter analyze` and `flutter test`. The Android
code can only be built inside an app; try an update on a phone after
changing it.
