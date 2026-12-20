package app.squared.squared

import android.Manifest
import android.app.Activity
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import com.google.firebase.FirebaseApp
import com.google.firebase.FirebaseOptions
import com.google.firebase.messaging.FirebaseMessaging
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry

/**
 * Android push notifications through Firebase Cloud Messaging. Same channel
 * and methods as the iPhone's PushPlugin in ios/Runner/AppDelegate.swift,
 * so lib/src/push/push_service.dart works the same on both.
 *
 *   requestPermission -> Bool   asks once (Android 13+); registers if allowed
 *   status            -> String authorized / denied / notDetermined /
 *                               unavailable (no Firebase config in this build)
 *   register          -> nil    sends the token again if allowed
 *   setBadge(Int)     -> nil    0 clears our notifications from the shade
 *   takeTap           -> Map?   the notification that opened the app, once
 * Calls into Dart: onToken(String), onMessage(Map), onTap(Map).
 */
class PushPlugin :
    FlutterPlugin,
    MethodChannel.MethodCallHandler,
    ActivityAware,
    PluginRegistry.RequestPermissionsResultListener,
    PluginRegistry.NewIntentListener {

    private var channel: MethodChannel? = null
    private var context: Context? = null
    private var activity: Activity? = null
    private var binding: ActivityPluginBinding? = null
    private var pendingTap: Map<String, String>? = null
    private var pendingPermission: MethodChannel.Result? = null
    private var dartReady = false

    companion object {
        private const val TAG = "SquareUpPush"
        private const val CHANNEL_ID = "activity"
        private const val PERMISSION_REQUEST = 4207
        private const val PREFS = "squareup_push"
        private val main = Handler(Looper.getMainLooper())

        /** The plugin of the running app, if any. */
        @Volatile private var current: PushPlugin? = null

        /** Firebase from the build's config, plus the notification channel. */
        fun setUp(app: Context) {
            createChannel(app)
            if (FirebaseApp.getApps(app).isNotEmpty()) return
            try {
                val meta = app.packageManager
                    .getApplicationInfo(app.packageName, PackageManager.GET_META_DATA)
                    .metaData ?: return
                fun get(key: String) = meta.get("squareup.$key")?.toString().orEmpty()
                val appId = get("firebase_app_id")
                val apiKey = get("firebase_api_key")
                val projectId = get("firebase_project_id")
                val senderId = get("firebase_sender_id").removePrefix("id:")
                if (appId.isEmpty() || apiKey.isEmpty() || projectId.isEmpty() ||
                    senderId.isEmpty()
                ) {
                    return
                }
                FirebaseApp.initializeApp(
                    app,
                    FirebaseOptions.Builder()
                        .setApplicationId(appId)
                        .setApiKey(apiKey)
                        .setProjectId(projectId)
                        .setGcmSenderId(senderId)
                        .build(),
                )
            } catch (e: Exception) {
                Log.w(TAG, "Firebase not set up: $e")
            }
        }

        private fun firebaseReady(context: Context) =
            FirebaseApp.getApps(context).isNotEmpty()

        private fun createChannel(context: Context) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
            val manager = context.getSystemService(NotificationManager::class.java)
            manager.createNotificationChannel(
                NotificationChannel(
                    CHANNEL_ID,
                    "Group activity",
                    NotificationManager.IMPORTANCE_HIGH,
                ).apply {
                    description = "Expenses, payments and settle-ups in your groups"
                },
            )
        }

        fun onNewToken(token: String) {
            main.post { current?.channel?.invokeMethod("onToken", token) }
        }

        fun onMessage(data: Map<String, String>) {
            main.post { current?.channel?.invokeMethod("onMessage", data) }
        }

        /** Shows a push that arrived while the app was open. */
        fun show(context: Context, title: String?, body: String?, data: Map<String, String>) {
            if (!NotificationManagerCompat.from(context).areNotificationsEnabled()) return
            val open = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
                for ((k, v) in data) putExtra(k, v)
            }
            val tag = data["group_id"] ?: data["kind"] ?: "squareup"
            val pending = PendingIntent.getActivity(
                context,
                tag.hashCode(),
                open,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            val notification = NotificationCompat.Builder(context, CHANNEL_ID)
                .setSmallIcon(R.drawable.ic_notification)
                .setColor(ContextCompat.getColor(context, R.color.notification_green))
                .setContentTitle(title)
                .setContentText(body)
                .setStyle(NotificationCompat.BigTextStyle().bigText(body))
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setAutoCancel(true)
                .setContentIntent(pending)
                .build()
            try {
                NotificationManagerCompat.from(context).notify(tag, 0, notification)
            } catch (e: SecurityException) {
                // Permission was taken away in the meantime.
            }
        }

        /** Our keys (group_id, kind) from a notification's tap intent. */
        private fun tapData(intent: Intent?): Map<String, String>? {
            val extras = intent?.extras ?: return null
            val kind = extras.getString("kind") ?: return null
            val out = mutableMapOf("kind" to kind)
            extras.getString("group_id")?.let { out["group_id"] = it }
            return out
        }
    }

    // ------------------------------------------------------------ plugin

    override fun onAttachedToEngine(b: FlutterPlugin.FlutterPluginBinding) {
        context = b.applicationContext
        channel = MethodChannel(b.binaryMessenger, "squareup/push").also {
            it.setMethodCallHandler(this)
        }
        current = this
    }

    override fun onDetachedFromEngine(b: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        if (current === this) current = null
    }

    override fun onAttachedToActivity(b: ActivityPluginBinding) {
        activity = b.activity
        binding = b
        b.addRequestPermissionsResultListener(this)
        b.addOnNewIntentListener(this)
        takeTapFrom(b.activity.intent)
    }

    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    override fun onReattachedToActivityForConfigChanges(b: ActivityPluginBinding) {
        onAttachedToActivity(b)
    }

    override fun onDetachedFromActivity() {
        binding?.removeRequestPermissionsResultListener(this)
        binding?.removeOnNewIntentListener(this)
        binding = null
        activity = null
    }

    override fun onNewIntent(intent: Intent): Boolean {
        takeTapFrom(intent)
        return false
    }

    private fun takeTapFrom(intent: Intent?) {
        val tap = tapData(intent) ?: return
        // Handle each tap once, even if the activity is recreated.
        intent?.removeExtra("kind")
        if (dartReady) channel?.invokeMethod("onTap", tap) else pendingTap = tap
    }

    // ------------------------------------------------------------ methods

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val ctx = context ?: return result.error("no_context", null, null)
        when (call.method) {
            "status" -> result.success(status(ctx))
            "requestPermission" -> requestPermission(ctx, result)
            "register" -> {
                register(ctx)
                result.success(null)
            }
            "setBadge" -> {
                if ((call.arguments as? Int ?: 0) == 0) {
                    NotificationManagerCompat.from(ctx).cancelAll()
                }
                result.success(null)
            }
            "takeTap" -> {
                dartReady = true
                result.success(pendingTap)
                pendingTap = null
            }
            else -> result.notImplemented()
        }
    }

    private fun status(ctx: Context): String {
        if (!firebaseReady(ctx)) return "unavailable"
        if (Build.VERSION.SDK_INT < 33) {
            return if (NotificationManagerCompat.from(ctx).areNotificationsEnabled()) {
                "authorized"
            } else {
                "denied"
            }
        }
        if (ContextCompat.checkSelfPermission(ctx, Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            return "authorized"
        }
        val asked = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getBoolean("asked", false)
        return if (asked) "denied" else "notDetermined"
    }

    private fun requestPermission(ctx: Context, result: MethodChannel.Result) {
        val act = activity
        if (Build.VERSION.SDK_INT < 33 || act == null || pendingPermission != null) {
            register(ctx)
            result.success(NotificationManagerCompat.from(ctx).areNotificationsEnabled())
            return
        }
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit().putBoolean("asked", true).apply()
        pendingPermission = result
        ActivityCompat.requestPermissions(
            act,
            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
            PERMISSION_REQUEST,
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ): Boolean {
        if (requestCode != PERMISSION_REQUEST) return false
        val granted = grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
        context?.let { if (granted) register(it) }
        pendingPermission?.success(granted)
        pendingPermission = null
        return true
    }

    /** Hands this phone's push token to the app, if pushes are allowed. */
    private fun register(ctx: Context) {
        if (!firebaseReady(ctx)) return
        if (!NotificationManagerCompat.from(ctx).areNotificationsEnabled()) return
        FirebaseMessaging.getInstance().token
            .addOnSuccessListener { token -> channel?.invokeMethod("onToken", token) }
            .addOnFailureListener { e -> Log.w(TAG, "No push token: $e") }
    }
}
