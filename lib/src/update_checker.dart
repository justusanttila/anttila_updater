import 'dart:convert';

import 'package:dio/dio.dart';

import 'distribution.dart';
import 'feed.dart';
import 'feed_signature.dart';
import 'store_updates.dart';

/// What a check found.
class UpdateInfo {
  final String latestVersion;
  final String currentVersion;

  /// The build of [latestVersion] in the feed, and the build running now.
  /// Either is null when unknown (an old feed entry, a local build).
  final int? latestBuild;
  final int? currentBuild;

  /// Where the user can get the update by hand: the file for this build, or
  /// the download page when the feed has several packages to choose from.
  final String? downloadUrl;
  final String? releaseNotes;
  final bool updateAvailable;

  /// The file for this build, when the feed has one that fits it.
  final FeedArtifact? artifact;

  /// Whether the feed's signature checked out. Only a verified feed's files
  /// are installed from inside the app; otherwise the update is offered as
  /// a download link.
  final bool verified;

  /// Who has the update: the feed ([Distribution.direct]) or the store this
  /// build came from, which then installs it. For a store, [downloadUrl] is
  /// the app's page there.
  final Distribution distribution;

  /// Whether the update is a newer build of the version already installed,
  /// so a dialog should name the builds rather than two equal versions.
  bool get isRebuild =>
      latestBuild != null &&
      currentBuild != null &&
      !isVersionNewer(latestVersion, currentVersion) &&
      !isVersionNewer(currentVersion, latestVersion);

  /// The new version as a dialog names it: with its build when the update
  /// is a rebuild ("1.6.0 (build 10)"), else the version alone.
  /// A Google Play update the feed doesn't name yet is known only by its
  /// build ("build 24").
  String get latestLabel => latestVersion.isEmpty
      ? 'build ${latestBuild ?? '?'}'
      : isRebuild
      ? '$latestVersion (build $latestBuild)'
      : latestVersion;

  /// The running version, named the same way as [latestLabel].
  String get currentLabel =>
      isRebuild ? '$currentVersion (build $currentBuild)' : currentVersion;

  /// What to remember when the user puts this update off: the version and
  /// its build, so a later rebuild of the same version is offered again.
  String get dismissKey =>
      latestBuild == null ? latestVersion : '$latestVersion+$latestBuild';

  const UpdateInfo({
    required this.latestVersion,
    required this.currentVersion,
    required this.updateAvailable,
    this.latestBuild,
    this.currentBuild,
    this.downloadUrl,
    this.releaseNotes,
    this.artifact,
    this.verified = false,
    this.distribution = Distribution.direct,
  });
}

/// Reads an app's update feed and tells whether a newer version is out for
/// this build.
class UpdateChecker {
  /// The feed, e.g. https://anttila.dev/releases/chapterai/update-feed.json.
  /// Its signature is read from the same URL with ".sig" added.
  final String feedUrl;
  final FeedSignature signature;

  /// Where this build came from. A store build asks its store instead of
  /// the feed; see [check].
  final Distribution distribution;

  /// The app's store listings, for the App Store check and the store's page.
  final StoreListing store;

  /// The App Store front to look in (a two-letter country code); the US
  /// store when null.
  final String? appStoreCountry;

  final Dio _dio;
  final PlayUpdates _play;
  final AppStoreLookup _appStore;

  UpdateChecker({
    required this.feedUrl,
    this.signature = const FeedSignature(),
    this.store = const StoreListing(),
    this.appStoreCountry,
    Distribution? distribution,
    Dio? dio,
    PlayUpdates? play,
    AppStoreLookup? appStore,
  }) : distribution = distribution ?? Distribution.current,
       _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 10),
               receiveTimeout: const Duration(seconds: 10),
             ),
           ),
       _play = play ?? const InAppPlayUpdates(),
       _appStore = appStore ?? AppStoreLookup(dio: dio);

  /// Checks for a version newer than [currentVersion] (e.g. "1.2.4") for
  /// [platform], or for a newer build of the same version when
  /// [currentBuild] (the "+N" this build was made with) is given (UpdatePlatform.current's names). [arch] picks the file for
  /// this build's architecture; empty takes the platform's first.
  /// [packageType] picks among several packages of one architecture (Linux's
  /// deb, rpm, Arch package and tarball); without it such a choice is left
  /// to the download page.
  ///
  /// Null when the check couldn't be made: no version yet, no network, a
  /// broken feed, or a signature that doesn't match it. A feed without a
  /// signature is still read, but nothing from it is installed in the app.
  ///
  /// A store build never reads the feed for an update: Google Play and the
  /// App Store are asked instead, and the update is the store's to install.
  /// The other stores update the app on their own ([Distribution.canCheck]
  /// is false), so the check gives null.
  Future<UpdateInfo?> check({
    required String currentVersion,
    required String platform,
    int? currentBuild,
    String arch = '',
    String? packageType,
  }) async {
    if (currentVersion.trim().isEmpty) return null;
    return switch (distribution) {
      Distribution.direct => _checkFeed(
        currentVersion: currentVersion,
        platform: platform,
        currentBuild: currentBuild,
        arch: arch,
        packageType: packageType,
      ),
      Distribution.googlePlay => _checkPlay(currentVersion, currentBuild),
      Distribution.appStore => _checkAppStore(currentVersion, currentBuild),
      _ => Future.value(),
    };
  }

  /// Asks Google Play. Play knows the new version only by its build number,
  /// so the feed is read for that build's version and notes when it has
  /// them.
  Future<UpdateInfo?> _checkPlay(
    String currentVersion,
    int? currentBuild,
  ) async {
    final play = await _play.check();
    if (play == null) return null;
    FeedRelease? release;
    if (play.available && play.versionCode != null) {
      final feed = await _readFeed();
      release = feed?.$1.releases
          .where((r) => r.build == play.versionCode)
          .firstOrNull;
    }
    return UpdateInfo(
      distribution: Distribution.googlePlay,
      latestVersion: play.available ? release?.version ?? '' : currentVersion,
      latestBuild: play.available ? play.versionCode : currentBuild,
      currentVersion: currentVersion,
      currentBuild: currentBuild,
      updateAvailable: play.available,
      releaseNotes: release?.releaseNotes,
      downloadUrl: store.pageUrl(Distribution.googlePlay),
    );
  }

  /// Compares with the App Store's listing. App Store versions differ for
  /// every release, so builds aren't compared.
  Future<UpdateInfo?> _checkAppStore(
    String currentVersion,
    int? currentBuild,
  ) async {
    final bundleId = store.appId;
    if (bundleId == null || bundleId.isEmpty) return null;
    final release = await _appStore.latest(bundleId, country: appStoreCountry);
    if (release == null) return null;
    return UpdateInfo(
      distribution: Distribution.appStore,
      latestVersion: release.version,
      currentVersion: currentVersion,
      currentBuild: currentBuild,
      updateAvailable: isVersionNewer(release.version, currentVersion),
      releaseNotes: release.releaseNotes,
      downloadUrl: release.pageUrl ?? store.pageUrl(Distribution.appStore),
    );
  }

  Future<UpdateInfo?> _checkFeed({
    required String currentVersion,
    required String platform,
    int? currentBuild,
    String arch = '',
    String? packageType,
  }) async {
    if (platform.trim().isEmpty) return null;
    final read = await _readFeed();
    if (read == null) return null;
    final (feed, verified) = read;
    return _info(
      feed,
      currentVersion: currentVersion,
      currentBuild: currentBuild,
      platform: platform,
      arch: arch,
      packageType: packageType,
      verified: verified,
    );
  }

  /// The feed and whether its signature checked out, or null when it
  /// couldn't be read or its signature doesn't match it.
  Future<(UpdateFeed, bool)?> _readFeed() async {
    try {
      final response = await _dio.get<List<int>>(
        feedUrl,
        options: Options(responseType: ResponseType.bytes),
      );
      final bytes = response.data;
      if (response.statusCode != 200 || bytes == null) return null;

      final sig = await _signature();
      final verified = sig != null && await signature.verify(bytes, sig);
      // A signature that's there but doesn't fit means the feed was
      // tampered with (or the two were published apart): trust neither.
      if (sig != null && !verified) return null;

      final json = jsonDecode(utf8.decode(bytes));
      if (json is! Map<String, dynamic>) return null;
      return (UpdateFeed.fromJson(json), verified);
    } catch (_) {
      // Network and parse failures are quiet: the next check tries again.
      return null;
    }
  }

  /// The feed's signature, or null when it has none (404, or any other
  /// failure to fetch it).
  Future<String?> _signature() async {
    try {
      final response = await _dio.get<String>(
        '$feedUrl.sig',
        options: Options(responseType: ResponseType.plain),
      );
      final text = response.data?.trim();
      return response.statusCode == 200 && text != null && text.isNotEmpty
          ? text
          : null;
    } on DioException {
      return null;
    }
  }

  static UpdateInfo _info(
    UpdateFeed feed, {
    required String currentVersion,
    required int? currentBuild,
    required String platform,
    required String arch,
    required String? packageType,
    required bool verified,
  }) {
    final release = feed.latestFor(platform);
    final latestVersion =
        release?.version ?? feed.latestVersion ?? currentVersion;
    final latestBuild = release?.build;
    final forPlatform = [
      for (final a in release?.artifacts ?? const <FeedArtifact>[])
        if (a.platform == platform) a,
    ];
    final forArch = arch.isEmpty
        ? forPlatform
        : forPlatform.where((a) => a.arch == arch).toList();
    // An unknown arch (a new build the feed doesn't name yet) falls back to
    // the platform's files.
    final candidates = forArch.isEmpty ? forPlatform : forArch;
    final sameArch = candidates.isEmpty
        ? const <FeedArtifact>[]
        : candidates.where((a) => a.arch == candidates.first.arch).toList();

    FeedArtifact? artifact;
    if (packageType != null) {
      artifact = sameArch.where((a) => a.type == packageType).firstOrNull;
    } else if (sameArch.map((a) => a.type).toSet().length <= 1) {
      artifact = sameArch.firstOrNull;
    }

    return UpdateInfo(
      latestVersion: latestVersion,
      currentVersion: currentVersion,
      latestBuild: latestBuild,
      currentBuild: currentBuild,
      updateAvailable: isUpdateNewer(
        latestVersion: latestVersion,
        latestBuild: latestBuild,
        currentVersion: currentVersion,
        currentBuild: currentBuild,
      ),
      releaseNotes: release?.releaseNotes,
      artifact: artifact,
      // Several packages and no way to tell which: the page lets the user
      // pick.
      downloadUrl: artifact?.downloadUrl ?? feed.downloadPageUrl,
      verified: verified,
    );
  }
}
