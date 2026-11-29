// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.service

/**
 * Uygulamanın görevi son kullanılanlardan kaydırıldı ([TranslationService.onTaskRemoved]): çeviri durmalı mı. iPhone'da
 * kaydırılan uygulama sonlanır, çeviri de durur; Android'de ön plan hizmeti süresiz sürüyordu (X: "kapatınca bile ısınıyor").
 * Resim içinde resim penceresine geçen altyazı ekranı ayrı göreve taşınabilir: o pencere açıkken ana görev kaydırılırsa
 * çeviri sürer. Kalan görevler, kaydırılanla aynı etkinlikten başlayanlar dışında sayılır (kaydırılan görev o anda
 * listede hâlâ görünebilir).
 */
object TaskRemoval {
    /** [removed]: kaydırılan görevin kök etkinliği; [alive]: uygulamanın açık görevlerinin kök etkinlikleri. */
    fun stops(removed: String?, alive: List<String?>): Boolean = alive.none { it != null && it != removed }
}
