package ru.okiok.okiok_mobile

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val PUSH_CHANNEL = "ru.okiok.mobile/push"
        private const val SHARE_CHANNEL = "ru.okiok.mobile/share"
        private const val REQUEST_POST_NOTIFICATIONS = 1001
    }

    private var pendingLink: String? = null
    private var pendingType: String? = null
    private var pushChannel: MethodChannel? = null
    private var shareChannel: MethodChannel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        createNotificationChannels()
        requestNotificationPermission()
        // Повторное создание Activity (поворот, смена темы) не должно заново
        // открывать раздел из старого push-intent.
        if (savedInstanceState == null) captureInitialIntent(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        pushChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PUSH_CHANNEL)
        pushChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "getInitialLink" -> {
                    // Обычный запуск (launcher intent) приходит без ссылки:
                    // возвращаем null, а не пустой payload.
                    val link = pendingLink
                    val type = pendingType ?: ""
                    pendingLink = null
                    pendingType = null
                    if (link.isNullOrBlank()) {
                        result.success(null)
                    } else {
                        result.success(mapOf("link" to link, "type" to type))
                    }
                }
                "getPushProjectId" -> {
                    val meta = packageManager.getApplicationInfo(packageName, PackageManager.GET_META_DATA).metaData
                    result.success(meta?.getString("ru.rustore.sdk.pushclient.project_id") ?: "")
                }
                else -> result.notImplemented()
            }
        }
        // Системное меню «Поделиться» для объявлений и шопсов.
        shareChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SHARE_CHANNEL)
        shareChannel?.setMethodCallHandler { call, result ->
            if (call.method == "shareText") {
                val text = call.argument<String>("text") ?: ""
                if (text.isBlank()) {
                    result.success(false)
                    return@setMethodCallHandler
                }
                try {
                    val send = Intent(Intent.ACTION_SEND).apply {
                        type = "text/plain"
                        putExtra(Intent.EXTRA_TEXT, text)
                        val subject = call.argument<String>("subject")
                        if (!subject.isNullOrBlank()) putExtra(Intent.EXTRA_SUBJECT, subject)
                    }
                    val chooserTitle = call.argument<String>("title")?.takeIf { it.isNotBlank() } ?: "Поделиться"
                    startActivity(Intent.createChooser(send, chooserTitle))
                    result.success(true)
                } catch (e: Exception) {
                    result.success(false)
                }
            } else {
                result.notImplemented()
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handlePushIntent(intent)
    }

    /**
     * Холодный старт из ссылки (App Link / push): сохраняем payload до того, как
     * Flutter зарегистрирует обработчик канала. Раньше при уже созданном канале
     * вызов onPushClick терялся, и переход по ссылке не срабатывал.
     */
    private fun captureInitialIntent(intent: Intent?) {
        if (intent == null) return
        val link = extractLink(intent) ?: return
        pendingLink = link
        pendingType = intent.getStringExtra("type") ?: ""
    }

    /** Передаёт deep link в уже запущенное приложение (onNewIntent). */
    private fun handlePushIntent(intent: Intent?) {
        if (intent == null) return
        val link = extractLink(intent) ?: return
        val type = intent.getStringExtra("type") ?: ""
        val payload = mapOf("link" to link, "type" to type)
        val channel = pushChannel
        if (channel != null) {
            channel.invokeMethod("onPushClick", payload)
        } else {
            pendingLink = link
            pendingType = type
        }
    }

    private fun extractLink(intent: Intent?): String? {
        if (intent == null) return null
        val direct = intent.getStringExtra("link")
        if (!direct.isNullOrBlank()) return direct
        val data = intent.dataString
        return if (data.isNullOrBlank()) null else data
    }

    /**
     * Каналы, которые использует сервер OkiOk (server/rustorePush.js):
     * messages, moderation, promo.
     */
    private fun createNotificationChannels() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        val channels = listOf(
            Triple("messages", "Сообщения", "Сообщения и обращения в поддержку"),
            Triple("moderation", "Модерация", "Статусы объявлений, отзывы, жалобы"),
            Triple("promo", "Новости и акции", "Новости OkiOk и специальные предложения"),
        )
        for ((id, name, description) in channels) {
            val channel = NotificationChannel(id, name, NotificationManager.IMPORTANCE_DEFAULT)
            channel.description = description
            manager.createNotificationChannel(channel)
        }
    }

    private fun requestNotificationPermission() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQUEST_POST_NOTIFICATIONS)
        }
    }
}
