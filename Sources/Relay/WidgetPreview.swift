import AppKit
import SwiftUI

/// Renders every widget in every style to one image (`Relay --render-widgets <png>`): the
/// memory widget in each of its styles, the processor widget in the same, then the checks widget in each of its. Nothing is
/// put on screen, so it works with the display asleep, and GitHub is not asked: the checks
/// are the sample ones. `--light` shows them in light appearance.
@MainActor
enum WidgetSheet {
    static func write(to path: String) -> Bool {
        let isLight = CommandLine.arguments.contains("--light")
        let memory = MemoryModel()
        memory.start()
        let checks = ChecksModel(sample: ChecksSamples.pullRequests())
        let side: CGFloat = 170
        let gap: CGFloat = 18
        let columns = 6

        // What stands in for the glass a widget has behind it, shaped as the widget is.
        func tile(_ widget: some View) -> some View {
            widget
                .frame(width: side, height: side)
                .background(Color(white: isLight ? 0.9 : 0.22))
                .clipShape(.rect(cornerRadius: side * 0.135, style: .continuous))
        }
        let grid = Array(repeating: GridItem(.fixed(side), spacing: gap), count: columns)
        // A grid each: the two sets share names, and one grid would take them for the same thing.
        let content = VStack(alignment: .leading, spacing: gap) {
            LazyVGrid(columns: grid, alignment: .leading, spacing: gap) {
                ForEach(MemoryStyles.all) { tile(MemoryWidgetView(model: memory, wearing: $0)) }
            }
            LazyVGrid(columns: grid, alignment: .leading, spacing: gap) {
                ForEach(MemoryStyles.all) { tile(CPUWidgetView(model: memory, wearing: $0)) }
            }
            LazyVGrid(columns: grid, alignment: .leading, spacing: gap) {
                ForEach(ChecksStyles.all) { tile(ChecksWidgetView(model: checks, wearing: $0)) }
            }
        }
        .padding(gap)
        .background(Color(white: isLight ? 0.78 : 0.1))
        .environment(\.colorScheme, isLight ? .light : .dark)

        // The bars are AppKit views, which only draw inside a window.
        _ = NSApplication.shared
        let rows = CGFloat(2 * ((MemoryStyles.all.count + columns - 1) / columns) + (ChecksStyles.all.count + columns - 1) / columns)
        let size = NSSize(width: CGFloat(columns) * (side + gap) + gap, height: rows * (side + gap) + gap)
        let hosting = NSHostingView(rootView: content)
        hosting.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: isLight ? .aqua : .darkAqua)
        window.contentView = hosting
        // Time for the first reading of memory and for the layout to settle.
        RunLoop.main.run(until: Date().addingTimeInterval(1.2))
        hosting.layoutSubtreeIfNeeded()
        guard let bitmap = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return false }
        hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else { return false }
        return (try? png.write(to: URL(fileURLWithPath: path))) != nil
    }
}
