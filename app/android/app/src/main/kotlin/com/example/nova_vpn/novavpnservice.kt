package com.example.nova_vpn

import android.content.Context
import android.content.Intent
import android.net.VpnService
import android.os.ParcelFileDescriptor

class NovaVpnService : VpnService() {
    companion object {
        const val ACTION_STOP = "com.example.nova_vpn.STOP_VPN"
        private const val PREFS_NAME = "nova_vpn_prefs"
        private const val ALLOWED_PACKAGES_KEY = "allowed_vpn_packages"
    }

    private var vpnInterface: ParcelFileDescriptor? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopVpn()
            return START_NOT_STICKY
        }

        startVpn()
        return START_STICKY
    }

    private fun startVpn() {
        closeInterface()

        val builder = Builder()
            .setSession("NOVA VPN")
            .addAddress("10.0.0.2", 24)
            .addDnsServer("1.1.1.1")
            .addRoute("0.0.0.0", 0)

        val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val allowedPackages = prefs.getStringSet(ALLOWED_PACKAGES_KEY, emptySet()) ?: emptySet()

        if (allowedPackages.isNotEmpty()) {
            for (pkg in allowedPackages) {
                try {
                    builder.addAllowedApplication(pkg)
                } catch (_: Exception) {
                    // برنامه ممکن است حذف شده باشد یا در دسترس نباشد
                }
            }
        }

        vpnInterface = builder.establish()
    }

    private fun closeInterface() {
        try {
            vpnInterface?.close()
        } catch (_: Exception) {
        } finally {
            vpnInterface = null
        }
    }

    private fun stopVpn() {
        closeInterface()
        stopSelf()
    }

    override fun onDestroy() {
        stopVpn()
        super.onDestroy()
    }
}
