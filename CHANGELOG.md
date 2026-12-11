## Unreleased

- Store builds are updated by their store. `Distribution` says where the
  build came from (`--dart-define=APP_STORE=play|appstore|msstore|flatpak|snap`,
  or a Flatpak or Snap sandbox), and `UpdateChecker` asks Google Play or the
  App Store instead of the feed, and nothing for the stores that update the
  app themselves. `StoreListing` holds the app's store ids and pages;
  `UpdateInstaller.openDownload` shows Play's update screen or opens the
  store's page or the download link. `UpdateInfo.distribution` tells which.
- A Google Play build leaves `REQUEST_INSTALL_PACKAGES` out of the manifest.
- `Distribution.sellsOnlyInStore`: Google Play and the App Store want paid
  features sold through the store, with no link to a sale elsewhere.
- Needs Flutter 3.44 (in_app_update 5).

- A newer build of the version already installed is an update too: the
  feed's `build` is compared with the app's own (`currentBuild`), so a
  rebuild with a fix but the same version number reaches everyone.
  `UpdateInfo` names both builds (`latestLabel`, `currentLabel`) and gives
  `dismissKey` for remembering a put-off update by version and build.

## 0.1.0

- Update check moved here from ChapterAI's story_engine: reads schema 1 and 2
  feeds, picks the newest release for the platform and the file for the
  build's architecture and, on Linux, its package format.
- Feeds are signed (update-feed.json.sig, Ed25519). A signature that doesn't
  match rejects the feed; an unsigned feed is still read, but only offered as
  a download link.
- In-app install of a signed feed's file after checking its size and
  SHA-256: Android's install screen, a quiet Inno Setup run on Windows,
  Installer on macOS, pkexec with apt/dnf/zypper/pacman on Linux.
