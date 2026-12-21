
package com.example.nova_vpn

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.VpnService
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val appsChannelName = "nova_vpn/installed_apps"
    private val tunnelChannelName = "nova_vpn/tunnel"
    private val prefsName = "nova_vpn_prefs"
    private val allowedPackagesKey = "allowed_vpn_packages"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, appsChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getInstalledApps" -> {
                        try {
                            val apps = fetchUserInstalledApps()
                            result.success(apps)
                        } catch (e: Exception) {
                            result.error("APPS_ERROR", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, tunnelChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setAllowedPackages" -> {
                        val packages = call.argument<List<String>>("packages") ?: emptyList()
                        val prefs = getSharedPreferences(prefsName, Context.MODE_PRIVATE)
                        prefs.edit().putStringSet(allowedPackagesKey, packages.toSet()).apply()
                        result.success(true)
                    }
                    "getAllowedPackages" -> {
                        val prefs = getSharedPreferences(prefsName, Context.MODE_PRIVATE)
                        val saved = prefs.getStringSet(allowedPackagesKey, emptySet()) ?: emptySet()
                        result.success(saved.toList())
                    }
                    "prepareVpn" -> {
                        val intent = VpnService.prepare(this)
                        if (intent != null) {
                            startActivityForResult(intent, 1001)
                            result.success(false)
                        } else {
                            result.success(true)
                        }
                    }
                    "startVpn" -> {
                        val intent = Intent(this, NovaVpnService::class.java)
                        startService(intent)
                        result.success(true)
                    }
                    "stopVpn" -> {
                        val intent = Intent(this, NovaVpnService::class.java).apply {
                            action = NovaVpnService.ACTION_STOP
                        }
                        startService(intent)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun fetchUserInstalledApps(): List<Map<String, String>> {
        val pm = packageManager
        val intent = Intent(Intent.ACTION_MAIN, null).apply {
            addCategory(Intent.CATEGORY_LAUNCHER)
        }
        val resolveInfos = pm.queryIntentActivities(intent, PackageManager.GET_META_DATA)

        val apps = ArrayList<Map<String, String>>()

        val seenPackages = HashSet<String>()

        for (info in resolveInfos) {
            val pkg = info.activityInfo?.packageName ?: continue
            if (!seenPackages.add(pkg)) continue
            val label = info.loadLabel(pm).toString()
            val entry = HashMap<String, String>()
            entry["packageName"] = pkg
            entry["appName"] = label
            apps.add(entry)
        }

        return apps.sortedBy { (it["appName"] ?: "").lowercase() }
    }
}
