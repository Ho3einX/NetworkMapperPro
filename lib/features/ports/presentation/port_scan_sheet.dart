import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/net/port_services.dart';
import '../../../core/net/tcp_probe.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/fmt.dart';
import '../../../core/widgets/common.dart';
import '../../devices/domain/device.dart';
import '../data/port_scanner.dart';
import '../domain/port_models.dart';

/// Bottom sheet that runs a TCP connect assessment against ONE device the user
/// confirms they are authorized to test.
class PortScanSheet extends ConsumerStatefulWidget {
  const PortScanSheet({super.key, required this.device});
  final Device device;

  static Future<bool?> show(BuildContext context, Device d) => showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => PortScanSheet(device: d),
  );

  @override
  ConsumerState<PortScanSheet> createState() => _PortScanSheetState();
}

enum _Mode { common, custom }

class _PortScanSheetState extends ConsumerState<PortScanSheet> {
  _Mode _mode = _Mode.common;
  final _custom = TextEditingController(text: '1-1024');
  double _timeoutMs = 1200;
  bool _authorized = false;
  bool _running = false;
  bool _cancel = false;
  int _done = 0, _total = 0;
  final _results = <PortResult>[];

  @override
  void dispose() {
    _custom.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    List<int> ports;
    try {
      ports = _mode == _Mode.common ? PortServices.common : PortServices.parse(_custom.text);
    } catch (e) {
      showSnack(context, 'فهرست پورت نامعتبر است (حداکثر ${Fmt.fa(PortServices.maxPortsPerRun)} پورت)', error: true);
      return;
    }
    if (ports.isEmpty) return;
    setState(() {
      _running = true;
      _cancel = false;
      _results.clear();
      _done = 0;
      _total = ports.length;
    });
    final res = await PortScanner().scan(
      deviceId: widget.device.id!,
      ip: widget.device.ip,
      ports: ports,
      timeout: Duration(milliseconds: _timeoutMs.round()),
      concurrency: 32,
      isCancelled: () => _cancel,
      onResult: (done, total, r) {
        if (mounted) setState(() => _done = done);
      },
    );
    await ref.read(portRepositoryProvider).saveRun(res);
    ref.read(networkDataVersionProvider.notifier).bump();
    if (mounted) {
      setState(() {
        _running = false;
        _results
          ..clear()
          ..addAll(res);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final open = _results.where((r) => r.state == PortState.open).toList();
    final counts = {for (final s in PortState.values) s: _results.where((r) => r.state == s).length};
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      builder: (context, sc) => ListView(
        controller: sc,
        padding: const EdgeInsets.all(Gap.md),
        children: [
          Text('ارزیابی پورت‌های TCP', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 4),
          MonoText('${widget.device.displayName}  ${widget.device.ip}', selectable: false, maxLines: 1),
          const SizedBox(height: Gap.md),
          const Banner2(
            color: AppColors.cyan,
            text:
                'فقط اتصال TCP برقرار و بلافاصله بسته می‌شود؛ هیچ داده یا اکسپلویتی ارسال نمی‌شود. '
                'پورت باز به معنای آسیب‌پذیری نیست و «بدون پاسخ» با «بسته» یکی نیست.',
          ),
          const SizedBox(height: Gap.md),
          SegmentedButton<_Mode>(
            segments: const [
              ButtonSegment(value: _Mode.common, label: Text('پورت‌های رایج')),
              ButtonSegment(value: _Mode.custom, label: Text('سفارشی / بازه')),
            ],
            selected: {_mode},
            onSelectionChanged: _running ? null : (s) => setState(() => _mode = s.first),
          ),
          if (_mode == _Mode.custom) ...[
            const SizedBox(height: 8),
            TextField(
              controller: _custom,
              enabled: !_running,
              textDirection: TextDirection.ltr,
              style: AppTheme.mono,
              decoration: InputDecoration(
                labelText: 'پورت‌ها (حداکثر ${Fmt.fa(PortServices.maxPortsPerRun)})',
                hintText: '22, 80, 443, 8000-8100',
              ),
            ),
          ],
          const SizedBox(height: 8),
          Text('مهلت هر اتصال: ${Fmt.ms(_timeoutMs.round())}'),
          Slider(
            value: _timeoutMs,
            min: 300,
            max: 5000,
            divisions: 47,
            onChanged: _running ? null : (v) => setState(() => _timeoutMs = v),
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _authorized,
            onChanged: _running ? null : (v) => setState(() => _authorized = v ?? false),
            title: const Text('مالک این دستگاه هستم یا مجوز ارزیابی آن را دارم'),
          ),
          const SizedBox(height: 8),
          if (_running) ...[
            LinearProgressIndicator(value: _total == 0 ? null : _done / _total),
            const SizedBox(height: 6),
            Text('${Fmt.fa(_done)} از ${Fmt.fa(_total)}'),
            TextButton(onPressed: () => setState(() => _cancel = true), child: const Text('توقف')),
          ] else
            FilledButton.icon(
              onPressed: _authorized ? _run : null,
              icon: const Icon(Icons.policy),
              label: const Text('شروع ارزیابی'),
            ),
          if (_results.isNotEmpty) ...[
            const SizedBox(height: Gap.md),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [for (final s in PortState.values) Pill('${s.label}: ${Fmt.fa(counts[s])}', color: s.color)],
            ),
            const SizedBox(height: 8),
            if (open.isEmpty) const Text('هیچ پورت بازی در میان پورت‌های بررسی‌شده یافت نشد.'),
            for (final r in open) PortResultTile(result: r),
            if (counts[PortState.timeout]! > 0)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '${Fmt.fa(counts[PortState.timeout])} پورت پاسخی نداد (احتمالاً فایروال یا فیلتر)؛ این پورت‌ها «بسته» محسوب نمی‌شوند.',
                  style: const TextStyle(color: AppColors.warning, fontSize: 12.5),
                ),
              ),
            const SizedBox(height: 8),
            OutlinedButton(onPressed: () => Navigator.pop(context, true), child: const Text('بستن')),
          ],
        ],
      ),
    );
  }
}

class PortResultTile extends StatelessWidget {
  const PortResultTile({super.key, required this.result});
  final PortResult result;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Pill('${result.port}/tcp', color: result.state.color, mono: true),
      title: Text(result.service ?? 'سرویس ناشناخته (نام از جدول محلی)'),
      subtitle: Text(result.state.label),
      trailing: Text(Fmt.ms(result.responseMs)),
    );
  }
}
