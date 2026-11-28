package com.ho3einx.network_mapper_pro

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.net.Inet4Address

/**
 * Reads the active network's LinkProperties (read-only, ACCESS_NETWORK_STATE).
 *
 * This is the only reliable non-root way to get the DHCP-provided DNS servers and the
 * real IPv4 prefix length on Android; network_info_plus only exposes Wi-Fi fields.
 * Nothing here changes any network state.
 */
class LinkInfo(private val context: Context) : MethodChannel.MethodCallHandler {
    companion object {
        const val CHANNEL = "network_mapper_pro/link_info"
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getLinkInfo" -> {
                try {
                    result.success(readLinkInfo())
                } catch (e: Exception) {
                    result.error("LINK_INFO_FAILED", e.message, null)
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun readLinkInfo(): Map<String, Any?> {
        val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val network = cm.activeNetwork ?: return mapOf("connected" to false)
        val lp = cm.getLinkProperties(network) ?: return mapOf("connected" to false)
        val caps = cm.getNetworkCapabilities(network)
        val transport = when {
            caps == null -> "unknown"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "wifi"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> "ethernet"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "cellular"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN) -> "vpn"
            else -> "other"
        }
        val ipv4 = lp.linkAddresses.firstOrNull { it.address is Inet4Address }
        val gateway = lp.routes.firstOrNull { it.isDefaultRoute && it.gateway is Inet4Address }
            ?.gateway?.hostAddress
        return mapOf(
            "connected" to true,
            "transport" to transport,
            "interfaceName" to lp.interfaceName,
            "ipv4" to ipv4?.address?.hostAddress,
            "prefixLength" to ipv4?.prefixLength,
            "gateway" to gateway,
            "dnsServers" to lp.dnsServers.mapNotNull { it.hostAddress },
            "privateDnsActive" to (if (android.os.Build.VERSION.SDK_INT >= 28) lp.isPrivateDnsActive else null),
            "domains" to lp.domains,
        )
    }
}
