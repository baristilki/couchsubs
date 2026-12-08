// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.xbox

import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import javax.xml.parsers.DocumentBuilderFactory

/**
 * #1679, #1646: Xbox tam kapatılıp fişi çekilince de görüntü gelmedi; oyunu (Hızlı Devam'dan dönen GTA) Xbox düğmesi ›
 * Menü › Çık ile kapatıp açmak hemen düzeltti. Görüntüsüz iki bağlantıdan sonra ve ses gelip görüntü gelmeyince gösterilen
 * metinde önce oyunu kapatma, sonra Xbox'ı 10 sn basılı tutarak kapatma gelir (Windows ve Mac/iPhone ile aynı metin).
 */
class XboxNoPictureAdviceTest {
    private fun strings(folder: String): Map<String, String> {
        val file = listOf("src/main/res/$folder/strings.xml", "app/src/main/res/$folder/strings.xml").map(::File).first { it.exists() }
        val nodes = DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(file).getElementsByTagName("string")
        return (0 until nodes.length).associate { i ->
            val node = nodes.item(i)
            node.attributes.getNamedItem("name").nodeValue to node.textContent.replace("\\'", "'")
        }
    }

    @Test fun gameIsClosedBeforeTheXboxRestart() {
        val advice = mapOf(
            "values" to ("oyunu tamamen kapatıp yeniden açın (kumandada Xbox düğmesi › oyunun üstünde Menü düğmesi › Çık)" to "10 sn"),
            "values-en" to ("close the game completely and open it again (Xbox button on the controller › Menu button on the game › Quit)" to "10 seconds"),
        )
        for ((folder, words) in advice) {
            val s = strings(folder)
            for (name in listOf("xbox_stopped_stuck_picture", "xbox_stopped_no_picture")) {
                val text = s.getValue(name)
                val quit = text.indexOf(words.first)
                assertTrue("$folder/$name: $text", quit > 0)
                assertTrue("$folder/$name: $text", text.indexOf(words.second) > quit)
            }
        }
        val line = XboxSessionMachine.AUDIO_ONLY_LINE
        assertTrue(line, line.indexOf("Çık") in 1 until line.indexOf("10 sn"))
    }
}
