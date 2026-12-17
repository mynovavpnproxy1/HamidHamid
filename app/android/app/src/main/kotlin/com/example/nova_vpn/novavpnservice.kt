package com.example.nova_vpn

import android.content.Intent
import android.content.pm.PackageManager
import android.net.VpnService
import android.os.ParcelFileDescriptor
import android.util.Log

class NovaVpnService : VpnService() {

    companion object {
        private const val TAG = "NovaVpnService"
        const val ACTION_START = "com.example.nova_vpn.START"
        const val ACTION_STOP = "com.example.nova_vpn.STOP"
    }

    private var vpnInterface: ParcelFileDescriptor? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                stopVpnTunnel()
                stopSelf()
                return START_NOT_STICKY
            }
            ACTION_START, null -> {
                startVpnTunnel()
                return START_STICKY
            }
        }
        return START_NOT_STICKY
    }

    private fun startVpnTunnel() {
        stopVpnTunnel()

        val builder = Builder()
            .setSession("NovaVPN")
            .addAddress("10.66.0.2", 32)
            .addDnsServer("1.1.1.1")
            .addRoute("0.0.0.0", 0)
            .setMtu(1400)

        val selectedPackages = MainActivity.loadAllowedApps(applicationContext)
        applyAllowedApps(
            builder = builder,
            packageNames = selectedPackages,
            ownPackageName = applicationContext.packageName
        )

        try {
            vpnInterface = builder.establish()
            if (vpnInterface == null) {
                Log.w(TAG, "builder.establish() returned null; VPN permission may be missing.")
            }
        } catch (e: Exception) {
            Log.e(TAG, "Failed to establish VPN interface", e)
        }
    }

    private fun applyAllowedApps(
        builder: Builder,
        packageNames: List<String>,
        ownPackageName: String
    ) {
        val cleanPackages = packageNames
            .map { it.trim() }
            .filter { it.isNotEmpty() && it != ownPackageName }
            .distinct()

        if (cleanPackages.isEmpty()) {
            return
        }

        for (pkg in cleanPackages) {
            try {
                builder.addAllowedApplication(pkg)
            } catch (e: PackageManager.NameNotFoundException) {
                Log.w(TAG, "App not installed, skipped: $pkg", e)
            } catch (e: UnsupportedOperationException) {
                Log.w(TAG, "addAllowedApplication not supported: $pkg", e)
            }
        }
    }

    private fun stopVpnTunnel() {
        try {
            vpnInterface?.close()
        } catch (e: Exception) {
            Log.e(TAG, "Error closing VPN interface", e)
        } finally {
            vpnInterface = null
        }
    }

    override fun onDestroy() {
        stopVpnTunnel()
        super.onDestroy()
    }
}
