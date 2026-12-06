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
