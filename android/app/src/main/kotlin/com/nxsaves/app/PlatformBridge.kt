package com.nxsaves.app

import android.Manifest
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.lang.ref.WeakReference
import java.util.concurrent.Executors

/**
 * Android-only platform features (channel "nxsaves/platform"): saving into the shared
 * Movies/Music collections, opening/sharing/deleting saved media, runtime permissions, the
 * foreground download service, links shared into the app from other apps, and Instagram sign-in.
 */
class PlatformBridge(private val context: Context, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler {

    private val channel = MethodChannel(messenger, "nxsaves/platform")
    private val main = Handler(Looper.getMainLooper())
    private val io = Executors.newSingleThreadExecutor()
    private var activityRef: WeakReference<Activity>? = null
    private val pendingPermissions = mutableMapOf<Int, MethodChannel.Result>()
    private var nextRequestCode = 4100

    private var pendingShare: String? = null
    private var dartReady = false
    private var pendingInstagram: MethodChannel.Result? = null

    companion object {
        private const val INSTAGRAM_REQUEST = 4099
    }

    init {
        channel.setMethodCallHandler(this)
    }

    fun attachActivity(activity: Activity) {
        activityRef = WeakReference(activity)
    }

    fun detachActivity(activity: Activity) {
        if (activityRef?.get() === activity) activityRef = null
    }

    /** Extracts shared text (a link) from ACTION_SEND intents and forwards it to Dart. */
    fun handleIntent(intent: Intent?) {
        if (intent?.action != Intent.ACTION_SEND) return
        val text = intent.getStringExtra(Intent.EXTRA_TEXT) ?: intent.getStringExtra(Intent.EXTRA_SUBJECT) ?: return
        // Consume the intent so a configuration change does not re-deliver it.
        intent.action = null
        if (dartReady) {
            channel.invokeMethod("onShared", text)
        } else {
            pendingShare = text
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "takePendingShare" -> {
                dartReady = true
                result.success(pendingShare)
                pendingShare = null
            }
            "saveToPublic" -> ioTask(result) {
                MediaSaver.save(
                    context,
                    File(call.argument<String>("path")!!),
                    call.argument<String>("kind")!!,
                    call.argument<String>("name")!!,
                )
            }
            "open" -> result.success(launch(MediaSaver.viewIntent(context, call.argument("uri"), call.argument("path"), call.argument<String>("mime")!!)))
            "share" -> result.success(launch(MediaSaver.shareIntent(context, call.argument("uri"), call.argument("path"), call.argument<String>("mime")!!)))
            "delete" -> ioTask(result) { MediaSaver.delete(context, call.argument("uri"), call.argument("path")) }
            "exists" -> ioTask(result) {
                val items = call.argument<List<Map<String, String?>>>("items") ?: emptyList()
                items.map { MediaSaver.exists(context, it["uri"], it["path"]) }
            }
            "sdkInt" -> result.success(Build.VERSION.SDK_INT)
            "hasNotificationPermission" -> result.success(hasNotificationPermission())
            "requestNotificationPermission" -> {
                if (hasNotificationPermission()) result.success(true)
                else requestPermission(Manifest.permission.POST_NOTIFICATIONS, result)
            }
            "requestLegacyStoragePermission" -> {
                if (Build.VERSION.SDK_INT >= 29 || granted(Manifest.permission.WRITE_EXTERNAL_STORAGE)) result.success(true)
                else requestPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE, result)
            }
            "setServiceState" -> {
                DownloadService.setState(
                    context,
                    call.argument<Int>("active") ?: 0,
                    call.argument<String>("title") ?: "",
                    call.argument<String>("text") ?: "",
                    call.argument<Int>("progress") ?: -1,
                )
                result.success(null)
            }
            "moveToBackground" -> {
                val moved = activityRef?.get()?.moveTaskToBack(true) ?: false
                result.success(moved)
            }
            "instagramSignIn" -> {
                val activity = activityRef?.get()
                if (activity == null || pendingInstagram != null) {
                    result.success(null)
                    return
                }
                pendingInstagram = result
                activity.startActivityForResult(Intent(activity, InstagramLoginActivity::class.java), INSTAGRAM_REQUEST)
            }
            "instagramSignOut" -> result.success(InstagramLoginActivity.signOut(context))
            else -> result.notImplemented()
        }
    }

    /** Result of [InstagramLoginActivity]: the cookies.txt path once signed in, or null. */
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != INSTAGRAM_REQUEST) return
        val result = pendingInstagram ?: return
        pendingInstagram = null
        result.success(if (resultCode == Activity.RESULT_OK) data?.getStringExtra(InstagramLoginActivity.EXTRA_PATH) else null)
    }

    fun onPermissionResult(requestCode: Int, grantResults: IntArray) {
        val result = pendingPermissions.remove(requestCode) ?: return
        result.success(grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED)
    }

    private fun hasNotificationPermission(): Boolean =
        Build.VERSION.SDK_INT < 33 || granted(Manifest.permission.POST_NOTIFICATIONS)

    private fun granted(permission: String) =
        ContextCompat.checkSelfPermission(context, permission) == PackageManager.PERMISSION_GRANTED

    private fun requestPermission(permission: String, result: MethodChannel.Result) {
        val activity = activityRef?.get()
        if (activity == null) {
            result.success(false)
            return
        }
        val code = nextRequestCode++
        pendingPermissions[code] = result
        ActivityCompat.requestPermissions(activity, arrayOf(permission), code)
    }

    private fun launch(intent: Intent?): Boolean {
        if (intent == null) return false
        val activity = activityRef?.get()
        return try {
            if (activity != null) activity.startActivity(intent)
            else context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            true
        } catch (e: ActivityNotFoundException) {
            false
        }
    }

    private fun ioTask(result: MethodChannel.Result, block: () -> Any?) {
        io.execute {
            try {
                val value = block()
                main.post { result.success(value) }
            } catch (e: Throwable) {
                main.post { result.error("PLATFORM_ERROR", e.message ?: e.toString(), null) }
            }
        }
    }
}
