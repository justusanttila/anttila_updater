import 'dart:io';

import 'package:flutter/foundation.dart';

/// What this build is, in the feed's terms.
class UpdatePlatform {
  const UpdatePlatform._();

  /// The feed's name for the platform this build runs on, matching the
  /// `platform` of its artifacts. Fuchsia has no builds and falls back to
  /// Windows.
  static String get current => switch (defaultTargetPlatform) {
    TargetPlatform.android => 'android',
    TargetPlatform.iOS => 'ios',
    TargetPlatform.linux => 'linux',
    TargetPlatform.macOS => 'macos',
    _ => 'windows',
  };

  /// The architecture the build was made for, set by the Build workflow with
  /// --dart-define=APP_ARCH=... ("x64", "arm64", "arm64-v8a"). Empty in
  /// debug builds, which then take the platform's first file.
  static const String buildArch = String.fromEnvironment('APP_ARCH');

  /// How this Linux install got here, as the feed's artifact type: "deb",
  /// "rpm" or "pkg.tar.zst" when a package manager owns the running
  /// executable, else "tar.gz" (unpacked by hand). Null on other platforms.
  ///
  /// The feed has one file per package format for the same architecture,
  /// and an update has to come in the same one.
  static Future<String?> linuxPackageType({
    Future<ProcessResult> Function(String, List<String>)? run,
  }) async {
    if (run == null && !Platform.isLinux) return null;
    final runner = run ?? Process.run;
    final exe = Platform.resolvedExecutable;
    for (final (command, args, type) in [
      ('dpkg-query', ['-S', exe], 'deb'),
      ('rpm', ['-qf', exe], 'rpm'),
      ('pacman', ['-Qo', exe], 'pkg.tar.zst'),
    ]) {
      try {
        final result = await runner(command, args);
        if (result.exitCode == 0) return type;
      } on ProcessException {
        // That package manager isn't on this system.
      }
    }
    return 'tar.gz';
  }
}
