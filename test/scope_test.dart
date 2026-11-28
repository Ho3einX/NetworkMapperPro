import 'package:flutter_test/flutter_test.dart';
import 'package:network_mapper_pro/features/web_tester/domain/scope.dart';
import 'package:network_mapper_pro/features/web_tester/domain/url_validation.dart';

void main() {
  group('ScopeRule.parse', () {
    test('accepts explicit hosts, wildcards, IPs and ports', () {
      final a = ScopeRule.parse('https://Example.com/');
      expect(a.host, 'example.com');
      expect(a.scheme, 'https');
      expect(a.includeSubdomains, isFalse);
      final b = ScopeRule.parse('*.staging.example.com');
      expect(b.includeSubdomains, isTrue);
      expect(b.host, 'staging.example.com');
      final c = ScopeRule.parse('http://192.168.1.20:8080');
      expect((c.host, c.port, c.scheme), ('192.168.1.20', 8080, 'http'));
      expect(ScopeRule.parse('localhost:3000').port, 3000);
      expect(ScopeRule.parse('example.com.').host, 'example.com');
    });

    test('rejects unsafe or ambiguous input', () {
      for (final bad in [
        '',
        '*',
        '*.com',
        'com',
        'co.uk',
        '*.co.uk',
        '*.github.io',
        'github.io',
        'ftp://example.com',
        'https://example.com/path',
        'example.com?x=1',
        'user@example.com',
        'exa*mple.com',
        '*.192.168.1.1',
        'example.com:0',
        'example.com:99999',
        '-bad.example.com',
        'intranet',
        'مثال.ایران',
        '999.1.1.1',
      ]) {
        expect(() => ScopeRule.parse(bad), throwsFormatException, reason: bad);
      }
    });

    test('display round-trips', () {
      for (final s in ['https://example.com', '*.example.com', 'http://10.0.0.5:8080', 'api.example.org']) {
        expect(ScopeRule.parse(ScopeRule.parse(s).display), ScopeRule.parse(s));
      }
    });
  });

  group('Scope enforcement', () {
    final scope = Scope.fromText('https://example.com\n*.test.example.org\nhttp://192.168.1.20:8080');

    bool allows(String u) => scope.allows(u);

    test('exact host and scheme', () {
      expect(allows('https://example.com/login?a=1'), isTrue);
      expect(allows('https://EXAMPLE.com./x'), isTrue);
      expect(allows('http://example.com/'), isFalse, reason: 'scheme pinned to https');
      expect(allows('https://www.example.com/'), isFalse, reason: 'no implicit sub-domains');
    });

    test('wildcard covers apex and sub-domains but never look-alikes', () {
      expect(allows('https://test.example.org/'), isTrue);
      expect(allows('http://a.b.test.example.org:9000/'), isTrue);
      expect(allows('https://eviltest.example.org/'), isFalse);
      expect(allows('https://test.example.org.evil.net/'), isFalse);
      expect(allows('https://example.org/'), isFalse);
    });

    test('port pinning', () {
      expect(allows('http://192.168.1.20:8080/api'), isTrue);
      expect(allows('http://192.168.1.20/api'), isFalse);
      expect(allows('http://192.168.1.21:8080/'), isFalse);
    });

    test('non-http schemes, user-info and empty scope are rejected', () {
      expect(allows('javascript:alert(1)'), isFalse);
      expect(allows('file:///etc/passwd'), isFalse);
      expect(allows('https://user:pw@example.com/'), isFalse);
      expect(Scope.empty.allows('https://example.com/'), isFalse);
      expect(scope.check(null).inScope, isFalse);
    });
  });

  group('validateRequestUrl', () {
    final scope = Scope.fromText('https://example.com');
    test('accepts valid in-scope URLs', () {
      expect(validateRequestUrl('https://example.com/a?b=c', scope: scope).ok, isTrue);
      expect(validateRequestUrl(' https://example.com ', scope: scope).ok, isTrue);
    });
    test('rejects malformed, out-of-scope and credential URLs', () {
      expect(validateRequestUrl('').ok, isFalse);
      expect(validateRequestUrl('example.com').ok, isFalse);
      expect(validateRequestUrl('ftp://example.com/').ok, isFalse);
      expect(validateRequestUrl('https://exa mple.com/').ok, isFalse);
      expect(validateRequestUrl('https://a:b@example.com/').ok, isFalse);
      expect(validateRequestUrl('https://other.com/', scope: scope).error, contains('محدوده'));
      expect(validateRequestUrl('https:///nohost').ok, isFalse);
    });
  });
}
