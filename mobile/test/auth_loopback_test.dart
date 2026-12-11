import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mymusic_mobile/services/auth_sync_service.dart';

void main() {
  test('AuthLoopbackServer receives PKCE code and POST hash tokens', () async {
    final server = AuthLoopbackServer();
    final port = await server.bind(startPort: 54421, maxPort: 54430);
    expect(port, isNotNull);

    final resultFuture = server.waitForResult(timeout: const Duration(seconds: 5));
    final client = HttpClient();
    final req = await client.getUrl(
      Uri.parse('http://127.0.0.1:$port/auth/callback?code=pkce_test_code'),
    );
    final res = await req.close();
    expect(res.statusCode, HttpStatus.ok);
    await res.drain<void>();

    final res1 = await resultFuture;
    expect(res1?.code, 'pkce_test_code');
    expect(res1?.error, isNull);

    final port2 = await server.bind(startPort: 54421, maxPort: 54430);
    expect(port2, isNotNull);
    final resultFuture2 = server.waitForResult(timeout: const Duration(seconds: 5));
    final postReq = await client.postUrl(
      Uri.parse('http://127.0.0.1:$port2/token'),
    );
    postReq.headers.contentType = ContentType.json;
    postReq.write(jsonEncode({
      'access_token': 'acc_tok_1',
      'refresh_token': 'ref_tok_1',
    }));
    final postRes = await postReq.close();
    expect(postRes.statusCode, HttpStatus.ok);
    await postRes.drain<void>();

    final res2 = await resultFuture2;
    expect(res2?.accessToken, 'acc_tok_1');
    expect(res2?.refreshToken, 'ref_tok_1');
    client.close();
  });

  test('AuthSyncService PKCE generator matches RFC 7636 S256 vector with no padding', () {
    expect(
      AuthSyncService.pkceChallengeForVerifier(
        'dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk',
      ),
      'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM',
    );

    final pair = AuthSyncService.generatePkcePair();
    expect(pair.verifier.length, inInclusiveRange(43, 128));
    expect(pair.challenge.length, 43);
    expect(RegExp(r'^[A-Za-z0-9\-._~]+$').hasMatch(pair.verifier), isTrue);
    expect(RegExp(r'^[A-Za-z0-9\-_]+$').hasMatch(pair.challenge), isTrue);
  });

  test('ResilientDnsHttpClient preserves POST JSON body & headers for PKCE exchange', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));

    String? receivedContentType;
    Map<String, dynamic>? receivedBody;
    server.listen((req) async {
      receivedContentType = req.headers.value('content-type');
      final bodyText = await utf8.decoder.bind(req).join();
      receivedBody = jsonDecode(bodyText) as Map<String, dynamic>;
      req.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({'access_token': 'acc', 'refresh_token': 'ref'}));
      await req.response.close();
    });

    final client = ResilientDnsHttpClient(
      systemLookup: (h) async => [InternetAddress.loopbackIPv4],
      dohLookup: (h) async => const [],
    );
    addTearDown(client.close);

    final resp = await client.post(
      Uri.parse('http://127.0.0.1:${server.port}/auth/v1/token?grant_type=pkce'),
      headers: {
        'apikey': 'test_key',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'auth_code': 'code_123',
        'code_verifier': 'verifier_12345678901234567890123456789012345',
      }),
    );

    expect(resp.statusCode, HttpStatus.ok);
    expect(receivedContentType, contains('application/json'));
    expect(receivedBody?['auth_code'], 'code_123');
    expect(receivedBody?['code_verifier'], 'verifier_12345678901234567890123456789012345');
  });
}
