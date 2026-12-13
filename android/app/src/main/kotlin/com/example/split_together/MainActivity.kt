package com.example.split_together

import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Intent
import android.os.PersistableBundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val backupFiles by lazy { FileBackupPicker(this) }
    private val mealImages by lazy { MealImageShare(this) }
    private val officialPackages = setOf(
        "com.chinatrust.mobilebank", "tw.com.taishinbank.mobile", "tw.gov.post.mpost"
    )

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // 舊版僅用這份偏好儲存連結帳戶名稱與備份時間，與 SQLite 帳本分開。
        applicationContext.deleteSharedPreferences("drive_backup")
        mealImages.cleanExpired()
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "split_together/backup_file_picker")
            .setMethodCallHandler(backupFiles::handle)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "split_together/bank_launcher")
            .setMethodCallHandler(::handleBankAction)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "split_together/meal_share")
            .setMethodCallHandler(::handleMealShare)
    }

    private fun handleMealShare(call: MethodCall, result: MethodChannel.Result) {
        if (call.method == "shareImage") {
            mealImages.share(call.arguments as? ByteArray, result)
            return
        }
        if (call.method != "shareText") {
            result.notImplemented()
            return
        }
        val text = call.arguments as? String
        if (text.isNullOrBlank()) {
            result.error("empty-list", "沒有可分享的聚餐清單", null)
            return
        }
        val send = Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            putExtra(Intent.EXTRA_TEXT, text)
        }
        if (startIfAvailable(Intent.createChooser(send, null))) {
            result.success(null)
        } else {
            result.error("share-unavailable", "無法開啟系統分享選單", null)
        }
    }

    private fun handleBankAction(call: MethodCall, result: MethodChannel.Result) {
        val value = call.arguments as? String
        try {
            when (call.method) {
                "openApp" -> result.success(value != null && openBank(value))
                "copyAccount" -> {
                    if (value == null || !Regex("[0-9]{6,20}").matches(value)) {
                        result.error("invalid-account", "帳號格式不正確", null)
                        return
                    }
                    copySensitive("收款帳號", value)
                    result.success(null)
                }
                "copyTransferInfo" -> {
                    if (value.isNullOrBlank()) {
                        result.error("empty-transfer", "沒有可複製的轉帳資訊", null)
                        return
                    }
                    copySensitive("轉帳資訊", value)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (_: SecurityException) {
            result.error("not-allowed", "裝置未允許此操作", null)
        }
    }

    private fun copySensitive(label: String, text: String) {
        val clip = ClipData.newPlainText(label, text)
        clip.description.extras = PersistableBundle().apply {
            putBoolean("android.content.extra.IS_SENSITIVE", true)
        }
        getSystemService(ClipboardManager::class.java).setPrimaryClip(clip)
    }

    // Resolve only the requested bank, and only after an explicit open action.
    private fun openBank(id: String): Boolean {
        if (id !in officialPackages) return false
        return try {
            val launch = packageManager.getLaunchIntentForPackage(id) ?: return false
            startActivity(launch)
            true
        } catch (_: RuntimeException) {
            false
        }
    }

    private fun startIfAvailable(intent: Intent): Boolean {
        return try {
            startActivity(intent)
            true
        } catch (_: ActivityNotFoundException) {
            false
        } catch (_: SecurityException) {
            false
        }
    }

    @Deprecated("Activity result bridge for the system file picker")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (!backupFiles.onActivityResult(requestCode, resultCode, data)) {
            super.onActivityResult(requestCode, resultCode, data)
        }
    }

    override fun onDestroy() {
        mealImages.close()
        backupFiles.close()
        super.onDestroy()
    }
}
