// SPDX-License-Identifier: AGPL-3.0-only

import AppKit
import Combine
import CouchSubsCore
import SwiftUI

/// "Ekranı Karart" (#1584): CouchSubs'ın bulunduğu ekranı (çoklu monitörde ana pencerenin ekranı) örten kenarsız siyah
/// pencere. Menü çubuğunu ve Dock'u da örter; altyazı penceresi ve telefon çizimi (aynı katta) onun üstünde kalır, başka
/// ekrandakiler hiç örtülmez. Tıklayınca ya da bir tuşa basınca ekran açılır. Mac'in uyuması çeviri sürerken zaten
/// engellenir; donanım parlaklığı değişmez. Durum `AppModel.screenDimmed`, kural `ScreenDimmer` (iPhone, Windows, Android ile aynı).
@MainActor
final class ScreenDimWindowController {
    private weak var model: AppModel?
    private var window: DimWindow?
    private var changes: AnyCancellable?

    func attach(_ model: AppModel) {
        guard self.model == nil else { return }
        self.model = model
        changes = model.$screenDimmed.removeDuplicates().sink { [weak self] dimmed in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.show(dimmed) } }
        }
    }

    private func show(_ dimmed: Bool) {
        guard let model else { return }
        guard dimmed else {
            window?.orderOut(nil)
            window = nil
            NSCursor.setHiddenUntilMouseMoves(false)
            return
        }
        guard window == nil else { return }
        let screen = Self.appScreen()
        let window = DimWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.level = .statusBar
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.backgroundColor = .black
        window.isOpaque = true
        window.hasShadow = false
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.onWake = { [weak model] in model?.wakeScreen(.touch) }
        window.contentView = NSHostingView(rootView: ScreenDimView().environmentObject(model))
        window.setFrame(screen.frame, display: true)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        // Altyazı penceresi ve telefon çizimi de .statusBar katında: siyah pencerenin üstüne alınır (altyazı görünür kalsın).
        for other in NSApp.windows where other !== window && other.isVisible && other.level >= window.level {
            other.orderFrontRegardless()
        }
        NSCursor.setHiddenUntilMouseMoves(true)
        self.window = window
    }

    /// CouchSubs'ın ana penceresinin bulunduğu ekran (yoksa ana ekran).
    private static func appScreen() -> NSScreen {
        let main = NSApp.windows.first { $0.isVisible && $0.styleMask.contains(.titled) && $0.level == .normal }
        return main?.screen ?? NSScreen.main ?? NSScreen.screens[0]
    }
}

/// Tıklama ya da tuş ekranı açar.
private final class DimWindow: NSWindow {
    var onWake: () -> Void = {}

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func mouseDown(with event: NSEvent) { onWake() }
    override func rightMouseDown(with event: NSEvent) { onWake() }
    override func otherMouseDown(with event: NSEvent) { onWake() }
    override func keyDown(with event: NSEvent) { onWake() }
    override func flagsChanged(with event: NSEvent) { onWake() }
}

/// Siyah zemin; çok soluk "Tıklayınca ya da bir tuşa basınca açılır" yazısı birkaç saniye görünüp söner, yeri her
/// karartmada değişir.
struct ScreenDimView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hintVisible = true

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black
                Text("Click or press a key to wake")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.white.opacity(0.22))
                    .position(x: geometry.size.width * model.dimHintSpot.x, y: geometry.size.height * model.dimHintSpot.y)
                    .opacity(hintVisible ? 1 : 0)
            }
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture { model.wakeScreen(.touch) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Click or press a key to wake"))
        .task {
            try? await Task.sleep(for: .seconds(ScreenDimmer.hintSeconds))
            withAnimation(.easeOut(duration: reduceMotion ? 0.1 : 1)) { hintVisible = false }
        }
    }
}
