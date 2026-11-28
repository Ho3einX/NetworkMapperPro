import 'package:material_ui/material_ui.dart';

import '../../../core/net/tcp_probe.dart';
import '../../../core/theme/app_theme.dart';

extension PortStateUi on PortState {
  String get label => switch (this) {
    PortState.open => 'باز',
    PortState.closed => 'بسته',
    PortState.timeout => 'بدون پاسخ / مهلت تمام شد',
    PortState.unknown => 'نامشخص',
  };

  Color get color => switch (this) {
    PortState.open => AppColors.success,
    PortState.closed => AppColors.muted,
    PortState.timeout => AppColors.warning,
    PortState.unknown => AppColors.purple,
  };
}

@immutable
class PortResult {
  const PortResult({
    this.id,
    required this.deviceId,
    required this.runAt,
    required this.port,
    required this.state,
    this.responseMs,
    this.service,
  });

  final int? id;
  final int deviceId;
  final DateTime runAt;
  final int port;
  final PortState state;
  final int? responseMs;
  final String? service;

  Map<String, Object?> toMap() => {
    'device_id': deviceId,
    'run_at': runAt.millisecondsSinceEpoch,
    'port': port,
    'protocol': 'tcp',
    'state': state.name,
    'response_ms': responseMs,
    'service': service,
  };

  factory PortResult.fromMap(Map<String, Object?> m) => PortResult(
    id: m['id'] as int?,
    deviceId: m['device_id'] as int,
    runAt: DateTime.fromMillisecondsSinceEpoch(m['run_at'] as int),
    port: m['port'] as int,
    state: PortState.parse(m['state'] as String),
    responseMs: m['response_ms'] as int?,
    service: m['service'] as String?,
  );
}

/// Ports whose state changed between two assessment runs of the same device.
class PortDiff {
  const PortDiff({required this.newlyOpen, required this.noLongerOpen});
  final List<int> newlyOpen;
  final List<int> noLongerOpen;

  static PortDiff compare(List<PortResult> older, List<PortResult> newer) {
    final o = {
      for (final r in older)
        if (r.state == PortState.open) r.port,
    };
    final n = {
      for (final r in newer)
        if (r.state == PortState.open) r.port,
    };
    // Only compare ports that were checked in both runs.
    final checkedBoth = {for (final r in older) r.port}.intersection({for (final r in newer) r.port});
    return PortDiff(
      newlyOpen: (n.difference(o).intersection(checkedBoth)).toList()..sort(),
      noLongerOpen: (o.difference(n).intersection(checkedBoth)).toList()..sort(),
    );
  }
}
