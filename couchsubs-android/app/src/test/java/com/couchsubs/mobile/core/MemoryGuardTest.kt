// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Bellek koruması (#1488, #1490, #1492, #1494). iPhone MemoryGuardTests.swift aynı durumları koşar. */
class MemoryGuardTest {
    @Test
    fun thresholdIsSixtyPercentOfTheLimit() {
        assertTrue(MemoryGuard.overLimit(1271, 826))
        assertFalse(MemoryGuard.overLimit(600, 1497))
        assertTrue(MemoryGuard.overLimit(600, 400))
        assertFalse(MemoryGuard.overLimit(599, 401))
        assertFalse(MemoryGuard.overLimit(4000, null))
        assertFalse(MemoryGuard.overLimit(0, 0))
        assertEquals("bellek koruması: 1250 MB, önbellek boşaltıldı", MemoryGuard.line(1250))
    }

    @Test
    fun normalMemoryChangesNothing() {
        val guard = MemoryGuard()
        var measured = 0
        for (i in 0 until 20) {
            val result = guard.frame(i * 100L) { measured++; 600L to 1497L }
            assertTrue(result.takes)
            assertNull(result.flush)
            assertEquals(1, guard.phoneFactor(i * 100L))
        }
        assertEquals(2, measured)
    }

    @Test
    fun overLimitFlushesOnceSparsesAndSkipsEveryOtherFrame() {
        val guard = MemoryGuard()
        val first = guard.frame(1000) { 1300L to 800L }
        assertEquals(1300L, first.flush)
        assertTrue(first.takes)
        assertEquals(MemoryGuard.PHONE_SLOWDOWN, guard.phoneFactor(1000))
        val taken = (1 until 10).map { guard.frame(1000L + it * 50) { 1300L to 800L }.takes }
        assertEquals(listOf(false, true, false, true, false, true, false, true, false), taken)
        assertNull(guard.frame(2000) { 1300L to 800L }.flush)
        assertEquals(1300L, guard.frame(11_000) { 1300L to 800L }.flush)
        guard.frame(12_000) { 500L to 1600L }
        assertEquals(MemoryGuard.PHONE_SLOWDOWN, guard.phoneFactor(15_999))
        assertEquals(1, guard.phoneFactor(16_000))
        assertTrue(guard.frame(16_000) { 500L to 1600L }.takes)
        assertTrue(guard.frame(16_050) { 500L to 1600L }.takes)
    }

    @Test
    fun warningSparsesAndFlushesAtMostEveryTenSeconds() {
        val guard = MemoryGuard()
        assertTrue(guard.warned(5000))
        assertFalse(guard.warned(5001))
        assertFalse(guard.warned(14_999))
        assertTrue(guard.warned(15_000))
        assertEquals(MemoryGuard.PHONE_SLOWDOWN, guard.phoneFactor(19_999))
        assertEquals(1, guard.phoneFactor(20_000))
        guard.reset()
        assertEquals(1, guard.phoneFactor(15_001))
        assertTrue(guard.warned(15_001))
    }

    @Test
    fun trackerSlowdownStretchesTheSearchInterval() {
        var looks = 0
        val tracker = GamePhoneTracker { _: PhoneImage -> looks++; null }
        val image = TestPhoneImage(4, 4) { _, _ -> 0 }
        for (t in 0L until 3300L step 110L) tracker.sample(image, t)
        assertEquals(10, looks)
        looks = 0
        tracker.slowdown = MemoryGuard.PHONE_SLOWDOWN
        for (t in 3300L until 6600L step 110L) tracker.sample(image, t)
        assertEquals(3, looks)
    }
}
