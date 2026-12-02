// SPDX-License-Identifier: AGPL-3.0-only

import AppKit
import SwiftUI
import XCTest
@testable import CouchSubs

/// Bilgisayar ekranındaki altyazı penceresi: satırlar pencereden uzun olunca alt kenar yerinde kalır (#1438).
@MainActor
final class OverlayLayoutTests: XCTestCase {
    private final class Frames { var values: [String: CGRect] = [:] }

    private struct Probe: View {
        let name: String
        let frames: Frames
        var body: some View {
            GeometryReader { proxy in
                Color.clear.onAppear { frames.values[name] = proxy.frame(in: .global) }
            }
        }
    }

    /// Altyazı penceresindeki gibi: üstte esnek boşluk, altta satırlar (en alttaki güncel satır).
    private func lines(_ heights: [CGFloat], frames: Frames) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            ForEach(heights.indices, id: \.self) { index in
                Color.white.frame(height: heights[index]).overlay(Probe(name: "\(index)", frames: frames))
            }
        }
    }

    /// Pencere boyunda (sizingOptions boş, SubtitleOverlayController gibi) çizer ve satırların yerlerini döndürür.
    private func layout(_ heights: [CGFloat], windowHeight: CGFloat) -> [String: CGRect] {
        let frames = Frames()
        let host = NSHostingView(rootView: lines(heights, frames: frames).pinnedToBottom())
        host.sizingOptions = []
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: windowHeight), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.frame = NSRect(x: 0, y: 0, width: 600, height: windowHeight)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        window.close()
        return frames.values
    }

    /// Üç satır (güncel satır üçe bölünmüş, önceki iki satır) pencereden uzun: güncel satır yine pencerenin alt kenarında
    /// biter, taşan kısım üstten kesilir. Eskiden içerik ortalanıyor, güncel satırın alt yarısı pencerenin altında kalıyordu.
    func testOverflowingLinesKeepTheCurrentLineAtTheBottom() throws {
        let frames = layout([160, 160, 220], windowHeight: 400)
        let current = try XCTUnwrap(frames["2"])
        XCTAssertEqual(current.maxY, 400, accuracy: 0.5)
        XCTAssertEqual(try XCTUnwrap(frames["0"]).minY, -140, accuracy: 0.5)
    }

    /// Satırlar sığıyorsa da alta yaslıdır (önceki davranış).
    func testFittingLinesStayAtTheBottom() throws {
        let frames = layout([60, 90], windowHeight: 400)
        XCTAssertEqual(try XCTUnwrap(frames["1"]).maxY, 400, accuracy: 0.5)
        XCTAssertEqual(try XCTUnwrap(frames["0"]).minY, 250, accuracy: 0.5)
    }

    /// Satır sayısı değişince alt kenar oynamaz: art arda gelen altyazılar birikince yazı aşağı kaymaz.
    func testBottomEdgeDoesNotMoveAsLinesPileUp() throws {
        for count in 1...5 {
            let frames = layout(Array(repeating: 120, count: count), windowHeight: 400)
            XCTAssertEqual(try XCTUnwrap(frames["\(count - 1)"]).maxY, 400, accuracy: 0.5, "\(count) satır")
        }
    }
}
