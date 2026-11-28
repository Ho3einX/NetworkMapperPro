import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/services.dart';
import 'package:network_info_plus/network_info_plus.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../core/net/ipv4.dart';
import '../domain/network_snapshot.dart';

/// Gathers the active network's parameters from:
/// * a small Kotlin MethodChannel (ConnectivityManager.getLinkProperties): prefix length,
///   default gateway, DNS servers, transport — read-only;
/// * network_info_plus as a fallback for Wi-Fi IP/netmask/gateway and for SSID/BSSID.
class NetworkInfoService {
  NetworkInfoService({NetworkInfo? info, Connectivity? connectivity})
    : _info = info ?? NetworkInfo(),
      _connectivity = connectivity ?? Connectivity();

  static const _channel = MethodChannel('network_mapper_pro/link_info');
  final NetworkInfo _info;
  final Connectivity _connectivity;

  Stream<List<ConnectivityResult>> get changes => _connectivity.onConnectivityChanged;

  Future<NetworkSnapshot> read() async {
    Map<Object?, Object?>? link;
    try {
      link = await _channel.invokeMapMethod<Object?, Object?>('getLinkInfo');
    } on MissingPluginException {
      link = null;
    } on PlatformException {
      link = null;
    }

    final conn = await _safe(() => _connectivity.checkConnectivity()) ?? const <ConnectivityResult>[];
    final connected = (link?['connected'] as bool?) ?? (conn.isNotEmpty && !conn.contains(ConnectivityResult.none));
    var transport = link?['transport'] as String? ?? _transportFrom(conn);

    var ip = link?['ipv4'] as String?;
    var prefix = link?['prefixLength'] as int?;
    var gateway = link?['gateway'] as String?;
    final dns = ((link?['dnsServers'] as List?) ?? const []).whereType<String>().where(Ipv4.isValid).toList();

    // Fallbacks via network_info_plus (Wi-Fi only).
    if (ip == null || !Ipv4.isValid(ip)) ip = await _safe(_info.getWifiIP);
    if (prefix == null) {
      final mask = await _safe(_info.getWifiSubmask);
      if (mask != null && Ipv4.isValid(mask)) {
        try {
          prefix = Ipv4.prefixFromMask(mask);
        } catch (_) {}
      }
    }
    if (gateway == null || !Ipv4.isValid(gateway)) gateway = await _safe(_info.getWifiGatewayIP);
    if (gateway != null && !Ipv4.isValid(gateway)) gateway = null;
    if (ip != null && !Ipv4.isValid(ip)) ip = null;

    String? ssid;
    String? bssid;
    var needsPermission = false;
    if (transport == 'wifi') {
      final granted = await _safe(() => Permission.locationWhenInUse.isGranted) ?? false;
      if (granted) {
        ssid = _cleanSsid(await _safe(_info.getWifiName));
        bssid = await _safe(_info.getWifiBSSID);
        if (bssid == '02:00:00:00:00:00') bssid = null; // Android's "hidden" placeholder
      } else {
        needsPermission = true;
      }
    }
    if (transport == 'unknown' && ip != null) transport = 'wifi';

    return NetworkSnapshot(
      connected: connected,
      transport: transport,
      ssid: ssid,
      bssid: bssid,
      ip: ip,
      prefixLength: prefix,
      gateway: gateway,
      dnsServers: dns,
      interfaceName: link?['interfaceName'] as String?,
      privateDnsActive: link?['privateDnsActive'] as bool?,
      ssidNeedsPermission: needsPermission,
    );
  }

  /// Asks for location only because Android requires it to reveal the SSID.
  Future<bool> requestSsidPermission() async => (await Permission.locationWhenInUse.request()).isGranted;

  static String? _cleanSsid(String? s) {
    if (s == null) return null;
    var v = s.trim();
    if (v.length >= 2 && v.startsWith('"') && v.endsWith('"')) v = v.substring(1, v.length - 1);
    if (v.isEmpty || v == '<unknown ssid>') return null;
    return v;
  }

  static String _transportFrom(List<ConnectivityResult> r) {
    if (r.contains(ConnectivityResult.wifi)) return 'wifi';
    if (r.contains(ConnectivityResult.ethernet)) return 'ethernet';
    if (r.contains(ConnectivityResult.vpn)) return 'vpn';
    if (r.contains(ConnectivityResult.mobile)) return 'cellular';
    return 'unknown';
  }

  static Future<T?> _safe<T>(Future<T?> Function() f) async {
    try {
      return await f();
    } catch (_) {
      return null;
    }
  }
}
