import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:network_mapper_pro/core/settings/app_settings.dart';
import 'package:network_mapper_pro/features/web_tester/data/storage_policy.dart';
import 'package:network_mapper_pro/features/web_tester/domain/http_models.dart';
import 'package:network_mapper_pro/features/web_tester/domain/redaction.dart';
import 'package:network_mapper_pro/features/web_tester/domain/scope.dart';

void main() {
  const r = Redactor();
  const jwt = 'eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NSJ9.c2lnbmF0dXJl';

  group('headers', () {
    test('sensitive headers are redacted by default, cookies dropped', () {
      final (h, changed) = r.headers(const [
        HttpHeader('Authorization', 'Bearer abc.def.ghi'),
        HttpHeader('Proxy-Authorization', 'Basic dXNlcjpwYXNz'),
        HttpHeader('Cookie', 'sid=123'),
        HttpHeader('X-Api-Key', 'k-123'),
        HttpHeader('Accept', 'application/json'),
        HttpHeader('Set-Cookie', 'sid=secret; Path=/; Secure; HttpOnly; SameSite=Lax'),
      ]);
      expect(changed, isTrue);
      expect(HeaderCodec.get(h, 'authorization'), 'Bearer [REDACTED]');
      expect(HeaderCodec.get(h, 'proxy-authorization'), 'Basic [REDACTED]');
      expect(HeaderCodec.get(h, 'cookie'), isNull);
      expect(HeaderCodec.get(h, 'x-api-key'), '[REDACTED]');
      expect(HeaderCodec.get(h, 'accept'), 'application/json');
      expect(HeaderCodec.get(h, 'set-cookie'), 'sid=[REDACTED]; Path=/; Secure; HttpOnly; SameSite=Lax');
    });

    test('with cookie storage on, Cookie is kept but values still redacted', () {
      final (h, _) = const Redactor(storeCookies: true).headers(const [HttpHeader('Cookie', 'sid=1')]);
      expect(HeaderCodec.get(h, 'cookie'), '[REDACTED]');
    });

    test('free-text tokens in other headers are scrubbed', () {
      final (h, changed) = r.headers(const [HttpHeader('X-Debug', 'token=$jwt')]);
      expect(changed, isTrue);
      expect(h.single.value, isNot(contains('eyJ')));
    });
  });

  group('URL, form and JSON bodies', () {
    test('query parameters', () {
      final (u, c) = r.url('https://ex.com/cb?code=1&access_token=abc&page=2&api_key=z#frag');
      expect(c, isTrue);
      expect(u, 'https://ex.com/cb?code=1&access_token=[REDACTED]&page=2&api_key=[REDACTED]#frag');
      expect(r.url('https://ex.com/?q=hello').$2, isFalse);
    });

    test('form bodies', () {
      final (b, c) = r.body('user=ali&password=hunter2&remember=1', 'application/x-www-form-urlencoded');
      expect(c, isTrue);
      expect(b, 'user=ali&password=[REDACTED]&remember=1');
    });

    test('nested JSON keys and token-looking strings', () {
      final (b, c) = r.body(
        jsonEncode({
          'user': {'name': 'a', 'Password': 'p', 'refresh_token': 'r'},
          'items': [
            {'clientSecret': 's', 'n': 1},
          ],
          'note': 'Bearer abcdefghijklmnop',
          'id_token': jwt,
          'code': 404,
        }),
        'application/json',
      );
      expect(c, isTrue);
      final m = jsonDecode(b!) as Map;
      expect(m['user']['Password'], '[REDACTED]');
      expect(m['user']['refresh_token'], '[REDACTED]');
      expect(m['user']['name'], 'a');
      expect(m['items'][0]['clientSecret'], '[REDACTED]');
      expect(m['items'][0]['n'], 1);
      expect(m['note'], 'Bearer [REDACTED]');
      expect(m['id_token'], '[REDACTED]');
      expect(m['code'], 404, reason: 'non-credential fields are untouched');
    });

    test('key heuristics', () {
      for (final k in ['password', 'new_password', 'X-CSRF-Token', 'api-key', 'sessionId', 'client_secret', 'otp']) {
        expect(Redactor.isSensitiveKey(k), isTrue, reason: k);
      }
      for (final k in ['author', 'username', 'page', 'tokenizer_mode', 'id']) {
        expect(Redactor.isSensitiveKey(k), isFalse, reason: k);
      }
    });
  });

  group('StoragePolicy', () {
    WebRequestRecord req(String url, {String? body, List<HttpHeader> headers = const []}) => WebRequestRecord.build(
      sessionId: 1,
      sourceType: SourceType.fetch,
      method: 'POST',
      url: url,
      headers: headers,
      body: body,
      scope: Scope.fromText('https://ex.com').check(Uri.parse(url)),
    );

    test('default policy redacts and marks the record', () {
      final s = const StoragePolicy(AppSettings()).request(
        req(
          'https://ex.com/login',
          body: '{"password":"x"}',
          headers: const [
            HttpHeader('Authorization', 'Bearer t0k3n1234567'),
            HttpHeader('Content-Type', 'application/json'),
          ],
        ),
      );
      expect(s.redacted, isTrue);
      expect(s.body, contains('[REDACTED]'));
      expect(HeaderCodec.get(s.headers, 'authorization'), 'Bearer [REDACTED]');
    });

    test('out-of-scope records keep only the origin', () {
      final s = const StoragePolicy(
        AppSettings(),
      ).request(req('https://other.com/private/path?token=1', body: 'secret', headers: const [HttpHeader('X', 'y')]));
      expect(s.url, 'https://other.com/');
      expect(s.body, isNull);
      expect(s.headers, isEmpty);
      expect(s.query, isNull);
      expect(s.scopeResult, 'out_of_scope');
    });

    test('body storage toggles and size cap', () {
      final off = const StoragePolicy(AppSettings(saveRequestBodies: false))
          .request(req('https://ex.com/', body: 'abc'));
      expect(off.body, isNull);
      final capped = const StoragePolicy(AppSettings(maxBodyKb: 16, redactSensitive: false))
          .request(req('https://ex.com/', body: 'a' * 20000));
      expect(capped.body!.length, 16 * 1024);
      final res = const StoragePolicy(AppSettings(saveResponseBodies: false))
          .response(WebResponseRecord(requestId: 1, body: 'x', receivedAt: DateTime(2026)));
      expect(res.body, isNull);
    });
  });
}
