// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.remoteplay

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

/** Elle yazılan adreste konsol türü bilinmiyorken kayıt araması (#1672, CS-2FDD9Z). */
class RegistrationPlanTest {
    private val host = "192.168.1.40"

    /** Sahte konsol: yalnız [answers] adımında kaydı kabul eder, gerisinde arama yanıtsız kalır. */
    private fun fakeConsole(tried: MutableList<SearchStep>, answers: (SearchStep) -> Boolean): (SearchStep) -> RegisteredConsole = { step ->
        tried += step
        if (!answers(step)) throw RegistrationException(RegistrationFailure.NO_ANSWER, detail = "Regist timed out waiting for search response")
        RegisteredConsole(host, "PS4-106", ByteArray(16), ByteArray(16), null, step.target)
    }

    @Test
    fun unknownKindTriesBothKindsInTurn() {
        assertEquals(listOf(
            SearchStep(ConsoleTarget.PS5_1, RegistSearch.DIRECT), SearchStep(ConsoleTarget.PS4_10, RegistSearch.DIRECT),
            SearchStep(ConsoleTarget.PS5_1, RegistSearch.DIRECT), SearchStep(ConsoleTarget.PS4_10, RegistSearch.OPEN),
            SearchStep(ConsoleTarget.PS5_1, RegistSearch.DIRECT), SearchStep(ConsoleTarget.PS4_10, RegistSearch.BROADCAST),
        ), Registration.searchSteps(null, host))
        // Tür biliniyorsa eski plan: PS5 hep doğrudan, PS4 doğrudan → bağlanmamış soket → yayın.
        assertEquals(List(3) { RegistSearch.DIRECT }, Registration.searchSteps(ConsoleTarget.PS5_1, host).map { it.mode })
        assertEquals(listOf(RegistSearch.DIRECT, RegistSearch.OPEN, RegistSearch.BROADCAST),
            Registration.searchSteps(ConsoleTarget.PS4_9, host).map { it.mode })
        assertTrue(Registration.searchSteps(ConsoleTarget.PS4_9, host).all { it.target == ConsoleTarget.PS4_9 })
    }

    /** Yoklamaya yanıt vermeyen, yalnız PS4 yayın yolunda yanıt veren konsol PS4 olarak kaydedilir. */
    @Test
    fun ps4AnsweringOnlyOnTheBroadcastPathIsRegisteredAsPs4() {
        val tried = mutableListOf<SearchStep>()
        val log = mutableListOf<String>()
        val console = Registration.runSteps(host, null, { log += it }) { step ->
            fakeConsole(tried) { it.kind == ConsoleKind.PS4 && it.mode == RegistSearch.BROADCAST }(step)
        }
        assertEquals(ConsoleKind.PS4, console.kind)
        assertEquals(ConsoleTarget.PS4_10, console.target)
        assertEquals(6, tried.size)
        assertTrue(log.first(), log.first().startsWith("Konsol türü bilinmiyor"))
        assertTrue(log.toString(), log.contains("PS4 kayıt araması ağa yayınla, 255.255.255.255 (deneme 6)"))
        assertTrue(log.toString(), log.contains("PS5 kayıt araması doğrudan (deneme 1)"))
    }

    /** Hiçbir yol yanıt vermezse hata türsüz: ileti "Konsol yanıt vermedi" der, "PS5" demez. */
    @Test
    fun noAnswerOnAnyPathIsNeutral() {
        try {
            Registration.runSteps(host, null) { fakeConsole(mutableListOf()) { false }(it) }
            fail()
        } catch (error: RegistrationException) {
            assertEquals(RegistrationFailure.NO_ANSWER, error.failure)
            assertNull(error.console)
            assertEquals("Konsol yanıt vermedi. Telefon ve konsol aynı Wi-Fi'da mı?",
                ConsoleKind.label(error.console, "PS5 yanıt vermedi. Telefon ve PS5 aynı Wi-Fi'da mı?"))
        }
    }

    /** Konsol PS4 aramasına yanıt verip kodu reddederse plan durur, hata PS4'ün adıyla yazılır. */
    @Test
    fun answeredFailureStopsAndNamesTheKind() {
        val tried = mutableListOf<SearchStep>()
        try {
            Registration.runSteps(host, null) { step ->
                tried += step
                if (step.kind == ConsoleKind.PS4) throw RegistrationException(RegistrationFailure.WRONG_CODE, console = ConsoleKind.PS4)
                throw RegistrationException(RegistrationFailure.NO_ANSWER)
            }
            fail()
        } catch (error: RegistrationException) {
            assertEquals(RegistrationFailure.WRONG_CODE, error.failure)
            assertEquals(ConsoleKind.PS4, error.console)
            assertEquals(2, tried.size)
        }
    }

    /** "Connection refused" türü göstermez: tür bilinmiyorken hata nötr kalır. */
    @Test
    fun refusedSearchDoesNotNameAKind() {
        try {
            Registration.runSteps(host, null) { throw RegistrationException(RegistrationFailure.PAIRING_CLOSED) }
            fail()
        } catch (error: RegistrationException) {
            assertEquals(RegistrationFailure.PAIRING_CLOSED, error.failure)
            assertNull(error.console)
        }
    }

    /** Elle seçilen PS5 eski davranışla aranır (yalnız PS5, üç doğrudan deneme). */
    @Test
    fun chosenPs5StaysOnItsOwnPath() {
        val tried = mutableListOf<SearchStep>()
        val error = runCatching { Registration.runSteps(host, ConsoleTarget.PS5_1) { fakeConsole(tried) { false }(it) } }.exceptionOrNull()
        assertEquals(ConsoleKind.PS5, (error as RegistrationException).console)
        assertEquals(3, tried.size)
        assertTrue(tried.all { it.kind == ConsoleKind.PS5 && it.mode == RegistSearch.DIRECT })
    }

    @Test
    fun neutralTextsNameNoConsole() {
        assertEquals("Konsolu eşle", ConsoleKind.neutral("PS5'i eşle"))
        assertEquals("Konsola bağlanılıyor (en çok 30 sn)…", ConsoleKind.neutral("PS5'e bağlanılıyor (en çok 30 sn)…"))
        assertEquals("Konsolda Ayarlar › Sistem açık mı; konsolun kodu.", ConsoleKind.neutral("PS5'te Ayarlar › Sistem açık mı; PS5'in kodu."))
        assertEquals("Pair your console", ConsoleKind.neutral("Pair your PS5"))
        assertEquals("The console did not respond. Are the phone and console on the same Wi-Fi?",
            ConsoleKind.neutral("The PS5 did not respond. Are the phone and PS5 on the same Wi-Fi?"))
        assertEquals("Looking for the PS5 / PS4…", ConsoleKind.neutral("Looking for the PS5 / PS4…"))
        assertEquals("PS4'ü eşle", ConsoleKind.label(ConsoleKind.PS4, "PS5'i eşle"))
        assertEquals("PS5'i eşle", ConsoleKind.label(ConsoleKind.PS5, "PS5'i eşle"))
    }
}
