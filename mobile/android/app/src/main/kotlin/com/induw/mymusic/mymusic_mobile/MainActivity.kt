package com.induw.mymusic.mymusic_mobile

import android.Manifest
import android.app.DownloadManager
import android.content.Context
import android.content.pm.PackageManager
import android.content.Intent
import android.database.Cursor
import android.media.AudioManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.PowerManager
import android.provider.Settings
import android.view.Display
import android.view.WindowManager
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import com.ryanheise.audioservice.AudioServiceActivity
import com.ryanheise.just_audio.SpatialDspEngine
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : AudioServiceActivity() {
    companion object {
        private const val CHANNEL = "com.induw.mymusic/native"
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        requestHighRefreshRate()
    }

    private fun requestHighRefreshRate() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        try {
            val activeDisplay: Display? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                display
            } else {
                @Suppress("DEPRECATION")
                windowManager.defaultDisplay
            }
            val currentMode = activeDisplay?.mode ?: return
            val bestMode = activeDisplay.supportedModes
                .filter {
                    it.physicalWidth == currentMode.physicalWidth &&
                        it.physicalHeight == currentMode.physicalHeight
                }
                .maxByOrNull { it.refreshRate }
            if (bestMode != null && bestMode.modeId != currentMode.modeId) {
                val params = window.attributes
                params.preferredDisplayModeId = bestMode.modeId
                window.attributes = params
            }
        } catch (_: Throwable) {}
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getAppVersion" -> {
                        try {
                            val pkgInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                                packageManager.getPackageInfo(
                                    packageName,
                                    android.content.pm.PackageManager.PackageInfoFlags.of(0)
                                )
                            } else {
                                @Suppress("DEPRECATION")
                                packageManager.getPackageInfo(packageName, 0)
                            }
                            val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                                pkgInfo.longVersionCode
                            } else {
                                @Suppress("DEPRECATION")
                                pkgInfo.versionCode.toLong()
                            }
                            result.success(
                                mapOf(
                                    "versionName" to (pkgInfo.versionName ?: "1.3.0"),
                                    "versionCode" to code
                                )
                            )
                        } catch (e: Exception) {
                            result.error("VERSION_ERR", e.message, null)
                        }
                    }

                    "enqueueDownload" -> {
                        try {
                            val url = call.argument<String>("url")
                                ?: return@setMethodCallHandler result.error("ARG_ERR", "Missing url", null)
                            val fileName = call.argument<String>("fileName")
                                ?: return@setMethodCallHandler result.error("ARG_ERR", "Missing fileName", null)
                            val title = call.argument<String>("title") ?: fileName
                            val description = call.argument<String>("description") ?: ""
                            val mimeType = call.argument<String>("mimeType")
                            val notifyCompleted = call.argument<Boolean>("notifyCompleted") ?: true
                            val headers = call.argument<Map<String, String>>("headers")

                            val downloadDir = getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS)
                            if (downloadDir != null && !downloadDir.exists()) {
                                downloadDir.mkdirs()
                            }
                            val destFile = File(downloadDir, fileName)
                            if (destFile.exists()) {
                                destFile.delete()
                            }

                            val request = DownloadManager.Request(Uri.parse(url)).apply {
                                setTitle(title)
                                if (description.isNotEmpty()) setDescription(description)
                                if (!mimeType.isNullOrEmpty()) setMimeType(mimeType)
                                setAllowedOverMetered(true)
                                setAllowedOverRoaming(true)
                                setNotificationVisibility(
                                    if (notifyCompleted)
                                        DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED
                                    else
                                        DownloadManager.Request.VISIBILITY_VISIBLE
                                )
                                setDestinationInExternalFilesDir(
                                    this@MainActivity,
                                    Environment.DIRECTORY_DOWNLOADS,
                                    fileName
                                )
                                headers?.forEach { (k, v) -> addRequestHeader(k, v) }
                            }

                            val dm = getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
                            val downloadId = dm.enqueue(request)
                            result.success(
                                mapOf(
                                    "downloadId" to downloadId,
                                    "destPath" to destFile.absolutePath
                                )
                            )
                        } catch (e: Exception) {
                            result.error("ENQUEUE_ERR", e.message, null)
                        }
                    }

                    "queryDownload" -> {
                        try {
                            val rawId = call.argument<Number>("downloadId")
                                ?: return@setMethodCallHandler result.error("ARG_ERR", "Missing downloadId", null)
                            val downloadId = rawId.toLong()
                            val dm = getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
                            val cursor: Cursor? = dm.query(DownloadManager.Query().setFilterById(downloadId))
                            if (cursor == null || !cursor.moveToFirst()) {
                                cursor?.close()
                                result.success(mapOf("status" to "unknown", "bytesDownloaded" to 0L, "bytesTotal" to -1L, "reason" to 0))
                                return@setMethodCallHandler
                            }
                            cursor.use { c ->
                                val statusInt = c.getInt(c.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS))
                                val downloaded = c.getLong(c.getColumnIndexOrThrow(DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR))
                                val total = c.getLong(c.getColumnIndexOrThrow(DownloadManager.COLUMN_TOTAL_SIZE_BYTES))
                                val reason = c.getInt(c.getColumnIndexOrThrow(DownloadManager.COLUMN_REASON))
                                val localUriIdx = c.getColumnIndex(DownloadManager.COLUMN_LOCAL_URI)
                                val localUri = if (localUriIdx >= 0) c.getString(localUriIdx) else null
                                val statusStr = when (statusInt) {
                                    DownloadManager.STATUS_PENDING -> "pending"
                                    DownloadManager.STATUS_RUNNING -> "running"
                                    DownloadManager.STATUS_PAUSED -> "paused"
                                    DownloadManager.STATUS_SUCCESSFUL -> "successful"
                                    DownloadManager.STATUS_FAILED -> "failed"
                                    else -> "unknown"
                                }
                                result.success(
                                    mapOf(
                                        "status" to statusStr,
                                        "bytesDownloaded" to downloaded,
                                        "bytesTotal" to total,
                                        "reason" to reason,
                                        "localUri" to localUri
                                    )
                                )
                            }
                        } catch (e: Exception) {
                            result.error("QUERY_ERR", e.message, null)
                        }
                    }

                    "cancelDownload" -> {
                        try {
                            val rawId = call.argument<Number>("downloadId")
                            if (rawId != null) {
                                val dm = getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
                                dm.remove(rawId.toLong())
                            }
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("CANCEL_ERR", e.message, null)
                        }
                    }

                    "requestNotificationPermission" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            val granted = ContextCompat.checkSelfPermission(
                                this,
                                Manifest.permission.POST_NOTIFICATIONS
                            ) == PackageManager.PERMISSION_GRANTED
                            if (!granted) {
                                ActivityCompat.requestPermissions(
                                    this,
                                    arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                                    1001
                                )
                            }
                            result.success(granted)
                        } else {
                            result.success(true)
                        }
                    }

                    "canRequestPackageInstalls" -> {
                        val granted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            packageManager.canRequestPackageInstalls()
                        } else {
                            true
                        }
                        result.success(granted)
                    }

                    "openUnknownSourcesSettings" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            val intent = Intent(
                                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                Uri.parse("package:$packageName")
                            ).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                        }
                        result.success(true)
                    }

                    "installApk" -> {
                        try {
                            val filePath = call.argument<String>("filePath")
                                ?: return@setMethodCallHandler result.error("ARG_ERR", "Missing filePath", null)
                            val file = File(filePath)
                            if (!file.exists() || file.length() == 0L) {
                                return@setMethodCallHandler result.error("FILE_ERR", "APK file missing or empty", null)
                            }
                            val apkUri = FileProvider.getUriForFile(
                                this,
                                "$packageName.fileprovider",
                                file
                            )
                            val installIntent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(apkUri, "application/vnd.android.package-archive")
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            }
                            startActivity(installIntent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("INSTALL_ERR", e.message, null)
                        }
                    }

                    "setDspConfig" -> {
                        val mode = call.argument<String>("orbitMode") ?: "off"
                        val intensity = call.argument<Double>("orbitIntensity") ?: 1.0
                        val manualAngle = call.argument<Double>("manualAngle") ?: 0.0
                        val width = call.argument<Double>("stereoWidth") ?: 1.0
                        val filter = call.argument<Double>("djFilter") ?: 0.0
                        val punch = call.argument<Boolean>("bassPunch") ?: false
                        val boost = call.argument<Double>("bassBoost") ?: 0.0
                        val reverb = call.argument<String>("reverbPreset") ?: "off"
                        val revLevel = call.argument<Double>("reverbLevel") ?: 0.25
                        SpatialDspEngine.setConfig(mode, intensity, manualAngle, width, filter, punch, boost, reverb, revLevel)
                        result.success(true)
                    }

                    "setManualDspAngle" -> {
                        val angle = call.argument<Double>("angle") ?: 0.0
                        SpatialDspEngine.setManualAngle(angle)
                        result.success(true)
                    }

                    "setDeckMixState" -> {
                        val sid = call.argument<Int>("sessionId") ?: 0
                        val bassCutDb = call.argument<Double>("bassCutDb") ?: 0.0
                        val lpfHz = call.argument<Double>("lpfHz") ?: 22050.0
                        SpatialDspEngine.setDeckMixState(sid, bassCutDb, lpfHz)
                        result.success(true)
                    }

                    "clearDeckMixState" -> {
                        val sid = call.argument<Int>("sessionId") ?: 0
                        SpatialDspEngine.clearDeckMixState(sid)
                        result.success(true)
                    }

                    "getDspAzimuth" -> {
                        result.success(SpatialDspEngine.getCurrentAzimuthRad().toDouble())
                    }

                    "setKeepScreenOn" -> {
                        val enable = call.argument<Boolean>("enable") ?: false
                        runOnUiThread {
                            if (enable) {
                                window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                            } else {
                                window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                            }
                        }
                        result.success(true)
                    }

                    "getNetworkProfile" -> {
                        result.success(readNetworkProfile())
                    }

                    "getAudioEnvironment" -> {
                        result.success(readAudioEnvironment())
                    }

                    "isBatteryOptimizationIgnored" -> {
                        result.success(isBatteryOptimizationIgnored())
                    }

                    "requestIgnoreBatteryOptimization" -> {
                        result.success(requestIgnoreBatteryOptimization())
                    }

                    "openBatterySettings" -> {
                        result.success(openBatterySettings())
                    }

                    "isScreenInteractive" -> {
                        val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
                        val interactive = if (pm == null) {
                            true
                        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.KITKAT_WATCH) {
                            pm.isInteractive
                        } else {
                            @Suppress("DEPRECATION")
                            pm.isScreenOn
                        }
                        result.success(interactive)
                    }

                    else -> result.notImplemented()
                }
            }
    }

    @Suppress("DEPRECATION")
    private fun readNetworkProfile(): Map<String, Any> {
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            ?: return mapOf(
                "isConnected" to true,
                "isMetered" to false,
                "isCellular" to false,
                "isWifi" to false,
                "downstreamKbps" to 0
            )

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val net = cm.activeNetwork
            val caps = if (net != null) cm.getNetworkCapabilities(net) else null
            val connected = caps?.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) == true
            val isWifi = caps?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true
            val isCellular = caps?.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) == true
            val isMetered = cm.isActiveNetworkMetered ||
                (caps != null && !caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED))
            val downstream = caps?.linkDownstreamBandwidthKbps ?: 0
            return mapOf(
                "isConnected" to connected,
                "isMetered" to isMetered,
                "isCellular" to isCellular,
                "isWifi" to isWifi,
                "downstreamKbps" to if (downstream > 0) downstream else 0
            )
        }

        val info = cm.activeNetworkInfo
        val connected = info?.isConnected == true
        val isWifi = info?.type == ConnectivityManager.TYPE_WIFI
        val isCellular = info?.type == ConnectivityManager.TYPE_MOBILE
        return mapOf(
            "isConnected" to connected,
            "isMetered" to cm.isActiveNetworkMetered,
            "isCellular" to isCellular,
            "isWifi" to isWifi,
            "downstreamKbps" to 0
        )
    }

    private fun readAudioEnvironment(): Map<String, Any> {
        val am = getSystemService(Context.AUDIO_SERVICE) as? AudioManager
            ?: return mapOf("isMusicActive" to false, "isInCall" to false)
        val mode = am.mode
        val inCall = mode == AudioManager.MODE_IN_CALL ||
            mode == AudioManager.MODE_IN_COMMUNICATION ||
            mode == AudioManager.MODE_RINGTONE
        return mapOf(
            "isMusicActive" to am.isMusicActive,
            "isInCall" to inCall
        )
    }

    private fun isBatteryOptimizationIgnored(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return true
        return pm.isIgnoringBatteryOptimizations(packageName)
    }

    private fun requestIgnoreBatteryOptimization(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        if (isBatteryOptimizationIgnored()) return true
        return try {
            val intent = Intent(
                Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
                Uri.parse("package:$packageName")
            ).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            true
        } catch (_: Throwable) {
            openBatterySettings()
        }
    }

    private fun openBatterySettings(): Boolean {
        val candidates = listOf(
            Intent(
                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.parse("package:$packageName")
            ),
            Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
        )
        for (intent in candidates) {
            try {
                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                startActivity(intent)
                return true
            } catch (_: Throwable) {}
        }
        return false
    }
}
