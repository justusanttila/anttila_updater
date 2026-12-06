import 'dart:convert';

import 'package:cryptography/cryptography.dart';

/// The public halves of the keys that sign Anttila.dev update feeds, base64
/// of the raw 32-byte Ed25519 key. The private half is the releases'
/// FEED_SIGNING_KEY secret. A new key is added here a release before the
/// workflow switches to it, so apps already know it when its feeds arrive.
const anttilaFeedKeys = <String>[
  'IkTpeCZAOwj8Gh/9a4mNM1zzCd8koSGcu9KBGBhKccg=',
];

/// Checks the detached signature that sits beside a feed
/// (update-feed.json.sig: base64 of the Ed25519 signature of the feed's
/// exact bytes).
///
/// The app only installs files from a feed it could check, so someone who
/// got write access to the website still can't hand it their own installer:
/// the feed carries each file's SHA-256, and the signature covers the feed.
class FeedSignature {
  final List<String> publicKeys;

  const FeedSignature([this.publicKeys = anttilaFeedKeys]);

  /// Whether [signature] signs [feed] under one of [publicKeys]. A malformed
  /// signature is just not valid.
  Future<bool> verify(List<int> feed, String signature) async {
    final List<int> bytes;
    try {
      bytes = base64.decode(signature.trim());
    } on FormatException {
      return false;
    }
    if (bytes.length != 64) return false;
    final algorithm = Ed25519();
    for (final key in publicKeys) {
      final keyBytes = base64.decode(key);
      final ok = await algorithm.verify(
        feed,
        signature: Signature(
          bytes,
          publicKey: SimplePublicKey(keyBytes, type: KeyPairType.ed25519),
        ),
      );
      if (ok) return true;
    }
    return false;
  }
}
