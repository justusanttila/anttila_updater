import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:in_app_update/in_app_update.dart';

/// What Google Play said about an update.
class PlayUpdate {
  /// Whether Play has a newer version for this install, or is already
  /// installing one.
  final bool available;

  /// The new version's version code: the build number after the "+".
  final int? versionCode;

  /// Whether Play can show its full-screen update now. When it can't (an
  /// old Play Store, or the update isn't ready on this device yet), the app
  /// opens its Play page instead.
  final bool canUpdateInApp;

  const PlayUpdate({
    required this.available,
    this.versionCode,
    this.canUpdateInApp = false,
  });
}

/// Google Play's in-app update API, behind an interface so the checker and
/// installer can be tested without Play.
abstract interface class PlayUpdates {
  /// What Play knows about an update; null when Play couldn't be asked (the
  /// app wasn't installed from Play, no Play Store, no network).
  Future<PlayUpdate?> check();

  /// Shows Play's full-screen update, which downloads the update, installs
  /// it and restarts the app. False when it didn't start or the user
  /// turned it down.
  Future<bool> update();
}

/// [PlayUpdates] on the in_app_update plugin.
class InAppPlayUpdates implements PlayUpdates {
  const InAppPlayUpdates();

  @override
  Future<PlayUpdate?> check() async {
    try {
      final info = await InAppUpdate.checkForUpdate();
      final available = switch (info.updateAvailability) {
        UpdateAvailability.updateAvailable => true,
        // An update the user started and left: Play's screen resumes it.
        UpdateAvailability.developerTriggeredUpdateInProgress => true,
        _ => false,
      };
      return PlayUpdate(
        available: available,
        versionCode: available ? info.availableVersionCode : null,
        canUpdateInApp: info.immediateUpdateAllowed,
      );
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<bool> update() async {
    try {
      // Play wants a fresh check in this session before its update screen.
      final info = await InAppUpdate.checkForUpdate();
      if (!info.immediateUpdateAllowed) return false;
      return await InAppUpdate.performImmediateUpdate() ==
          AppUpdateResult.success;
    } on PlatformException {
      return false;
    }
  }
}

/// The App Store's listing of an app, from Apple's public lookup.
class AppStoreRelease {
  final String version;
  final String? releaseNotes;
  final String? pageUrl;

  const AppStoreRelease({
    required this.version,
    this.releaseNotes,
    this.pageUrl,
  });
}

/// Looks the app up in the App Store by its bundle id.
class AppStoreLookup {
  final Dio _dio;

  AppStoreLookup({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(seconds: 10),
            ),
          );

  /// The App Store's current release of [bundleId], or null when it isn't
  /// listed (not yet out, or not sold in that country) or the lookup failed.
  /// [country] is the store front to look in; Apple's default is the US.
  Future<AppStoreRelease?> latest(String bundleId, {String? country}) async {
    try {
      // Apple serves the JSON as text/javascript, which Dio leaves as text.
      final response = await _dio.get<String>(
        'https://itunes.apple.com/lookup',
        queryParameters: {
          'bundleId': bundleId,
          if (country != null && country.isNotEmpty) 'country': country,
        },
        options: Options(responseType: ResponseType.plain),
      );
      final json = jsonDecode(response.data ?? '');
      if (json is! Map<String, dynamic>) return null;
      final results = json['results'];
      if (results is! List || results.isEmpty) return null;
      final app = results.first;
      if (app is! Map<String, dynamic>) return null;
      final version = app['version'];
      if (version is! String || version.trim().isEmpty) return null;
      return AppStoreRelease(
        version: version.trim(),
        releaseNotes: app['releaseNotes'] as String?,
        pageUrl: app['trackViewUrl'] as String?,
      );
    } catch (_) {
      // Quiet like the feed: the next check tries again.
      return null;
    }
  }
}
