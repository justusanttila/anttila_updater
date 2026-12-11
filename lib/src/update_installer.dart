import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import 'distribution.dart';
import 'feed.dart';
import 'store_updates.dart';
import 'update_checker.dart';

/// What happened after [UpdateInstaller.install] handed the file over.
enum InstallOutcome {
  /// Android's install screen is up; the user finishes there, and Android
  /// restarts the app.
  installerShown,

  /// The Windows setup is running quietly; the app has to quit now so its
  /// files can be replaced. The setup starts it again when it's done.
  quitToFinish,

  /// The macOS installer has the package; it quits the app itself.
  installerOpened,

  /// The Linux package is installed; restart the app (UpdateInstaller.
  /// relaunch) to run the new version.
  restartToFinish,
}

/// A download that didn't produce the file the feed describes.
class UpdateDownloadException implements Exception {
  final String message;
  const UpdateDownloadException(this.message);
  @override
  String toString() => message;
}

/// Downloads an update's file, checks it against the feed, and starts it.
///
/// - Android: opens the system's install screen for the APK. The first time,
///   Android asks the user to let this app install apps.
/// - Windows: runs the Inno Setup installer quietly (/SILENT), with
///   /RELAUNCH=1 so the setup starts the app again, and the app quits.
/// - macOS: saves the .pkg to Downloads and opens it in Installer.
/// - Linux: installs the deb, rpm or Arch package with pkexec, which asks for
///   the user's password. A tarball install is updated by hand.
/// - iOS: nothing; a sideloaded app is updated through the tool that
///   installed it.
///
/// A store build installs nothing itself: [openDownload] hands the update to
/// the store.
class UpdateInstaller {
  static const _channel = MethodChannel('dev.anttila.anttila_updater');

  final Dio _dio;
  final TargetPlatform _platform;
  final Future<Process> Function(
    String executable,
    List<String> arguments, {
    ProcessStartMode mode,
  })
  _start;
  final Future<ProcessResult> Function(String, List<String>) _run;
  final Future<Directory> Function()? _directory;
  final PlayUpdates _play;
  final Future<bool> Function(Uri) _launch;

  UpdateInstaller({
    Dio? dio,
    @visibleForTesting TargetPlatform? platform,
    @visibleForTesting
    Future<Process> Function(
      String executable,
      List<String> arguments, {
      ProcessStartMode mode,
    })?
    start,
    @visibleForTesting
    Future<ProcessResult> Function(String, List<String>)? run,
    @visibleForTesting this._directory,
    @visibleForTesting PlayUpdates? play,
    @visibleForTesting Future<bool> Function(Uri)? launch,
  }) : _play = play ?? const InAppPlayUpdates(),
       _launch =
           launch ??
           ((url) => launchUrl(url, mode: LaunchMode.externalApplication)),
       _dio = dio ?? Dio(),
       _platform = platform ?? defaultTargetPlatform,
       _start = start ?? Process.start,
       _run = run ?? Process.run;

  /// Whether [info]'s update can be installed from inside the app: its feed
  /// was signed, it names a file with a checksum, and this platform can run
  /// that kind of file. Otherwise the app offers [UpdateInfo.downloadUrl].
  bool canInstall(UpdateInfo info) {
    // A store installs its own updates.
    if (info.distribution.isStore) return false;
    final artifact = info.artifact;
    if (!info.verified || artifact == null) return false;
    if ((artifact.sha256 ?? '').isEmpty) return false;
    return switch (_platform) {
      TargetPlatform.android => artifact.type == 'apk',
      TargetPlatform.windows => artifact.type == 'installer',
      TargetPlatform.macOS => artifact.type == 'pkg',
      TargetPlatform.linux => const {
        'deb',
        'rpm',
        'pkg.tar.zst',
      }.contains(artifact.type),
      _ => false,
    };
  }

  /// Gets [info]'s update outside the app: in Google Play's own update
  /// screen when Play can show it, else on the store's page, or for a feed
  /// update its file or download page in the browser. False when there was
  /// nothing to open.
  Future<bool> openDownload(UpdateInfo info) async {
    if (info.distribution == Distribution.googlePlay &&
        info.updateAvailable &&
        await _play.update()) {
      return true;
    }
    final url = Uri.tryParse(info.downloadUrl ?? '');
    if (url == null || !url.hasScheme) return false;
    return _launch(url);
  }

  /// Downloads [artifact] and checks its size and SHA-256 against the feed.
  /// [onProgress] gets the bytes so far and the total (or -1 when unknown).
  /// A file that doesn't match is deleted and throws
  /// [UpdateDownloadException].
  Future<File> download(
    FeedArtifact artifact, {
    void Function(int received, int total)? onProgress,
    CancelToken? cancelToken,
  }) async {
    final dir = await _downloadDirectory();
    final file = File(
      '${dir.path}${Platform.pathSeparator}${artifact.filename}',
    );
    final part = File('${file.path}.part');
    if (part.existsSync()) part.deleteSync();
    try {
      await _dio.download(
        artifact.downloadUrl,
        part.path,
        onReceiveProgress: (received, total) =>
            onProgress?.call(received, total > 0 ? total : -1),
        cancelToken: cancelToken,
      );
      final size = await part.length();
      if (artifact.sizeBytes != null && size != artifact.sizeBytes) {
        throw UpdateDownloadException(
          'The download is $size bytes, not the ${artifact.sizeBytes} the '
          'release lists.',
        );
      }
      final digest = await sha256.bind(part.openRead()).first;
      if (digest.toString() != artifact.sha256?.toLowerCase()) {
        throw const UpdateDownloadException(
          "The download doesn't match the release's checksum.",
        );
      }
      if (file.existsSync()) file.deleteSync();
      return part.renameSync(file.path);
    } catch (_) {
      if (part.existsSync()) part.deleteSync();
      rethrow;
    }
  }

  /// Hands [file], a download of [artifact], to the platform's installer.
  /// See [InstallOutcome] for what the app does next.
  Future<InstallOutcome> install(File file, FeedArtifact artifact) async {
    switch (_platform) {
      case TargetPlatform.android:
        await _channel.invokeMethod<void>('installApk', {'path': file.path});
        return InstallOutcome.installerShown;
      case TargetPlatform.windows:
        // /SP- skips the "This will install..." question, /NOCANCEL keeps
        // a half-done update from being stopped, and /RELAUNCH=1 is read by
        // the app's setup script to start it again afterwards.
        await _start(file.path, const [
          '/SILENT',
          '/SP-',
          '/NOCANCEL',
          '/RELAUNCH=1',
        ], mode: ProcessStartMode.detached);
        return InstallOutcome.quitToFinish;
      case TargetPlatform.macOS:
        if (!await launchUrl(Uri.file(file.path))) {
          throw const UpdateDownloadException("Installer couldn't be opened.");
        }
        return InstallOutcome.installerOpened;
      case TargetPlatform.linux:
        final command = await _linuxInstall(file, artifact.type);
        final result = await _run('pkexec', command);
        // pkexec exits 126 when the password dialog is dismissed and 127
        // when authorization fails.
        if (result.exitCode != 0) {
          throw UpdateDownloadException(
            result.exitCode == 126 || result.exitCode == 127
                ? 'The update was not authorized.'
                : 'The package manager failed: ${'${result.stderr}'.trim()}',
          );
        }
        return InstallOutcome.restartToFinish;
      default:
        throw UnsupportedError('No in-app install on $_platform.');
    }
  }

  /// Starts this app again from the same executable and quits this one.
  /// For after a Linux package update.
  Future<Never> relaunch() async {
    await _start(
      Platform.resolvedExecutable,
      const [],
      mode: ProcessStartMode.detached,
    );
    exit(0);
  }

  /// The command pkexec runs for a package of [type]. apt and dnf are
  /// preferred over dpkg and rpm because they also install a dependency a
  /// new version brings.
  Future<List<String>> _linuxInstall(File file, String type) async {
    Future<bool> has(String tool) async {
      try {
        return (await _run('which', [tool])).exitCode == 0;
      } on ProcessException {
        return false;
      }
    }

    final path = file.absolute.path;
    return switch (type) {
      'deb' when await has('apt-get') => ['apt-get', 'install', '-y', path],
      'deb' => ['dpkg', '-i', path],
      'rpm' when await has('dnf') => ['dnf', 'install', '-y', path],
      'rpm' when await has('zypper') => [
        'zypper',
        '--non-interactive',
        'install',
        '--allow-unsigned-rpm',
        path,
      ],
      'rpm' => ['rpm', '-U', path],
      'pkg.tar.zst' => ['pacman', '-U', '--noconfirm', path],
      _ => throw UnsupportedError('No in-app install for $type packages.'),
    };
  }

  /// Where downloads go: a folder of the app's cache, which Android's
  /// FileProvider shares with the install screen; Downloads on macOS, where
  /// Installer can open a sandboxed app's file.
  Future<Directory> _downloadDirectory() async {
    final Directory base;
    if (_directory != null) {
      base = await _directory();
    } else if (_platform == TargetPlatform.macOS) {
      base = await getDownloadsDirectory() ?? await getTemporaryDirectory();
      return base;
    } else {
      base = await getTemporaryDirectory();
    }
    final dir = Directory(
      '${base.path}${Platform.pathSeparator}anttila_updater',
    );
    if (dir.existsSync()) {
      // Earlier updates' files, which are of no use now.
      for (final old in dir.listSync()) {
        try {
          old.deleteSync(recursive: true);
        } on FileSystemException {
          // Still open somewhere; the next update clears it.
        }
      }
    } else {
      dir.createSync(recursive: true);
    }
    return dir;
  }
}
