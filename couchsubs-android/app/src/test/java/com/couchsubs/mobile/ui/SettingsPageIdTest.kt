// SPDX-License-Identifier: AGPL-3.0-only
// Sadeleştirilmiş Ayarlar'ın gezinmesi: eski bölümlere giden her bağlantı (eski SettingsSection adları, kayıtlı sayfa adları,
// "settings?page=X" yolları) yeni yerine gider; beş ana bölüm dört platformdaki sırayla (core SettingsGroup.MAIN).
package com.couchsubs.mobile.ui

import com.couchsubs.mobile.core.SettingsGroup
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test

class SettingsPageIdTest {
    /** Eski Android SettingsSection adları (0.1.0-beta.113 ve öncesi) ve beklenen yeni sayfaları. */
    private val legacy = mapOf(
        "BASICS" to SettingsPageId.TRANSLATION,
        "APPEARANCE" to SettingsPageId.SUBTITLES,
        "ADVANCED" to SettingsPageId.ADVANCED,
        "AREA" to SettingsPageId.READING,
        "PACKS" to SettingsPageId.TRANSLATION,
        "DUBBING" to SettingsPageId.DUBBING,
        "OUTPUTS" to SettingsPageId.SUBTITLES,
        "CONSOLE" to SettingsPageId.DEVICES,
        // Mac'teki Klavye Kısayolları (telefonda yok) Okuma'ya düşer.
        "shortcuts" to SettingsPageId.READING,
    )

    @Test fun everyLegacySectionOpensItsNewPage() {
        for ((id, page) in legacy) {
            assertEquals(id, page, SettingsPageId.ofLegacySection(id))
            assertEquals(id, page, SettingsPageId.named(id))
            assertEquals(id, page, SettingsPageId.ofLegacySection(id.lowercase()))
        }
    }

    @Test fun legacyTargetsMatchTheSharedGroupMapping() {
        // Alt sayfa (Türkçe Seslendirme) dışındaki her eski bölüm, ortak eşlemedeki bölümün sayfasını açar.
        for ((id, group) in SettingsGroup.LEGACY_SECTIONS) {
            val page = SettingsPageId.ofLegacySection(id)
            assertNotNull(id, page)
            assertEquals(id, group, page!!.group)
        }
    }

    @Test fun mainSectionsFollowTheSharedOrder() {
        assertEquals(SettingsGroup.MAIN, SettingsPageId.MAIN.map { it.group })
        assertEquals(listOf(SettingsPageId.TRANSLATION, SettingsPageId.SUBTITLES, SettingsPageId.READING, SettingsPageId.DEVICES,
            SettingsPageId.APP), SettingsPageId.MAIN)
    }

    @Test fun subPagesGoBackToTheirSection() {
        assertEquals(SettingsPageId.APP, SettingsPageId.ADVANCED.parent)
        assertEquals(SettingsPageId.TRANSLATION, SettingsPageId.DUBBING.parent)
        assertEquals(SettingsPageId.READING, SettingsPageId.EXTRA_AREAS.parent)
        assertEquals(SettingsPageId.READING, SettingsPageId.GAME_PROFILES.parent)
        for (page in SettingsPageId.MAIN) assertNull(page.parent)
    }

    @Test fun pageNamesRoundTrip() {
        for (page in SettingsPageId.entries) assertEquals(page, SettingsPageId.named(page.name))
        assertNull(SettingsPageId.named(null))
        assertNull(SettingsPageId.named("nope"))
    }
}
