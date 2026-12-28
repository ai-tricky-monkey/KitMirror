import SwiftUI

struct AppearanceView: View {
    @Environment(AppearancePreferences.self) private var preferences
    @Environment(\.relay) private var style
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var systemMotion

    var body: some View {
        @Bindable var preferences = preferences
        VStack(alignment: .leading, spacing: 19) {
            HStack(spacing: 16) {
                ForEach(RelayAppearance.allCases) { choice in
                    appearanceTile(choice)
                }
            }
            Panel {
                HStack {
                    Text("强调色")
                    Spacer()
                    ForEach(RelayTint.allCases) { tint in swatch(tint) }
                }
                Divider()
                HStack {
                    Text("列表密度")
                    Spacer()
                    Picker("列表密度", selection: $preferences.density) {
                        ForEach(RelayDensity.allCases) { density in
                            Text(density.title).tag(density)
                        }
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 194)
                    .accessibilityLabel("列表密度")
                    .help("调整应用配置、软件、Skills 和 Profiles 的行距")
                }
                Divider()
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("减少动态效果")
                        Text(systemMotion ? "已按 macOS 辅助功能设置减少动态效果" : "关闭切换方向、展开列表和按钮反馈的过渡动画")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("减少动态效果", isOn: Binding(
                        get: { systemMotion || preferences.reduceMotion },
                        set: { preferences.reduceMotion = $0 }
                    )).labelsHidden().toggleStyle(.switch).disabled(systemMotion)
                }
            }
            HStack {
                Label("立即生效，仅保存在这台 Mac", systemImage: "laptopcomputer")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("恢复默认外观") { preferences.reset() }
                    .disabled(preferences.isDefault)
            }
        }
        .padding(24)
        .frame(width: 522)
        .navigationTitle("外观")
        .accessibilityIdentifier("appearance.settings")
    }

    private func appearanceTile(_ choice: RelayAppearance) -> some View {
        let selected = preferences.appearance == choice
        return Button { preferences.appearance = choice } label: {
            VStack(spacing: 10) {
                DesktopSample(mode: choice, tint: preferences.tint)
                    .frame(height: 92)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(.black.opacity(0.14))
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(selected ? style.accent : .clear, lineWidth: 2.5).padding(-4)
                    }
                HStack(spacing: 4) {
                    if selected { Image(systemName: "checkmark").foregroundStyle(style.accent).fontWeight(.bold) }
                    Text(choice.title).fontWeight(selected ? .semibold : .regular)
                }.frame(height: 17)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(RelayButtonStyle())
        .accessibilityLabel(Text(choice.title)).accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("appearance.mode." + choice.rawValue)
    }

    private func swatch(_ tint: RelayTint) -> some View {
        let selected = tint == preferences.tint
        let color = tint.color(dark: scheme == .dark)
        return Button { preferences.tint = tint } label: {
            ZStack {
                if tint == .system {
                    Circle().fill(AngularGradient(colors: [.red,.orange,.yellow,.green,.teal,.blue,.purple,.pink,.red],
                                                 center: .center))
                } else {
                    Circle().fill(color)
                }
                if selected {
                    Circle().strokeBorder(style.accent, lineWidth: 2).padding(-3.5)
                    Image(systemName: "checkmark").font(.system(size: 11, weight: .bold))
                        .foregroundStyle(scheme == .dark && tint != .system ? Color.black : Color.white)
                        .shadow(color: .black.opacity(0.3), radius: 1)
                }
            }
            .frame(width: 21, height: 21)
            .padding(4).contentShape(Circle())
        }.buttonStyle(RelayButtonStyle())
            .help(tint.title).accessibilityLabel(Text("强调色，" + tint.title))
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier("appearance.tint." + tint.rawValue)
    }
}

/// An illustration of the active theme. Both halves use exactly the same window geometry.
private struct DesktopSample: View {
    let mode: RelayAppearance
    let tint: RelayTint

    var body: some View {
        ZStack {
            scene(dark: mode == .dark)
            if mode == .system {
                scene(dark: true).mask {
                    HStack(spacing: 0) { Color.clear; Color.black }
                }
            }
        }.accessibilityHidden(true)
    }

    private func scene(dark: Bool) -> some View {
        let color = tint.color(dark: dark)
        let ink = dark ? Color.white : Color.black
        return ZStack {
            LinearGradient(colors: dark ? [Color(red: 0.08, green: 0.10, blue: 0.26), color.opacity(0.64)] :
                            [Color(red: 0.73, green: 0.91, blue: 1), color.opacity(0.7)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Ellipse().fill(color.opacity(0.52)).frame(width: 204, height: 68)
                .rotationEffect(.degrees(-27)).offset(y: 26)
            Ellipse().fill(.white.opacity(dark ? 0.10 : 0.27)).frame(width: 201, height: 50)
                .rotationEffect(.degrees(-29)).offset(x: 36, y: 23)
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 2) {
                        ForEach([Color.red, .yellow, .green], id: \.self) { dot in
                            Circle().fill(dot).frame(width: 4, height: 4)
                        }
                    }
                    RoundedRectangle(cornerRadius: 2).fill(color).frame(height: 7)
                    Capsule().fill(ink.opacity(0.22)).frame(width: 17, height: 3)
                    Capsule().fill(ink.opacity(0.16)).frame(width: 22, height: 3)
                    Spacer(minLength: 0)
                }
                .padding(6).frame(width: 37)
                .background(dark ? Color(white: 0.19).opacity(0.94) : Color(white: 0.94).opacity(0.92))
                VStack(alignment: .leading, spacing: 6) {
                    Capsule().fill(ink.opacity(0.55)).frame(width: 23, height: 4)
                    ForEach(0..<3) { i in
                        HStack(spacing: 5) {
                            RoundedRectangle(cornerRadius: 1.5).fill(i == 1 ? ink.opacity(0.18) : color)
                                .frame(width: 6, height: 6)
                            Capsule().fill(ink.opacity(0.2)).frame(height: 3)
                        }
                    }
                }
                .padding(8).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(dark ? Color(white: 0.12) : .white)
            }.frame(width: 103, height: 63)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(ink.opacity(0.16), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
        }.frame(width: 147, height: 92)
    }
}
