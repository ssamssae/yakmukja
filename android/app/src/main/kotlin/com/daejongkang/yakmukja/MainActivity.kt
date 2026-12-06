package com.daejongkang.yakmukja

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // 「알림 켜기」: 권한 창이 다시 안 뜨면 이 앱의 알림 설정 화면을 연다.
        // NotificationService 의 같은 이름 채널과 짝이다. (T-261206-102)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, APP_SETTINGS_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openNotificationSettings" -> result.success(openNotificationSettings())
                    else -> result.notImplemented()
                }
            }
    }

    // 안드로이드 8(API 26)+ 는 앱 알림 설정 화면, 그 아래나 그 화면이 없는 기기는
    // 앱 정보 화면을 연다. 하나라도 열면 true.
    private fun openNotificationSettings(): Boolean {
        val intents = mutableListOf<Intent>()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            intents.add(
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                    .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
            )
        }
        intents.add(
            Intent(
                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.fromParts("package", packageName, null)
            )
        )
        for (intent in intents) {
            try {
                startActivity(intent)
                return true
            } catch (e: Exception) {
                // 다음 화면을 시도한다.
            }
        }
        return false
    }

    private companion object {
        const val APP_SETTINGS_CHANNEL = "yakmukja/app_settings"
    }
}
