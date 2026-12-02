// SPDX-License-Identifier: AGPL-3.0-only
// Ayarlar sekmesi (Perde): hesap kartları ve beş ayar bölümü (eski Profil satırları bölümlere dağıldı; hesap yok).
package com.couchsubs.mobile.ui

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.heightIn
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.heading
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Person
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.couchsubs.mobile.BuildConfig
import com.couchsubs.mobile.R
import com.couchsubs.mobile.Services
import com.couchsubs.mobile.account.Backend
import com.couchsubs.mobile.core.LogUpload
import com.couchsubs.mobile.core.SubtitleBackgroundShape
import com.couchsubs.mobile.core.SubtitlePlacement
import com.couchsubs.mobile.core.SubtitleTextColor
import com.couchsubs.mobile.core.TvDisplayMode
import com.couchsubs.mobile.remoteplay.LoginPasscode
import com.couchsubs.mobile.service.TranslationService
import com.couchsubs.mobile.settings.AppSettings
import com.couchsubs.mobile.settings.EngineChoice
import com.couchsubs.mobile.settings.SubtitleTarget
import com.couchsubs.mobile.translation.AiModel
import com.couchsubs.mobile.translation.AiRequest
import com.couchsubs.mobile.translation.AiProvider
import com.couchsubs.mobile.translation.DeepLKey
import com.couchsubs.mobile.translation.KeyCheck
import com.couchsubs.mobile.translation.OnlineKeyState
import com.couchsubs.mobile.translation.aiProvider
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import com.couchsubs.mobile.tv.FoundTv
import com.couchsubs.mobile.tv.TvDiscovery


/**
 * Ayarlar sekmesi (Perde; iPhone SettingsScreen ile aynı yapı): en üstte hesap kartları, beş bölüm (Çeviri · Altyazı · Okuma ·
 * Cihazlar · Uygulama; Mac, Windows ve iPhone ile aynı ad, alt yazı ve sıra), altında künye. Eski Profil satırları (cihazlar,
 * altyazı hedefi, PSN, PS5) kalktı: hepsi Cihazlar ve Altyazı'da. Sekme kökünde büyük başlık; başka bir sayfadan açılınca
 * ([onBack]) geri düğmesi. [initialPage] verilirse (ana ekrandaki kısayollar, eski bağlantılar) o sayfa açılır; adı eski bölüm
 * adı da olabilir ([SettingsPageId.named]). Geri tuşu üst sayfaya, oradan bölüm listesine döner.
 */
@Composable
fun SettingsScreen(onBack: (() -> Unit)?, actions: SettingsActions, initialPage: String? = null) {
    var page by androidx.compose.runtime.saveable.rememberSaveable { mutableStateOf(SettingsPageId.named(initialPage)?.name) }
    val open = SettingsPageId.named(page)
    if (open != null) {
        val up = { page = open.parent?.name }
        androidx.activity.compose.BackHandler(onBack = up)
        SettingsPage(open, onBack = up, onOpen = { page = it.name }, actions = actions)
        return
    }
    val settings = Services.settings
    // "Ayarlar yenilendi": yeni düzenden sonraki ilk açılışta bir kez (kurulumu yeni bitirenlerde görülmüş sayılır).
    var notice by remember { mutableStateOf(!settings.settingsLayoutNoticeSeen) }
    ScreenScaffold(top = { TopBar(stringResource(R.string.settings), onBack = onBack) }) {
        if (notice) Tile(Modifier.fillMaxWidth(), style = TileStyle.ACTIVE) {
            Text(stringResource(R.string.ss_notice_title), style = Tokens.Type.headline, color = Tokens.Color.text)
            Text(stringResource(R.string.ss_notice_body), style = Tokens.Type.caption, color = Tokens.Color.secondary)
            SecondaryButton(stringResource(R.string.ss_notice_ok)) {
                settings.settingsLayoutNoticeSeen = true
                notice = false
            }
        }
        AccountCards(onPsn = actions.onPsn, onConsole = actions.onPairing)
        RowList(SettingsPageId.MAIN.map { item ->
            { SectionRow(item.icon, item.tint(), stringResource(item.title), stringResource(item.hint)) { page = item.name } }
        })
        // Künye (iPhone ile aynı): logo, uygulama adı, sürüm ve telif (Enmera adına), hesapsız ve ücretsiz.
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Tokens.Space.gap),
            modifier = Modifier.padding(top = Tokens.Space.inline)) {
            LogoMark(28.dp)
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(Tokens.Space.micro)) {
                Text("CouchSubs", style = Tokens.Type.headline, color = Tokens.Color.text)
                Text("${BuildConfig.VERSION_NAME} · " + stringResource(R.string.settings_copyright), style = Tokens.Type.small, color = Tokens.Color.secondary)
                Text(stringResource(R.string.perde_free_no_account), style = Tokens.Type.small, color = Tokens.Color.tertiary)
            }
        }
        Text(stringResource(R.string.profile_no_account), style = Tokens.Type.muted, color = Tokens.Color.secondary)
        DeveloperSignature()
    }
}

/** Ayarlar menüsündeki bölüm satırı (iPhone SettingsSectionRow): renkli simge karesi, ad ve iki kelimelik alt yazı. */
@Composable
private fun SectionRow(icon: ImageVector, tint: Color, title: String, hint: String, onClick: () -> Unit) {
    Row(Modifier.fillMaxWidth().heightIn(min = 60.dp).clickable(role = Role.Button, onClick = onClick).padding(vertical = Tokens.Space.inline),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Tokens.Space.gap)) {
        SoftIconTile(icon, tint)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(Tokens.Space.hair)) {
            Text(title, style = Tokens.Type.headline, color = Tokens.Color.text)
            Text(hint, style = Tokens.Type.caption, color = Tokens.Color.secondary)
        }
        Chevron()
    }
}

/**
 * Yapay zekâ modeli: Gemini, OpenAI, Claude ve DeepSeek (Mac ve Windows'taki Model seçimi, iPhone ile aynı). Seçenekler ortak
 * ai-models.json'dan gelir, ilki varsayılandır. Kayıt "geminiModel" / "openAIModel" / "claudeModel" adıyla tutulur;
 * Gemini'de dakikalık istek hakkı seçilen modelin sınırıdır.
 */
@Composable
internal fun AiModelChoice(settings: AppSettings, provider: AiProvider) {
    val context = LocalContext.current
    val models = remember(provider) { AiModel.load(context)[provider.id].orEmpty() }
    if (models.isEmpty()) return
    var selected by remember(provider) { mutableStateOf(AiModel.selected(models, settings.aiModel(provider))!!.id) }
    TileLabel(stringResource(R.string.settings_model))
    Segmented(models.map { modelLabel(it) }, models.indexOfFirst { it.id == selected }.coerceAtLeast(0)) { index ->
        selected = models[index].id
        settings.setAiModel(provider, selected)
    }
    Text(selected, style = Tokens.Type.caption, color = Tokens.Color.secondary)
}

/**
 * Ek talimat (#306; iPhone, Mac ve Windows ile aynı): yapay zekâ çevirmeninin talimatının sonuna eklenir, boşsa hiçbir
 * şey değişmez. Yazıldıkça kaydedilir; çeviri sürerken de sonraki istekten itibaren yeni talimat kullanılır.
 */
@Composable
internal fun AiInstructionField(settings: AppSettings) {
    var text by remember { mutableStateOf(settings.aiInstruction) }
    Field(text, { value ->
        text = value.take(AiRequest.MAX_INSTRUCTION_LENGTH)
        settings.aiInstruction = text
    }, stringResource(R.string.settings_instruction), lines = 3, placeholder = stringResource(R.string.settings_instruction_example))
    Text(stringResource(R.string.settings_instruction_note), style = Tokens.Type.caption, color = Tokens.Color.secondary)
}

/** Modelin kısa açıklaması; listedeki açıklama (label) tanınmazsa olduğu gibi gösterilir. */
@Composable
private fun modelLabel(model: AiModel): String = when (model.label) {
    "Fast and cheap (recommended)" -> stringResource(R.string.settings_model_fast)
    "Better quality, a little slower" -> stringResource(R.string.settings_model_quality)
    else -> model.label
}


/**
 * PSN'den çıkış (iPhone signOutPSN ile aynı): çeviri durur; ikinci hesabın kimliği, PS5 eşleşmesi (PS5 o hesaba bağlıdır)
 * ve giriş şifresi bu telefondan silinir. TV ve çeviri ayarları kalır. Yanlış hesapla giren kurulumu baştan almak zorundaydı.
 */
@Composable
internal fun PsnSignOutRow() {
    val context = LocalContext.current
    val settings = Services.settings
    var linked by remember { mutableStateOf(settings.accountId != null || settings.console != null) }
    var confirm by remember { mutableStateOf(false) }
    if (settings.xbox || !linked) return
    Tile(Modifier.fillMaxWidth()) {
        RowItem(stringResource(R.string.psn_sign_out), onClick = { confirm = true })
    }
    if (confirm) androidx.compose.material3.AlertDialog(
        onDismissRequest = { confirm = false },
        title = { Text(stringResource(R.string.psn_sign_out_title)) },
        text = { Text(stringResource(R.string.psn_sign_out_body)) },
        confirmButton = {
            androidx.compose.material3.TextButton({
                confirm = false
                TranslationService.stop(context)
                settings.accountId = null
                settings.console = null
                settings.loginPasscode = null
                linked = false
            }) { Text(stringResource(R.string.psn_sign_out_confirm), color = Tokens.Color.danger) }
        },
        dismissButton = { androidx.compose.material3.TextButton({ confirm = false }) { Text(stringResource(R.string.cancel)) } },
        containerColor = Tokens.Color.surface2,
    )
}

/** Hakkında (iPhone AboutScreen ile aynı): sürüm, lisans, Remote Play teşekkürü ve kaynak kodu bağlantısı. */
@Composable
internal fun AboutDialog(onDismiss: () -> Unit) {
    val context = LocalContext.current
    var sendingLog by remember { mutableStateOf(false) }
    if (sendingLog) LogSendDialog { sendingLog = false }
    androidx.compose.material3.AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("CouchSubs ${BuildConfig.VERSION_NAME}") },
        text = {
            Column(verticalArrangement = androidx.compose.foundation.layout.Arrangement.spacedBy(Tokens.Space.inline)) {
                Text("© 2026 Enmera", style = Tokens.Type.caption, color = Tokens.Color.secondary)
                Text(stringResource(R.string.about_body), style = Tokens.Type.body, color = Tokens.Color.secondary)
                // Uygulamanın günlükleri tek dosyada, kişisel veri maskelenmiş (iPhone'da da aynı; masaüstünde "Günlük
                // dosyasını göster").
                androidx.compose.material3.OutlinedButton({ shareLogs(context) }) { Text(stringResource(R.string.share_logs)) }
                Text(stringResource(R.string.share_logs_note), style = Tokens.Type.caption, color = Tokens.Color.secondary)
                // GitHub hesabı olmayan için: günlük sunucuya gider, karşılığında kısa kod (iPhone'da da aynı; masaüstünde
                // Günlüğü Kopyala'nın yanında "Günlüğü Gönder").
                androidx.compose.material3.OutlinedButton({ sendingLog = true }) { Text(stringResource(R.string.log_send)) }
            }
        },
        confirmButton = {
            androidx.compose.material3.TextButton({ open(context, context.getString(R.string.url_source)) }) { Text(stringResource(R.string.about_source)) }
        },
        dismissButton = { androidx.compose.material3.TextButton(onDismiss) { Text(stringResource(R.string.close)) } },
        containerColor = Tokens.Color.surface2,
    )
}

/**
 * "Günlüğü gönder" (iPhone LogSendButton, masaüstünde Günlüğü Gönder ile aynı akış): önce ne gönderildiğini söyleyen onay,
 * sonra maskelenmiş günlük ([collectLogText]) gzip'lenip CouchSubs sunucusuna gider ([LogUpload]); dönen kod (CS-7F3K9Q)
 * Kopyala düğmesiyle gösterilir. Sınır ya da hata açık yazılır.
 */
@Composable
internal fun LogSendDialog(onDismiss: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var sending by remember { mutableStateOf(false) }
    var outcome by remember { mutableStateOf<LogUpload.Outcome?>(null) }
    var copied by remember { mutableStateOf(false) }
    val done = outcome
    androidx.compose.material3.AlertDialog(
        onDismissRequest = { if (!sending) onDismiss() },
        title = { Text(stringResource(if (done == null) R.string.log_send_title else R.string.log_send)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(Tokens.Space.inline)) {
                when (done) {
                    null -> Text(stringResource(if (sending) R.string.log_sending else R.string.log_send_body),
                        style = Tokens.Type.body, color = Tokens.Color.secondary)
                    is LogUpload.Outcome.Sent -> {
                        Text(stringResource(R.string.log_sent, done.code), style = Tokens.Type.headline, color = Tokens.Color.text)
                        androidx.compose.material3.OutlinedButton({
                            context.getSystemService(android.content.ClipboardManager::class.java)
                                ?.setPrimaryClip(android.content.ClipData.newPlainText("CouchSubs", done.code))
                            copied = true
                        }) { Text(stringResource(if (copied) R.string.history_copied else R.string.history_copy)) }
                        Text(stringResource(R.string.log_sent_note), style = Tokens.Type.caption, color = Tokens.Color.secondary)
                    }
                    else -> Text(stringResource(when (done) {
                        LogUpload.Outcome.RateLimited -> R.string.log_send_rate_limited
                        LogUpload.Outcome.TooLarge -> R.string.log_send_too_large
                        else -> R.string.log_send_failed
                    }), style = Tokens.Type.body, color = Tokens.Color.danger)
                }
            }
        },
        confirmButton = {
            if (done == null) androidx.compose.material3.TextButton(enabled = !sending, onClick = {
                sending = true
                val app = context.applicationContext
                scope.launch {
                    val result = withContext(Dispatchers.IO) {
                        LogUpload.send(collectLogText(app), "android", BuildConfig.VERSION_NAME)
                    }
                    sending = false
                    outcome = result
                }
            }) { Text(stringResource(R.string.log_send_confirm)) }
            else androidx.compose.material3.TextButton(onDismiss) { Text(stringResource(R.string.close)) }
        },
        dismissButton = {
            if (done == null) androidx.compose.material3.TextButton(enabled = !sending, onClick = onDismiss) { Text(stringResource(R.string.cancel)) }
        },
        containerColor = Tokens.Color.surface2,
    )
}

/** Xbox seçiliyken ve giriş yapılmışken Microsoft hesabından çıkış (jeton Keystore'dan silinir). */
@Composable
internal fun XboxSignOutRow() {
    val settings = Services.settings
    var signedIn by remember { mutableStateOf(Services.xboxAuth.signedIn) }
    if (!settings.xbox || !signedIn) return
    Tile(Modifier.fillMaxWidth()) {
        RowItem(stringResource(R.string.xbox_sign_out), onClick = {
            Services.xboxAuth.signOut()
            signedIn = false
        })
    }
}

/**
 * DeepL anahtarının bu ayki kullanımı: "Bu ay: 500.000 karakterin 12.345 kadarı kullanıldı." (Mac, Windows ve iPhone ile
 * aynı metin). Ayarlar açılınca ve anahtar kaydedilince sorulur; sorgu karakter kotasından yemez.
 */
@Composable
internal fun DeepLUsageNote(settings: AppSettings) {
    var usage by remember { mutableStateOf<KeyCheck.DeepLUsage?>(null) }
    LaunchedEffect(Unit) {
        val key = settings.apiKey(EngineChoice.DEEPL)
        usage = if (key.isNullOrBlank()) null else withContext(Dispatchers.IO) { KeyCheck.deepLUsage(key) }
    }
    usage?.let { Text(deepLUsageText(it), style = Tokens.Type.caption, color = Tokens.Color.secondary) }
}

@Composable
internal fun deepLUsageText(usage: KeyCheck.DeepLUsage): String = when {
    // Mac/iPhone'daki DeepLUsageText ve Windows'taki ShowDeepLStatus ile aynı metinler.
    usage.state == OnlineKeyState.VALID && usage.limit >= KeyCheck.UNLIMITED ->
        stringResource(R.string.deepl_usage_unlimited, "%,d".format(usage.used))
    usage.state == OnlineKeyState.VALID && usage.limit <= 0 -> stringResource(R.string.deepl_usage_unknown)
    usage.state == OnlineKeyState.VALID -> stringResource(R.string.deepl_usage, "%,d".format(usage.used), "%,d".format(usage.limit))
    usage.state == OnlineKeyState.QUOTA_EXCEEDED -> stringResource(R.string.deepl_quota_used_up)
    usage.state == OnlineKeyState.INVALID && usage.reason == KeyCheck.Reason.MALFORMED_KEY -> stringResource(R.string.deepl_key_malformed)
    usage.state == OnlineKeyState.INVALID -> stringResource(R.string.deepl_key_not_accepted)
    usage.state == OnlineKeyState.BUSY -> stringResource(R.string.deepl_rate_limited)
    usage.reason == KeyCheck.Reason.HTTP_STATUS -> stringResource(R.string.deepl_server_error, usage.code)
    else -> stringResource(R.string.deepl_unreachable)
}

/** Bekleme süresi kaydırıcısı: 0–1 sn, 0,1 sn adım; değer milisaniye olarak verilir. */
@Composable
internal fun WaitSlider(title: String, note: String, ms: Int, onChange: (Int) -> Unit) {
    val max = com.couchsubs.mobile.core.SubtitlePipeline.WAIT_SLIDER_MAX_MS
    val seconds = ms.coerceIn(0, max) / 1000f
    SliderRow(title, "${String.format(java.util.Locale.getDefault(), "%.1f", seconds)} ${stringResource(R.string.unit_seconds)}", seconds,
        { onChange(Math.round(it * 10) * 100) }, valueRange = 0f..max / 1000f, steps = max / 100 - 1, note = note)
}

