import AppKit
import LiveSetCore
import SwiftUI

/// Colours from the cartbox-carton palette, with its bright red-orange as the accent.
enum Theme {
    static let background = Color(hex: 0x282624)
    static let sidebar = Color(hex: 0x32302F)
    static let surface = Color(hex: 0x3C3836)
    static let raised = Color(hex: 0x46413E)
    static let line = Color(hex: 0x504945)
    static let footer = Color(hex: 0x2C2A28)
    static let footerHeight: CGFloat = 72
    /// The hidden title bar's row: the traffic lights are centred in it and take this much width.
    static let titleRowHeight: CGFloat = 52
    static let trafficLightsWidth: CGFloat = 96

    static let text = Color(hex: 0xEBDBB2)
    static let secondary = Color(hex: 0xA89984)
    static let tertiary = Color(hex: 0x7C6F64)

    static let accent = Color(hex: 0xFF7059)
    static let accentDeep = Color(hex: 0xE25D51)
    static let warning = Color(hex: 0xFABD2F)
    static let success = Color(hex: 0x8EC07C)

    static let teal = Color(hex: 0x7ABCC5)
    static let amber = Color(hex: 0xD79921)
    static let red = Color(hex: 0xE25D51)
    static let purple = Color(hex: 0xB4A7D6)
    static let green = Color(hex: 0x8EC07C)
    static let pink = Color(hex: 0xD3869B)
    static let off = Color(hex: 0x665C54)

    static let radius: CGFloat = 14
    static let smallRadius: CGFloat = 9

    /// A stable colour per return track: by name for the usual ones, otherwise by position.
    static func color(forReturn name: String, in returns: [String]) -> Color {
        let lower = name.lowercased()
        let named: [(String, Color)] = [("guide", teal), ("click", amber), ("drum", red), ("bass", purple), ("guitar", green), ("key", pink)]
        if let match = named.first(where: { lower.contains($0.0) }) { return match.1 }
        let cycle = [teal, amber, red, purple, green, pink]
        return cycle[(returns.firstIndex(of: name) ?? 0) % cycle.count]
    }

    static func color(for outcome: Outcome?, returns: [String]) -> Color {
        switch outcome {
        case .send(let name): return color(forReturn: name, in: returns)
        case .off, .skip: return off
        case nil: return warning
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

// MARK: - Shared pieces

/// The big orange call to action.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(isEnabled ? Color(hex: 0x282624) : Theme.tertiary)
            .padding(.horizontal, 22)
            .padding(.vertical, 11)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(isEnabled ? (configuration.isPressed ? Theme.accentDeep : Theme.accent) : Theme.raised)
            )
            .shadow(color: isEnabled ? Theme.accent.opacity(0.35) : .clear, radius: 10, y: 3)
            .contentShape(Rectangle())
    }
}

/// A quiet rounded button on a dark surface.
struct SoftButtonStyle: ButtonStyle {
    var tint: Color = Theme.text

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(tint)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: Theme.smallRadius, style: .continuous)
                    .fill(configuration.isPressed ? Theme.line : Theme.raised)
            )
            .contentShape(Rectangle())
    }
}

/// A small label such as a key or tempo.
struct Tag: View {
    let text: String
    var color: Color = Theme.secondary
    var icon: String?

    var body: some View {
        HStack(spacing: 3) {
            if let icon { Image(systemName: icon).font(.system(size: 9, weight: .bold)) }
            Text(text)
        }
        .font(.system(size: 11, weight: .semibold, design: .rounded))
        .foregroundStyle(color)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Capsule().fill(color.opacity(0.14)))
    }
}

/// Lets the window move by dragging its background, since the title bar is hidden.
struct WindowConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            guard let window = view.window else { return }
            window.isMovableByWindowBackground = true
            window.backgroundColor = NSColor(Theme.background)
            // An empty unified toolbar gives the taller title row, with the window buttons inset like in Safari or Notes.
            if window.toolbar == nil {
                window.toolbar = NSToolbar(identifier: "main")
                window.toolbarStyle = .unified
                window.titleVisibility = .hidden
                window.titlebarAppearsTransparent = true
                window.titlebarSeparatorStyle = .none
            }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

extension View {
    /// The bottom bar on both sides of the window: same height, colour and top line, so they read as one band.
    func footerBand() -> some View {
        frame(height: Theme.footerHeight)
            .frame(maxWidth: .infinity)
            .background(Theme.footer)
            .overlay(alignment: .top) { Rectangle().fill(Theme.line.opacity(0.45)).frame(height: 1) }
    }
}

/// Switches the enclosing scroll view to thin overlay scrollers with no track, even when a mouse is connected.
struct OverlayScrollers: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = Probe()
        view.frame = .zero
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    final class Probe: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            apply()
            // macOS resets the style when the mouse or trackpad setting changes.
            NotificationCenter.default.addObserver(self, selector: #selector(styleChanged),
                                                   name: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil)
        }

        @objc private func styleChanged() { apply() }

        private func apply() {
            DispatchQueue.main.async { [weak self] in
                guard let scrollView = self?.enclosingScrollView else { return }
                scrollView.scrollerStyle = .overlay
                scrollView.drawsBackground = false
            }
        }
    }
}

/// A rounded keyboard-focus ring in the theme's colours, in place of the system's square one.
/// Applied to the button itself: focus isn't reported inside a ButtonStyle.
struct FocusRing: ViewModifier {
    let radius: CGFloat
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content
            .focused($focused)
            .overlay(
                RoundedRectangle(cornerRadius: radius + 4, style: .continuous)
                    .strokeBorder(Theme.text.opacity(focused ? 0.8 : 0), lineWidth: 2)
                    .padding(-4)
                    .animation(.easeOut(duration: 0.15), value: focused)
                    .allowsHitTesting(false)
            )
    }
}

extension View {
    func primaryButton() -> some View {
        buttonStyle(PrimaryButtonStyle()).modifier(FocusRing(radius: 11))
    }

    func softButton(tint: Color = Theme.text) -> some View {
        buttonStyle(SoftButtonStyle(tint: tint)).modifier(FocusRing(radius: Theme.smallRadius))
    }

    /// Hides the system focus ring where our own styles draw one (macOS 14 and later).
    @ViewBuilder func themedFocus() -> some View {
        if #available(macOS 14.0, *) { focusEffectDisabled() } else { self }
    }
}
