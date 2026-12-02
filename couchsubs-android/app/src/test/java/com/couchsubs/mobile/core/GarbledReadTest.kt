// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.core

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Test

/**
 * Yazı tanımanın bozuk okuması ([ScreenTextNoise.isGarbled]): tireli sözcük ve "Mc"/"Mac" adı bozuk sayılmaz. Kurallar ortak
 * deneme dosyasından (fixtures/garbled-reads.json, core/Tests/CouchSubsCoreTests/Fixtures kopyası; Mac GarbledReadTests.swift
 * ve Windows GarbledReadTests.cs aynı dosyayı okur).
 */
class GarbledReadTest {
    @Test fun garbledReadings() {
        val cases = JSONObject(Fixtures.text("garbled-reads.json")).getJSONArray("garbled")
        for (i in 0 until cases.length()) {
            val vector = cases.getJSONObject(i)
            val text = vector.getString("text")
            assertEquals(text, vector.getBoolean("garbled"), ScreenTextNoise.isGarbled(TextLine(text)))
        }
    }
}
