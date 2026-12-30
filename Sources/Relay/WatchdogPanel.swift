import AppKit
import SwiftUI
import WatchdogKit

/// Watchdog's settings and its Arm button, in a Liquid Glass panel that rises from its tile.
@MainActor
final class WatchdogPanelController: NSObject, NSWindowDelegate {
    private let rising: RisingPanel
    private let model: WatchdogModel

    init(model: WatchdogModel) {
        self.model = model
        let size = WatchdogPanelView.size
        let panel = KeyPanel(
            contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        rising = RisingPanel(panel: panel, size: size, takesKeyboard: true)
        super.init()

        let hosting = NSHostingView(
            rootView: WatchdogPanelView(model: model, onArm: { [weak self] in self?.arm() }))
        hosting.sizingOptions = []
        let glass = NSGlassEffectView()
        glass.style = .regular
        glass.cornerRadius = 26
        glass.contentView = hosting
        let root = NSView(frame: panel.contentLayoutRect)
        glass.frame = root.bounds
        glass.autoresizingMask = [.width, .height]
        root.addSubview(glass)
        panel.contentView = root
        panel.delegate = self
        panel.onCancel = { [weak self] in self?.hide() }
        rising.onChange = { [weak model] isOpen in if !isOpen { model?.stopRecording() } }
    }

    /// Arms Watchdog and gets out of the way, or stays open to say why it could not.
    func arm() {
        model.arm()
        if model.problem == nil { hide() }
    }

    func toggle(above anchor: NSRect?) {
        rising.toggle(above: anchor)
    }

    func hide() {
        rising.hide()
    }

    func windowDidResignKey(_ notification: Notification) {
        if !model.isChoosingFile { hide() }
    }
}

struct WatchdogPanelView: View {
    static let size = NSSize(width: 380, height: 470)

    @Bindable var model: WatchdogModel
    var onArm: () -> Void = {}

    private static let sounds: [(WatchdogSettings.Sound, String)] = [
        (.buzzer, "Buzzer"), (.siren, "Siren"), (.klaxon, "Klaxon"), (.bell, "Alarm Bell"), (.file, "Your Own Sound…"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Watchdog", systemImage: "lock.shield.fill").font(.title3.bold())
            Text(
                "Arm it before you step away. Any touch of the keyboard, mouse or trackpad sets off a loud alarm and covers the screen until your combo is typed."
            )
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)

            Divider()
            row("Unlock combo") {
                Text(model.isRecording ? "Press the keys…" : model.settings.combo?.display ?? "None")
                    .font(.body.monospaced()).foregroundStyle(model.settings.combo == nil ? .secondary : .primary)
                Button(model.isRecording ? "Cancel" : "Record") {
                    model.isRecording ? model.stopRecording() : model.record()
                }
            }
            row("Alarm") {
                Picker("Alarm", selection: $model.settings.sound) {
                    ForEach(Self.sounds, id: \.0) { Text($0.1).tag($0.0) }
                }
                .labelsHidden().fixedSize()
                Button("Play", systemImage: "play.fill") { model.preview() }.labelStyle(.iconOnly)
            }
            if model.settings.sound == .file {
                row("Sound file") {
                    Text(model.settings.filePath.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "None")
                        .lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                    Button("Choose…") { model.chooseFile() }
                }
            }
            row("Alarm volume") {
                Image(systemName: "speaker.fill").foregroundStyle(.secondary)
                Slider(value: $model.settings.volume, in: 0.1...1).frame(width: 150)
                Text("\(Int((model.settings.volume * 100).rounded()))%").monospacedDigit()
                    .frame(width: 40, alignment: .trailing)
            }
            row("Style") {
                ForEach(WatchdogStyle.allCases) { style in
                    let isChosen = model.settings.style == style.rawValue
                    Button {
                        model.settings.style = style.rawValue
                    } label: {
                        WatchdogFace(style: style, state: .armed).frame(width: 30, height: 30)
                            .padding(2)
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(isChosen ? Color.accentColor : .clear, lineWidth: 2))
                    }
                    .buttonStyle(.plain).help(style.name).accessibilityLabel(style.name)
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
                }
            }
            row("Wait before arming") {
                Picker("Wait before arming", selection: $model.settings.grace) {
                    ForEach([0, 5, 10, 30], id: \.self) { Text("\($0) s").tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            Divider()
            if let problem = model.problem {
                Text(problem).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button(action: onArm) {
                Text("Arm Watchdog").font(.headline).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).controlSize(.extraLarge)
            .disabled(model.settings.combo == nil)
            Text("Watchdog plays through the built-in speakers at this volume, even when the Mac is muted. Holding the power button still turns the Mac off.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .onChange(of: model.settings.sound) { _, sound in
            if sound == .file, model.settings.filePath == nil { model.chooseFile() }
        }
    }

    private func row<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 8) {
            Text(title)
            Spacer(minLength: 12)
            content()
        }
    }
}

/// Watchdog's tile in the Dock, in the chosen style: off, counting down while arming, armed
/// or ringing.
struct WatchdogTile: View {
    let model: WatchdogModel

    var body: some View {
        WatchdogFace(style: .named(model.settings.style), state: model.state, secondsLeft: model.secondsLeft)
            .accessibilityElement()
        .accessibilityLabel("Watchdog")
        .accessibilityValue(accessibilityValue)
    }

    private var accessibilityValue: String {
        switch model.state {
        case .off: "Off"
        case .arming: "Arming in \(model.secondsLeft) seconds"
        case .armed: "Armed"
        case .ringing: "Ringing"
        }
    }
}

/// `--render-watchdog <png>` draws the panel and the tile in each state, for checking the
/// layout without arming anything.
@MainActor
enum WatchdogPreview {
    static func write(to path: String) -> Bool {
        let isLight = CommandLine.arguments.contains("--light")
        // Nothing chosen here is saved.
        let model = WatchdogModel(defaults: nil)
        model.settings.combo = KeyCombo(keyCode: 2, modifiers: KeyCombo.control | KeyCombo.option | KeyCombo.command, display: "⌃⌥⌘D")
        model.settings.sound = .siren
        let states: [WatchdogState] = [.off, .arming(until: .distantFuture), .armed, .ringing]
        let content = HStack(alignment: .bottom, spacing: 24) {
            WatchdogPanelView(model: model)
                .background(Color(white: isLight ? 0.93 : 0.2), in: .rect(cornerRadius: 26))
            Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                ForEach(WatchdogStyle.allCases) { style in
                    GridRow {
                        Text(style.name).font(.caption).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                        ForEach(Array(states.enumerated()), id: \.offset) { _, state in
                            WatchdogFace(style: style, state: state, secondsLeft: 4).frame(width: 52, height: 52)
                        }
                    }
                }
            }
            WatchdogCover().frame(width: 640, height: 400)
        }
        .padding(20)
        .environment(\.colorScheme, isLight ? .light : .dark)
        _ = NSApplication.shared
        let hosting = NSHostingView(rootView: content)
        hosting.frame = NSRect(origin: .zero, size: hosting.fittingSize)
        let window = NSWindow(contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: isLight ? .aqua : .darkAqua)
        window.contentView = hosting
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        hosting.layoutSubtreeIfNeeded()
        guard let bitmap = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return false }
        hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else { return false }
        return (try? png.write(to: URL(fileURLWithPath: path))) != nil
    }
}
