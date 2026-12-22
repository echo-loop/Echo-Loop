package app.echoloop

import android.content.Intent
import android.os.Build
import com.google.android.gms.common.ConnectionResult
import com.google.android.gms.common.GoogleApiAvailability
import android.util.Log
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : AudioServiceActivity() {
    private var googleServicesChannel: MethodChannel? = null
    private var appUpdateChannel: MethodChannel? = null
    private var deviceInfoChannel: MethodChannel? = null
    private var speechPracticeHandler: AndroidSpeechPracticeHandler? = null
    private var audioDecodeHandler: AndroidAudioDecodeHandler? = null
    private var localAudioPicker: AndroidLocalAudioPicker? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        Log.i("GMS", "register google services availability channel")
        googleServicesChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "top.echo-loop/google_services",
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "isGooglePlayServicesAvailable" -> result.success(
                        googlePlayServicesStatus(
                            call.argument<Int>("minVersion")
                                ?: GoogleApiAvailability.GOOGLE_PLAY_SERVICES_VERSION_CODE,
                        ),
                    )
                    else -> result.notImplemented()
                }
            }
        }
        appUpdateChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "top.echo-loop/app_update",
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "getInstallerPackageName" -> result.success(installerPackageName())
                    else -> result.notImplemented()
                }
            }
        }
        deviceInfoChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "top.echo-loop/device_info",
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "getDeviceInfo" -> result.success(deviceInfo())
                    else -> result.notImplemented()
                }
            }
        }
        speechPracticeHandler = AndroidSpeechPracticeHandler(
            this, flutterEngine.dartExecutor.binaryMessenger,
        )
        audioDecodeHandler = AndroidAudioDecodeHandler(
            flutterEngine.dartExecutor.binaryMessenger,
        )
        localAudioPicker = AndroidLocalAudioPicker(
            this,
            flutterEngine.dartExecutor.binaryMessenger,
        )
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        googleServicesChannel?.setMethodCallHandler(null)
        googleServicesChannel = null
        appUpdateChannel?.setMethodCallHandler(null)
        appUpdateChannel = null
        deviceInfoChannel?.setMethodCallHandler(null)
        deviceInfoChannel = null
        speechPracticeHandler?.dispose()
        speechPracticeHandler = null
        audioDecodeHandler?.dispose()
        audioDecodeHandler = null
        localAudioPicker?.dispose()
        localAudioPicker = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        // 本地音频选择器消费掉自己的请求码，其余一律继续交给插件体系分发。
        if (localAudioPicker?.onActivityResult(requestCode, resultCode, data) == true) return
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int, permissions: Array<out String>, grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        speechPracticeHandler?.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    /**
     * 判断 Play services 是否可用且不低于 [minVersion]。
     *
     * 版本要求由 Dart 调用方按功能决定，此处不内置任何功能的门槛。
     */
    private fun googlePlayServicesStatus(minVersion: Int): Map<String, Any?> {
        val status = GoogleApiAvailability.getInstance()
            .isGooglePlayServicesAvailable(this, minVersion)
        val available = status == ConnectionResult.SUCCESS
        val installedVersion = installedGooglePlayServicesVersion()
        Log.i(
            "GMS",
            "Google Play services status=${statusName(status)}($status) " +
                "installedVersion=$installedVersion " +
                "minVersion=$minVersion available=$available",
        )
        // 状态与版本回传 Dart 写入应用日志，问题反馈附带的日志即可定位设备情况。
        return mapOf(
            "available" to available,
            "status" to statusName(status),
            "installedVersion" to installedVersion,
            "minVersion" to minVersion,
        )
    }

    /** 已安装的 Play services 版本号，未安装时返回 null。 */
    private fun installedGooglePlayServicesVersion(): Long? {
        return try {
            val info = packageManager.getPackageInfo(GoogleApiAvailability.GOOGLE_PLAY_SERVICES_PACKAGE, 0)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                info.longVersionCode
            } else {
                @Suppress("DEPRECATION")
                info.versionCode.toLong()
            }
        } catch (_: android.content.pm.PackageManager.NameNotFoundException) {
            null
        }
    }

    private fun statusName(status: Int): String {
        return when (status) {
            ConnectionResult.SUCCESS -> "SUCCESS"
            ConnectionResult.SERVICE_MISSING -> "SERVICE_MISSING"
            ConnectionResult.SERVICE_VERSION_UPDATE_REQUIRED -> "SERVICE_VERSION_UPDATE_REQUIRED"
            ConnectionResult.SERVICE_DISABLED -> "SERVICE_DISABLED"
            ConnectionResult.SERVICE_INVALID -> "SERVICE_INVALID"
            else -> "UNKNOWN"
        }
    }

    private fun installerPackageName(): String? {
        return try {
            val installer = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                packageManager.getInstallSourceInfo(packageName).installingPackageName
            } else {
                @Suppress("DEPRECATION")
                packageManager.getInstallerPackageName(packageName)
            }
            Log.i("AppUpdate", "installerPackageName=${installer ?: "(null)"}")
            installer
        } catch (e: Exception) {
            Log.w("AppUpdate", "installer source failed", e)
            null
        }
    }

    private fun deviceInfo(): Map<String, Any?> {
        return mapOf(
            "manufacturer" to Build.MANUFACTURER,
            "brand" to Build.BRAND,
            "model" to Build.MODEL,
            "device" to Build.DEVICE,
            "product" to Build.PRODUCT,
            "androidRelease" to Build.VERSION.RELEASE,
            "sdkInt" to Build.VERSION.SDK_INT,
            "supportedAbis" to Build.SUPPORTED_ABIS.toList(),
        )
    }
}
