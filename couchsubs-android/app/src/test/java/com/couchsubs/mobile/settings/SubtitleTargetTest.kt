// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.settings

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Altyazı hedefi: TV, bu telefon ya da ikisi de (Mac/iPhone: SubtitleOutput.showsOnTV / showsOnComputer). */
class SubtitleTargetTest {
    @Test
    fun bothShowsOnTheTvAndOnThePhone() {
        assertTrue(SubtitleTarget.TV.showsOnTv)
        assertFalse(SubtitleTarget.TV.showsOnPhone)
        assertFalse(SubtitleTarget.PHONE.showsOnTv)
        assertTrue(SubtitleTarget.PHONE.showsOnPhone)
        assertTrue(SubtitleTarget.BOTH.showsOnTv)
        assertTrue(SubtitleTarget.BOTH.showsOnPhone)
        // "Yalnız OBS (yayın)": TV aranmaz, bu telefonda altyazı ekranı açılmaz (Mac/iPhone: SubtitleOutput.obs).
        assertFalse(SubtitleTarget.OBS.showsOnTv)
        assertFalse(SubtitleTarget.OBS.showsOnPhone)
    }

    /**
     * Ayarlar › Çıkış Ekranları: yer ve zemin alanı yalnız TV ve OBS'te; "Bu telefon"da gizli. Kart (kalın yazı, önceki satırlar)
     * her seçimde görünür çünkü telefon ekranı da bu ayarlara uyar (#1473; iPhone/Mac: SubtitleOutput.usesPlacement).
     */
    @Test
    fun placementOnlyForTvAndObs() {
        assertTrue(SubtitleTarget.TV.usesPlacement)
        assertTrue(SubtitleTarget.BOTH.usesPlacement)
        assertTrue(SubtitleTarget.OBS.usesPlacement)
        assertFalse(SubtitleTarget.PHONE.usesPlacement)
    }

    /** Kayıtlı adlar değişmedi: eski kayıt (TV, PHONE) aynı okunur. */
    @Test
    fun storedNamesAreStable() {
        assertEquals(listOf("TV", "PHONE", "BOTH", "OBS"), SubtitleTarget.entries.map { it.name })
    }
}
