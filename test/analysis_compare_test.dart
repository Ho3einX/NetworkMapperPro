import 'package:flutter_test/flutter_test.dart';
import 'package:network_mapper_pro/features/web_tester/domain/http_models.dart';
import 'package:network_mapper_pro/features/web_tester/domain/passive_analyzer.dart';
import 'package:network_mapper_pro/features/web_tester/domain/response_compare.dart';
import 'package:network_mapper_pro/features/web_tester/domain/scope.dart';
import 'package:network_mapper_pro/features/web_tester/domain/text_diff.dart';

WebRequestRecord req(String url, {String? body, String method = 'GET'}) => WebRequestRecord.build(
  sourceType: SourceType.repeater,
  method: method,
  url: url,
  body: body,
  scope: const ScopeDecision(true, reason: ''),
);

WebResponseRecord res({int status = 200, List<HttpHeader> headers = const [], String? body, String? error}) =>
    WebResponseRecord(
      requestId: 1,
      statusCode: status,
      headers: headers,
      body: body,
      error: error,
      receivedAt: DateTime(2026),
    );

void main() {
  const analyzer = PassiveAnalyzer();
  Set<String> ids(List<Finding> f) => f.map((e) => e.ruleId).toSet();

  group('PassiveAnalyzer', () {
    test('HTML over HTTPS without security headers yields low/informational observations only', () {
      final f = analyzer.analyze(
        req('https://ex.com/'),
        res(headers: const [HttpHeader('Content-Type', 'text/html')], body: '<!doctype html><p>hi</p>'),
      );
      expect(ids(f), containsAll(['missing-hsts', 'missing-csp', 'missing-frame-protection', 'missing-nosniff']));
      expect(f.every((x) => x.severity == Severity.low || x.severity == Severity.informational), isTrue);
      expect(f.every((x) => x.verification.isNotEmpty && x.description.isNotEmpty), isTrue);
    });

    test('well-configured HTML response yields no header findings', () {
      final f = analyzer.analyze(
        req('https://ex.com/'),
        res(
          headers: const [
            HttpHeader('Content-Type', 'text/html'),
            HttpHeader('Strict-Transport-Security', 'max-age=63072000'),
            HttpHeader('Content-Security-Policy', "default-src 'self'; frame-ancestors 'none'"),
            HttpHeader('X-Content-Type-Options', 'nosniff'),
            HttpHeader('Set-Cookie', 'sid=1; Secure; HttpOnly; SameSite=Lax'),
          ],
          body: '<html></html>',
        ),
      );
      expect(f, isEmpty);
    });

    test('insecure HTTP with a body is medium', () {
      final f = analyzer.analyze(req('http://ex.com/login', method: 'POST', body: 'u=a&p=b'), res());
      expect(f.firstWhere((x) => x.ruleId == 'insecure-http').severity, Severity.medium);
    });

    test('cookie attribute checks', () {
      final f = analyzer.analyze(
        req('https://ex.com/api'),
        res(headers: const [HttpHeader('Set-Cookie', 'sid=[REDACTED]; Path=/; SameSite=None')]),
      );
      expect(ids(f), containsAll(['cookie-no-secure', 'cookie-no-httponly', 'cookie-samesite-none-insecure']));
    });

    test('mixed content, redirects, TLS errors, content types', () {
      expect(
        ids(
          analyzer.analyze(
            req('https://ex.com/'),
            res(
              headers: const [HttpHeader('Content-Type', 'text/html')],
              body: '<script src="http://cdn.x/a.js"></script>',
            ),
          ),
        ),
        contains('mixed-content'),
      );
      expect(
        ids(
          analyzer.analyze(
            req('https://ex.com/'),
            res(status: 301, headers: const [HttpHeader('Location', 'http://ex.com/')]),
          ),
        ),
        contains('redirect-downgrade'),
      );
      final open = analyzer.analyze(
        req('https://ex.com/go?next=https://evil.test/'),
        res(status: 302, headers: const [HttpHeader('Location', 'https://evil.test/')]),
      );
      expect(open.firstWhere((x) => x.ruleId == 'redirect-offsite').severity, Severity.medium);
      expect(
        analyzer
            .analyze(req('https://ex.com/'), res(status: 0, error: 'TLS handshake failed: CERTIFICATE_VERIFY_FAILED'))
            .single
            .severity,
        Severity.high,
      );
      expect(
        ids(
          analyzer.analyze(
            req('https://ex.com/api'),
            res(headers: const [HttpHeader('Content-Type', 'text/html')], body: '{"a":1}'),
          ),
        ),
        contains('json-as-html'),
      );
      expect(ids(analyzer.analyze(req('https://ex.com/api'), res(body: 'x'))), contains('missing-content-type'));
    });
  });

  group('diff', () {
    test('line diff finds added and removed lines', () {
      final d = diffLines('a\nb\nc\nd', 'a\nB\nc\nd\ne');
      expect(d.where((l) => l.op == DiffOp.removed).map((l) => l.text), ['b']);
      expect(d.where((l) => l.op == DiffOp.added).map((l) => l.text), ['B', 'e']);
      expect(d.where((l) => l.op == DiffOp.equal).length, 3);
    });

    test('identical inputs and huge inputs are handled', () {
      expect(diffLines('x\ny', 'x\ny').every((l) => l.op == DiffOp.equal), isTrue);
      final big = List.generate(3000, (i) => 'l$i').join('\n');
      final d = diffLines(big, '${big}x', maxCells: 1000);
      expect(d.where((l) => l.op != DiffOp.equal).length, 2);
    });
  });

  group('ResponseComparison', () {
    test('status, header and body differences; volatile headers ignored', () {
      final a = res(
        headers: const [HttpHeader('Date', 'Mon'), HttpHeader('X-A', '1'), HttpHeader('X-Old', 'o')],
        body: '{"a":1,"b":2}',
      );
      final b = res(
        status: 403,
        headers: const [HttpHeader('Date', 'Tue'), HttpHeader('X-A', '2'), HttpHeader('X-New', 'n')],
        body: '{"a":1,"b":3}',
      );
      final c = ResponseComparison.compare(a, b);
      expect(c.statusDiffers, isTrue);
      expect(
        {for (final h in c.headerDiffs) h.name: h.change},
        {'x-a': HeaderChange.changed, 'x-new': HeaderChange.added, 'x-old': HeaderChange.removed},
      );
      expect(c.addedLines, 1);
      expect(c.removedLines, 1);
      expect(ResponseComparison.compare(a, b, ignoreVolatile: false).headerDiffs.any((h) => h.name == 'date'), isTrue);
      expect(ResponseComparison.compare(a, a).identical, isTrue);
    });
  });
}
