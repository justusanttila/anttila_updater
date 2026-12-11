import 'dart:convert';

import 'package:anttila_updater/anttila_updater.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_http.dart';

const feedUrl = 'https://anttila.dev/releases/app/update-feed.json';

Map<String, dynamic> artifact(
  String platform,
  String arch,
  String type,
  String name,
) => {
  'filename': name,
  'platform': platform,
  'arch': arch,
  'type': type,
  'size_bytes': 3,
  'sha256': 'abc',
  'download_url': 'https://files/$name',
};

final feed = utf8.encode(
  jsonEncode({
    'schema_version': 2,
    'latest_version': '1.6.0',
    'download_page_url': 'https://anttila.dev/app/download',
    'releases': [
      {
        'version': '1.6.0',
        'build': 10,
        'release_notes': 'New things',
        'artifacts': [
          artifact('windows', 'x64', 'installer', 'App-1.6.0-windows-x64.exe'),
          artifact(
            'windows',
            'arm64',
            'installer',
            'App-1.6.0-windows-arm64.exe',
          ),
          artifact('linux', 'x86_64', 'deb', 'App-1.6.0-linux-x64.deb'),
          artifact('linux', 'x86_64', 'rpm', 'App-1.6.0-linux-x64.rpm'),
        ],
      },
    ],
  }),
);

void main() {
  late TestSigner signer;

  setUpAll(() async => signer = await TestSigner.create());

  Future<UpdateChecker> checker({
    bool signed = true,
    bool tampered = false,
  }) async {
    final sig = await signer.sign(feed);
    return UpdateChecker(
      feedUrl: feedUrl,
      distribution: Distribution.direct,
      signature: FeedSignature([signer.publicKey]),
      dio: fakeDio({
        feedUrl: tampered ? [...feed, 32] : feed,
        if (signed) '$feedUrl.sig': sig,
      }),
    );
  }

  test('a signed feed gives the file for the build', () async {
    final info = await (await checker()).check(
      currentVersion: '1.5.0',
      platform: 'windows',
      arch: 'arm64',
    );
    expect(info!.updateAvailable, isTrue);
    expect(info.verified, isTrue);
    expect(info.latestVersion, '1.6.0');
    expect(info.releaseNotes, 'New things');
    expect(info.artifact!.filename, 'App-1.6.0-windows-arm64.exe');
    expect(info.downloadUrl, 'https://files/App-1.6.0-windows-arm64.exe');
  });

  test('an unsigned feed is read but not verified', () async {
    final info = await (await checker(
      signed: false,
    )).check(currentVersion: '1.5.0', platform: 'windows', arch: 'x64');
    expect(info!.updateAvailable, isTrue);
    expect(info.verified, isFalse);
    expect(info.artifact!.filename, 'App-1.6.0-windows-x64.exe');
  });

  test("a signature that doesn't match rejects the feed", () async {
    final info = await (await checker(
      tampered: true,
    )).check(currentVersion: '1.5.0', platform: 'windows');
    expect(info, isNull);
  });

  test(
    'several Linux packages without a type go to the download page',
    () async {
      final info = await (await checker()).check(
        currentVersion: '1.5.0',
        platform: 'linux',
        arch: 'x86_64',
      );
      expect(info!.artifact, isNull);
      expect(info.downloadUrl, 'https://anttila.dev/app/download');
    },
  );

  test("the installed package's type picks its file", () async {
    final info = await (await checker()).check(
      currentVersion: '1.5.0',
      platform: 'linux',
      arch: 'x86_64',
      packageType: 'rpm',
    );
    expect(info!.artifact!.filename, 'App-1.6.0-linux-x64.rpm');
  });

  test('an unknown arch falls back to the platform', () async {
    final info = await (await checker()).check(
      currentVersion: '1.5.0',
      platform: 'windows',
      arch: 'riscv64',
    );
    expect(info!.artifact!.filename, 'App-1.6.0-windows-x64.exe');
  });

  test('the same version is no update', () async {
    final info = await (await checker()).check(
      currentVersion: '1.6.0',
      platform: 'windows',
    );
    expect(info!.updateAvailable, isFalse);
  });

  test('a newer build of the same version is an update', () async {
    final info = await (await checker()).check(
      currentVersion: '1.6.0',
      currentBuild: 9,
      platform: 'windows',
      arch: 'x64',
    );
    expect(info!.updateAvailable, isTrue);
    expect(info.isRebuild, isTrue);
    expect(info.latestLabel, '1.6.0 (build 10)');
    expect(info.currentLabel, '1.6.0 (build 9)');
    expect(info.dismissKey, '1.6.0+10');
    expect(info.artifact!.filename, 'App-1.6.0-windows-x64.exe');
  });

  test('the build that is out is no update', () async {
    final info = await (await checker()).check(
      currentVersion: '1.6.0',
      currentBuild: 10,
      platform: 'windows',
    );
    expect(info!.updateAvailable, isFalse);
  });

  test('a new version is named without builds', () async {
    final info = await (await checker()).check(
      currentVersion: '1.5.0',
      currentBuild: 9,
      platform: 'windows',
    );
    expect(info!.isRebuild, isFalse);
    expect(info.latestLabel, '1.6.0');
  });

  test('no version or no feed is no answer', () async {
    expect(
      await (await checker()).check(currentVersion: '', platform: 'windows'),
      isNull,
    );
    final missing = UpdateChecker(feedUrl: feedUrl, dio: fakeDio({}));
    expect(
      await missing.check(currentVersion: '1.0.0', platform: 'windows'),
      isNull,
    );
  });

  group('store builds', () {
    const listing = StoreListing(appId: 'dev.anttila.app');

    test("Google Play's update is named from the feed", () async {
      final http = FakeHttp({feedUrl: feed});
      final info = await UpdateChecker(
        feedUrl: feedUrl,
        distribution: Distribution.googlePlay,
        store: listing,
        dio: Dio()..httpClientAdapter = http,
        play: FakePlay(const PlayUpdate(available: true, versionCode: 10)),
      ).check(currentVersion: '1.5.0', currentBuild: 9, platform: 'android');
      expect(info!.updateAvailable, isTrue);
      expect(info.distribution, Distribution.googlePlay);
      expect(info.latestLabel, '1.6.0');
      expect(info.releaseNotes, 'New things');
      expect(info.artifact, isNull);
      expect(
        info.downloadUrl,
        'https://play.google.com/store/apps/details?id=dev.anttila.app',
      );
    });

    test("a Play build the feed doesn't have is named by its build", () async {
      final info = await UpdateChecker(
        feedUrl: feedUrl,
        distribution: Distribution.googlePlay,
        dio: fakeDio({feedUrl: feed}),
        play: FakePlay(const PlayUpdate(available: true, versionCode: 12)),
      ).check(currentVersion: '1.6.0', currentBuild: 10, platform: 'android');
      expect(info!.updateAvailable, isTrue);
      expect(info.latestLabel, 'build 12');
    });

    test('Play saying no update reads no feed', () async {
      final http = FakeHttp({feedUrl: feed});
      final info = await UpdateChecker(
        feedUrl: feedUrl,
        distribution: Distribution.googlePlay,
        dio: Dio()..httpClientAdapter = http,
        play: FakePlay(const PlayUpdate(available: false)),
      ).check(currentVersion: '1.5.0', currentBuild: 9, platform: 'android');
      expect(info!.updateAvailable, isFalse);
      expect(http.requested, isEmpty);
    });

    test("Play that can't be asked is no answer", () async {
      final info = await UpdateChecker(
        feedUrl: feedUrl,
        distribution: Distribution.googlePlay,
        dio: fakeDio({feedUrl: feed}),
        play: FakePlay(null),
      ).check(currentVersion: '1.5.0', platform: 'android');
      expect(info, isNull);
    });

    const lookup = 'https://itunes.apple.com/lookup?bundleId=dev.anttila.app';
    List<int> listingJson(String version) => utf8.encode(
      jsonEncode({
        'resultCount': 1,
        'results': [
          {
            'version': version,
            'releaseNotes': 'Store notes',
            'trackViewUrl': 'https://apps.apple.com/app/app/id42',
          },
        ],
      }),
    );

    test("the App Store's newer version is the update", () async {
      final http = FakeHttp({lookup: listingJson('1.6.0'), feedUrl: feed});
      final info = await UpdateChecker(
        feedUrl: feedUrl,
        distribution: Distribution.appStore,
        store: listing,
        dio: Dio()..httpClientAdapter = http,
      ).check(currentVersion: '1.5.0', currentBuild: 3, platform: 'ios');
      expect(info!.updateAvailable, isTrue);
      expect(info.distribution, Distribution.appStore);
      expect(info.latestLabel, '1.6.0');
      expect(info.releaseNotes, 'Store notes');
      expect(info.downloadUrl, 'https://apps.apple.com/app/app/id42');
      expect(http.requested, [lookup]);
    });

    test('the App Store at this version is no update', () async {
      final info = await UpdateChecker(
        feedUrl: feedUrl,
        distribution: Distribution.appStore,
        store: listing,
        dio: fakeDio({lookup: listingJson('1.5.0')}),
      ).check(currentVersion: '1.5.0', currentBuild: 3, platform: 'ios');
      expect(info!.updateAvailable, isFalse);
    });

    test('an app not yet in the App Store is no answer', () async {
      final info = await UpdateChecker(
        feedUrl: feedUrl,
        distribution: Distribution.appStore,
        store: listing,
        dio: fakeDio({lookup: utf8.encode('{"resultCount":0,"results":[]}')}),
      ).check(currentVersion: '1.5.0', platform: 'ios');
      expect(info, isNull);
    });

    test('stores that update the app themselves are not asked', () async {
      for (final store in [
        Distribution.macAppStore,
        Distribution.microsoftStore,
        Distribution.flatpak,
        Distribution.snap,
      ]) {
        final http = FakeHttp({feedUrl: feed});
        final info = await UpdateChecker(
          feedUrl: feedUrl,
          distribution: store,
          store: listing,
          dio: Dio()..httpClientAdapter = http,
        ).check(currentVersion: '1.5.0', platform: 'linux');
        expect(info, isNull, reason: '$store');
        expect(http.requested, isEmpty, reason: '$store');
      }
    });
  });
}
