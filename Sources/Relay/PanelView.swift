import MemoryKit
import SwiftUI

/// The readout bound to the live model.
struct LivePanelView: View {
    @Bindable var model: MemoryModel
    let onOpen: () -> Void
    /// Told how tall the content is, so the panel can be exactly that tall.
    var onHeight: (CGFloat) -> Void = { _ in }
    /// Whether the gallery of styles is showing in place of the readout.
    @State private var showsStyles = false

    var body: some View {
        PanelView(
            snapshot: model.snapshot, history: model.history, cpu: model.cpu, cpuHistory: model.cpuHistory,
            onOpen: onOpen, styleID: $model.styleID, showsStyles: $showsStyles
        )
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { onHeight($0) }
        // Pinned to the top while the panel catches up with a new height.
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

/// The full readout that opens above the Dock bar. Everything Activity Monitor's memory
/// footer shows, arranged by what matters most: the pressure reading and its history first,
/// then how much memory is in use and what it is made of, then swap, then the processor.
struct PanelView: View {
    let snapshot: MemorySnapshot?
    let history: PressureHistory
    var cpu: CPUSnapshot?
    var cpuHistory = PressureHistory(capacity: 2)
    /// Opens Activity Monitor; the button is drawn but does nothing in a picture.
    var onOpen: () -> Void = {}
    /// The style the bar in the Dock wears; nil in a picture, which offers no choice of one.
    var styleID: Binding<String>?
    /// Whether the gallery of styles is showing in place of the readout.
    var showsStyles: Binding<Bool> = .constant(false)

    /// As wide as the checks' panel, with the same margins, hairlines and foot.
    static let width: CGFloat = 384

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if showsStyles.wrappedValue, let styleID {
                gallery(choosing: styleID)
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    pressure
                    Hairline()
                    usage
                    Hairline()
                    row(label: "Swap Used", bytes: snapshot?.swapUsed)
                    Hairline()
                    processor
                }
                .padding(.top, 18)
                .padding(.bottom, 14)
            }
            Hairline()
            HStack(spacing: 8) {
                if styleID != nil {
                    let shows = showsStyles.wrappedValue
                    Button(shows ? "Done" : "Style", systemImage: shows ? "checkmark" : "paintpalette") {
                        withAnimation(.snappy(duration: 0.2)) { showsStyles.wrappedValue.toggle() }
                    }
                    .help("Choose how the bar in the Dock looks")
                }
                Spacer(minLength: 0)
                if !showsStyles.wrappedValue {
                    Button("Open Activity Monitor", systemImage: "arrow.up.forward", action: onOpen)
                }
            }
            .buttonStyle(QuietButtonStyle())
            .padding(.vertical, 12)
        }
        .padding(.horizontal, 20)
        .frame(width: Self.width)
    }

    // MARK: Styles

    /// Every style, drawn as the bar in the Dock is right now; click one to wear it.
    private func gallery(choosing styleID: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Caption("Style")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 14) {
                ForEach(MemoryStyles.all) { style in
                    let isChosen = style.id == styleID.wrappedValue
                    Button {
                        styleID.wrappedValue = style.id
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            MemoryBarPreview(style: style, reading: .memory(snapshot, history))
                                .aspectRatio(176.0 / 48, contentMode: .fit)
                                // The clear styles need something to be clear over.
                                .background(.primary.opacity(style.isClear ? 0.07 : 0), in: .rect(cornerRadius: 10))
                                .padding(3)
                                .overlay {
                                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                                        .strokeBorder(Color.accentColor, lineWidth: 2)
                                        .opacity(isChosen ? 1 : 0)
                                }
                            VStack(alignment: .leading, spacing: 0) {
                                Text(style.name).font(.system(size: 12, weight: .medium))
                                Text(style.style).font(.system(size: 11)).foregroundStyle(.secondary)
                            }
                            .padding(.leading, 4)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(style.name), \(style.style)")
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
                }
            }
        }
        .padding(.top, 18)
        .padding(.bottom, 16)
    }

    // MARK: Pressure

    private var pressure: some View {
        reading(
            "Memory Pressure", value: snapshot?.pressure, level: snapshot?.level, levelName: snapshot?.level.name,
            history: history)
    }

    // MARK: Processor

    private var processor: some View {
        VStack(alignment: .leading, spacing: 9) {
            reading(
                "CPU Usage", value: cpu?.usage, level: cpu?.level, levelName: cpu?.levelName, history: cpuHistory)
            VStack(spacing: 7) {
                HStack(spacing: 14) {
                    row(label: "User", value: Self.percent(cpu?.user))
                    row(label: "System", value: Self.percent(cpu?.system))
                }
                row(label: "Load, Last Minute", value: cpu.map { String(format: "%.1f on %d cores", $0.load, $0.cores) })
            }
        }
    }

    private static func percent(_ share: Double?) -> String? {
        share.map { String(format: "%.1f%%", $0 * 100) }
    }

    /// A headline percentage with its state and its recent history.
    private func reading(
        _ title: String, value: Double?, level: PressureLevel?, levelName: String?, history: PressureHistory
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Caption(title)
                Spacer()
                if let level, let levelName {
                    HStack(spacing: 5) {
                        Circle().fill(level.color).frame(width: 7, height: 7)
                        Text(levelName)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }

            HStack(alignment: .bottom, spacing: 14) {
                Figure(
                    value: value.map { "\(Int(($0 * 100).rounded()))" } ?? "–",
                    unit: "%", size: 34)
                    .fixedSize()
                SparklineView(history: history)
                    .frame(height: 42)
            }
        }
    }

    // MARK: Usage

    private var usage: some View {
        VStack(alignment: .leading, spacing: 9) {
            VStack(alignment: .leading, spacing: 2) {
                Caption("Memory Used")
                HStack(alignment: .firstTextBaseline) {
                    let used = Self.split(snapshot?.used)
                    Figure(value: used.value, unit: used.unit, size: 24)
                    Spacer()
                    if let physical = snapshot?.physical {
                        Text("of \(Self.installed(physical))")
                            .font(.system(size: 12))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            }

            CapacityBar(parts: parts, total: snapshot?.physical ?? 0)
                .frame(height: 8)

            // Two columns of equal width.
            HStack(alignment: .top, spacing: 14) {
                VStack(spacing: 7) {
                    legend(parts[0])
                    legend(parts[2])
                }
                .frame(maxWidth: .infinity)
                VStack(spacing: 7) {
                    legend(parts[1])
                    legend(parts[3])
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    /// What physical memory is holding, in the order Activity Monitor lists it. Cached files
    /// are memory the system can hand back at once, so they are drawn as a quiet grey.
    fileprivate var parts: [Part] {
        [
            Part(label: "App Memory", bytes: snapshot?.app, color: .blue),
            Part(label: "Wired Memory", bytes: snapshot?.wired, color: .orange),
            Part(label: "Compressed", bytes: snapshot?.compressed, color: .indigo),
            Part(label: "Cached Files", bytes: snapshot?.cached, color: .primary.opacity(0.3)),
        ]
    }

    private func legend(_ part: Part) -> some View {
        HStack(spacing: 6) {
            Circle().fill(part.color).frame(width: 7, height: 7)
            row(label: part.label, bytes: part.bytes)
        }
    }

    private func row(label: String, bytes: UInt64?) -> some View {
        row(label: label, value: bytes.map(MemoryFormat.string))
    }

    private func row(label: String, value: String?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(label)
                .foregroundStyle(.secondary)
            Spacer(minLength: 6)
            Text(value ?? "–")
                .monospacedDigit()
                .foregroundStyle(.primary)
        }
        .font(.system(size: 12))
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    /// Installed memory comes in whole gigabytes; "32 GB" reads better than "32.00 GB".
    fileprivate static func installed(_ bytes: UInt64) -> String {
        let gigabytes = Double(bytes) / 1_073_741_824
        return gigabytes == gigabytes.rounded() ? String(format: "%.0f GB", gigabytes) : MemoryFormat.string(bytes)
    }

    /// "27.31 GB" as its number and its unit, so the unit can be set smaller.
    fileprivate static func split(_ bytes: UInt64?) -> (value: String, unit: String) {
        guard let bytes else { return ("–", "") }
        let text = MemoryFormat.string(bytes).split(separator: " ", maxSplits: 1)
        return (String(text.first ?? ""), text.count > 1 ? String(text[1]) : "")
    }
}

private struct Part {
    let label: String
    let bytes: UInt64?
    let color: Color
}

private struct Caption: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.secondary)
    }
}

/// A prominent number with its unit set smaller beside it, as system widgets do.
private struct Figure: View {
    let value: String
    let unit: String
    let size: CGFloat

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: size * 0.08) {
            Text(value)
                .font(.system(size: size, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .tracking(-size * 0.015)
            Text(unit)
                .font(.system(size: size * 0.52, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

private struct Hairline: View {
    var body: some View {
        Rectangle()
            .fill(.primary.opacity(0.1))
            .frame(height: 1)
    }
}

/// The Dock's own memory bar view, so a preview cannot differ from the real thing.
private struct MemoryBarPreview: NSViewRepresentable {
    let style: MemoryStyle
    let reading: BarReading
    /// On a widget the bar heads a square, and its style covers the whole of it.
    var isWidget = false

    func makeNSView(context: Context) -> BarContentView {
        let view = BarContentView(frame: .zero)
        view.isOnDock = true
        return view
    }

    func updateNSView(_ view: BarContentView, context: Context) {
        view.isWidget = isWidget
        view.style = style
        view.reading = reading
        view.needsDisplay = true
    }
}

/// A widget's content is laid out once, on a square of 170 points, and scaled to whatever
/// size the widget is dragged to, so it keeps its proportions as the clock's faces do.
struct WidgetSquare<Content: View>: View {
    static var side: CGFloat { 170 }
    @ViewBuilder var content: Content

    var body: some View {
        GeometryReader { proxy in
            content
                .frame(width: Self.side, height: Self.side)
                .scaleEffect(min(proxy.size.width, proxy.size.height) / Self.side)
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }
}

/// The memory bar as a widget on the screen: the bar itself in the style it wears in the
/// Dock, and beneath it what the Dock has no room for - how much memory is in use, what
/// it is made of, and swap.
struct MemoryWidgetView: View {
    let model: MemoryModel
    /// A style to wear in place of the one chosen for the Dock; for pictures.
    var wearing: MemoryStyle?
    private var style: MemoryStyle { wearing ?? model.style }

    var body: some View {
        let snapshot = model.snapshot
        let used = PanelView.split(snapshot?.used)
        let parts = PanelView(snapshot: snapshot, history: model.history).parts
        // The style chosen for the Dock covers the whole widget: its bar across the top, and
        // its ground on down beneath, with the rest written on that ground.
        ZStack {
            MemoryBarPreview(style: style, reading: .memory(snapshot, model.history), isWidget: true)
            WidgetSquare {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(used.value).font(.system(size: 15, weight: .semibold, design: .rounded)).monospacedDigit()
                    Text(used.unit).font(.system(size: 10, weight: .semibold, design: .rounded)).foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    if let physical = snapshot?.physical {
                        Text("of \(PanelView.installed(physical))")
                            .font(.system(size: 10.5))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                CapacityBar(parts: parts, total: snapshot?.physical ?? 0)
                    .frame(height: 6)
                    .padding(.top, 5)
                // What the bar is made of, and swap: the short names, for the room there is.
                VStack(spacing: 3.5) {
                    ForEach(Array(zip(["App", "Wired", "Compressed"], parts)), id: \.0) { name, part in
                        HStack(spacing: 5) {
                            Circle().fill(part.color).frame(width: 5.5, height: 5.5)
                            Text(name).foregroundStyle(.secondary)
                            Spacer(minLength: 4)
                            Text(part.bytes.map(MemoryFormat.string) ?? "–").monospacedDigit()
                        }
                    }
                    HStack(spacing: 5) {
                        Circle().strokeBorder(.tertiary, lineWidth: 1).frame(width: 5.5, height: 5.5)
                        Text("Swap").foregroundStyle(.secondary)
                        Spacer(minLength: 4)
                        Text(snapshot.map { MemoryFormat.string($0.swapUsed) } ?? "–").monospacedDigit()
                    }
                }
                .font(.system(size: 10))
                .padding(.top, 7)
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 13)
            .padding(.top, WidgetSquare<EmptyView>.side * (WidgetBar.aspect + WidgetBar.drop) + 7)
            .frame(maxHeight: .infinity, alignment: .top)
            }
            // Light lettering on a dark ground and dark on a light one, whatever the Mac is set to.
            .environment(\.colorScheme, style.groundIsDark.map { $0 ? .dark : .light } ?? colorScheme)
        }
        .accessibilityElement(children: .combine)
    }

    @Environment(\.colorScheme) private var colorScheme
}

/// The processor bar as a widget, the twin of the memory one: the bar in its style, and
/// beneath it how the time is being spent and how much work is waiting.
struct CPUWidgetView: View {
    let model: MemoryModel
    /// A style to wear in place of the one chosen for the Dock; for pictures.
    var wearing: MemoryStyle?
    private var style: MemoryStyle { wearing ?? model.style }
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let cpu = model.cpu
        let user = cpu?.user ?? 0
        let system = cpu?.system ?? 0
        // The bar takes whole numbers: hundredths of a percent.
        let parts = [
            Part(label: "User", bytes: UInt64(user * 10_000), color: .blue),
            Part(label: "System", bytes: UInt64(system * 10_000), color: .orange),
        ]
        func percent(_ share: Double) -> String { cpu == nil ? "–" : String(format: "%.1f%%", share * 100) }
        return ZStack {
            MemoryBarPreview(style: style, reading: .cpu(cpu, model.cpuHistory), isWidget: true)
            WidgetSquare {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(cpu.map { String(format: "%.1f", $0.load) } ?? "–")
                            .font(.system(size: 15, weight: .semibold, design: .rounded)).monospacedDigit()
                        Text("load").font(.system(size: 10, weight: .semibold, design: .rounded)).foregroundStyle(.secondary)
                        Spacer(minLength: 4)
                        Text(cpu.map { "on \($0.cores) cores" } ?? "")
                            .font(.system(size: 10.5)).monospacedDigit().foregroundStyle(.secondary)
                    }
                    CapacityBar(parts: parts, total: 10_000)
                        .frame(height: 6)
                        .padding(.top, 5)
                    VStack(spacing: 3.5) {
                        ForEach(Array(zip(parts, [user, system])), id: \.0.label) { part, share in
                            HStack(spacing: 5) {
                                Circle().fill(part.color).frame(width: 5.5, height: 5.5)
                                Text(part.label).foregroundStyle(.secondary)
                                Spacer(minLength: 4)
                                Text(percent(share)).monospacedDigit()
                            }
                        }
                        HStack(spacing: 5) {
                            Circle().strokeBorder(.tertiary, lineWidth: 1).frame(width: 5.5, height: 5.5)
                            Text("Idle").foregroundStyle(.secondary)
                            Spacer(minLength: 4)
                            Text(percent(max(0, 1 - user - system))).monospacedDigit()
                        }
                        HStack(spacing: 5) {
                            Circle().fill((cpu?.level ?? .normal).color).frame(width: 5.5, height: 5.5)
                            Text("State").foregroundStyle(.secondary)
                            Spacer(minLength: 4)
                            Text(cpu?.levelName ?? "–")
                        }
                    }
                    .font(.system(size: 10))
                    .padding(.top, 7)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 13)
                .padding(.top, WidgetSquare<EmptyView>.side * (WidgetBar.aspect + WidgetBar.drop) + 7)
                .frame(maxHeight: .infinity, alignment: .top)
            }
            .environment(\.colorScheme, style.groundIsDark.map { $0 ? .dark : .light } ?? colorScheme)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Physical memory as one bar, divided by what it holds; the unfilled remainder is free.
private struct CapacityBar: View {
    let parts: [Part]
    let total: UInt64

    var body: some View {
        GeometryReader { proxy in
            let gap: CGFloat = 1.5
            HStack(spacing: gap) {
                ForEach(parts.indices, id: \.self) { index in
                    let share = total > 0 ? CGFloat(parts[index].bytes ?? 0) / CGFloat(total) : 0
                    Rectangle()
                        .fill(parts[index].color)
                        .frame(width: max(0, proxy.size.width * share - gap))
                }
                Spacer(minLength: 0)
            }
            .frame(width: proxy.size.width, alignment: .leading)
            .background(.primary.opacity(0.08))
            .clipShape(.capsule)
        }
        .accessibilityHidden(true)
    }
}
