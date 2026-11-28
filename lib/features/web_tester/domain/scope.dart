import '../../../core/net/ipv4.dart';

/// One authorized-target rule. Rules are only ever created from explicit user input;
/// nothing in the app adds or widens a rule automatically.
class ScopeRule {
  const ScopeRule({required this.host, this.scheme, this.port, this.includeSubdomains = false});

  /// Lower-case host name or IPv4 address.
  final String host;

  /// `http` / `https`, or null for both.
  final String? scheme;

  /// Explicit port, or null for any port.
  final int? port;

  /// `*.example.com`: matches example.com and any sub-domain (a.example.com, a.b.example.com),
  /// but never look-alikes such as `evil-example.com` or `example.com.evil.net`.
  final bool includeSubdomains;

  /// Small built-in list of public suffixes that may never be wildcarded.
  static const _publicSuffixes = {
    'com',
    'net',
    'org',
    'edu',
    'gov',
    'io',
    'dev',
    'app',
    'ir',
    'co',
    'uk',
    'de',
    'info',
    'biz',
    'me',
    'xyz',
    'co.uk',
    'org.uk',
    'ac.uk',
    'gov.uk',
    'co.ir',
    'ac.ir',
    'gov.ir',
    'org.ir',
    'net.ir',
    'id.ir',
    'sch.ir',
    'com.au',
    'net.au',
    'org.au',
    'co.jp',
    'co.nz',
    'com.br',
    'com.tr',
    'co.in',
    'com.cn',
    'github.io',
    'gitlab.io',
    'herokuapp.com',
    'vercel.app',
    'netlify.app',
    'pages.dev',
    'web.app',
    'firebaseapp.com',
    'appspot.com',
    'cloudfront.net',
    'azurewebsites.net',
    'blogspot.com',
  };

  static final _label = RegExp(r'^(?!-)[a-z0-9-]{1,63}(?<!-)$');

  /// Parses user input such as `https://example.com`, `example.com`, `*.example.com`,
  /// `http://192.168.1.10:8080`, `localhost:3000`. Throws [FormatException] with a
  /// Persian message when the input is not a safe, unambiguous rule.
  factory ScopeRule.parse(String input) {
    var s = input.trim();
    if (s.isEmpty) throw const FormatException('دامنه خالی است');
    if (s.runes.any((r) => r > 127)) {
      throw const FormatException('دامنه‌های غیر ASCII را به شکل punycode (xn--) وارد کنید');
    }
    String? scheme;
    final schemeMatch = RegExp(r'^([a-zA-Z][a-zA-Z0-9+.-]*)://').firstMatch(s);
    if (schemeMatch != null) {
      scheme = schemeMatch.group(1)!.toLowerCase();
      if (scheme != 'http' && scheme != 'https') throw const FormatException('فقط http و https پشتیبانی می‌شود');
      s = s.substring(schemeMatch.end);
    }
    if (s.endsWith('/')) s = s.substring(0, s.length - 1);
    if (s.contains('/') || s.contains('?') || s.contains('#')) {
      throw const FormatException('محدوده بر اساس میزبان است؛ مسیر یا پارامتر وارد نکنید');
    }
    if (s.contains('@')) throw const FormatException('اطلاعات کاربری در آدرس مجاز نیست');

    var wildcard = false;
    if (s.startsWith('*.')) {
      wildcard = true;
      s = s.substring(2);
    }
    if (s.contains('*')) throw const FormatException('ستاره فقط به شکل *.example.com در ابتدای دامنه مجاز است');

    int? port;
    final colon = s.lastIndexOf(':');
    if (colon != -1) {
      port = int.tryParse(s.substring(colon + 1));
      if (port == null || port < 1 || port > 65535) throw const FormatException('شماره پورت نامعتبر است');
      s = s.substring(0, colon);
    }
    var host = s.toLowerCase();
    if (host.endsWith('.')) host = host.substring(0, host.length - 1);
    if (host.isEmpty) throw const FormatException('نام میزبان خالی است');

    final isIp = Ipv4.isValid(host);
    if (isIp) {
      if (wildcard) throw const FormatException('برای آدرس IP نمی‌توان از ستاره استفاده کرد');
    } else if (RegExp(r'^[0-9.]+$').hasMatch(host)) {
      throw const FormatException('آدرس IP نامعتبر است');
    } else {
      final labels = host.split('.');
      if (!labels.every(_label.hasMatch)) throw const FormatException('نام دامنه نامعتبر است');
      if (labels.length < 2 && host != 'localhost') {
        throw const FormatException('دامنه باید کامل باشد (مثلاً example.com)');
      }
      if (_publicSuffixes.contains(host)) {
        throw const FormatException('افزودن یک پسوند عمومی (مثل com یا co.uk) به محدوده مجاز نیست');
      }
    }
    return ScopeRule(host: host, scheme: scheme, port: port, includeSubdomains: wildcard);
  }

  static int _defaultPort(String scheme) => scheme == 'https' ? 443 : 80;

  bool matches(Uri uri) {
    final s = uri.scheme.toLowerCase();
    if (s != 'http' && s != 'https') return false;
    if (scheme != null && scheme != s) return false;
    if (port != null) {
      final p = uri.hasPort ? uri.port : _defaultPort(s);
      if (p != port) return false;
    }
    var h = uri.host.toLowerCase();
    if (h.endsWith('.')) h = h.substring(0, h.length - 1);
    if (h.isEmpty) return false;
    if (h == host) return true;
    return includeSubdomains && h.endsWith('.$host');
  }

  /// Canonical text form (round-trips through [ScopeRule.parse]).
  String get display {
    final b = StringBuffer();
    if (scheme != null) b.write('$scheme://');
    if (includeSubdomains) b.write('*.');
    b.write(host);
    if (port != null) b.write(':$port');
    return b.toString();
  }

  @override
  bool operator ==(Object other) =>
      other is ScopeRule &&
      other.host == host &&
      other.scheme == scheme &&
      other.port == port &&
      other.includeSubdomains == includeSubdomains;

  @override
  int get hashCode => Object.hash(host, scheme, port, includeSubdomains);

  @override
  String toString() => display;
}

class ScopeDecision {
  const ScopeDecision(this.inScope, {this.rule, required this.reason});
  final bool inScope;
  final ScopeRule? rule;
  final String reason;

  String get dbValue => inScope ? 'in_scope' : 'out_of_scope';
}

/// The authorized target list of a testing session.
class Scope {
  const Scope(this.rules);
  final List<ScopeRule> rules;

  static const empty = Scope([]);

  bool get isEmpty => rules.isEmpty;

  factory Scope.fromText(String text) => Scope([
    for (final l in text.split('\n'))
      if (l.trim().isNotEmpty) ScopeRule.parse(l),
  ]);

  String toText() => rules.map((r) => r.display).join('\n');

  ScopeDecision check(Uri? uri) {
    if (uri == null) return const ScopeDecision(false, reason: 'آدرس نامعتبر');
    final s = uri.scheme.toLowerCase();
    if (s != 'http' && s != 'https') return ScopeDecision(false, reason: 'طرح $s قابل آزمون نیست');
    if (uri.userInfo.isNotEmpty) return const ScopeDecision(false, reason: 'آدرس حاوی اطلاعات کاربری است');
    if (rules.isEmpty) return const ScopeDecision(false, reason: 'هیچ دامنه مجازی تعریف نشده است');
    for (final r in rules) {
      if (r.matches(uri)) return ScopeDecision(true, rule: r, reason: 'مطابق با ${r.display}');
    }
    return ScopeDecision(false, reason: '${uri.host} در فهرست دامنه‌های مجاز نیست');
  }

  bool allows(String url) => check(Uri.tryParse(url)).inScope;
}
