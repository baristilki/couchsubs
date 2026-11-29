// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.core

import org.junit.Assert.assertEquals
import org.junit.Test

/**
 * Çeviri sürerken telefon ısınıyordu (X): okuma saniyede en çok 5, ısı yüksekken 2, kritikken 1 (iPhone ReadPaceTests ile aynı).
 */
class ReadPaceTest {
    @Test
    fun intervalSlowsDownWithHeat() {
        assertEquals(200L, ReadPace.intervalMs(0))
        assertEquals(200L, ReadPace.intervalMs(1))
        assertEquals(500L, ReadPace.intervalMs(2))
        assertEquals(1000L, ReadPace.intervalMs(3))
        assertEquals(1000L, ReadPace.intervalMs(6))
    }

    @Test
    fun waitIsRemainderOfIntervalAndNeverNegative() {
        assertEquals(0L, ReadPace.waitMs(1000, null, 0))
        assertEquals(150L, ReadPace.waitMs(1050, 1000, 0))
        assertEquals(0L, ReadPace.waitMs(1300, 1000, 0))
        assertEquals(200L, ReadPace.waitMs(1300, 1000, 2))
        assertEquals(700L, ReadPace.waitMs(1300, 1000, 3))
        // Saat geri gitti: beklenmez.
        assertEquals(0L, ReadPace.waitMs(900, 1000, 3))
    }

    @Test
    fun thermalLineNamesHeatPaceBackgroundAndSession() {
        assertEquals("ısı yüksek; okuma saniyede en çok 2; arka planda 12 dk 5 sn; oturum 40 dk",
            ReadPace.thermalLine(2, 725, 40))
        assertEquals("ısı kritik; okuma saniyede en çok 1; arka planda 42 sn; oturum 3 dk",
            ReadPace.thermalLine(3, 42, 3))
        assertEquals("ısı normal; okuma saniyede en çok 5; uygulama önde; oturum 0 dk",
            ReadPace.thermalLine(0, null, -1))
    }
}
