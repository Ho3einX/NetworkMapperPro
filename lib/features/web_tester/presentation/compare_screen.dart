import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/fmt.dart';
import '../../../core/widgets/common.dart';
import '../domain/http_models.dart';
import '../domain/response_compare.dart';
import '../domain/text_diff.dart';

/// Side-by-side summary + unified line diff of two responses.
class CompareScreen extends StatefulWidget {
  const CompareScreen({super.key, required this.a, required this.b, this.titleA = 'A', this.titleB = 'B'});
  final WebResponseRecord a;
  final WebResponseRecord b;
  final String titleA;
  final String titleB;

  @override
  State<CompareScreen> createState() => _CompareScreenState();
}

class _CompareScreenState extends State<CompareScreen> {
  bool _ignoreVolatile = true;
  bool _onlyChanges = true;

  @override
  Widget build(BuildContext context) {
    final c = ResponseComparison.compare(widget.a, widget.b, ignoreVolatile: _ignoreVolatile);
    final lines = _onlyChanges ? _withContext(c.bodyDiff) : c.bodyDiff;
    return Scaffold(
      appBar: AppBar(title: const Text('مقایسه پاسخ‌ها')),
      body: ListView(
        padding: const EdgeInsets.all(Gap.md),
        children: [
          if (c.identical)
            const Banner2(
              color: AppColors.success,
              icon: Icons.check_circle,
              text: 'دو پاسخ (با تنظیمات فعلی) یکسان هستند.',
            ),
          SectionCard(
            title: 'خلاصه',
            child: Table(
              columnWidths: const {0: FlexColumnWidth(1.2), 1: FlexColumnWidth(), 2: FlexColumnWidth()},
              children: [
                TableRow(
                  children: [
                    const Text(''),
                    Text(widget.titleA, style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(widget.titleB, style: const TextStyle(fontWeight: FontWeight.w700)),
                  ],
                ),
                _row('وضعیت', '${widget.a.statusCode ?? '—'}', '${widget.b.statusCode ?? '—'}', c.statusDiffers),
                _row(
                  'حجم',
                  Fmt.bytes(widget.a.size ?? widget.a.body?.length),
                  Fmt.bytes(widget.b.size ?? widget.b.body?.length),
                  (widget.a.size ?? 0) != (widget.b.size ?? 0),
                ),
                _row('زمان', Fmt.ms(widget.a.durationMs), Fmt.ms(widget.b.durationMs), false),
              ],
            ),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('نادیده گرفتن هدرهای متغیر (Date، Age، …)'),
            value: _ignoreVolatile,
            onChanged: (v) => setState(() => _ignoreVolatile = v),
          ),
          SectionCard(
            title: 'تفاوت هدرها (${Fmt.fa(c.headerDiffs.length)})',
            child: c.headerDiffs.isEmpty
                ? const Text('بدون تفاوت')
                : Directionality(
                    textDirection: TextDirection.ltr,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final h in c.headerDiffs)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 3),
                            child: Text(
                              switch (h.change) {
                                HeaderChange.added => '+ ${h.name}: ${h.after}',
                                HeaderChange.removed => '- ${h.name}: ${h.before}',
                                HeaderChange.changed => '~ ${h.name}: ${h.before}  →  ${h.after}',
                              },
                              style: AppTheme.mono.copyWith(
                                color: switch (h.change) {
                                  HeaderChange.added => AppColors.success,
                                  HeaderChange.removed => AppColors.danger,
                                  HeaderChange.changed => AppColors.warning,
                                },
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  'تفاوت بدنه: +${Fmt.fa(c.addedLines)} / −${Fmt.fa(c.removedLines)} خط',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              const Text('فقط تغییرات'),
              Switch(value: _onlyChanges, onChanged: (v) => setState(() => _onlyChanges = v)),
            ],
          ),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.muted.withValues(alpha: 0.25)),
            ),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final l in lines.take(3000))
                    Container(
                      color: switch (l?.op) {
                        DiffOp.added => AppColors.success.withValues(alpha: 0.15),
                        DiffOp.removed => AppColors.danger.withValues(alpha: 0.15),
                        _ => null,
                      },
                      child: Text(l == null ? '…' : l.toString(), style: AppTheme.mono.copyWith(fontSize: 11.5)),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  TableRow _row(String label, String a, String b, bool differs) => TableRow(
    children: [
      Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text(label)),
      Text(
        a,
        textDirection: TextDirection.ltr,
        style: TextStyle(color: differs ? AppColors.warning : null),
      ),
      Text(
        b,
        textDirection: TextDirection.ltr,
        style: TextStyle(color: differs ? AppColors.warning : null),
      ),
    ],
  );

  /// Keeps changed lines plus 2 lines of context; null marks an elided gap.
  static List<DiffLine?> _withContext(List<DiffLine> d) {
    final keep = List.filled(d.length, false);
    for (var i = 0; i < d.length; i++) {
      if (d[i].op != DiffOp.equal) {
        for (var j = i - 2; j <= i + 2; j++) {
          if (j >= 0 && j < d.length) keep[j] = true;
        }
      }
    }
    final out = <DiffLine?>[];
    var gap = false;
    for (var i = 0; i < d.length; i++) {
      if (keep[i]) {
        out.add(d[i]);
        gap = false;
      } else if (!gap) {
        out.add(null);
        gap = true;
      }
    }
    return out;
  }
}
