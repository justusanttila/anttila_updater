import 'dart:convert';
import 'dart:typed_data';

import 'package:anttila_updater/anttila_updater.dart';
import 'package:cryptography/cryptography.dart';
import 'package:dio/dio.dart';

/// Serves fixed bodies by URL; anything else is a 404.
class FakeHttp implements HttpClientAdapter {
  final Map<String, List<int>> bodies;
  final requested = <String>[];

  FakeHttp(this.bodies);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final url = options.uri.toString();
    requested.add(url);
    final body = bodies[url];
    if (body == null) return ResponseBody.fromString('Not found', 404);
    return ResponseBody.fromBytes(
      body,
      200,
      headers: {
        Headers.contentLengthHeader: ['${body.length}'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Dio fakeDio(Map<String, List<int>> bodies) =>
    Dio()..httpClientAdapter = FakeHttp(bodies);

/// A key pair for signing feeds in tests, and its public key as the app
/// holds it.
class TestSigner {
  final SimpleKeyPair _pair;
  final String publicKey;

  TestSigner._(this._pair, this.publicKey);

  static Future<TestSigner> create() async {
    final pair = await Ed25519().newKeyPair();
    final public = await pair.extractPublicKey();
    return TestSigner._(pair, base64.encode(public.bytes));
  }

  Future<List<int>> sign(List<int> feed) async {
    final signature = await Ed25519().sign(feed, keyPair: _pair);
    return utf8.encode(base64.encode(signature.bytes));
  }
}

/// Google Play as a test sets it up: [result] for every check, and
/// whether its update screen starts.
class FakePlay implements PlayUpdates {
  FakePlay(this.result, {this.updates = true});

  final PlayUpdate? result;
  final bool updates;
  var updateCalls = 0;

  @override
  Future<PlayUpdate?> check() async => result;

  @override
  Future<bool> update() async {
    updateCalls++;
    return updates;
  }
}
