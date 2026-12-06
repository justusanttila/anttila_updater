/// Update check and in-app install for Anttila.dev apps.
///
/// [UpdateChecker] reads an app's update feed and its signature;
/// [UpdateInstaller] downloads the file for this build, checks it against the
/// feed and starts the platform's installer. Each app keeps its own dialogs.
library;

export 'src/feed.dart';
export 'src/feed_signature.dart';
export 'src/update_checker.dart';
export 'src/update_installer.dart';
export 'src/update_platform.dart';
