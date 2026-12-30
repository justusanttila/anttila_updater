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

## Stores

A build from a store leaves updates to the store: stores don't let an app
update itself, and the store's copy can lag behind the feed while a release
is in review. The build says which store it is for with
`--dart-define=APP_STORE=...`; Linux sandboxes are recognised as they run.

| `APP_STORE` | `Distribution` | The check | Getting the update |
|---|---|---|---|
| (none) | `direct` | the feed | in-app install, or the download link |
| `play` | `googlePlay` | Google Play's in-app update API (the feed only names Play's build) | Play's full-screen update, else the Play page |
| `appstore` on iOS | `appStore` | Apple's lookup of the bundle id (`itunes.apple.com/lookup`) | the App Store page |
| `appstore` on macOS | `macAppStore` | none: the Mac App Store updates the app | — |
| `msstore` | `microsoftStore` | none: the Store updates the app | — |
| `flatpak` or a Flatpak sandbox | `flatpak` | none: the software center updates it | — |
| `snap` or a Snap sandbox | `snap` | none: snapd keeps it up to date | — |

A value this package doesn't know throws, rather than letting a store build
update itself from the feed. Where `Distribution.canCheck` is false,
`check` gives null: show the store's name (`storeName`) and its page
(`StoreListing.pageUrl`) in place of a check button.

On Android, `APP_STORE=play` also takes `REQUEST_INSTALL_PACKAGES` and the
update FileProvider out of this plugin's manifest (`android/src/play/`):
Play doesn't allow an app that installs its own updates. Gradle reads the
define from the `dart-defines` Flutter passes it, so no second flag is
needed.

## Use

```dart
final info = await UpdateChecker(
  feedUrl: profile.updateFeedUrl,
  store: const StoreListing(appId: 'dev.anttila.app', snapName: 'app'),
).check(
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
} else if (info != null && info.updateAvailable) {
  await installer.openDownload(info); // the store, or the download link
}
```

## Per platform

| Platform | File | What happens |
|---|---|---|
| Android | apk | Android's install screen. The first time, the user allows installs from the app. Needs `REQUEST_INSTALL_PACKAGES`, which this plugin's manifest adds, except in a Google Play build. |
| Windows | Inno Setup installer | Runs `/SILENT /SP- /NOCANCEL /RELAUNCH=1`; the app quits. The app's setup script must start the app when `/RELAUNCH=1` is given (its `[Run]` entry is `skipifsilent`). |
| macOS | pkg | Saved to Downloads (needs the `com.apple.security.files.downloads.read-write` entitlement in a sandboxed app) and opened in Installer. An unnotarized pkg still needs "Open Anyway" the first time. |
| Linux | deb, rpm, pkg.tar.zst | `pkexec` with apt-get, dnf, zypper, rpm or pacman, after the password dialog. A tarball install gets the download link. |
| iOS | — | The download link; sideloaded apps are updated through their sideloading tool. |

## Checks

`dart format lib test`, `flutter analyze` and `flutter test`. The Android
code can only be built inside an app; try an update on a phone after
changing it.

## License

MIT. See [LICENSE](LICENSE).
