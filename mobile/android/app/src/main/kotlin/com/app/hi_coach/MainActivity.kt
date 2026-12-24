package com.app.hi_coach

import android.app.KeyguardManager
import android.app.NotificationManager
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.view.WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS
import android.view.WindowManager
import android.webkit.CookieManager
import android.webkit.WebStorage
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// A FlutterFragmentActivity, as Airwallex's card screen needs
// (airwallex_payment_flutter's guide, "Installation", Android).
class MainActivity : FlutterFragmentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        overLockScreen(intent)
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        overLockScreen(intent)
        super.onNewIntent(intent)
    }

    // From Android 15 the bar with the phone's own Back, Home and Recents
    // buttons takes the window's colour (Paper, NormalTheme) and keeps the
    // buttons white unless told otherwise. Said here and not in the theme,
    // because Flutter resets the window's flags as the app comes back.
    override fun onPostResume() {
        super.onPostResume()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.VANILLA_ICE_CREAM) {
            window.insetsController?.setSystemBarsAppearance(
                APPEARANCE_LIGHT_NAVIGATION_BARS,
                APPEARANCE_LIGHT_NAVIGATION_BARS,
            )
        }
    }

    // Leaving the screen (it went off, or another app came up) ends it, so
    // the next wake shows the phone's own lock screen.
    override fun onStop() {
        super.onStop()
        overLockScreen(null)
    }

    // The coach's alarm (firebase_push_phone.dart) opens the app over the lock
    // screen and turns the screen on, as the phone's own alarm does. Only the
    // app's own notices open it with SELECT_NOTIFICATION
    // (flutter_local_notifications), and the app shows only alarms itself.
    // Set here rather than in the manifest, where it would put the app over
    // the lock screen whenever it was in front as the phone locked.
    private fun overLockScreen(intent: Intent?) {
        val alarm = intent?.action == "SELECT_NOTIFICATION"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(alarm)
            setTurnScreenOn(alarm)
        } else {
            @Suppress("DEPRECATION")
            val flags = WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            if (alarm) window.addFlags(flags) else window.clearFlags(flags)
        }
    }

    // The alarm's questions to the phone (firebase_push_phone.dart,
    // lock_screen.dart):
    //   canUseFullScreenIntent  whether the alarm can show full-screen: always
    //                           below Android 14; from 14 only once the coach
    //                           allows it (flutter_local_notifications 22 can
    //                           open that setting but not read it)
    //   isKeyguardLocked        whether the phone is locked: with the app on
    //                           the screen, only when the alarm opened it
    //   unlock                  asks the phone to unlock; true once it is,
    //                           false when the coach cancels
    // And one from sharing.dart:
    //   forgetWebPages          signs the web view that shows hicoach.app's
    //                           pages out, once a login has left the phone
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.app.hiCoach/alarm")
            .setMethodCallHandler { call, result ->
                val keyguard = getSystemService(KeyguardManager::class.java)
                when (call.method) {
                    "canUseFullScreenIntent" -> result.success(
                        Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE ||
                            getSystemService(NotificationManager::class.java).canUseFullScreenIntent()
                    )
                    "isKeyguardLocked" -> result.success(keyguard.isKeyguardLocked)
                    "unlock" -> when {
                        !keyguard.isKeyguardLocked -> result.success(true)
                        Build.VERSION.SDK_INT >= Build.VERSION_CODES.O ->
                            keyguard.requestDismissKeyguard(this, object : KeyguardManager.KeyguardDismissCallback() {
                                override fun onDismissSucceeded() = result.success(true)
                                override fun onDismissCancelled() = result.success(false)
                                override fun onDismissError() = result.success(false)
                            })
                        // Android 7 can't be asked: the coach unlocks the usual way.
                        else -> result.success(false)
                    }
                    "forgetWebPages" -> {
                        WebStorage.getInstance().deleteAllData()
                        CookieManager.getInstance().removeAllCookies {
                            CookieManager.getInstance().flush()
                            result.success(null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
