import SwiftUI
import WatchdogKit

/// The looks Watchdog's tile can wear, chosen in its panel, as the other pieces have styles.
enum WatchdogStyle: String, CaseIterable, Identifiable {
    case relay, glass, terminal, lamp, display, grotesk

    var id: String { rawValue }

    var name: String {
        switch self {
        case .relay: "Relay"
        case .glass: "Glass"
        case .terminal: "Terminal"
        case .lamp: "Lamp"
        case .display: "Display"
        case .grotesk: "Grotesk"
        }
    }

    static func named(_ id: String) -> WatchdogStyle { WatchdogStyle(rawValue: id) ?? .relay }
}

/// One tile in one style and state, drawn to fill a square.
struct WatchdogFace: View {
    let style: WatchdogStyle
    let state: WatchdogState
    /// The countdown, while arming.
    var secondsLeft = 0

    var body: some View {
        GeometryReader { geometry in
            let side = min(geometry.size.width, geometry.size.height)
            face(side)
                .frame(width: side, height: side)
                .clipShape(RoundedRectangle(cornerRadius: side * 0.225, style: .continuous))
                .frame(width: geometry.size.width, height: geometry.size.height)
        }
    }

    /// Grey, amber, green and red for off, arming, armed and ringing.
    private var tint: Color {
        switch state {
        case .off: Color(white: 0.5)
        case .arming: .orange
        case .armed: .green
        case .ringing: .red
        }
    }

    /// "OFF", the countdown, "ON" or "ALARM".
    private var word: String {
        switch state {
        case .off: "OFF"
        case .arming: "\(secondsLeft)"
        case .armed: "ON"
        case .ringing: "ALARM"
        }
    }

    private var isArming: Bool {
        if case .arming = state { return true }
        return false
    }

    @ViewBuilder private func face(_ side: CGFloat) -> some View {
        switch style {
        case .relay:
            ZStack {
                Rectangle().fill(tint.gradient)
                symbol(side * 0.56, countdown: side * 0.5).foregroundStyle(.white)
            }
        case .glass:
            // No ground of its own: it sits on the Dock's glass.
            symbol(side * 0.6, countdown: side * 0.52).foregroundStyle(state == .off ? Color.primary.opacity(0.7) : tint)
        case .terminal:
            ZStack(alignment: .topLeading) {
                Color(white: 0.06)
                Text(">_").font(.system(size: side * 0.18, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color.green.opacity(0.55)).padding(side * 0.1)
                Text(word).font(.system(size: side * (word.count > 3 ? 0.21 : 0.32), weight: .bold, design: .monospaced))
                    .foregroundStyle(state == .off ? Color.green.opacity(0.45) : tint)
                    .frame(maxWidth: .infinity, maxHeight: .infinity).offset(y: side * 0.08)
            }
        case .lamp:
            // A jewel lamp on a dark plate, lit while Watchdog is on.
            ZStack {
                LinearGradient(colors: [Color(white: 0.3), Color(white: 0.12)], startPoint: .top, endPoint: .bottom)
                Circle()
                    .fill(
                        RadialGradient(
                            colors: state == .off ? [Color(white: 0.45), Color(white: 0.2)] : [.white, tint, tint.opacity(0.6)],
                            center: UnitPoint(x: 0.4, y: 0.35), startRadius: 0, endRadius: side * 0.3))
                    .frame(width: side * 0.52, height: side * 0.52)
                    .shadow(color: state == .off ? .clear : tint.opacity(0.9), radius: side * 0.12)
                    .overlay(Circle().strokeBorder(Color(white: 0.55), lineWidth: side * 0.04))
                if isArming {
                    Text(word).font(.system(size: side * 0.26, weight: .heavy, design: .rounded)).foregroundStyle(.black.opacity(0.75))
                }
            }
        case .display:
            // A liquid-crystal panel.
            ZStack {
                Color(red: 0.6, green: 0.68, blue: 0.54)
                RoundedRectangle(cornerRadius: side * 0.08).strokeBorder(Color.black.opacity(0.25), lineWidth: side * 0.05)
                    .padding(side * 0.08)
                Text(word).font(.system(size: side * (word.count > 3 ? 0.22 : 0.34), weight: .semibold, design: .monospaced))
                    .foregroundStyle(Color(white: 0.08).opacity(state == .off ? 0.45 : 0.9))
            }
        case .grotesk:
            // Swiss type: one bold word and a bar of colour.
            ZStack(alignment: .bottom) {
                Color.white
                Text(state == .off ? "Off" : state == .armed ? "On" : state == .ringing ? "Alarm" : word)
                    .font(.system(size: side * (state == .ringing ? 0.24 : 0.36), weight: .black))
                    .foregroundStyle(.black).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(side * 0.1)
                tint.frame(height: side * 0.16)
            }
        }
    }

    @ViewBuilder private func symbol(_ size: CGFloat, countdown: CGFloat) -> some View {
        if isArming {
            Text(word).font(.system(size: countdown, weight: .bold, design: .rounded)).monospacedDigit()
        } else {
            Image(systemName: state == .ringing ? "exclamationmark.shield.fill" : "lock.shield.fill").font(.system(size: size))
        }
    }
}
