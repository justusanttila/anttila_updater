import 'dart:io';

import 'package:anttila_updater/anttila_updater.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_http.dart';

void main() {
  late Directory temp;
  final body = [1, 2, 3, 4];
  final digest = sha256.convert(body).toString();

  setUp(() => temp = Directory.systemTemp.createTempSync('updater_test'));
  tearDown(() => temp.deleteSync(recursive: true));

  FeedArtifact file(String type, {String? sha, int? size}) => FeedArtifact(
    filename: 'App-1.6.0.$type',
    platform: 'any',
    arch: 'x64',
    type: type,
    sizeBytes: size ?? body.length,
    sha256: sha ?? digest,
    downloadUrl: 'https://files/App-1.6.0.$type',
  );

  UpdateInfo info(FeedArtifact? artifact, {bool verified = true}) => UpdateInfo(
    latestVersion: '1.6.0',
    currentVersion: '1.5.0',
    updateAvailable: true,
    artifact: artifact,
    verified: verified,
  );

  group('canInstall', () {
    bool can(TargetPlatform platform, String type, {bool verified = true}) =>
        UpdateInstaller(
          platform: platform,
        ).canInstall(info(file(type), verified: verified));

    test('each platform takes its own kind of file', () {
      expect(can(TargetPlatform.android, 'apk'), isTrue);
      expect(can(TargetPlatform.windows, 'installer'), isTrue);
      expect(can(TargetPlatform.macOS, 'pkg'), isTrue);
      expect(can(TargetPlatform.linux, 'deb'), isTrue);
      expect(can(TargetPlatform.linux, 'rpm'), isTrue);
      expect(can(TargetPlatform.linux, 'pkg.tar.zst'), isTrue);
      expect(can(TargetPlatform.linux, 'tar.gz'), isFalse);
      expect(can(TargetPlatform.iOS, 'ipa'), isFalse);
      expect(can(TargetPlatform.windows, 'apk'), isFalse);
    });

    test('only from a signed feed with a checksum', () {
      expect(
        can(TargetPlatform.windows, 'installer', verified: false),
        isFalse,
      );
      expect(
        UpdateInstaller(
          platform: TargetPlatform.windows,
        ).canInstall(info(file('installer', sha: ''))),
        isFalse,
      );
      expect(
        UpdateInstaller(
          platform: TargetPlatform.windows,
        ).canInstall(info(null)),
        isFalse,
      );
    });
  });

  group('download', () {
    UpdateInstaller installer() => UpdateInstaller(
      platform: TargetPlatform.windows,
      dio: fakeDio({'https://files/App-1.6.0.installer': body}),
      directory: () async => temp,
    );

    test('keeps a file that matches the feed', () async {
      final progress = <int>[];
      final got = await installer().download(
        file('installer'),
        onProgress: (received, _) => progress.add(received),
      );
      expect(got.readAsBytesSync(), body);
      expect(got.path, endsWith('App-1.6.0.installer'));
      expect(progress.last, body.length);
    });

    test("deletes a file whose checksum doesn't match", () async {
      await expectLater(
        installer().download(file('installer', sha: 'ff' * 32)),
        throwsA(isA<UpdateDownloadException>()),
      );
      final left = Directory(
        '${temp.path}/anttila_updater',
      ).listSync().map((e) => e.path);
      expect(left, isEmpty);
    });

    test('rejects a file of the wrong size', () async {
      await expectLater(
        installer().download(file('installer', size: 5)),
        throwsA(isA<UpdateDownloadException>()),
      );
    });
  });

  group('install', () {
    test('Windows runs the setup quietly and asks the app to quit', () async {
      String? ran;
      List<String>? args;
      final installer = UpdateInstaller(
        platform: TargetPlatform.windows,
        start: (exe, arguments, {mode = ProcessStartMode.normal}) async {
          ran = exe;
          args = arguments;
          expect(mode, ProcessStartMode.detached);
          return _FakeProcess();
        },
      );
      final outcome = await installer.install(
        File('/tmp/setup.exe'),
        file('installer'),
      );
      expect(outcome, InstallOutcome.quitToFinish);
      expect(ran, '/tmp/setup.exe');
      expect(args, containsAll(['/SILENT', '/RELAUNCH=1']));
    });

    test('Linux installs a deb with apt-get through pkexec', () async {
      final calls = <List<String>>[];
      final installer = UpdateInstaller(
        platform: TargetPlatform.linux,
        run: (exe, args) async {
          calls.add([exe, ...args]);
          return ProcessResult(0, 0, '', '');
        },
      );
      final outcome = await installer.install(File('/tmp/a.deb'), file('deb'));
      expect(outcome, InstallOutcome.restartToFinish);
      expect(calls.last, ['pkexec', 'apt-get', 'install', '-y', '/tmp/a.deb']);
    });

    test('Linux falls back to rpm and reports a refused password', () async {
      final installer = UpdateInstaller(
        platform: TargetPlatform.linux,
        run: (exe, args) async =>
            ProcessResult(0, exe == 'which' ? 1 : 126, '', ''),
      );
      await expectLater(
        installer.install(File('/tmp/a.rpm'), file('rpm')),
        throwsA(
          isA<UpdateDownloadException>().having(
            (e) => e.message,
            'message',
            contains('not authorized'),
          ),
        ),
      );
    });
  });

  test('linuxPackageType asks each package manager in turn', () async {
    Future<String?> type(Set<String> owners) => UpdatePlatform.linuxPackageType(
      run: (exe, args) async {
        if (exe == 'pacman' && !owners.contains(exe)) {
          throw const ProcessException('pacman', []);
        }
        return ProcessResult(0, owners.contains(exe) ? 0 : 1, '', '');
      },
    );
    expect(await type({'dpkg-query'}), 'deb');
    expect(await type({'rpm'}), 'rpm');
    expect(await type({'pacman'}), 'pkg.tar.zst');
    expect(await type({}), 'tar.gz');
  });

  group('store updates', () {
    final opened = <Uri>[];
    setUp(opened.clear);
    Future<bool> launch(Uri url) async {
      opened.add(url);
      return true;
    }

    UpdateInfo storeInfo(Distribution store, {String? url}) => UpdateInfo(
      latestVersion: '1.6.0',
      currentVersion: '1.5.0',
      updateAvailable: true,
      distribution: store,
      downloadUrl: url,
    );

    test('are never installed from inside the app', () {
      final installer = UpdateInstaller(platform: TargetPlatform.android);
      final info = UpdateInfo(
        latestVersion: '1.6.0',
        currentVersion: '1.5.0',
        updateAvailable: true,
        artifact: file('apk'),
        verified: true,
        distribution: Distribution.googlePlay,
      );
      expect(installer.canInstall(info), isFalse);
    });

    test("Google Play's update screen comes before its page", () async {
      final play = FakePlay(null);
      final done = await UpdateInstaller(
        play: play,
        launch: launch,
      ).openDownload(storeInfo(Distribution.googlePlay, url: 'https://p/x'));
      expect(done, isTrue);
      expect(play.updateCalls, 1);
      expect(opened, isEmpty);
    });

    test("Play's page when its update screen can't show", () async {
      await UpdateInstaller(
        play: FakePlay(null, updates: false),
        launch: launch,
      ).openDownload(storeInfo(Distribution.googlePlay, url: 'https://p/x'));
      expect(opened, [Uri.parse('https://p/x')]);
    });

    test('other stores open their page', () async {
      final play = FakePlay(null);
      await UpdateInstaller(
        play: play,
        launch: launch,
      ).openDownload(storeInfo(Distribution.appStore, url: 'https://a/id1'));
      expect(opened, [Uri.parse('https://a/id1')]);
      expect(play.updateCalls, 0);
    });

    test('nothing to open without a page', () async {
      final done = await UpdateInstaller(
        play: FakePlay(null, updates: false),
        launch: (_) async => true,
      ).openDownload(storeInfo(Distribution.googlePlay));
      expect(done, isFalse);
    });
  });
}

class _FakeProcess implements Process {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
