import AppKit
import PRKit
import SwiftUI

/// Renders the checks bar in every style and every state to one image
/// (`Relay --render-checks <png>`), from sample pull requests: GitHub is not asked.
/// `--light` shows them in light appearance.
@MainActor
enum ChecksSheet {
    static func write(to path: String) -> Bool {
        let isLight = CommandLine.arguments.contains("--light")
        let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let states =
            CommandLine.arguments.contains("--edge")
            ? edgeCases(at: now)
            : ChecksSamples.pullRequests(at: now).map { ChecksBarContent($0, at: now) }
                + [ChecksBarContent(note: "No open pull requests", symbol: "arrow.triangle.pull")]
        let bar = NSSize(width: 176, height: 48)
        let gap: CGFloat = 16
        let scale: CGFloat = 3
        let canvas = NSSize(
            width: CGFloat(states.count) * (bar.width + gap) + gap,
            height: CGFloat(ChecksStyles.all.count) * (bar.height + gap) + gap)
        guard
            let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(canvas.width * scale), pixelsHigh: Int(canvas.height * scale),
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return false }
        bitmap.size = canvas
        guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return false }
        let appearance = NSAppearance(named: isLight ? .aqua : .darkAqua)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        // The Dock's glass, near enough: the clear styles are drawn straight onto it.
        NSColor(white: isLight ? 0.8 : 0.16, alpha: 1).setFill()
        NSRect(origin: .zero, size: canvas).fill()
        appearance?.performAsCurrentDrawingAppearance {
            for (row, style) in ChecksStyles.all.enumerated() {
                for (column, content) in states.enumerated() {
                    let view = ChecksBarView(frame: NSRect(origin: .zero, size: bar))
                    view.appearance = appearance
                    view.isOnDock = true
                    view.show(content, style: style)
                    context.cgContext.saveGState()
                    context.cgContext.translateBy(
                        x: gap + CGFloat(column) * (bar.width + gap),
                        y: canvas.height - CGFloat(row + 1) * (bar.height + gap))
                    view.draw(view.bounds)
                    context.cgContext.restoreGState()
                }
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        guard let png = bitmap.representation(using: .png, properties: [:]) else { return false }
        return (try? png.write(to: URL(fileURLWithPath: path))) != nil
    }
}

extension ChecksSheet {
    /// `--edge`: the states that are hardest on a style. A run that has barely begun, one
    /// whose checks have yet to appear, the longest note, and far more checks than fit.
    fileprivate static func edgeCases(at now: Date) -> [ChecksBarContent] {
        func pull(_ states: [Check.State], pending: Bool = false) -> PullRequest {
            PullRequest(
                id: "edge", number: 1284, title: "Edge", repository: "acme/observatory-control", branch: "edge",
                checks: states.enumerated().map {
                    Check(
                        id: "\($0.offset)", name: "check \($0.offset)", workflow: "CI", state: $0.element,
                        startedAt: now.addingTimeInterval(-4000), completedAt: $0.element.isFinished ? now : nil)
                }, rollupIsPending: pending)
        }
        let early = [Check.State.passed] + Array(repeating: .running, count: 3) + Array(repeating: .queued, count: 8)
        let many =
            Array(repeating: Check.State.passed, count: 38) + Array(repeating: .failed, count: 4)
            + Array(repeating: .running, count: 10) + Array(repeating: .queued, count: 8)
        return [
            ChecksBarContent(pull(early), at: now),
            ChecksBarContent(pull([], pending: true), at: now),
            ChecksBarContent(note: "Not signed in to GitHub", symbol: "person.crop.circle.badge.exclamationmark"),
            ChecksBarContent(pull(many), at: now),
        ]
    }
}

/// Renders the checks panel to an image (`Relay --render-checks-panel <png>`) from sample
/// pull requests, with a flat backdrop standing in for its glass. `--styles` shows the
/// gallery of styles, `--style <id>` wears one, and `--light` shows it in light appearance.
@MainActor
enum ChecksPanelPreview {
    static func write(to path: String) -> Bool {
        let arguments = CommandLine.arguments
        let isLight = arguments.contains("--light")
        let styleID = arguments.firstIndex(of: "--style").flatMap {
            arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil
        }
        // `--empty` shows it with no pull requests open, and `--pick <n>` with the nth chosen.
        let samples = arguments.contains("--empty") ? [] : ChecksSamples.pullRequests()
        let pick = arguments.firstIndex(of: "--pick").flatMap { arguments.indices.contains($0 + 1) ? Int(arguments[$0 + 1]) : nil }
        let model = ChecksModel(
            sample: samples, chosenID: pick.flatMap { samples.indices.contains($0) ? samples[$0].id : nil },
            styleID: styleID ?? ChecksStyles.fallback.id)
        // As tall as its content, which the view reports as it does to the real panel.
        final class Measured { var height: CGFloat = 240 }
        let measured = Measured()
        let content = ChecksPanelView(
            model: model, onHeight: { measured.height = $0 },
            mode: arguments.contains("--styles") ? .styles : arguments.contains("--repos") ? .repositories : .checks
        )
        .background(Color(white: isLight ? 0.93 : 0.2), in: .rect(cornerRadius: 26))
        .environment(\.colorScheme, isLight ? .light : .dark)
        // The gallery is made of AppKit views, which only draw inside a window.
        _ = NSApplication.shared
        let hosting = NSHostingView(rootView: content)
        hosting.sizingOptions = []
        hosting.frame = NSRect(x: 0, y: 0, width: ChecksPanelView.width, height: measured.height)
        let window = NSWindow(contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: isLight ? .aqua : .darkAqua)
        window.backgroundColor = .clear
        window.isOpaque = false
        window.contentView = hosting
        // Once to learn the height, once more at that height.
        for _ in 0..<2 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.4))
            window.setContentSize(NSSize(width: ChecksPanelView.width, height: measured.height.rounded(.up)))
        }
        hosting.layoutSubtreeIfNeeded()
        guard let bitmap = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return false }
        hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else { return false }
        return (try? png.write(to: URL(fileURLWithPath: path))) != nil
    }
}
