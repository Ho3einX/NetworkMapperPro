import 'package:flutter_test/flutter_test.dart';
import 'package:network_mapper_pro/features/web_tester/domain/bridge_message.dart';
import 'package:network_mapper_pro/features/web_tester/domain/http_models.dart';
import 'package:network_mapper_pro/features/web_tester/domain/request_draft.dart';

void main() {
  group('RequestDraft headers', () {
    const base = RequestDraft(
      method: 'GET',
      url: 'https://ex.com/a',
      headers: [HttpHeader('Accept', '*/*'), HttpHeader('X-A', '1')],
    );

    test('add, edit, delete, duplicate, set, search', () {
      var d = base.addHeader('X-B', '2');
      expect(d.headers.length, 3);
      d = d.updateHeader(0, value: 'application/json');
      expect(d.headers[0], const HttpHeader('Accept', 'application/json'));
      d = d.duplicateHeader(1);
      expect(d.headers.where((h) => h.name == 'X-A').length, 2);
      d = d.setHeader('x-a', '9');
      expect(HeaderCodec.getAll(d.headers, 'X-A'), ['9']);
      d = d.removeHeader(0);
      expect(HeaderCodec.get(d.headers, 'accept'), isNull);
      expect(d.searchHeaders('x-'), [0, 1]);
      expect(base.headers.length, 2, reason: 'immutable');
    });

    test('diff lists changes and is empty for identical drafts', () {
      expect(base.diff(base), isEmpty);
      final d = base.copyWith(method: 'POST', body: '{}').addHeader('X-C', '3');
      final diffs = d.diff(base);
      expect(diffs.length, 3);
      expect(d.differsFrom(base), isTrue);
    });
  });

  group('query parameters', () {
    test('parse and rebuild without re-encoding untouched values', () {
      const d = RequestDraft(method: 'GET', url: 'https://ex.com/s?q=a%20b&flag&x=1#top');
      final p = d.queryParams;
      expect(p.map((e) => e.key), ['q', 'flag', 'x']);
      expect(p[0].value, 'a%20b');
      expect(p[1].hasEquals, isFalse);
      expect(d.withQueryParams(p).url, d.url);
      final edited = d.withQueryParams([...p]..[2] = const QueryParam('x', '2'));
      expect(edited.url, 'https://ex.com/s?q=a%20b&flag&x=2#top');
      expect(d.withQueryParams(const []).url, 'https://ex.com/s#top');
    });

    test('encode / decode helpers', () {
      expect(RequestDraft.encodeComponent('a b&c'), 'a+b%26c');
      expect(RequestDraft.decodeComponent('a+b%26c'), 'a b&c');
      expect(RequestDraft.decodeComponent('%E0%A4%A'), '%E0%A4%A');
    });
  });

  group('bodies', () {
    test('kind detection', () {
      expect(BodyKind.detect('application/json; charset=utf-8', '{}'), BodyKind.json);
      expect(BodyKind.detect(null, '[1,2]'), BodyKind.json);
      expect(BodyKind.detect('application/x-www-form-urlencoded', 'a=1'), BodyKind.form);
      expect(BodyKind.detect('text/plain', 'hi'), BodyKind.text);
      expect(BodyKind.detect(null, null), BodyKind.none);
      expect(BodyKind.detect(null, '{bad'), BodyKind.raw);
    });

    test('form round trip and JSON formatting', () {
      final f = RequestDraft.parseForm('a=1&b=x+y&c=%26');
      expect(f, [('a', '1'), ('b', 'x y'), ('c', '&')]);
      expect(RequestDraft.encodeForm(f), 'a=1&b=x+y&c=%26');
      expect(RequestDraft.prettyJson('{"a":1}'), '{\n  "a": 1\n}');
      expect(RequestDraft.minifyJson('{ "a" : 1 }'), '{"a":1}');
      expect(RequestDraft.prettyJson('nope'), isNull);
    });
  });

  group('BridgeMessage (request parsing)', () {
    test('parses a fetch request and resolves relative URLs against the page', () {
      final m = BridgeMessage.parse(
        '{"type":"request","id":"r1","kind":"fetch","method":"post","url":"/api/items?x=1","headers":[["Content-Type","application/json"]],"body":"{\\"a\\":1}","bodyText":true,"pageUrl":"https://ex.com/app/"}',
      )!;
      expect(m.type, BridgeType.request);
      expect(m.method, 'POST');
      expect(m.url, 'https://ex.com/api/items?x=1');
      expect(m.headers.single.name, 'Content-Type');
      expect(m.body, '{"a":1}');
    });

    test('parses XHR responses with raw header blocks', () {
      final m = BridgeMessage.parse(
        '{"type":"response","id":"r2","status":201,"statusText":"Created","rawHeaders":"content-type: application/json\\r\\nx-a: 1\\r\\n","body":"{}","duration":12}',
      )!;
      expect(m.status, 201);
      expect(HeaderCodec.get(m.responseHeaders, 'X-A'), '1');
      expect(m.responseBody, '{}');
      expect(m.durationMs, 12);
    });

    test('rejects malformed or hostile messages', () {
      expect(BridgeMessage.parse('not json'), isNull);
      expect(BridgeMessage.parse('[]'), isNull);
      expect(BridgeMessage.parse('{"type":"nope","id":"x"}'), isNull);
      expect(BridgeMessage.parse('{"type":"request"}'), isNull);
      expect(BridgeMessage.parse('{"type":"request","id":"x","method":"GE T","url":"https://a.b/"}'), isNull);
      final m = BridgeMessage.parse('{"type":"request","id":"x","headers":[["a",1],["b","2"],"junk"]}')!;
      expect(m.headers.single.name, 'b');
      expect(BridgeMessage.parse('{"type":"ready"}')!.type, BridgeType.ready);
    });
  });

  group('HeaderCodec', () {
    test('encode/decode preserve order and duplicates', () {
      const h = [HttpHeader('A', '1'), HttpHeader('A', '2'), HttpHeader('B', '3')];
      expect(HeaderCodec.decode(HeaderCodec.encode(h)), h);
      expect(HeaderCodec.decode('garbage'), isEmpty);
    });
  });
}
