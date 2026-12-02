// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.core

import org.json.JSONArray
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Bozuk kodlamalı çeviri onarımı (#1551): ortak deneme dosyası (fixtures/mojibake-repair.json, core/Tests/CouchSubsCoreTests/
 * Fixtures kopyası; Mac/iPhone AITranslationTests.testSharedMojibakeCases ve Windows MojibakeRepairTests aynı dosyayı okur).
 */
class MojibakeRepairTest {
    @Test fun sharedMojibakeCases() {
        val cases = JSONArray(Fixtures.text("mojibake-repair.json"))
        assertTrue(cases.length() > 10)
        for (i in 0 until cases.length()) {
            val case = cases.getJSONObject(i)
            val repaired = MojibakeRepair.repair(case.getString("input"))
            assertEquals(case.getString("note"), case.getString("repaired"), repaired)
            assertEquals(case.getString("note"), case.getBoolean("broken"), MojibakeRepair.isBroken(repaired))
        }
    }
}
