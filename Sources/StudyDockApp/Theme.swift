import SwiftUI
import StudyDockCore

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

struct Theme: Identifiable, Equatable {
    let id: String
    let name: String
    let blurb: String
    let dark: Bool
    let paper: Color, card: Color, ink: Color, muted: Color, line: Color
    let accent: Color, soft: Color, onAccent: Color, hero: Color

    static let dock = Theme(id: "dock", name: "Classic Dock", blurb: "Warm paper and deep green", dark: false,
                            paper: Color(hex: 0xF7F5ED), card: .white, ink: Color(hex: 0x1F333B), muted: Color(hex: 0x6B7570), line: Color(hex: 0xDEE0D6),
                            accent: Color(hex: 0x386B52), soft: Color(hex: 0xD9EBCB), onAccent: .white, hero: Color(hex: 0x1F333B))
    static let ocean = Theme(id: "ocean", name: "Ocean", blurb: "Cool, clear blues", dark: false,
                             paper: Color(hex: 0xEEF6FA), card: .white, ink: Color(hex: 0x12303F), muted: Color(hex: 0x5A7785), line: Color(hex: 0xD3E3EB),
                             accent: Color(hex: 0x0E7FA8), soft: Color(hex: 0xCBE9F5), onAccent: .white, hero: Color(hex: 0x0F3A4F))
    static let sunrise = Theme(id: "sunrise", name: "Sunrise", blurb: "Peach and soft orange", dark: false,
                               paper: Color(hex: 0xFFF6EC), card: .white, ink: Color(hex: 0x3B2A20), muted: Color(hex: 0x857062), line: Color(hex: 0xF0DCC8),
                               accent: Color(hex: 0xCF5A24), soft: Color(hex: 0xFFDCC4), onAccent: .white, hero: Color(hex: 0x5A2E1A))
    static let lavender = Theme(id: "lavender", name: "Lavender", blurb: "Quiet purple", dark: false,
                                paper: Color(hex: 0xF6F3FB), card: .white, ink: Color(hex: 0x2D2640), muted: Color(hex: 0x756E8C), line: Color(hex: 0xE2DBF0),
                                accent: Color(hex: 0x6E56CF), soft: Color(hex: 0xE3DBFB), onAccent: .white, hero: Color(hex: 0x2D2640))
    static let midnight = Theme(id: "midnight", name: "Midnight", blurb: "Dark navy for late nights", dark: true,
                                paper: Color(hex: 0x0F1420), card: Color(hex: 0x1A2233), ink: Color(hex: 0xE8ECF5), muted: Color(hex: 0x93A0B8), line: Color(hex: 0x2A3550),
                                accent: Color(hex: 0x7AA2FF), soft: Color(hex: 0x24345C), onAccent: Color(hex: 0x0F1420), hero: Color(hex: 0x1E2A4A))
    static let graphite = Theme(id: "graphite", name: "Graphite", blurb: "Neutral dark with green", dark: true,
                                paper: Color(hex: 0x1C1C1E), card: Color(hex: 0x2A2A2D), ink: Color(hex: 0xF2F2F7), muted: Color(hex: 0xA0A0A8), line: Color(hex: 0x3C3C40),
                                accent: Color(hex: 0x4CD080), soft: Color(hex: 0x21402E), onAccent: Color(hex: 0x10221A), hero: Color(hex: 0x111113))

    static let all = [dock, ocean, sunrise, lavender, midnight, graphite]
    static let automaticID = "system"

    /// The palette every view reads. Set by `Themed` before its content is built.
    nonisolated(unsafe) static var current = dock

    static func resolve(_ id: String, systemDark: Bool) -> Theme {
        all.first { $0.id == id } ?? (systemDark ? graphite : dock)
    }
}

/// Applies the chosen theme to a window, sheet, or the menu bar panel.
struct Themed<Content: View>: View {
    @AppStorage("theme") private var themeID = Theme.automaticID
    @Environment(\.colorScheme) private var scheme
    @ViewBuilder var content: () -> Content

    var body: some View {
        let theme = Theme.resolve(themeID, systemDark: scheme == .dark)
        let _ = (Theme.current = theme)
        content()
            .id(theme.id)
            .tint(theme.accent)
            .foregroundStyle(theme.ink)
            .preferredColorScheme(themeID == Theme.automaticID ? nil : (theme.dark ? .dark : .light))
    }
}

enum DockStyle {
    static var ink: Color { Theme.current.ink }
    static var paper: Color { Theme.current.paper }
    static var card: Color { Theme.current.card }
    static var accent: Color { Theme.current.accent }
    static var soft: Color { Theme.current.soft }
    static var onAccent: Color { Theme.current.onAccent }
    static var muted: Color { Theme.current.muted }
    static var line: Color { Theme.current.line }
    static var hero: Color { Theme.current.hero }
    static var warning: Color { Theme.current.dark ? Color(hex: 0xFFB454) : Color(hex: 0xB85C00) }
    static var danger: Color { Theme.current.dark ? Color(hex: 0xFF7B72) : Color(hex: 0xC0392B) }
    static func color(_ kind: WorkKind) -> Color {
        let dark = Theme.current.dark
        switch kind {
        case .homework: return dark ? Color(hex: 0x6FD3A0) : Color(hex: 0x2F7A55)
        case .quiz: return dark ? Color(hex: 0xF2B36B) : Color(hex: 0xA85F22)
        case .test: return dark ? Color(hex: 0xB9A6FF) : Color(hex: 0x6B56B0)
        case .project: return dark ? Color(hex: 0x7CC0F5) : Color(hex: 0x2F6FA3)
        }
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var light = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(.subheadline, design: .rounded, weight: .semibold))
            .padding(.horizontal, 18).padding(.vertical, 11)
            .background(light ? DockStyle.soft : DockStyle.accent, in: RoundedRectangle(cornerRadius: 12))
            .foregroundStyle(light ? DockStyle.ink : DockStyle.onAccent)
            .modifier(ButtonResponse(pressed: configuration.isPressed, radius: 12))
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(.subheadline, design: .rounded, weight: .medium))
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(DockStyle.card, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(DockStyle.line, lineWidth: 1))
            .foregroundStyle(DockStyle.ink)
            .modifier(ButtonResponse(pressed: configuration.isPressed, radius: 10))
    }
}

struct ResponsiveButtonStyle: ButtonStyle {
    var radius: CGFloat = 10
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(RoundedRectangle(cornerRadius: radius))
            .modifier(ButtonResponse(pressed: configuration.isPressed, radius: radius))
    }
}

private struct ButtonResponse: ViewModifier {
    var pressed: Bool
    var radius: CGFloat
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    func body(content: Content) -> some View {
        content
            .overlay {
                RoundedRectangle(cornerRadius: radius)
                    .fill(DockStyle.ink.opacity(enabled ? (pressed ? 0.12 : hovered ? 0.06 : 0) : 0))
                    .allowsHitTesting(false)
            }
            .opacity(enabled ? 1 : 0.5)
            .scaleEffect(pressed && enabled && !reduceMotion ? 0.98 : 1)
            .onHover { hovered = $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovered)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.1), value: pressed)
    }
}

struct DockCard<Content: View>: View {
    var padding: CGFloat = 20
    @ViewBuilder var content: Content
    var body: some View {
        content.padding(padding).frame(maxWidth: .infinity, alignment: .leading)
            .background(DockStyle.card, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(DockStyle.line, lineWidth: 0.8))
    }
}

struct KindBadge: View {
    var kind: WorkKind
    var body: some View {
        Label(kind.title, systemImage: kind.symbol)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(DockStyle.color(kind))
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(DockStyle.color(kind).opacity(0.14), in: Capsule())
    }
}

/// A selectable pill. Used wherever a short list of choices replaces a dropdown.
struct Chip: View {
    var title: String
    var symbol: String?
    var selected: Bool
    var tint: Color?
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol { Image(systemName: symbol) }
                Text(title)
            }
            .font(.system(size: 12, weight: selected ? .semibold : .regular))
            .padding(.horizontal, 11).padding(.vertical, 7)
            .foregroundStyle(selected ? DockStyle.onAccent : DockStyle.ink)
            .background(selected ? (tint ?? DockStyle.accent) : DockStyle.card, in: Capsule())
            .overlay(Capsule().stroke(selected ? Color.clear : DockStyle.line, lineWidth: 1))
        }
        .buttonStyle(ResponsiveButtonStyle(radius: 20))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct SectionLabel: View {
    var text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased()).font(.system(size: 10, weight: .bold)).tracking(1.4).foregroundStyle(DockStyle.muted)
    }
}

struct Hint: View {
    var text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.caption).foregroundStyle(DockStyle.muted).fixedSize(horizontal: false, vertical: true)
    }
}

enum DueText {
    /// "Today, 5:00 PM" · "Tomorrow, 9:00 AM" · "Friday, 3:00 PM" · "Nov 30, 5:00 PM"
    static func string(_ date: Date, now: Date = Date()) -> String {
        let calendar = Calendar.current
        let time = date.formatted(date: .omitted, time: .shortened)
        if calendar.isDateInToday(date) { return "Today, \(time)" }
        if calendar.isDateInTomorrow(date) { return "Tomorrow, \(time)" }
        if calendar.isDateInYesterday(date) { return "Yesterday, \(time)" }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        if (2...6).contains(days) { return "\(date.formatted(.dateTime.weekday(.wide))), \(time)" }
        return "\(date.formatted(.dateTime.month(.abbreviated).day())), \(time)"
    }
}

extension ExportDestination {
    var symbol: String {
        switch self {
        case .calendar: return "calendar"
        case .reminders: return "checklist"
        case .none: return "tray"
        }
    }
    var shortTitle: String {
        switch self {
        case .calendar: return "Calendar"
        case .reminders: return "Reminders"
        case .none: return "Only StudyDock"
        }
    }
}

extension View {
    /// Standard sheet chrome: themed background, sensible size.
    func dockSheet(width: CGFloat = 600, height: CGFloat = 680) -> some View {
        Themed { self.frame(minWidth: 480, idealWidth: width, minHeight: 420, idealHeight: height).background(DockStyle.paper) }
    }
}
