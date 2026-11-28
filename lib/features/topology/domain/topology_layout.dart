import 'dart:math' as math;
import 'dart:ui';

import '../../devices/domain/device.dart';

enum TopologyEdgeKind {
  /// This phone's default route goes to the gateway (read from the OS routing table).
  defaultRoute,
}

class TopologyEdge {
  const TopologyEdge(this.fromId, this.toId, this.kind);
  final int fromId;
  final int toId;
  final TopologyEdgeKind kind;
}

class TopologyGraph {
  const TopologyGraph({required this.positions, required this.edges, required this.ringRadii, this.gatewayId});
  final Map<int, Offset> positions;
  final List<TopologyEdge> edges;
  final List<double> ringRadii;
  final int? gatewayId;
}

/// Deterministic auto-layout. Only relationships we can actually observe are drawn:
/// the phone → gateway default route. Every other device is *grouped* around the
/// gateway on rings (sorted by category) WITHOUT drawing physical links, because a
/// TCP sweep cannot reveal switches, access points or cabling.
TopologyGraph layoutTopology(List<Device> devices, {Offset center = Offset.zero}) {
  final positions = <int, Offset>{};
  final gateway = devices.where((d) => d.isGateway).firstOrNull;
  final self = devices.where((d) => d.isSelf).firstOrNull;
  if (gateway != null) positions[gateway.id!] = center;

  final others = devices.where((d) => d.id != gateway?.id && d.id != self?.id).toList()
    ..sort((a, b) {
      final c = a.category.index.compareTo(b.category.index);
      return c != 0 ? c : _ipKey(a.ip).compareTo(_ipKey(b.ip));
    });

  final radii = <double>[];
  var i = 0;
  var ring = 0;
  while (i < others.length) {
    final r = 190.0 + ring * 120.0;
    final capacity = (2 * math.pi * r / 95).floor();
    final count = math.min(capacity, others.length - i);
    radii.add(r);
    for (var k = 0; k < count; k++) {
      // Start at the top, go clockwise; leave the top slot of ring 0 for "this device".
      final a = -math.pi / 2 + (2 * math.pi * (k + (ring == 0 ? 0.5 : 0))) / count;
      positions[others[i + k].id!] = center + Offset(math.cos(a) * r, math.sin(a) * r);
    }
    i += count;
    ring++;
  }
  if (self != null) positions[self.id!] = center + const Offset(0, -110);
  if (radii.isEmpty) radii.add(190);

  final edges = <TopologyEdge>[
    if (gateway != null && self != null) TopologyEdge(self.id!, gateway.id!, TopologyEdgeKind.defaultRoute),
  ];
  return TopologyGraph(positions: positions, edges: edges, ringRadii: radii, gatewayId: gateway?.id);
}

int _ipKey(String ip) {
  final p = ip.split('.').map((e) => int.tryParse(e) ?? 0).toList();
  if (p.length != 4) return 0;
  return (p[0] << 24) | (p[1] << 16) | (p[2] << 8) | p[3];
}
