// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** "Ekranı Karart" durum makinesi (#1584). Mac/iPhone ScreenDimmerTests.swift ve Windows ScreenDimmerTests.cs aynı durumları koşar. */
class ScreenDimmerTest {
    @Test
    fun dimSavesBrightnessAndWakeRestoresIt() {
        val dimmer = ScreenDimmer()
        assertTrue(dimmer.dim(0.8f, translating = true))
        assertTrue(dimmer.isDimmed)
        assertEquals(0.8f, dimmer.savedBrightness)
        // İkinci basış bir şey değiştirmez; saklı parlaklık karartılmış değerle ezilmez.
        assertFalse(dimmer.dim(ScreenDimmer.DIMMED_BRIGHTNESS, translating = true))
        assertEquals(0.8f, dimmer.savedBrightness)
        val wake = dimmer.wake(ScreenDimmer.WakeReason.TOUCH)
        assertEquals(ScreenDimmer.Wake(0.8f, ScreenDimmer.WakeReason.TOUCH), wake)
        assertEquals("ekran açıldı (dokunuldu)", wake?.logLine)
        assertFalse(dimmer.isDimmed)
        assertNull(dimmer.savedBrightness)
        assertNull(dimmer.wake(ScreenDimmer.WakeReason.TOUCH))
        assertEquals("ekran karartıldı (elle)", ScreenDimmer.dimmedLine(automatic = false))
    }

    @Test
    fun dimNeedsTranslation() {
        val dimmer = ScreenDimmer()
        assertFalse(dimmer.dim(0.5f, translating = false))
        assertFalse(dimmer.isDimmed)
    }

    @Test
    fun backgroundWakes() {
        val dimmer = ScreenDimmer()
        assertTrue(dimmer.dim(0.4f, translating = true))
        val wake = dimmer.wake(ScreenDimmer.WakeReason.BACKGROUND)
        assertEquals(0.4f, wake?.brightness)
        assertEquals("ekran açıldı (uygulama arka plana geçti)", wake?.logLine)
        assertFalse(dimmer.isDimmed)
    }

    @Test
    fun translationStopWakes() {
        val dimmer = ScreenDimmer()
        assertTrue(dimmer.dim(null, translating = true))
        val wake = dimmer.wake(ScreenDimmer.WakeReason.TRANSLATION_STOPPED)
        assertEquals(ScreenDimmer.Wake(null, ScreenDimmer.WakeReason.TRANSLATION_STOPPED), wake)
        assertEquals("ekran açıldı (çeviri durdu)", wake?.logLine)
    }

    @Test
    fun autoDimOncePerSession() {
        val dimmer = ScreenDimmer()
        assertFalse(dimmer.streamingStarted(autoDim = false, brightness = 0.7f))
        assertTrue(dimmer.streamingStarted(autoDim = true, brightness = 0.7f))
        assertEquals("ekran karartıldı (çeviri başlayınca)", ScreenDimmer.dimmedLine(automatic = true))
        dimmer.wake(ScreenDimmer.WakeReason.TOUCH)
        // Kullanıcı açtı; bağlantı kopup yeniden gelince ekran yine kararmaz.
        assertFalse(dimmer.streamingStarted(autoDim = true, brightness = 0.7f))
        assertFalse(dimmer.isDimmed)
        // Çeviri durup yeniden başlayınca yine kararır.
        assertNull(dimmer.wake(ScreenDimmer.WakeReason.TRANSLATION_STOPPED))
        assertTrue(dimmer.streamingStarted(autoDim = true, brightness = 0.6f))
        assertEquals(0.6f, dimmer.savedBrightness)
    }

    @Test
    fun hintMovesEachTime() {
        val dimmer = ScreenDimmer()
        val spots = mutableListOf<ScreenDimmer.HintSpot>()
        repeat(3) {
            assertTrue(dimmer.dim(1f, translating = true))
            spots += dimmer.hintSpot
            dimmer.wake(ScreenDimmer.WakeReason.TOUCH)
        }
        assertEquals(ScreenDimmer.HintSpot(0.5, 0.5), spots[0])
        assertNotEquals(spots[0], spots[1])
        assertNotEquals(spots[1], spots[2])
        for (spot in ScreenDimmer.HINT_SPOTS) assertTrue(spot.x in 0.1..0.9 && spot.y in 0.1..0.9)
        assertTrue(ScreenDimmer.allowedOnPhone(showsSubtitlesOnPhone = false))
        assertFalse(ScreenDimmer.allowedOnPhone(showsSubtitlesOnPhone = true))
    }
}
