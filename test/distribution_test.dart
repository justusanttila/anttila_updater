import 'package:anttila_updater/anttila_updater.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Distribution detect(
    String store, {
    TargetPlatform platform = TargetPlatform.android,
    Map<String, String> environment = const {},
    bool flatpakInfo = false,
  }) => Distribution.detect(
    store: store,
    platform: platform,
    environment: environment,
    flatpakInfo: () => flatpakInfo,
  );

  test('a build without a store reads the feed', () {
    for (final platform in TargetPlatform.values) {
      expect(detect('', platform: platform), Distribution.direct);
    }
  });

  test('the build flag names the store', () {
    expect(detect('play'), Distribution.googlePlay);
    expect(
      detect('appstore', platform: TargetPlatform.iOS),
      Distribution.appStore,
    );
    expect(
      detect('appstore', platform: TargetPlatform.macOS),
      Distribution.macAppStore,
    );
    expect(
      detect('msstore', platform: TargetPlatform.windows),
      Distribution.microsoftStore,
    );
    expect(detect(' Play '), Distribution.googlePlay);
  });

  test('a Linux sandbox is its store without a build flag', () {
    final linux = TargetPlatform.linux;
    expect(
      detect('', platform: linux, environment: {'FLATPAK_ID': 'dev.x'}),
      Distribution.flatpak,
    );
    expect(
      detect('', platform: linux, flatpakInfo: true),
      Distribution.flatpak,
    );
    expect(
      detect('', platform: linux, environment: {'SNAP_NAME': 'x'}),
      Distribution.snap,
    );
    expect(detect('', platform: linux), Distribution.direct);
  });

  test('an unknown store is refused rather than read as anttila.dev', () {
    expect(() => detect('googleplay'), throwsArgumentError);
  });

  test('only the feed, Play and the App Store can be asked', () {
    expect(Distribution.values.where((d) => d.canCheck), [
      Distribution.direct,
      Distribution.googlePlay,
      Distribution.appStore,
    ]);
    expect(Distribution.direct.isStore, isFalse);
    expect(Distribution.snap.isStore, isTrue);
  });

  test("the listing gives each store's page", () {
    const listing = StoreListing(
      appId: 'dev.anttila.app',
      appleAppId: 'id123',
      microsoftProductId: '9ABC',
      snapName: 'app',
    );
    expect(
      listing.pageUrl(Distribution.googlePlay),
      'https://play.google.com/store/apps/details?id=dev.anttila.app',
    );
    expect(
      listing.pageUrl(Distribution.appStore),
      'https://apps.apple.com/app/id123',
    );
    expect(
      listing.pageUrl(Distribution.microsoftStore),
      'https://apps.microsoft.com/detail/9ABC',
    );
    expect(
      listing.pageUrl(Distribution.flatpak),
      'https://flathub.org/apps/dev.anttila.app',
    );
    expect(listing.pageUrl(Distribution.snap), 'https://snapcraft.io/app');
    expect(listing.pageUrl(Distribution.direct), isNull);
    expect(const StoreListing().pageUrl(Distribution.googlePlay), isNull);
  });

  test('only Google Play and the App Store keep sales in the store', () {
    expect(
      [
        for (final distribution in Distribution.values)
          if (distribution.sellsOnlyInStore) distribution,
      ],
      [
        Distribution.googlePlay,
        Distribution.appStore,
        Distribution.macAppStore,
      ],
    );
  });
}
