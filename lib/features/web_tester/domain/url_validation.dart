import 'scope.dart';

class UrlValidation {
  const UrlValidation.ok(Uri this.uri) : error = null;
  const UrlValidation.fail(String this.error) : uri = null;
  final Uri? uri;
  final String? error;
  bool get ok => error == null;
}

/// Strict URL checks applied before anything is sent by the Repeater or released
/// by the Interceptor.
UrlValidation validateRequestUrl(String input, {Scope? scope}) {
  final s = input.trim();
  if (s.isEmpty) return const UrlValidation.fail('آدرس خالی است');
  if (s.length > 8192) return const UrlValidation.fail('آدرس بیش از حد طولانی است');
  if (RegExp(r'[\s\x00-\x1f\x7f]').hasMatch(s)) {
    return const UrlValidation.fail('آدرس شامل فاصله یا کاراکتر کنترلی است');
  }
  final uri = Uri.tryParse(s);
  if (uri == null) return const UrlValidation.fail('آدرس قابل تجزیه نیست');
  if (uri.scheme != 'http' && uri.scheme != 'https') {
    return const UrlValidation.fail('فقط آدرس‌های http و https مجاز است');
  }
  if (uri.host.isEmpty) return const UrlValidation.fail('نام میزبان مشخص نیست');
  if (uri.userInfo.isNotEmpty) return const UrlValidation.fail('قرار دادن نام کاربری/رمز در آدرس مجاز نیست');
  if (uri.hasPort && (uri.port < 1 || uri.port > 65535)) return const UrlValidation.fail('شماره پورت نامعتبر است');
  if (scope != null) {
    final d = scope.check(uri);
    if (!d.inScope) return UrlValidation.fail('خارج از محدوده مجاز: ${d.reason}');
  }
  return UrlValidation.ok(uri);
}
