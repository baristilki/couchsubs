// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.service

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Uygulama son kullanılanlardan kaydırılınca çeviri iPhone'daki gibi durur; ayrı görevdeki PiP penceresi açıksa sürer. */
class TaskRemovalTest {
    private val main = "com.couchsubs.mobile.ui.MainActivity"
    private val phone = "com.couchsubs.mobile.ui.PhoneSubtitleActivity"

    @Test
    fun swipingTheOnlyTaskStopsTranslation() {
        assertTrue(TaskRemoval.stops(main, emptyList()))
        // Kaydırılan görev o anda listede hâlâ görünebilir.
        assertTrue(TaskRemoval.stops(main, listOf(main)))
        assertTrue(TaskRemoval.stops(null, emptyList()))
    }

    @Test
    fun pipWindowInItsOwnTaskKeepsTranslationRunning() {
        assertFalse(TaskRemoval.stops(main, listOf(main, phone)))
        assertFalse(TaskRemoval.stops(phone, listOf(main)))
    }

    @Test
    fun unknownTasksAreIgnored() {
        assertTrue(TaskRemoval.stops(main, listOf(null, main)))
    }
}
