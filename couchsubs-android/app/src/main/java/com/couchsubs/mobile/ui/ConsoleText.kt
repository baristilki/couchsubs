// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.ui

import com.couchsubs.mobile.R

/**
 * Konsolun adını taşıyan ekran metinleri: konsol Xbox seçiliyken "PS5" yazmaz (#1470). Her metnin Xbox eşi strings.xml'de
 * `_xbox` ekiyle durur; Mac ve iPhone'da ConsoleText (mac/CouchSubs/UI/XboxText.swift), Windows'ta ConsoleText.cs.
 */
object ConsoleText {
    /** Ana ekran "Hazır" başlığının altı. */
    fun readyBody(xbox: Boolean) = if (xbox) R.string.main_ready_body_xbox else R.string.main_ready_body

    /** Kullanım turunun ilk adımı (Başlat düğmesi). */
    fun tourStart(xbox: Boolean) = if (xbox) R.string.tour1_body_xbox else R.string.tour1_body

    /** Konsol kurulmamışken ana ekran başlığı. */
    fun unpaired(xbox: Boolean) = if (xbox) R.string.main_unpaired_xbox else R.string.main_unpaired

    /** Konsol kurulmamışken ana ekran notu. */
    fun unpairedNote(xbox: Boolean) = if (xbox) R.string.main_unpaired_note_xbox else R.string.main_unpaired_note

    /** Konsol kurulmamışken ana ekranın birincil düğmesi. */
    fun pairButton(xbox: Boolean) = if (xbox) R.string.perde_choose_xbox else R.string.main_pair_button

    /** Ekran çevirisi istendi ama konsoldan henüz görüntü yok (TV'de kısa altyazı). */
    fun screenNoPicture(xbox: Boolean) = if (xbox) R.string.screen_no_picture_xbox else R.string.screen_no_picture

    /** Telefon altyazı ekranında bağlı durumu. */
    fun connected(xbox: Boolean) = if (xbox) R.string.subtitle_connected_xbox else R.string.subtitle_connected

    /** "Bağlantı koptu" bildiriminin başlığı. */
    fun connectionLost(xbox: Boolean) = if (xbox) R.string.connection_lost_title_xbox else R.string.connection_lost_title

    /** Çeviri başlayınca durum satırı ("PS5'e bağlanılıyor…"; Xbox seçiliyken "Xbox'a bağlanılıyor…", #1648). */
    fun connecting(xbox: Boolean) = if (xbox) R.string.phase_connecting_xbox else R.string.phase_connecting
}
