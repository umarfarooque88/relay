import AppKit
import ClockKit
import SwiftUI

/// The clock's settings: a Liquid Glass panel that rises from the clock when it is clicked,
/// with the gallery of faces on one side and the choice of city on the other.
@MainActor
final class ClockPanelController: NSObject, NSWindowDelegate {
    private static let cornerRadius: CGFloat = 26

    private let rising: RisingPanel
    private let search = PlaceSearch()

    init(model: ClockModel) {
        let size = ClockPanelView.size
        let panel = KeyPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false)
        rising = RisingPanel(panel: panel, size: size, takesKeyboard: true)
        super.init()

        let rising = rising
        let hosting = NSHostingView(
            rootView: ClockPanelView(model: model, search: search, onClose: { [weak rising] in rising?.hide() }))
        hosting.sizingOptions = []

        let glass = NSGlassEffectView()
        glass.style = .regular
        glass.cornerRadius = Self.cornerRadius
        glass.contentView = hosting

        let root = NSView(frame: panel.contentLayoutRect)
        glass.frame = root.bounds
        glass.autoresizingMask = [.width, .height]
        root.addSubview(glass)
        panel.contentView = root
        panel.delegate = self
        panel.onCancel = { [weak self] in self?.hide() }

        // The gallery's second hands only run while there is someone to see them.
        rising.onChange = { [weak model, search] isOpen in
            model?.isWatched = isOpen
            if !isOpen { search.reset() }
        }
    }

    /// `anchor` is the clock's frame on screen, when it is known.
    func toggle(above anchor: NSRect?) {
        rising.toggle(above: anchor)
    }

    func hide() {
        rising.hide()
    }

    /// A click anywhere else puts the panel away, as it would a menu.
    func windowDidResignKey(_ notification: Notification) {
        hide()
    }
}

/// A borderless panel that can still be typed into, and that Escape closes.
private final class KeyPanel: NSPanel {
    var onCancel: (() -> Void)?

    override var canBecomeKey: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }
}

struct ClockPanelView: View {
    @Bindable var model: ClockModel
    @Bindable var search: PlaceSearch
    /// Asks for the panel to be put away.
    var onClose: () -> Void = {}

    private static let tile: CGFloat = 66
    private static let tileGap: CGFloat = 12
    private static let columns = 4
    private static var gridWidth: CGFloat { CGFloat(columns) * tile + CGFloat(columns - 1) * tileGap }
    /// As tall as the gallery: its caption, its four rows and the margins.
    static let size = CGSize(width: 660, height: 366)

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            faces
                .frame(width: Self.gridWidth)
            Rectangle()
                .fill(.primary.opacity(0.1))
                .frame(width: 1)
                .padding(.horizontal, 20)
            zone
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 18)
        .frame(width: Self.size.width, height: Self.size.height)
        // Escape, when it reaches SwiftUI rather than the window (from a field being edited).
        .onExitCommand(perform: onClose)
    }

    // MARK: Faces

    private var faces: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                PanelCaption("Face")
                Spacer()
                Text("\(model.face.name)  ·  \(model.face.style)")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            let columns = Array(repeating: GridItem(.fixed(Self.tile), spacing: Self.tileGap), count: Self.columns)
            LazyVGrid(columns: columns, spacing: Self.tileGap) {
                ForEach(WatchFaces.all) { face in
                    FaceButton(
                        face: face, reading: model.displayed, label: model.settings.label,
                        uses24Hour: model.settings.uses24Hour, isSelected: face.id == model.settings.faceID,
                        side: Self.tile
                    ) {
                        model.settings.faceID = face.id
                    }
                }
            }
        }
    }

    // MARK: Time zone

    private var zone: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                PanelCaption("Time Zone")
                Spacer()
                Text("\(model.settings.place.name)  ·  \(model.settings.place.offsetText())")
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("City, country or time zone", text: $search.query)
                    .textFieldStyle(.plain)
                    .onSubmit {
                        if let first = places.first { choose(first) }
                    }
                if search.isLookingUp {
                    ProgressView()
                        .controlSize(.small)
                        .scaleEffect(0.7)
                        .frame(width: 14, height: 14)
                } else if !search.query.isEmpty {
                    Button {
                        search.reset()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear")
                }
            }
            .font(.system(size: 13))
            .padding(.horizontal, 9)
            .frame(height: 30)
            .background(.primary.opacity(0.07), in: .rect(cornerRadius: 8))

            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(places) { place in
                        PlaceRow(
                            place: place, time: time(in: place), isSelected: place == model.settings.place
                        ) {
                            choose(place)
                        }
                    }
                    if places.isEmpty {
                        Text(search.isLookingUp ? "Looking it up…" : "No city or time zone by that name")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 28)
                    }
                }
            }
            .scrollIndicators(.never)
            .frame(maxHeight: .infinity)

            Rectangle()
                .fill(.primary.opacity(0.1))
                .frame(height: 1)

            HStack(spacing: 10) {
                Text("Label")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                TextField(model.settings.place.name, text: $model.settings.customLabel)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .padding(.horizontal, 8)
                    .frame(height: 26)
                    .background(.primary.opacity(0.07), in: .rect(cornerRadius: 7))
                Picker("Hours", selection: $model.settings.uses24Hour) {
                    Text("12h").tag(false)
                    Text("24h").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
        }
    }

    /// Before anything is typed, the place the clock is set to heads the list of suggestions.
    private var places: [Place] {
        guard search.query.isEmpty else { return search.results }
        let chosen = model.settings.place
        return [chosen] + search.results.filter { $0 != chosen }
    }

    /// A new place brings its own name; a label written for the last one would now be wrong.
    private func choose(_ place: Place) {
        var settings = model.settings
        settings.place = place
        settings.customLabel = ""
        model.settings = settings
    }

    /// "12:58 AM" there, with the weekday when it is not today's.
    private func time(in place: Place) -> String {
        // Reading `displayed` keeps the list's clocks in step with the gallery's.
        _ = model.displayed
        let now = Date()
        let there = ClockReading(date: now, timeZone: place.timeZone)
        let here = ClockReading(date: now, timeZone: .current)
        let hour = there.hourText(uses24Hour: model.settings.uses24Hour)
        let clock = model.settings.uses24Hour ? "\(hour):\(there.minuteText)" : "\(hour):\(there.minuteText) \(there.period)"
        return there.day == here.day ? clock : "\(there.weekdayName) \(clock)"
    }
}

private struct PanelCaption: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.secondary)
    }
}

/// One face in the gallery, running live.
private struct FaceButton: View {
    let face: WatchFace
    let reading: ClockReading
    let label: String
    let uses24Hour: Bool
    let isSelected: Bool
    let side: CGFloat
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            FaceTile(face: face, reading: reading, label: label, uses24Hour: uses24Hour)
                .frame(width: side, height: side)
                .allowsHitTesting(false)
                .overlay {
                    // The ring stands off the tile, in the tile's own shape.
                    RoundedRectangle(cornerRadius: (side + 8) * FaceCanvas.cornerRadiusRatio, style: .continuous)
                        .strokeBorder(Color.accentColor, lineWidth: 2.5)
                        .padding(-4)
                        .opacity(isSelected ? 1 : 0)
                }
                .scaleEffect(isHovered && !isSelected ? 1.05 : 1)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.snappy(duration: 0.18), value: isHovered)
        .animation(.snappy(duration: 0.18), value: isSelected)
        .help("\(face.name) — \(face.style)")
        .accessibilityLabel("\(face.name), \(face.style)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct FaceTile: NSViewRepresentable {
    let face: WatchFace
    let reading: ClockReading
    let label: String
    let uses24Hour: Bool

    func makeNSView(context: Context) -> ClockFaceView {
        ClockFaceView(frame: .zero)
    }

    func updateNSView(_ view: ClockFaceView, context: Context) {
        view.show(face, reading: reading, label: label, uses24Hour: uses24Hour)
    }
}

private struct PlaceRow: View {
    let place: Place
    let time: String
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(place.name)
                        .font(.system(size: 13, weight: .medium))
                    Text(place.region.isEmpty ? "Time zone" : place.region)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(time)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(isSelected ? .primary : .secondary)
                    Text(place.offsetText())
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .monospacedDigit()
                .fixedSize()
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .opacity(isSelected ? 1 : 0)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                isSelected ? Color.accentColor.opacity(0.16) : .primary.opacity(isHovered ? 0.07 : 0),
                in: .rect(cornerRadius: 8)
            )
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
