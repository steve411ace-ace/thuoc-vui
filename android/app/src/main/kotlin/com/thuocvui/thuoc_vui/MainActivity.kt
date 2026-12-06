package com.thuocvui.thuoc_vui

import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
  private var pendingOpenAddMedicine = false
  private var pendingOpenRefill = false
  private var pendingRefillMedId = ""
  private var reminderChannel: MethodChannel? = null

  override fun onCreate(savedInstanceState: Bundle?) {
    super.onCreate(savedInstanceState)
    captureWidgetIntent(intent)
  }

  override fun onNewIntent(intent: Intent) {
    super.onNewIntent(intent)
    setIntent(intent)
    captureWidgetIntent(intent)
    if (pendingOpenAddMedicine || pendingOpenRefill) {
      try {
        reminderChannel?.invokeMethod("onWidgetIntent", null)
      } catch (_: Exception) {
      }
    }
  }

  private fun captureWidgetIntent(intent: Intent?) {
    if (intent == null) return
    if (intent.action == ThuocVuiWidgetProvider.ACTION_OPEN_ADD_MEDICINE ||
        intent.getBooleanExtra(ThuocVuiWidgetProvider.EXTRA_OPEN_ADD_MEDICINE, false)) {
      pendingOpenAddMedicine = true
      intent.removeExtra(ThuocVuiWidgetProvider.EXTRA_OPEN_ADD_MEDICINE)
    }
    if (intent.action == ThuocVuiWidgetProvider.ACTION_OPEN_REFILL ||
        intent.getBooleanExtra(ThuocVuiWidgetProvider.EXTRA_OPEN_REFILL, false)) {
      pendingOpenRefill = true
      pendingRefillMedId = intent.getStringExtra(ThuocVuiWidgetProvider.EXTRA_REFILL_MED_ID) ?: ""
      intent.removeExtra(ThuocVuiWidgetProvider.EXTRA_OPEN_REFILL)
      intent.removeExtra(ThuocVuiWidgetProvider.EXTRA_REFILL_MED_ID)
    }
  }

  override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
    super.configureFlutterEngine(flutterEngine)
    // Kênh native cho báo lại: Dart gửi danh sách báo thức, native đặt
    // AlarmManager cho ReReminderReceiver. Receiver này kiểm tra log lúc
    // báo mới hiện, nên bấm đã uống ở app, widget hay thông báo đều
    // dừng báo lại cho lần đó.
    val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "thuoc_vui/reminders")
    reminderChannel = channel
    channel.setMethodCallHandler { call, result ->
          try {
            when (call.method) {
              "scheduleReReminders" -> {
                ReReminderReceiver.cancelAllStored(this)
                val alarms = call.argument<List<Map<String, Any>>>("alarms") ?: emptyList()
                for (alarm in alarms) {
                  val id = (alarm["id"] as? Number)?.toInt() ?: continue
                  val trigger = (alarm["triggerMillis"] as? Number)?.toLong() ?: continue
                  val title = alarm["title"] as? String ?: ""
                  val body = alarm["body"] as? String ?: ""
                  val medId = alarm["medId"] as? String ?: ""
                  val slotTime = alarm["slotTime"] as? String ?: ""
                  val interval = (alarm["intervalMinutes"] as? Number)?.toInt() ?: 10
                  val sound = alarm["sound"] as? Boolean ?: true
                  val vibration = alarm["vibration"] as? Boolean ?: true
                  ReReminderReceiver.scheduleAlarm(
                      this,
                      id,
                      ReReminderReceiver.ACTION_REMIND,
                      trigger,
                      title,
                      body,
                      medId,
                      slotTime,
                      interval,
                      false,
                      sound,
                      vibration,
                  )
                }
                result.success(null)
              }
              "cancelReReminders" -> {
                ReReminderReceiver.cancelAllStored(this)
                result.success(null)
              }
              "scheduleMidnightRefresh" -> {
                // 1.2.30: Dart gọi trong rescheduleAll để widget tự
                // reset lúc nửa đêm mà không cần mở app.
                ReReminderReceiver.scheduleMidnight(this)
                result.success(null)
              }
              "requestIgnoreBatteryOptimizations" -> {
                // Mở hộp xin miễn tối ưu pin của hệ thống. Samsung hay
                // đưa app vào danh sách ngủ, làm báo thức theo lịch bị
                // chặn dù thông báo gửi ngay vẫn hiện.
                val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                  data = Uri.parse("package:$packageName")
                }
                try {
                  startActivity(intent)
                  result.success(true)
                } catch (_: Exception) {
                  try {
                    startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                    result.success(true)
                  } catch (_: Exception) {
                    result.success(false)
                  }
                }
              }
              "consumeOpenAddMedicine" -> {
                val shouldOpen = pendingOpenAddMedicine
                pendingOpenAddMedicine = false
                result.success(shouldOpen)
              }
              "consumeOpenRefill" -> {
                if (pendingOpenRefill) {
                  val medId = pendingRefillMedId
                  pendingOpenRefill = false
                  pendingRefillMedId = ""
                  result.success(medId)
                } else {
                  result.success(null)
                }
              }
              "getAppVersion" -> {
                val pkgInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                  packageManager.getPackageInfo(packageName, PackageManager.PackageInfoFlags.of(0))
                } else {
                  @Suppress("DEPRECATION")
                  packageManager.getPackageInfo(packageName, 0)
                }
                val buildCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                  pkgInfo.longVersionCode.toString()
                } else {
                  @Suppress("DEPRECATION")
                  pkgInfo.versionCode.toString()
                }
                result.success(
                    mapOf(
                        "version" to (pkgInfo.versionName ?: ""),
                        "buildNumber" to buildCode,
                    ),
                )
              }
              else -> result.notImplemented()
            }
          } catch (_: Exception) {
            result.error("REMINDER_ERROR", WidgetLang.tr("Không đặt được báo lại", "Could not schedule reminders", WidgetLang.isEn(this)), null)
          }
        }
  }
}
