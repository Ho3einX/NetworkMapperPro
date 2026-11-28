import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/common.dart';

/// Collapsible JSON tree with key/value search and copy-on-long-press.
class JsonTreeView extends StatefulWidget {
  const JsonTreeView({super.key, required this.data});
  final Object? data;

  @override
  State<JsonTreeView> createState() => _JsonTreeViewState();
}

class _JsonTreeViewState extends State<JsonTreeView> {
  final _collapsed = <String>{};
  String _q = '';

  bool _matches(Object? v, String key) {
    if (_q.isEmpty) return true;
    final q = _q.toLowerCase();
    if (key.toLowerCase().contains(q)) return true;
    if (v is Map) return v.entries.any((e) => _matches(e.value, '${e.key}'));
    if (v is List) return v.any((e) => _matches(e, ''));
    return '$v'.toLowerCase().contains(q);
  }

  List<Widget> _build(Object? v, String path, String key, int depth) {
    if (!_matches(v, key)) return const [];
    final indent = EdgeInsets.only(left: depth * 14.0);
    final label = key.isEmpty ? '' : '$key: ';
    if (v is Map || v is List) {
      final isMap = v is Map;
      final count = isMap ? v.length : (v as List).length;
      final collapsed = _collapsed.contains(path) && _q.isEmpty;
      final out = <Widget>[
        InkWell(
          onTap: () => setState(() => collapsed ? _collapsed.remove(path) : _collapsed.add(path)),
          onLongPress: () => copyToClipboard(context, const JsonEncoder.withIndent('  ').convert(v)),
          child: Padding(
            padding: indent,
            child: Row(
              children: [
                Icon(collapsed ? Icons.chevron_right : Icons.expand_more, size: 16),
                Text(label, style: AppTheme.mono.copyWith(color: AppColors.cyan)),
                Text(isMap ? '{…} $count' : '[…] $count', style: AppTheme.mono.copyWith(color: AppColors.muted)),
              ],
            ),
          ),
        ),
      ];
      if (!collapsed) {
        if (isMap) {
          for (final e in v.entries) {
            out.addAll(_build(e.value, '$path/${e.key}', '${e.key}', depth + 1));
          }
        } else {
          final l = v as List;
          for (var i = 0; i < l.length && i < 2000; i++) {
            out.addAll(_build(l[i], '$path/$i', '[$i]', depth + 1));
          }
        }
      }
      return out;
    }
    final color = v is String ? AppColors.success : (v is num ? AppColors.warning : AppColors.purple);
    final text = v is String ? jsonEncode(v) : '$v';
    return [
      InkWell(
        onLongPress: () => copyToClipboard(context, v is String ? v : '$v'),
        child: Padding(
          padding: indent.add(const EdgeInsets.only(left: 16, top: 1, bottom: 1)),
          child: Text.rich(
            TextSpan(
              style: AppTheme.mono,
              children: [
                TextSpan(
                  text: label,
                  style: const TextStyle(color: AppColors.cyan),
                ),
                TextSpan(
                  text: text,
                  style: TextStyle(color: color),
                ),
              ],
            ),
          ),
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'جستجوی کلید یا مقدار'),
          onChanged: (v) => setState(() => _q = v.trim()),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            TextButton(onPressed: () => setState(_collapsed.clear), child: const Text('باز کردن همه')),
            TextButton(
              onPressed: () => setState(() {
                void walk(Object? v, String p) {
                  if (v is Map) {
                    _collapsed.add(p);
                    v.forEach((k, x) => walk(x, '$p/$k'));
                  } else if (v is List) {
                    _collapsed.add(p);
                    for (var i = 0; i < v.length; i++) {
                      walk(v[i], '$p/$i');
                    }
                  }
                }

                walk(widget.data, r'$');
                _collapsed.remove(r'$');
              }),
              child: const Text('بستن همه'),
            ),
          ],
        ),
        Directionality(
          textDirection: TextDirection.ltr,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: _build(widget.data, r'$', '', 0)),
        ),
        const Text('برای کپی، روی مقدار یا گره نگه دارید.', style: TextStyle(fontSize: 11, color: AppColors.muted)),
      ],
    );
  }
}
