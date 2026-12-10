import 'dart:convert';

import 'package:anttila_updater/anttila_updater.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('isVersionNewer', () {
    test('compares each part as a number', () {
      expect(isVersionNewer('1.5.10', '1.5.9'), isTrue);
      expect(isVersionNewer('1.5.0', '1.5.0'), isFalse);
      expect(isVersionNewer('1.4.9', '1.5.0'), isFalse);
      expect(isVersionNewer('2', '1.9.9'), isTrue);
    });
  });

  group('isUpdateNewer', () {
    bool newer(String lv, int? lb, String cv, int? cb) => isUpdateNewer(
      latestVersion: lv,
      latestBuild: lb,
      currentVersion: cv,
      currentBuild: cb,
    );

    test('a newer build of the same version is an update', () {
      expect(newer('1.6.0', 10, '1.6.0', 9), isTrue);
      expect(newer('1.6.0', 9, '1.6.0', 9), isFalse);
      expect(newer('1.6.0', 8, '1.6.0', 9), isFalse);
    });

    test('the version decides before the build', () {
      expect(newer('1.6.1', 3, '1.6.0', 9), isTrue);
      expect(newer('1.5.9', 20, '1.6.0', 9), isFalse);
    });

    test('an unknown build only counts versions', () {
      expect(newer('1.6.0', null, '1.6.0', 9), isFalse);
      expect(newer('1.6.0', 10, '1.6.0', null), isFalse);
      expect(newer('1.6.1', null, '1.6.0', null), isTrue);
    });
  });

  group('UpdateFeed', () {
    test('reads each release\'s build', () {
      final feed = UpdateFeed.fromJson({
        'schema_version': 2,
        'releases': [
          {'version': '1.6.0', 'build': 10, 'artifacts': []},
          {'version': '1.5.0', 'build': '7', 'artifacts': []},
          {'version': '1.4.0', 'artifacts': []},
        ],
      });
      expect([for (final r in feed.releases) r.build], [10, 7, null]);
    });

    test('takes the newest release that built the platform', () {
      final feed = UpdateFeed.fromJson({
        'schema_version': 2,
        'releases': [
          {
            'version': '1.3.10',
            'artifacts': [
              {
                'platform': 'windows',
                'download_url':
                    'https://x/ChapterAI-1.3.10-windows-x64-setup.exe',
              },
            ],
          },
          {
            'version': '1.3.9',
            'artifacts': [
              {'platform': 'linux', 'download_url': 'https://x/l.deb'},
            ],
          },
        ],
      });
      expect(feed.latestFor('windows')!.version, '1.3.10');
      expect(feed.latestFor('linux')!.version, '1.3.9');
      expect(feed.latestFor('ios')!.version, '1.3.10');
      expect(
        feed.releases.first.artifacts.single.filename,
        'ChapterAI-1.3.10-windows-x64-setup.exe',
      );
    });

    test('reads a schema 1 feed as one release', () {
      final feed = UpdateFeed.fromJson({
        'version': '1.2.0',
        'release_notes': 'Notes',
        'download_url_android': 'https://x/app.apk',
      });
      final release = feed.latestFor('android')!;
      expect(release.version, '1.2.0');
      expect(release.artifacts.single.downloadUrl, 'https://x/app.apk');
    });
  });

  group('FeedSignature', () {
    // Made with OpenSSL, as the Release workflow signs:
    //   openssl pkeyutl -sign -rawin -inkey key.pem -in msg | base64
    const key = 'X9RDuyJ3czNrCOTl1eEs8kVY4ufYcJwuQ90li4oiWyg=';
    const signature =
        'n3+pDjQdAJ+yH/ED2OhtwrUeB6fvN3yStKjH5FHF4lzwb9UoaQmvXLa8D/7wHL2OEQ2o'
        'umKsYfXMkWteO/6QDA==';
    final message = utf8.encode('{"hello":"feed"}');

    test("accepts OpenSSL's signature", () async {
      expect(
        await const FeedSignature([key]).verify(message, signature),
        isTrue,
      );
    });

    test(
      'rejects a changed feed, another key or a malformed signature',
      () async {
        expect(
          await const FeedSignature([
            key,
          ]).verify(utf8.encode('{"hello":"feeds"}'), signature),
          isFalse,
        );
        expect(await const FeedSignature().verify(message, signature), isFalse);
        expect(
          await const FeedSignature([key]).verify(message, 'not base64!'),
          isFalse,
        );
        expect(
          await const FeedSignature([key]).verify(message, 'AAAA'),
          isFalse,
        );
      },
    );

    test('tries every key', () async {
      expect(
        await const FeedSignature([
          'IkTpeCZAOwj8Gh/9a4mNM1zzCd8koSGcu9KBGBhKccg=',
          key,
        ]).verify(message, signature),
        isTrue,
      );
    });
  });
}
