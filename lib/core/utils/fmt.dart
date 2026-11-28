import 'package:shamsi_date/shamsi_date.dart';

/// Persian (fa-IR) presentation helpers: Persian digits, Jalali dates, durations, sizes.
///
/// Technical values (IPs, URLs, ports in code views, headers) are NOT converted to
/// Persian digits; wrap them with [ltr] or show them with a monospace LTR widget.
class Fmt {
  Fmt._();

  static const unavailable = 'در دسترس نیست';
  static const _fa = ['۰', '۱', '۲', '۳', '۴', '۵', '۶', '۷', '۸', '۹'];

  static String fa(Object? v) {
    final s = '$v';
    final b = StringBuffer();
    for (final c in s.codeUnits) {
      b.write(c >= 48 && c <= 57 ? _fa[c - 48] : String.fromCharCode(c));
    }
    return b.toString();
  }

  static String _pad(int n) => n.toString().padLeft(2, '0');

  /// Jalali date-time, e.g. ۱۴۰۵/۰۹/۰۷ - ۱۸:۰۵
  static String dateTime(DateTime? d, {bool seconds = false}) {
    if (d == null) return unavailable;
    final l = d.toLocal();
    final j = Jalali.fromDateTime(l);
    final t = seconds ? '${_pad(l.hour)}:${_pad(l.minute)}:${_pad(l.second)}' : '${_pad(l.hour)}:${_pad(l.minute)}';
    return fa('${j.year}/${_pad(j.month)}/${_pad(j.day)} - $t');
  }

  static String date(DateTime d) {
    final j = Jalali.fromDateTime(d.toLocal());
    return fa('${j.year}/${_pad(j.month)}/${_pad(j.day)}');
  }

  static String time(DateTime d) {
    final l = d.toLocal();
    return fa('${_pad(l.hour)}:${_pad(l.minute)}:${_pad(l.second)}');
  }

  static String ago(DateTime d, {DateTime? now}) {
    final diff = (now ?? DateTime.now()).difference(d);
    if (diff.inSeconds < 60) return 'لحظاتی پیش';
    if (diff.inMinutes < 60) return '${fa(diff.inMinutes)} دقیقه پیش';
    if (diff.inHours < 24) return '${fa(diff.inHours)} ساعت پیش';
    return '${fa(diff.inDays)} روز پیش';
  }

  /// Human duration such as "۲ ساعت و ۵ دقیقه".
  static String duration(Duration d) {
    if (d.inSeconds < 60) return '${fa(d.inSeconds)} ثانیه';
    if (d.inMinutes < 60) return '${fa(d.inMinutes)} دقیقه';
    if (d.inHours < 24) {
      final m = d.inMinutes % 60;
      return m == 0 ? '${fa(d.inHours)} ساعت' : '${fa(d.inHours)} ساعت و ${fa(m)} دقیقه';
    }
    return '${fa(d.inDays)} روز و ${fa(d.inHours % 24)} ساعت';
  }

  static String ms(int? v) => v == null ? unavailable : ltr('${fa(v)} ms');

  static String bytes(int? n) {
    if (n == null) return unavailable;
    if (n < 1024) return ltr('${fa(n)} B');
    if (n < 1024 * 1024) return ltr('${fa((n / 1024).toStringAsFixed(1))} KB');
    return ltr('${fa((n / 1024 / 1024).toStringAsFixed(2))} MB');
  }

  /// Wraps text in a left-to-right isolate (LRI…PDI).
  static String ltr(String s) => '\u2066$s\u2069';

  static String orUnavailable(String? s) => (s == null || s.trim().isEmpty) ? unavailable : s;
}
