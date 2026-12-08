// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.ui

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import android.util.Log
import android.view.WindowManager
import androidx.activity.compose.BackHandler
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.BiasAlignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import com.couchsubs.mobile.R
import com.couchsubs.mobile.Services
import com.couchsubs.mobile.core.ScreenDimmer
import com.couchsubs.mobile.service.LiveState
import com.couchsubs.mobile.service.LiveStatus
import kotlinx.coroutines.delay

/**
 * "Ekranı Karart" (#1584): çeviri sürerken ekran açık kalır (Android kapanan ekranda Wi-Fi'yi güç tasarrufuna alır,
 * bağlantı kopabilir) ama siyaha döner: pencere parlaklığı en aza iner (önceki pencere değeri saklanır), ekran açık tutulur,
 * sistem çubukları gizlenir, tam ekran siyah katman çizilir. Dokununca, geri tuşunda, çeviri durunca ya da uygulama arka
 * plana geçince açılır. Çeviri, TV'ye gönderim ve ses ön plan hizmetinde aynen sürer. Kural `ScreenDimmer` (iPhone, Mac,
 * Windows ile aynı).
 */
object ScreenDim {
    private const val TAG = "CouchSubs"
    private val dimmer = ScreenDimmer()

    /** Katman açık mı (Compose izler). */
    var dimmed by mutableStateOf(false)
        private set
    /** "Dokununca açılır" yazısının bu karartmadaki yeri. */
    var hint by mutableStateOf(ScreenDimmer.HINT_SPOTS[0])
        private set

    /** "Ekranı Karart" düğmesi görünür mü: çeviri sürüyor ve altyazı bu telefonun ekranında değil (yoksa altyazı da kararır). */
    fun allowed(status: LiveStatus): Boolean =
        status.running && ScreenDimmer.allowedOnPhone(Services.settings.target.showsOnPhone)

    /** "Ekranı Karart" düğmesi. */
    fun dim(activity: Activity, status: LiveStatus) {
        if (!allowed(status) || !resumed(activity)) return
        if (!dimmer.dim(current(activity), translating = status.running)) return
        apply(activity, automatic = false)
    }

    /** Görüntü geldi: "Çeviri Başlayınca Ekranı Karart" açıksa oturumda bir kez kendiliğinden kararır. */
    fun streamingStarted(activity: Activity, status: LiveStatus) {
        if (!allowed(status) || !resumed(activity)) return
        if (!dimmer.streamingStarted(Services.settings.dimScreenOnStart, current(activity))) return
        apply(activity, automatic = true)
    }

    /** Ekran açılır: pencere parlaklığı eski değerine döner, sistem çubukları geri gelir. */
    fun wake(activity: Activity, reason: ScreenDimmer.WakeReason) {
        val wake = dimmer.wake(reason) ?: return
        val window = activity.window
        window.attributes = window.attributes.apply {
            screenBrightness = wake.brightness ?: WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
        }
        // Ekranı açık tutma yalnız karartma için açıldıysa kalkar ("Ekranı açık tut" kapalıysa ya da çeviri durduysa).
        if (!(LiveState.status.value.running && Services.settings.keepScreenOn))
            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        WindowCompat.getInsetsController(window, window.decorView).show(WindowInsetsCompat.Type.systemBars())
        dimmed = false
        Log.i(TAG, wake.logLine)
        // Kalıcı günlüğe de (iPhone altyazi.log ile aynı satır).
        com.couchsubs.mobile.translation.TranslationLog.note(wake.logLine)
    }

    private fun apply(activity: Activity, automatic: Boolean) {
        dimWindow(activity)
        hint = dimmer.hintSpot
        dimmed = true
        val line = ScreenDimmer.dimmedLine(automatic)
        Log.i(TAG, line)
        com.couchsubs.mobile.translation.TranslationLog.note(line)
    }

    /** Döndürmeden sonra yeni pencere: karartma sürüyorsa yeniden uygulanır. */
    fun reapply(activity: Activity) {
        if (dimmer.isDimmed) dimWindow(activity)
    }

    private fun dimWindow(activity: Activity) {
        val window = activity.window
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        window.attributes = window.attributes.apply { screenBrightness = ScreenDimmer.DIMMED_BRIGHTNESS }
        WindowCompat.getInsetsController(window, window.decorView).apply {
            systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            hide(WindowInsetsCompat.Type.systemBars())
        }
    }

    /** Pencerenin şu anki parlaklık değeri (-1: sistemin parlaklığı). */
    private fun current(activity: Activity): Float = activity.window.attributes.screenBrightness

    private fun resumed(activity: Activity): Boolean =
        (activity as? LifecycleOwner)?.lifecycle?.currentState?.isAtLeast(Lifecycle.State.RESUMED) ?: true
}

/** Compose içinden etkinlik (tema sarmalayıcısının altındaki Activity). */
fun Context.findActivity(): Activity? = when (this) {
    is Activity -> this
    is ContextWrapper -> baseContext.findActivity()
    else -> null
}

/**
 * Tam ekran siyah katman. Çok soluk "Dokununca açılır" yazısı birkaç saniye görünüp söner; yeri her karartmada değişir
 * (OLED'de aynı yer yanmasın). Dokununca ya da geri tuşunda ekran açılır.
 */
@Composable
fun ScreenDimLayer() {
    val activity = LocalContext.current.findActivity() ?: return
    val wake = { ScreenDim.wake(activity, ScreenDimmer.WakeReason.TOUCH) }
    BackHandler { wake() }
    ScreenDimContent(ScreenDim.hint, onWake = wake)
}

/** Katmanın görünümü (ekran görüntüsü testi de bunu çizer). */
@Composable
fun ScreenDimContent(spot: ScreenDimmer.HintSpot, onWake: () -> Unit) {
    var hintVisible by remember { mutableStateOf(true) }
    LaunchedEffect(Unit) {
        delay(ScreenDimmer.HINT_MS)
        hintVisible = false
    }
    val alpha by animateFloatAsState(if (hintVisible) 1f else 0f, tween(if (reducedMotion()) 100 else 1000), label = "dimHint")
    val label = stringResource(R.string.dim_screen_hint)
    Box(
        Modifier.fillMaxSize().background(Color.Black)
            .pointerInput(Unit) { detectTapGestures { onWake() } }
            .semantics { contentDescription = label; role = Role.Button; onClick { onWake(); true } }
    ) {
        Text(label, style = Tokens.Type.caption, color = Color.White.copy(alpha = 0.22f * alpha),
            modifier = Modifier.align(BiasAlignment((spot.x * 2 - 1).toFloat(), (spot.y * 2 - 1).toFloat())))
    }
}
