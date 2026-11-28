import 'http_models.dart';
import 'request_draft.dart';
import 'text_diff.dart';

enum HeaderChange { added, removed, changed }

class HeaderDiff {
  const HeaderDiff(this.name, this.change, {this.before, this.after});
  final String name;
  final HeaderChange change;
  final String? before;
  final String? after;
}

/// Comparison of two responses: status, headers, size, timing and a line diff of bodies
/// (JSON bodies are pretty-printed first so the diff is meaningful).
class ResponseComparison {
  ResponseComparison._(this.a, this.b, this.headerDiffs, this.bodyDiff);

  final WebResponseRecord a;
  final WebResponseRecord b;
  final List<HeaderDiff> headerDiffs;
  final List<DiffLine> bodyDiff;

  bool get statusDiffers => a.statusCode != b.statusCode;
  int get addedLines => bodyDiff.where((l) => l.op == DiffOp.added).length;
  int get removedLines => bodyDiff.where((l) => l.op == DiffOp.removed).length;
  bool get identical => !statusDiffers && headerDiffs.isEmpty && addedLines == 0 && removedLines == 0;

  /// Headers that always differ between two requests and only add noise.
  static const volatileHeaders = {
    'date',
    'age',
    'expires',
    'x-request-id',
    'x-amzn-requestid',
    'cf-ray',
    'server-timing',
    'x-runtime',
  };

  static ResponseComparison compare(WebResponseRecord a, WebResponseRecord b, {bool ignoreVolatile = true}) {
    Map<String, String> group(List<HttpHeader> h) {
      final m = <String, String>{};
      for (final x in h) {
        if (ignoreVolatile && volatileHeaders.contains(x.lower)) continue;
        m[x.lower] = m.containsKey(x.lower) ? '${m[x.lower]}, ${x.value}' : x.value;
      }
      return m;
    }

    final ha = group(a.headers), hb = group(b.headers);
    final diffs = <HeaderDiff>[];
    for (final k in {...ha.keys, ...hb.keys}.toList()..sort()) {
      if (!ha.containsKey(k)) {
        diffs.add(HeaderDiff(k, HeaderChange.added, after: hb[k]));
      } else if (!hb.containsKey(k)) {
        diffs.add(HeaderDiff(k, HeaderChange.removed, before: ha[k]));
      } else if (ha[k] != hb[k]) {
        diffs.add(HeaderDiff(k, HeaderChange.changed, before: ha[k], after: hb[k]));
      }
    }
    String norm(String? body) => RequestDraft.prettyJson(body) ?? (body ?? '');
    return ResponseComparison._(a, b, diffs, diffLines(norm(a.body), norm(b.body)));
  }
}
