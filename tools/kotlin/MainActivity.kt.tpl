package __PKG__

import android.app.UiModeManager
import android.content.Intent
import android.content.res.Configuration
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

object PlayerData {
    var json: String? = null
    var result: String? = null
}

class MainActivity : FlutterActivity() {
    private var pendingPlay: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val msg = flutterEngine.dartExecutor.binaryMessenger

        MethodChannel(msg, "aybk/device").setMethodCallHandler { call, result ->
            if (call.method == "isTv") {
                val ui = getSystemService(UI_MODE_SERVICE) as UiModeManager
                val tv = ui.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION ||
                    packageManager.hasSystemFeature("android.software.leanback")
                result.success(tv)
            } else {
                result.notImplemented()
            }
        }

        MethodChannel(msg, "aybk/player").setMethodCallHandler { call, result ->
            if (call.method != "play") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            try {
                PlayerData.json = call.arguments as String
                PlayerData.result = null
                pendingPlay = result
                startActivityForResult(Intent(this, PlayerActivity::class.java), 4711)
            } catch (e: Exception) {
                pendingPlay = null
                result.error("play", e.toString(), null)
            }
        }

        MethodChannel(msg, "aybk/install").setMethodCallHandler { call, result ->
            if (call.method != "install") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            try {
                if (Build.VERSION.SDK_INT >= 26 && !packageManager.canRequestPackageInstalls()) {
                    val i = Intent(
                        Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                        Uri.parse("package:" + packageName)
                    )
                    i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    startActivity(i)
                    result.success("permission")
                    return@setMethodCallHandler
                }
                val f = File(call.arguments as String)
                val uri = FileProvider.getUriForFile(this, packageName + ".aybk_files", f)
                val i = Intent(Intent.ACTION_VIEW)
                i.setDataAndType(uri, "application/vnd.android.package-archive")
                i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                startActivity(i)
                result.success("ok")
            } catch (e: Exception) {
                result.error("install", e.toString(), null)
            }
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == 4711) {
            pendingPlay?.success(PlayerData.result ?: "")
            pendingPlay = null
        }
    }
}
