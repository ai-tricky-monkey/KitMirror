import AppKit
import Observation
import SwiftUI

enum RelayAppearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: Self { self }
    var title: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }

    var name: NSAppearance.Name? {
        switch self {
        case .system: return nil
        case .light: return .aqua
        case .dark: return .darkAqua
        }
    }
}

enum RelayTint: String, CaseIterable, Identifiable {
    case system, ocean, jade, violet, rose, amber, graphite
    var id: Self { self }
    var title: String {
        switch self {
        case .system: return "系统"
        case .ocean: return "海蓝"
        case .jade: return "松绿"
        case .violet: return "紫藤"
        case .rose: return "玫瑰"
        case .amber: return "琥珀"
        case .graphite: return "石墨"
        }
    }

    func color(dark: Bool) -> Color {
        switch self {
        case .system: return .accentColor
        case .ocean: return dark ? Color(red: 0.31, green: 0.68, blue: 1) : Color(red: 0.03, green: 0.39, blue: 0.83)
        case .jade: return dark ? Color(red: 0.26, green: 0.82, blue: 0.67) : Color(red: 0.01, green: 0.48, blue: 0.39)
        case .violet: return dark ? Color(red: 0.72, green: 0.57, blue: 1) : Color(red: 0.45, green: 0.28, blue: 0.86)
        case .rose: return dark ? Color(red: 1, green: 0.47, blue: 0.63) : Color(red: 0.79, green: 0.16, blue: 0.36)
        case .amber: return dark ? Color(red: 1, green: 0.70, blue: 0.24) : Color(red: 0.72, green: 0.36, blue: 0.02)
        case .graphite: return dark ? Color(white: 0.76) : Color(white: 0.35)
        }
    }
}

enum RelayDensity: String, CaseIterable, Identifiable {
    case regular, compact
    var id: Self { self }
    var title: String { self == .regular ? "标准" : "紧凑" }
    var rowHeight: CGFloat { self == .regular ? 42 : 33 }
    var groupHeight: CGFloat { self == .regular ? 65 : 53 }
}

/// Local to this Mac. Never part of the encrypted scope or a transfer request.
@MainActor @Observable final class AppearancePreferences {
    private let defaults: UserDefaults?
    var appearance: RelayAppearance { didSet { defaults?.set(appearance.rawValue, forKey: "relay.appearance") } }
    var tint: RelayTint { didSet { defaults?.set(tint.rawValue, forKey: "relay.tint") } }
    var density: RelayDensity { didSet { defaults?.set(density.rawValue, forKey: "relay.density") } }
    var reduceMotion: Bool { didSet { defaults?.set(reduceMotion, forKey: "relay.reduceMotion") } }

    init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
        appearance = defaults?.string(forKey: "relay.appearance").flatMap(RelayAppearance.init) ?? .system
        tint = defaults?.string(forKey: "relay.tint").flatMap(RelayTint.init) ?? .system
        density = defaults?.string(forKey: "relay.density").flatMap(RelayDensity.init) ?? .regular
        reduceMotion = defaults?.bool(forKey: "relay.reduceMotion") ?? false
    }

    var isDefault: Bool { appearance == .system && tint == .system && density == .regular && !reduceMotion }
    func reset() { appearance = .system; tint = .system; density = .regular; reduceMotion = false }
}

struct RelayStyle {
    var accent = Color.accentColor
    var density = RelayDensity.regular
    var reduceMotion = false
    var increasedContrast = false
    var movement: Animation? { reduceMotion ? nil : .snappy(duration: 0.19, extraBounce: 0) }
    var feedback: Animation? { reduceMotion ? nil : .easeOut(duration: 0.12) }
    var selection: Color { accent.opacity(increasedContrast ? 0.17 : 0.085) }
    var outline: Color { Color.primary.opacity(increasedContrast ? 0.35 : 0.11) }
}

private struct RelayStyleKey: EnvironmentKey { static let defaultValue = RelayStyle() }
extension EnvironmentValues {
    var relay: RelayStyle {
        get { self[RelayStyleKey.self] }
        set { self[RelayStyleKey.self] = newValue }
    }
}

struct RelayTheme: ViewModifier {
    let preferences: AppearancePreferences
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var systemMotion

    func body(content: Content) -> some View {
        let style = RelayStyle(accent: preferences.tint.color(dark: scheme == .dark),
                               density: preferences.density,
                               reduceMotion: preferences.reduceMotion || systemMotion,
                               increasedContrast: contrast == .increased)
        content
            .environment(preferences)
            .environment(\.relay, style)
            .tint(style.accent)
            .onChange(of: preferences.appearance, initial: true) { _, choice in
                // The app appearance also covers title bars, AppKit search and sheets.
                let name = choice.name
                if NSApp.appearance?.name != name { NSApp.appearance = name.flatMap(NSAppearance.init(named:)) }
            }
    }
}
