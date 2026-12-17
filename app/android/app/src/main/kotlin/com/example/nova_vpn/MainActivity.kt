package com.example.nova_vpn

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.BitmapDrawable
import android.graphics.drawable.Drawable
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

class MainActivity : FlutterActivity() {
    companion object {
        private const val INSTALLED_APPS_CHANNEL = "nova_vpn/installed_apps"
        private const val TUNNEL_CHANNEL = "nova_vpn/tunnel"
        private const val VPN_PREFS_NAME = "nova_vpn_prefs"
        private const val KEY_ALLOWED_APPS = "allowed_vpn_packages"

        fun loadAllowedApps(context: Context): List<String> {
            val prefs = context.getSharedPreferences(VPN_PREFS_NAME, Context.MODE_PRIVATE)
            return prefs.getStringSet(KEY_ALLOWED_APPS, emptySet())?.toList() ?: emptyList()
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, INSTALLED_APPS_CHANNEL)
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

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, TUNNEL_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setAllowedApps" -> {
                        try {
                            @Suppress("UNCHECKED_CAST")
                            val rawPackages = call.argument<List<String>>("packages") ?: emptyList()
                            saveAllowedApps(rawPackages)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("SAVE_APPS_ERROR", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun saveAllowedApps(packages: List<String>) {
        val cleanSet = packages
            .map { it.trim() }
            .filter { it.isNotEmpty() && it != applicationContext.packageName }
            .toSet()

        val prefs = applicationContext.getSharedPreferences(VPN_PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit().putStringSet(KEY_ALLOWED_APPS, cleanSet).apply()
    }

    private fun fetchUserInstalledApps(): List<Map<String, Any?>> {
        val pm = packageManager
        val mainIntent = Intent(Intent.ACTION_MAIN, null).apply {
            addCategory(Intent.CATEGORY_LAUNCHER)
        }

        val resolveInfos = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            pm.queryIntentActivities(mainIntent, PackageManager.ResolveInfoFlags.of(0L))
        } else {
            @Suppress("DEPRECATION")
            pm.queryIntentActivities(mainIntent, 0)
        }

        val seenPackages = HashSet<String>()
        val resultList = ArrayList<Map<String, Any?>>()

        for (info in resolveInfos) {
            val pkgName = info.activityInfo?.packageName ?: continue
            if (pkgName == applicationContext.packageName) continue
            if (!seenPackages.add(pkgName)) continue

            val appName = info.loadLabel(pm)?.toString()?.trim().orEmpty().ifEmpty { pkgName }
            val iconBytes = drawableToPngBytes(info.loadIcon(pm))

            resultList.add(
                mapOf(
                    "name" to appName,
                    "packageName" to pkgName,
                    "iconBytes" to iconBytes
                )
            )
        }

        resultList.sortBy { (it["name"] as? String)?.lowercase() ?: "" }
        return resultList
    }

    private fun drawableToPngBytes(drawable: Drawable?): ByteArray? {
        if (drawable == null) return null
        val bitmap: Bitmap = if (drawable is BitmapDrawable && drawable.bitmap != null) {
            drawable.bitmap
        } else {
            val width = if (drawable.intrinsicWidth > 0) drawable.intrinsicWidth else 96
            val height = if (drawable.intrinsicHeight > 0) drawable.intrinsicHeight else 96
            val bmp = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bmp)
            drawable.setBounds(0, 0, canvas.width, canvas.height)
            drawable.draw(canvas)
            bmp
        }
        val stream = ByteArrayOutputStream()
        bitmap.compress(Bitmap.CompressFormat.PNG, 85, stream)
        return stream.toByteArray()
    }
}
