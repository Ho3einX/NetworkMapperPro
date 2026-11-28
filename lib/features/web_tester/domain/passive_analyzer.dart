import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import 'http_models.dart';

enum Severity {
  informational('اطلاعاتی', AppColors.cyan),
  low('کم', AppColors.blue),
  medium('متوسط', AppColors.warning),
  high('زیاد', AppColors.danger);

  const Severity(this.label, this.color);
  final String label;
  final Color color;
  static Severity parse(String? s) =>
      Severity.values.firstWhere((e) => e.name == s, orElse: () => Severity.informational);
}

@immutable
class Finding {
  const Finding({
    this.id,
    this.requestId,
    this.sessionId,
    required this.ruleId,
    required this.severity,
    required this.title,
    required this.description,
    required this.verification,
    this.evidence,
    this.createdAt,
  });

  final int? id;
  final int? requestId;
  final int? sessionId;
  final String ruleId;
  final Severity severity;
  final String title;

  /// Why this observation was generated (and why it may not be a vulnerability).
  final String description;

  /// How to confirm manually.
  final String verification;
  final String? evidence;
  final DateTime? createdAt;

  Finding attach(int requestId, int? sessionId) => Finding(
    requestId: requestId,
    sessionId: sessionId,
    ruleId: ruleId,
    severity: severity,
    title: title,
    description: description,
    verification: verification,
    evidence: evidence,
  );

  Map<String, Object?> toMap() => {
    'request_id': requestId,
    'session_id': sessionId,
    'rule_id': ruleId,
    'severity': severity.name,
    'title': title,
    'description': description,
    'verification': verification,
    'evidence': evidence ?? '',
    'created_at': (createdAt ?? DateTime.now()).millisecondsSinceEpoch,
  };

  factory Finding.fromMap(Map<String, Object?> m) => Finding(
    id: m['id'] as int?,
    requestId: m['request_id'] as int?,
    sessionId: m['session_id'] as int?,
    ruleId: m['rule_id'] as String,
    severity: Severity.parse(m['severity'] as String?),
    title: m['title'] as String,
    description: m['description'] as String,
    verification: m['verification'] as String,
    evidence: m['evidence'] as String?,
    createdAt: DateTime.fromMillisecondsSinceEpoch(m['created_at'] as int),
  );
}

/// Passive, read-only review of ONE exchange. It never sends traffic and never claims a
/// vulnerability from a missing header alone: each finding explains the reasoning and
/// how to verify it manually.
class PassiveAnalyzer {
  const PassiveAnalyzer();

  static const _note = 'نبودِ یک هدر به‌تنهایی آسیب‌پذیری نیست؛ اهمیت آن به نوع صفحه و سایر کنترل‌ها بستگی دارد.';

  List<Finding> analyze(WebRequestRecord req, WebResponseRecord? res) {
    final out = <Finding>[];
    final uri = Uri.tryParse(req.url);
    final https = uri?.scheme == 'https';

    // ---- transport ----
    if (uri?.scheme == 'http') {
      final hasBody = (req.body ?? '').isNotEmpty;
      out.add(
        Finding(
          ruleId: 'insecure-http',
          severity: hasBody ? Severity.medium : Severity.low,
          title: 'ارسال درخواست از طریق HTTP رمزنشده',
          description:
              'این درخواست بدون TLS ارسال شده است؛ هر کسی در مسیر شبکه می‌تواند محتوای آن را ببیند یا تغییر دهد.'
              '${hasBody ? ' درخواست دارای بدنه است و ممکن است داده حساس (مثلاً فرم ورود) را حمل کند.' : ''}',
          verification:
              'بررسی کنید آیا نسخه https سایت در دسترس است و آیا سرور HTTP را به HTTPS هدایت (301/308) می‌کند.',
          evidence: req.url,
        ),
      );
    }
    if (res == null) return out;

    final err = (res.error ?? '').toLowerCase();
    if (err.contains('certificate') || err.contains('handshake') || err.contains('ssl') || err.contains('tls')) {
      out.add(
        Finding(
          ruleId: 'tls-error',
          severity: Severity.high,
          title: 'خطای اعتبارسنجی گواهی TLS',
          description:
              'اتصال به دلیل خطای TLS/گواهی برقرار نشد و برنامه آن را دور نزد. علت می‌تواند گواهی منقضی، نام نامطابق، '
              'زنجیره ناقص یا وجود پراکسی شنودکننده در شبکه باشد.',
          verification:
              'گواهی را با مرورگر دسکتاپ یا دستور openssl s_client -connect host:443 -servername host بررسی کنید.',
          evidence: res.error,
        ),
      );
    }
    if (res.statusCode == null || res.statusCode == 0) return out;

    final h = res.headers;
    final ct = (HeaderCodec.get(h, 'content-type') ?? res.contentType ?? '').toLowerCase();
    final isHtml = ct.contains('text/html');
    final body = res.body ?? '';

    // ---- security headers (HTML documents only) ----
    if (isHtml) {
      if (https && HeaderCodec.get(h, 'strict-transport-security') == null) {
        out.add(
          const Finding(
            ruleId: 'missing-hsts',
            severity: Severity.low,
            title: 'هدر Strict-Transport-Security وجود ندارد',
            description: 'بدون HSTS، مرورگر ممکن است در اولین بازدید یا با لینک http به نسخه رمزنشده هدایت شود. $_note',
            verification: 'پاسخ صفحه اصلی و زیردامنه‌ها را بررسی کنید؛ ممکن است HSTS فقط روی دامنه اصلی یا در preload list تنظیم شده باشد.',
          ),
        );
      }
      final csp = HeaderCodec.get(h, 'content-security-policy');
      if (csp == null) {
        out.add(
          const Finding(
            ruleId: 'missing-csp',
            severity: Severity.informational,
            title: 'هدر Content-Security-Policy وجود ندارد',
            description: 'CSP یک لایه دفاعی در برابر XSS و تزریق محتواست. $_note',
            verification: 'بررسی کنید آیا CSP از طریق تگ meta تعریف شده است و آیا صفحه ورودی کاربر را نمایش می‌دهد.',
          ),
        );
      }
      final xfo = HeaderCodec.get(h, 'x-frame-options');
      if (xfo == null && !(csp ?? '').contains('frame-ancestors')) {
        out.add(
          const Finding(
            ruleId: 'missing-frame-protection',
            severity: Severity.informational,
            title: 'محافظت در برابر قاب‌گذاری (clickjacking) دیده نشد',
            description:
                'نه X-Frame-Options و نه frame-ancestors در CSP تنظیم شده است. فقط برای صفحاتی که اقدام حساس دارند مهم است. $_note',
            verification: 'در یک صفحه آزمایشی محلی، صفحه را در iframe بارگذاری کنید و ببینید آیا نمایش داده می‌شود.',
          ),
        );
      }
      if (HeaderCodec.get(h, 'x-content-type-options')?.toLowerCase() != 'nosniff') {
        out.add(
          const Finding(
            ruleId: 'missing-nosniff',
            severity: Severity.informational,
            title: 'هدر X-Content-Type-Options: nosniff وجود ندارد',
            description: 'بدون nosniff، برخی مرورگرها ممکن است نوع محتوا را حدس بزنند. $_note',
            verification: 'بررسی کنید آیا فایل‌های بارگذاری‌شده توسط کاربر از همین دامنه سرو می‌شوند.',
          ),
        );
      }

      // ---- mixed content ----
      if (https) {
        final active = RegExp(
          r'''<(script|iframe|link)[^>]+(src|href)\s*=\s*["']http://''',
          caseSensitive: false,
        ).allMatches(body).length;
        final passive = RegExp(
          r'''<(img|audio|video|source)[^>]+src\s*=\s*["']http://''',
          caseSensitive: false,
        ).allMatches(body).length;
        if (active > 0 || passive > 0) {
          out.add(
            Finding(
              ruleId: 'mixed-content',
              severity: active > 0 ? Severity.medium : Severity.low,
              title: 'ارجاع به محتوای HTTP در صفحه HTTPS (محتوای مختلط)',
              description:
                  'صفحه امن به $active منبع فعال (اسکریپت/iframe/استایل) و $passive منبع غیرفعال (تصویر/رسانه) با http ارجاع می‌دهد. '
                  'مرورگرهای مدرن معمولاً محتوای فعال مختلط را مسدود می‌کنند.',
              verification: 'صفحه را در مرورگر دسکتاپ باز کنید و هشدارهای Mixed Content را در کنسول ببینید.',
              evidence: 'active=$active passive=$passive',
            ),
          );
        }
      }
    }

    // ---- cookies ----
    for (final c in HeaderCodec.getAll(h, 'set-cookie')) {
      final parts = c.split(';').map((e) => e.trim().toLowerCase()).toList();
      final name = c.split(';').first.split('=').first.trim();
      final secure = parts.contains('secure');
      final httpOnly = parts.contains('httponly');
      final sameSite = parts.firstWhere((p) => p.startsWith('samesite'), orElse: () => '');
      if (https && !secure) {
        out.add(
          Finding(
            ruleId: 'cookie-no-secure',
            severity: Severity.low,
            title: 'کوکی بدون ویژگی Secure',
            description: 'کوکی «$name» روی HTTPS تنظیم شده ولی Secure ندارد، پس ممکن است روی اتصال HTTP هم ارسال شود.',
            verification: 'بررسی کنید آیا این کوکی نشست/احراز هویت است؛ برای کوکی‌های غیرحساس اهمیت کمتری دارد.',
            evidence: name,
          ),
        );
      }
      if (!httpOnly) {
        out.add(
          Finding(
            ruleId: 'cookie-no-httponly',
            severity: Severity.informational,
            title: 'کوکی بدون ویژگی HttpOnly',
            description:
                'کوکی «$name» از جاوااسکریپت قابل خواندن است. برای کوکی‌های نشست توصیه می‌شود HttpOnly باشد؛ '
                'برخی کوکی‌ها (مثل توکن CSRF دوگانه) عمداً بدون HttpOnly هستند.',
            verification: 'نقش کوکی را بررسی کنید؛ اگر شناسه نشست است، HttpOnly را فعال کنید.',
            evidence: name,
          ),
        );
      }
      if (sameSite == 'samesite=none' && !secure) {
        out.add(
          Finding(
            ruleId: 'cookie-samesite-none-insecure',
            severity: Severity.medium,
            title: 'SameSite=None بدون Secure',
            description: 'مرورگرهای مدرن کوکی SameSite=None بدون Secure را رد می‌کنند و در غیر این صورت کوکی در درخواست‌های بین‌سایتی ارسال می‌شود.',
            verification: 'رفتار کوکی «$name» را در مرورگر بررسی کنید.',
            evidence: name,
          ),
        );
      } else if (sameSite.isEmpty) {
        out.add(
          Finding(
            ruleId: 'cookie-no-samesite',
            severity: Severity.informational,
            title: 'کوکی بدون ویژگی SameSite',
            description:
                'مرورگرهای مدرن به‌طور پیش‌فرض Lax در نظر می‌گیرند، اما تعیین صریح آن رفتار را قابل پیش‌بینی می‌کند.',
            verification: 'نیاز برنامه به ارسال این کوکی در درخواست‌های بین‌سایتی را بررسی کنید.',
            evidence: name,
          ),
        );
      }
    }

    // ---- redirects ----
    final code = res.statusCode!;
    if (code >= 300 && code < 400) {
      final loc = HeaderCodec.get(h, 'location');
      if (loc != null && uri != null) {
        final target = uri.resolve(loc);
        if (https && target.scheme == 'http') {
          out.add(
            Finding(
              ruleId: 'redirect-downgrade',
              severity: Severity.medium,
              title: 'هدایت از HTTPS به HTTP',
              description: 'سرور کاربر را از اتصال امن به آدرس رمزنشده هدایت می‌کند.',
              verification: 'زنجیره هدایت را با دستور curl -I دنبال کنید.',
              evidence: target.toString(),
            ),
          );
        } else if (target.host.isNotEmpty && target.host != uri.host) {
          final paramReflected = uri.queryParameters.values.any((v) => v.isNotEmpty && loc.contains(v));
          out.add(
            Finding(
              ruleId: 'redirect-offsite',
              severity: paramReflected ? Severity.medium : Severity.low,
              title: 'هدایت به میزبان دیگر',
              description:
                  'پاسخ به ${target.host} هدایت می‌کند.'
                  '${paramReflected ? ' مقصد شامل مقدار یکی از پارامترهای درخواست است؛ ممکن است Open Redirect باشد.' : ' اگر غیرمنتظره است بررسی شود.'}',
              verification: 'در محدوده مجاز خود، مقدار پارامتر را به یک دامنه آزمایشی که مالک آن هستید تغییر دهید و رفتار را بررسی کنید.',
              evidence: target.toString(),
            ),
          );
        }
      }
    }

    // ---- content type ----
    if (body.isNotEmpty) {
      final t = body.trimLeft();
      final looksJson = t.startsWith('{') || t.startsWith('[');
      final looksHtml = t.toLowerCase().startsWith('<!doctype html') || t.toLowerCase().startsWith('<html');
      if (ct.isEmpty) {
        out.add(
          const Finding(
            ruleId: 'missing-content-type',
            severity: Severity.low,
            title: 'پاسخ بدون Content-Type',
            description: 'بدنه دارد اما نوع محتوا اعلام نشده و مرورگر ممکن است نوع آن را حدس بزند.',
            verification: 'هدرهای پاسخ را با curl -I بررسی کنید.',
          ),
        );
      } else if (looksJson && isHtml) {
        out.add(
          const Finding(
            ruleId: 'json-as-html',
            severity: Severity.low,
            title: 'پاسخ شبیه JSON با Content-Type: text/html',
            description:
                'اگر مقادیر ورودی کاربر در این JSON بازتاب شوند، مرورگر ممکن است آن را به‌عنوان HTML تفسیر کند.',
            verification: 'بررسی کنید آیا پاسخ ورودی کاربر را بدون رمزگذاری بازتاب می‌دهد.',
          ),
        );
      } else if (looksHtml && (ct.contains('octet-stream') || ct.contains('text/plain'))) {
        out.add(
          Finding(
            ruleId: 'unusual-content-type',
            severity: Severity.informational,
            title: 'نوع محتوای غیرمعمول',
            description: 'بدنه شبیه HTML است ولی Content-Type برابر «$ct» است.',
            verification: 'نحوه نمایش این پاسخ در مرورگر را بررسی کنید.',
            evidence: ct,
          ),
        );
      }
    }
    return out;
  }
}
