/// The update feed an app's Release workflow writes (update-feed.json), as
/// the app reads it.
///
/// Schema 2:
/// ```json
/// {
///   "schema_version": 2,
///   "latest_version": "1.3.5",
///   "download_page_url": "https://anttila.dev/chapterai/download",
///   "releases": [
///     {
///       "version": "1.3.5",
///       "build": 42,
///       "release_notes": "...",
///       "artifacts": [
///         { "filename": "...", "platform": "windows", "arch": "x64",
///           "type": "installer", "size_bytes": 123, "sha256": "...",
///           "download_url": "..." }
///       ]
///     }
///   ]
/// }
/// ```
/// Newest release first. A release only carries the platforms it built, so
/// an older one stays in the feed while it is the latest for some platform.
library;

/// One downloadable file of a release.
class FeedArtifact {
  final String filename;
  final String platform;
  final String arch;
  final String type;
  final int? sizeBytes;
  final String? sha256;
  final String downloadUrl;

  const FeedArtifact({
    required this.filename,
    required this.platform,
    required this.arch,
    required this.type,
    required this.downloadUrl,
    this.sizeBytes,
    this.sha256,
  });

  /// The artifact in [json], or null when it lacks a platform or a URL.
  static FeedArtifact? fromJson(Map<String, dynamic> json) {
    final platform = json['platform'];
    final url = json['download_url'];
    if (platform is! String || url is! String || url.trim().isEmpty) {
      return null;
    }
    final filename = json['filename'];
    return FeedArtifact(
      filename: filename is String && filename.isNotEmpty
          ? filename
          : Uri.parse(url).pathSegments.lastOrNull ?? 'update',
      platform: platform,
      arch: json['arch'] as String? ?? '',
      type: json['type'] as String? ?? '',
      sizeBytes: (json['size_bytes'] as num?)?.toInt(),
      sha256: json['sha256'] as String?,
      downloadUrl: url,
    );
  }
}

/// One version in the feed with the files built for it.
class FeedRelease {
  final String version;

  /// The build number the release was made from (the "+N" of the app's
  /// pubspec), or null in entries from before builds were recorded.
  final int? build;
  final String? releaseNotes;
  final List<FeedArtifact> artifacts;

  const FeedRelease({
    required this.version,
    required this.artifacts,
    this.build,
    this.releaseNotes,
  });

  static FeedRelease? fromJson(Map<String, dynamic> json) {
    final version = json['version'];
    if (version is! String) return null;
    final raw = json['artifacts'];
    final build = json['build'];
    return FeedRelease(
      version: version,
      build: switch (build) {
        final num n => n.toInt(),
        final String s => int.tryParse(s.trim()),
        _ => null,
      },
      releaseNotes: json['release_notes'] as String?,
      artifacts: [
        if (raw is List)
          for (final a in raw.whereType<Map<String, dynamic>>())
            ?FeedArtifact.fromJson(a),
      ],
    );
  }

  bool hasPlatform(String platform) =>
      artifacts.any((a) => a.platform == platform);
}

/// A parsed feed.
class UpdateFeed {
  final String? latestVersion;
  final String? downloadPageUrl;
  final List<FeedRelease> releases;

  const UpdateFeed({
    required this.releases,
    this.latestVersion,
    this.downloadPageUrl,
  });

  /// Reads schema 2. A schema 1 feed (one version with a
  /// `download_url_<platform>` per platform) is read as a single release, so
  /// old feeds still work.
  factory UpdateFeed.fromJson(Map<String, dynamic> json) {
    final schema = (json['schema_version'] as num?)?.toInt() ?? 1;
    if (schema < 2) {
      final version = json['version'] as String?;
      return UpdateFeed(
        latestVersion: version,
        releases: [
          if (version != null)
            FeedRelease(
              version: version,
              releaseNotes: json['release_notes'] as String?,
              artifacts: [
                for (final entry in json.entries)
                  if (entry.key.startsWith('download_url_') &&
                      entry.value is String)
                    FeedArtifact(
                      filename:
                          Uri.parse(
                            entry.value as String,
                          ).pathSegments.lastOrNull ??
                          'update',
                      platform: entry.key.substring('download_url_'.length),
                      arch: '',
                      type: '',
                      downloadUrl: entry.value as String,
                    ),
              ],
            ),
        ],
      );
    }
    final raw = json['releases'];
    final List<Map<String, dynamic>> releases = switch (raw) {
      final List list => list.whereType<Map<String, dynamic>>().toList(),
      final Map<String, dynamic> one => [one],
      _ => const [],
    };
    return UpdateFeed(
      latestVersion: json['latest_version'] as String?,
      downloadPageUrl: json['download_page_url'] as String?,
      releases: [for (final r in releases) ?FeedRelease.fromJson(r)],
    );
  }

  /// The newest release that built [platform], else the newest release.
  /// The overall latest version may not have a build for every platform yet
  /// (1.3.10 on Windows and Android while Linux is still on 1.3.9).
  FeedRelease? latestFor(String platform) {
    for (final release in releases) {
      if (release.hasPlatform(platform)) return release;
    }
    return releases.firstOrNull;
  }
}

/// Whether [latest] is a higher x.y.z version than [current]. Missing or
/// non-numeric parts count as 0.
bool isVersionNewer(String latest, String current) {
  final l = latest.split('.').map(int.tryParse).toList();
  final c = current.split('.').map(int.tryParse).toList();
  for (var i = 0; i < 3; i++) {
    final a = (i < l.length ? l[i] : 0) ?? 0;
    final b = (i < c.length ? c[i] : 0) ?? 0;
    if (a > b) return true;
    if (a < b) return false;
  }
  return false;
}

/// Whether [latestVersion] at [latestBuild] is newer than what is installed.
/// A higher version always is. The same version is newer only when both
/// builds are known and the feed's is higher: a rebuild with a fix but no
/// new version number. A local build, which has no build number, is offered
/// only new versions.
bool isUpdateNewer({
  required String latestVersion,
  required int? latestBuild,
  required String currentVersion,
  required int? currentBuild,
}) {
  if (isVersionNewer(latestVersion, currentVersion)) return true;
  if (isVersionNewer(currentVersion, latestVersion)) return false;
  return latestBuild != null &&
      currentBuild != null &&
      latestBuild > currentBuild;
}
