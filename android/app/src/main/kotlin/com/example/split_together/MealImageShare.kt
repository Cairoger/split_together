package com.example.split_together

import android.app.Activity
import android.content.ClipData
import android.content.Intent
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

class MealImageProvider : FileProvider()

internal class MealImageShare(private val activity: Activity) {
    private val worker = Executors.newSingleThreadExecutor()
    private val directory get() = File(activity.cacheDir, "meal-images")

    // 保留接收端讀取所需的短暫時間。只清理這個功能產生的圖片。
    fun cleanExpired() {
        worker.execute {
            val cutoff = System.currentTimeMillis() - TimeUnit.HOURS.toMillis(24)
            directory.listFiles()?.forEach { file ->
                if (file.name.startsWith("meal-") && file.extension == "png" &&
                    file.lastModified() < cutoff
                ) {
                    file.delete()
                }
            }
        }
    }

    fun share(bytes: ByteArray?, result: MethodChannel.Result) {
        if (bytes == null || bytes.isEmpty()) {
            result.error("empty-image", "沒有可分享的分帳圖片", null)
            return
        }
        cleanExpired()
        worker.execute {
            var image: File? = null
            try {
                directory.mkdirs()
                val file = File.createTempFile("meal-", ".png", directory)
                image = file
                file.writeBytes(bytes)
                val uri = FileProvider.getUriForFile(activity, "${activity.packageName}.meal-images", file)
                val send = Intent(Intent.ACTION_SEND).apply {
                    type = "image/png"
                    putExtra(Intent.EXTRA_STREAM, uri)
                    clipData = ClipData.newUri(activity.contentResolver, "聚餐分帳", uri)
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
                activity.runOnUiThread {
                    if (activity.isFinishing || activity.isDestroyed) return@runOnUiThread
                    try {
                        activity.startActivity(Intent.createChooser(send, null))
                        result.success(null)
                    } catch (_: RuntimeException) {
                        file.delete()
                        result.error("share-unavailable", "無法開啟系統分享選單", null)
                    }
                }
            } catch (_: Exception) {
                image?.delete()
                activity.runOnUiThread {
                    if (!activity.isDestroyed) {
                        result.error("image-unavailable", "無法建立分帳圖片", null)
                    }
                }
            }
        }
    }

    fun close() = worker.shutdown()
}
