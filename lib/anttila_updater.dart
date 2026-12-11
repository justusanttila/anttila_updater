/// Update check and in-app install for Anttila.dev apps.
///
/// [UpdateChecker] reads an app's update feed and its signature;
/// [UpdateInstaller] downloads the file for this build, checks it against the
/// feed and starts the platform's installer. A build from a store
/// ([Distribution]) asks that store instead and leaves the install to it.
/// Each app keeps its own dialogs.
library;

export 'src/distribution.dart';
export 'src/feed.dart';
export 'src/feed_signature.dart';
export 'src/store_updates.dart'
    show PlayUpdate, PlayUpdates, AppStoreLookup, AppStoreRelease;
export 'src/update_checker.dart';
export 'src/update_installer.dart';
export 'src/update_platform.dart';
