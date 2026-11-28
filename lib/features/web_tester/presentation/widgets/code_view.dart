import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/common.dart';
import '../../domain/http_models.dart';

/// Tokenizes JSON text into coloured spans (keys, strings, numbers, literals).
/// Pure text processing: nothing is evaluated.
List<TextSpan> highlightJson(String src) {
  final spans = <TextSpan>[];
  final re = RegExp(r'("(?:\\.|[^"\\])*")(\s*:)?|(-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?)|\b(true|false|null)\b|([{}\[\],])');
  var last = 0;
  for (final m in re.allMatches(src)) {
    if (m.start > last) spans.add(TextSpan(text: src.substring(last, m.start)));
    if (m.group(1) != null) {
      final isKey = m.group(2) != null;
      spans.add(
        TextSpan(
          text: m.group(1),
          style: TextStyle(color: isKey ? AppColors.cyan : AppColors.success),
        ),
      );
      if (isKey) spans.add(TextSpan(text: m.group(2)));
    } else if (m.group(3) != null) {
      spans.add(
        TextSpan(
          text: m.group(3),
          style: const TextStyle(color: AppColors.warning),
        ),
      );
    } else if (m.group(4) != null) {
      spans.add(
        TextSpan(
          text: m.group(4),
          style: const TextStyle(color: AppColors.purple),
        ),
      );
    } else {
      spans.add(
        TextSpan(
          text: m.group(5),
          style: const TextStyle(color: AppColors.muted),
        ),
      );
    }
    last = m.end;
  }
  if (last < src.length) spans.add(TextSpan(text: src.substring(last)));
  return spans;
}

/// Scrollable, selectable, LTR monospace block. Large texts are capped for rendering.
class CodeBlock extends StatelessWidget {
  const CodeBlock(this.text, {super.key, this.json = false, this.maxChars = 200000});
  final String text;
  final bool json;
  final int maxChars;

  @override
  Widget build(BuildContext context) {
    final truncated = text.length > maxChars;
    final shown = truncated ? text.substring(0, maxChars) : text;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF0A1122) : const Color(0xFFF1F4F9),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.muted.withValues(alpha: 0.2)),
      ),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SelectableText.rich(
              TextSpan(
                style: AppTheme.mono.copyWith(color: Theme.of(context).colorScheme.onSurface),
                children: json ? highlightJson(shown) : [TextSpan(text: shown)],
              ),
            ),
            if (truncated)
              Text(
                '… (${text.length - maxChars} more characters not rendered)',
                style: const TextStyle(color: AppColors.warning, fontSize: 11),
              ),
          ],
        ),
      ),
    );
  }
}

/// Read-only header table.
class HeadersTable extends StatelessWidget {
  const HeadersTable(this.headers, {super.key, this.highlightSensitive = true});
  final List<HttpHeader> headers;
  final bool highlightSensitive;

  @override
  Widget build(BuildContext context) {
    if (headers.isEmpty) return const Text('هدری در دسترس نیست', style: TextStyle(color: AppColors.muted));
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final h in headers)
            InkWell(
              onLongPress: () => copyToClipboard(context, '${h.name}: ${h.value}'),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text.rich(
                  TextSpan(
                    style: AppTheme.mono,
                    children: [
                      TextSpan(
                        text: '${h.name}: ',
                        style: const TextStyle(color: AppColors.cyan, fontWeight: FontWeight.w700),
                      ),
                      TextSpan(
                        text: h.value,
                        style: TextStyle(color: h.value.contains('[REDACTED]') ? AppColors.warning : null),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
