// SPDX-License-Identifier: AGPL-3.0-only

import CouchSubsCore
import SwiftUI
import UIKit

/// "Ekranı Karart" (#1584): çeviri sürerken ekran açık kalır (iOS kararan ekranda uygulamayı askıya alır, bağlantı kopar)
/// ama siyaha döner, parlaklık en aza iner. Durum `PhoneModel.screenDimmed`; kural `ScreenDimmer` (Mac, Windows, Android ile
/// aynı).
@MainActor
enum ScreenBrightness {
    /// Uygulamanın öndeki ekranı (iPhone'da tek ekran).
    static var screen: UIScreen? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return (scenes.first { $0.activationState == .foregroundActive } ?? scenes.first)?.screen
    }
}

/// Tam ekran siyah katman. Çok soluk "Dokununca açılır" yazısı birkaç saniye görünüp söner; yeri her karartmada değişir
/// (OLED'de aynı yer yanmasın). Dokununca ekran açılır. Çeviri, TV'ye gönderim ve ses altta aynen sürer.
struct ScreenDimLayer: View {
    @EnvironmentObject private var model: PhoneModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hintVisible = true

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black
                Text("Tap to wake")
                    .font(Mobile.TypeScale.caption)
                    .foregroundStyle(Color.white.opacity(0.22))
                    .position(x: geometry.size.width * model.dimHintSpot.x, y: geometry.size.height * model.dimHintSpot.y)
                    .opacity(hintVisible ? 1 : 0)
            }
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture { model.wakeScreen(.touch) }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Tap to wake"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.wakeScreen(.touch) }
        .task {
            hintVisible = true
            try? await Task.sleep(for: .seconds(ScreenDimmer.hintSeconds))
            withAnimation(.easeOut(duration: reduceMotion ? 0.1 : 1)) { hintVisible = false }
        }
    }
}

/// Çeviri ekranındaki "Ekranı Karart" düğmesi (altyazı bu telefonda gösterilmiyorsa).
struct DimScreenButton: View {
    @EnvironmentObject private var model: PhoneModel

    var body: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            model.dimScreen()
        } label: {
            Label("Dim Screen", systemImage: "moon.fill")
        }
        .buttonStyle(DSButtonStyle(kind: .secondary, fullWidth: true))
        .accessibilityHint(Text("Turns the screen black while translation keeps running."))
    }
}
