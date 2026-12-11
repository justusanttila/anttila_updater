import 'dart:io';

import 'package:flutter/foundation.dart';

/// Where this build was installed from, which decides who updates it.
///
/// Builds from anttila.dev ([direct]) read the app's update feed and install
/// the update themselves. A store build leaves that to the store: stores
/// don't let an app update itself, and the store's copy may lag behind the
/// feed while a release is in review.
enum Distribution {
  /// The files on anttila.dev: the update feed and the in-app install.
  direct(''),

  /// Google Play. Play says whether there is an update and shows its own
  /// update screen.
  googlePlay('Google Play'),

  /// The App Store on iPhone and iPad. The app compares its version with
  /// the store's listing and opens the listing for the update.
  appStore('App Store'),

  /// The Mac App Store, which updates the app itself.
  macAppStore('Mac App Store'),

  /// The Microsoft Store, which updates the app itself.
  microsoftStore('Microsoft Store'),

  /// A Flatpak (Flathub), which the software center updates.
  flatpak('Flathub'),

  /// A Snap, which snapd keeps up to date.
  snap('Snap Store');

  const Distribution(this.storeName);

  /// The store's name as the user knows it; empty for [direct].
  final String storeName;

  /// Whether the store requires paid features to be sold through its own
  /// billing and forbids links to a sale anywhere else: Google Play and the
  /// App Store. The Microsoft Store lets an app that isn't a game take
  /// payments its own way, and Flathub and the Snap Store sell nothing, so
  /// their builds may link to a checkout like a download from anttila.dev.
  bool get sellsOnlyInStore =>
      this == googlePlay || this == appStore || this == macAppStore;

  /// The store this build was made for, set by the build with
  /// --dart-define=APP_STORE=... : "play", "appstore" (the App Store and
  /// the Mac App Store), "msstore", "flatpak" or "snap". Empty in builds for
  /// anttila.dev.
  static const String buildStore = String.fromEnvironment('APP_STORE');

  /// Where the running build came from: the store it was built for, or on
  /// Linux a Flatpak or Snap sandbox it runs in.
  static final Distribution current = detect(
    store: buildStore,
    platform: defaultTargetPlatform,
    environment: Platform.environment,
    flatpakInfo: () => File('/.flatpak-info').existsSync(),
  );

  /// The distribution for a build made with APP_STORE=[store] and running
  /// on [platform] with [environment]. Flatpak and Snap are known by their
  /// sandbox ([flatpakInfo] tells whether /.flatpak-info exists), so they
  /// need no build flag.
  @visibleForTesting
  static Distribution detect({
    required String store,
    required TargetPlatform platform,
    Map<String, String> environment = const {},
    bool Function()? flatpakInfo,
  }) {
    switch (store.trim().toLowerCase()) {
      case 'play':
        return googlePlay;
      case 'appstore':
        return platform == TargetPlatform.macOS ? macAppStore : appStore;
      case 'msstore':
        return microsoftStore;
      case 'flatpak' || 'flathub':
        return flatpak;
      case 'snap':
        return snap;
      case '':
        break;
      default:
        // A store this package doesn't know must not fall back to updating
        // itself from the feed, which the store wouldn't allow.
        throw ArgumentError.value(store, 'APP_STORE', 'Unknown store');
    }
    if (platform != TargetPlatform.linux) return direct;
    if ((environment['FLATPAK_ID'] ?? '').isNotEmpty ||
        (flatpakInfo?.call() ?? false)) {
      return flatpak;
    }
    if ((environment['SNAP_NAME'] ?? '').isNotEmpty) return snap;
    return direct;
  }

  /// Whether a store, not the app, installs updates.
  bool get isStore => this != direct;

  /// Whether the app can find out if a newer version is out: the feed, Play
  /// and the App Store can tell. The others update the app on their own and
  /// the app only names them.
  bool get canCheck => switch (this) {
    direct || googlePlay || appStore => true,
    macAppStore || microsoftStore || flatpak || snap => false,
  };
}

/// The app's listings in the stores, for checking them and opening its page.
class StoreListing {
  /// The id the app has in Google Play, the App Store (its bundle id) and
  /// Flathub, e.g. "dev.anttila.slugger".
  final String? appId;

  /// The App Store's number for the app ("id123456789" in its link). The
  /// App Store check finds the page without it.
  final String? appleAppId;

  /// The Microsoft Store's product id, e.g. "9NBLGGH4R32N".
  final String? microsoftProductId;

  /// The app's Flathub id when it isn't [appId].
  final String? flathubId;

  /// The snap's name, e.g. "slugger".
  final String? snapName;

  const StoreListing({
    this.appId,
    this.appleAppId,
    this.microsoftProductId,
    this.flathubId,
    this.snapName,
  });

  /// The app's page in [distribution]'s store, or null when there is none
  /// or the listing doesn't name it.
  String? pageUrl(Distribution distribution) {
    String? url(String? id, String Function(String) page) =>
        id == null || id.trim().isEmpty ? null : page(id.trim());
    return switch (distribution) {
      Distribution.direct => null,
      Distribution.googlePlay => url(
        appId,
        (id) => 'https://play.google.com/store/apps/details?id=$id',
      ),
      Distribution.appStore || Distribution.macAppStore => url(
        appleAppId,
        (id) => 'https://apps.apple.com/app/id${id.replaceFirst('id', '')}',
      ),
      Distribution.microsoftStore => url(
        microsoftProductId,
        (id) => 'https://apps.microsoft.com/detail/$id',
      ),
      Distribution.flatpak => url(
        flathubId ?? appId,
        (id) => 'https://flathub.org/apps/$id',
      ),
      Distribution.snap => url(snapName, (id) => 'https://snapcraft.io/$id'),
    };
  }
}
