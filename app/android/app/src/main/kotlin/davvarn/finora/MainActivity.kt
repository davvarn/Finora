package davvarn.finora

import android.app.PictureInPictureParams
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.drawable.Icon
import android.os.Build
import android.os.Bundle
import android.util.Rational
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val LAUNCHER_CHANNEL = "davvarn.finora/app_launcher"
    private val SHORTCUTS_CHANNEL = "davvarn.finora/shortcuts"

    private var pendingShortcut: String? = null
    private var shortcutsChannel: MethodChannel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        captureShortcutFromIntent(intent, notifyFlutter = false)
        registerDynamicShortcuts()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        captureShortcutFromIntent(intent, notifyFlutter = true)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        ensureMainActivityEnabled()

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, LAUNCHER_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == "setLauncherName") {
                    result.success(true)
                } else {
                    result.notImplemented()
                }
            }

        val scChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SHORTCUTS_CHANNEL)
        shortcutsChannel = scChannel
        scChannel.setMethodCallHandler { call, result ->
            if (call.method == "consumeInitialShortcut") {
                val target = pendingShortcut
                pendingShortcut = null
                result.success(target)
            } else {
                result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "davvarn.finora/player_utils")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setBrightness" -> {
                        val b = (call.argument<Double>("brightness") ?: -1.0).toFloat()
                        val lp = window.attributes
                        lp.screenBrightness = if (b < 0f) {
                            WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
                        } else {
                            b.coerceIn(0.02f, 1.0f)
                        }
                        window.attributes = lp
                        result.success(true)
                    }
                    "enterPip" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            try {
                                val params = PictureInPictureParams.Builder()
                                    .setAspectRatio(Rational(16, 9))
                                    .build()
                                result.success(enterPictureInPictureMode(params))
                            } catch (_: Exception) {
                                result.success(false)
                            }
                        } else {
                            result.success(false)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun captureShortcutFromIntent(intent: Intent?, notifyFlutter: Boolean) {
        if (intent == null) return
        val target = intent.getStringExtra("shortcut_target") ?: when (intent.action) {
            "davvarn.finora.SHORTCUT_SEARCH" -> "search"
            "davvarn.finora.SHORTCUT_SHOWS" -> "shows"
            "davvarn.finora.SHORTCUT_MOVIES" -> "movies"
            "davvarn.finora.SHORTCUT_DOWNLOADS" -> "downloads"
            else -> null
        }
        if (!target.isNullOrEmpty()) {
            if (notifyFlutter && shortcutsChannel != null) {
                shortcutsChannel?.invokeMethod("onShortcut", target)
            } else {
                pendingShortcut = target
            }
        }
    }

    private fun registerDynamicShortcuts() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N_MR1) return
        try {
            val sm = getSystemService(ShortcutManager::class.java) ?: return
            val specs = listOf(
                Triple("dyn_search", "search", Pair(R.string.shortcut_search_short, R.drawable.ic_shortcut_search)),
                Triple("dyn_shows", "shows", Pair(R.string.shortcut_shows_short, R.drawable.ic_shortcut_shows)),
                Triple("dyn_movies", "movies", Pair(R.string.shortcut_movies_short, R.drawable.ic_shortcut_movies)),
                Triple("dyn_downloads", "downloads", Pair(R.string.shortcut_downloads_short, R.drawable.ic_shortcut_downloads))
            )
            val list = specs.mapIndexed { idx, (id, target, ui) ->
                val launchIntent = Intent(this, MainActivity::class.java).apply {
                    action = "davvarn.finora.SHORTCUT_${target.uppercase()}"
                    putExtra("shortcut_target", target)
                    flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
                }
                ShortcutInfo.Builder(this, id)
                    .setShortLabel(getString(ui.first))
                    .setLongLabel(getString(ui.first))
                    .setIcon(Icon.createWithResource(this, ui.second))
                    .setIntent(launchIntent)
                    .setRank(idx)
                    .build()
            }
            sm.dynamicShortcuts = list
        } catch (_: Exception) {
        }
    }

    private fun ensureMainActivityEnabled() {
        try {
            val pm = packageManager
            val mainComponent = ComponentName(packageName, "$packageName.MainActivity")
            if (pm.getComponentEnabledSetting(mainComponent) == PackageManager.COMPONENT_ENABLED_STATE_DISABLED) {
                pm.setComponentEnabledSetting(
                    mainComponent,
                    PackageManager.COMPONENT_ENABLED_STATE_DEFAULT,
                    PackageManager.DONT_KILL_APP
                )
            }
        } catch (_: Exception) {
        }
    }
}
