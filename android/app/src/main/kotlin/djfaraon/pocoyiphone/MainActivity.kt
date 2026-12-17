package djfaraon.pocoyiphone

import android.app.role.RoleManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.AdaptiveIconDrawable
import android.graphics.drawable.BitmapDrawable
import android.graphics.drawable.Drawable
import android.os.BatteryManager
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "pocoyiphone/home")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getApps" -> result.success(getApps())
                    "launchApp" -> {
                        val pkg = call.argument<String>("package") ?: ""
                        val cls = call.argument<String>("class") ?: ""
                        result.success(launchApp(pkg, cls))
                    }
                    "getBattery" -> result.success(getBattery())
                    "isDefaultHome" -> result.success(isDefaultHome())
                    "requestDefaultHome" -> {
                        requestDefaultHome()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun getApps(): List<Map<String, Any>> {
        val pm = packageManager
        val intent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        val resolved = pm.queryIntentActivities(intent, 0)
        val seen = HashSet<String>()
        val apps = ArrayList<Map<String, Any>>()
        for (info in resolved) {
            val pkg = info.activityInfo.packageName
            if (pkg == packageName) continue
            if (!seen.add(pkg)) continue
            val label = info.loadLabel(pm).toString()
            val icon = drawableToPng(info.loadIcon(pm), 168)
            apps.add(
                mapOf(
                    "label" to label,
                    "package" to pkg,
                    "class" to info.activityInfo.name,
                    "icon" to icon
                )
            )
        }
        apps.sortBy { (it["label"] as String).lowercase() }
        return apps
    }

    private fun drawableToPng(drawable: Drawable, size: Int): ByteArray {
        val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            drawable is AdaptiveIconDrawable
        ) {
            // Icono adaptativo: las capas miden 108dp y solo el
            // centro de 72dp es visible. Se dibuja ampliado para
            // que ese centro llene el icono, como en iOS; si no,
            // el icono se ve chiquito dentro de un cuadro.
            val inset = (size * 0.25).toInt()
            drawable.setBounds(-inset, -inset, size + inset, size + inset)
            drawable.draw(canvas)
        } else if (drawable is BitmapDrawable && drawable.bitmap != null) {
            // Recorte centrado cuadrado, sin deformar el icono.
            val src = drawable.bitmap
            val side = minOf(src.width, src.height)
            val cropped = Bitmap.createBitmap(
                src, (src.width - side) / 2, (src.height - side) / 2, side, side
            )
            val scaled = Bitmap.createScaledBitmap(cropped, size, size, true)
            canvas.drawBitmap(scaled, 0f, 0f, null)
        } else {
            drawable.setBounds(0, 0, size, size)
            drawable.draw(canvas)
        }
        val out = ByteArrayOutputStream()
        bitmap.compress(Bitmap.CompressFormat.PNG, 100, out)
        return out.toByteArray()
    }

    private fun launchApp(pkg: String, cls: String): Boolean {
        return try {
            val intent = Intent(Intent.ACTION_MAIN).apply {
                addCategory(Intent.CATEGORY_LAUNCHER)
                component = ComponentName(pkg, cls)
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED
            }
            startActivity(intent)
            true
        } catch (e: Exception) {
            try {
                val fallback = packageManager.getLaunchIntentForPackage(pkg)
                if (fallback != null) {
                    fallback.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    startActivity(fallback)
                    true
                } else false
            } catch (e2: Exception) {
                false
            }
        }
    }

    private fun getBattery(): Map<String, Any> {
        val intent = registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        val level = intent?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
        val scale = intent?.getIntExtra(BatteryManager.EXTRA_SCALE, 100) ?: 100
        val status = intent?.getIntExtra(BatteryManager.EXTRA_STATUS, -1) ?: -1
        val pct = if (level >= 0 && scale > 0) level * 100 / scale else -1
        val charging = status == BatteryManager.BATTERY_STATUS_CHARGING ||
            status == BatteryManager.BATTERY_STATUS_FULL
        return mapOf("level" to pct, "charging" to charging)
    }

    private fun isDefaultHome(): Boolean {
        val intent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME)
        val resolved = packageManager.resolveActivity(intent, 0)
        return resolved?.activityInfo?.packageName == packageName
    }

    private fun requestDefaultHome() {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val roleManager = getSystemService(Context.ROLE_SERVICE) as RoleManager
                if (roleManager.isRoleAvailable(RoleManager.ROLE_HOME) &&
                    !roleManager.isRoleHeld(RoleManager.ROLE_HOME)
                ) {
                    startActivityForResult(
                        roleManager.createRequestRoleIntent(RoleManager.ROLE_HOME), 41
                    )
                    return
                }
            }
            startActivity(Intent(Settings.ACTION_HOME_SETTINGS))
        } catch (e: Exception) {
            try {
                startActivity(Intent(Settings.ACTION_SETTINGS))
            } catch (e2: Exception) {
                // Sin ajustes disponibles: no tronar el launcher.
            }
        }
    }
}
