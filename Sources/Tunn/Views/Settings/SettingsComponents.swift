import SwiftUI

/// Colors shared by every settings tab, so light and dark stay readable.
struct SettingsTheme {
    let palette: AlbumPalette
    let isLight: Bool

    var ink: Color { isLight ? Color(white: 0.10) : .white }
    var control: Color { ink.opacity(0.08) }
    var selection: Color { palette.primary.opacity(0.42) }
}

struct SettingsCard<Content: View>: View {
    let title: String
    let theme: SettingsTheme
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .bold))
                .tracking(1.4)
                .foregroundStyle(theme.ink.opacity(0.62))
                .accessibilityAddTraits(.isHeader)
                .accessibilityLabel(title)
            content()
        }
        .font(.system(size: 12.5, weight: .medium))
        .foregroundStyle(theme.ink)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.ink.opacity(0.055), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(theme.ink.opacity(0.10), lineWidth: 0.8))
    }
}

struct SettingsSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var suffix = ""
    var decimals = 0
    let theme: SettingsTheme

    private var formatted: String { String(format: "%.\(decimals)f%@", value, suffix) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.caption.weight(.medium))
                Spacer()
                Text(formatted)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(theme.ink.opacity(0.62))
            }
            .accessibilityHidden(true)
            Slider(value: $value, in: range)
                .tint(theme.palette.primary)
                .accessibilityLabel(title)
                .accessibilityValue(formatted)
        }
    }
}

/// A grid of mutually exclusive choices. The chosen option's description appears underneath.
struct SettingsChoiceGrid<Option: Identifiable & Equatable>: View {
    let options: [Option]
    @Binding var selection: Option
    var columns = 2
    let theme: SettingsTheme
    let label: (Option) -> String
    var icon: (Option) -> String? = { _ in nil }
    var detail: (Option) -> String? = { _ in nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: columns), spacing: 6) {
                ForEach(options) { option in
                    button(for: option)
                }
            }
            if let text = detail(selection) {
                Text(text)
                    .font(.caption)
                    .foregroundStyle(theme.ink.opacity(0.65))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func button(for option: Option) -> some View {
        let active = option == selection
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return Button {
            withAnimation(.easeInOut(duration: 0.2)) { selection = option }
        } label: {
            HStack(spacing: 6) {
                if let name = icon(option) {
                    Image(systemName: name).font(.system(size: 11, weight: .semibold))
                }
                Text(label(option))
                    .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(theme.ink.opacity(active ? 1 : 0.75))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .padding(.horizontal, 6)
            .background(active ? theme.selection : theme.control, in: shape)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

struct SettingsPillButton: View {
    let title: String
    let theme: SettingsTheme
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(theme.ink)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(theme.ink.opacity(0.10), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Label on the left, switch on the right, so a column of switches lines up.
struct SettingsToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.label
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityHidden(true)
            Spacer(minLength: 12)
            Toggle(isOn: configuration.$isOn) { configuration.label }
                .labelsHidden()
                .toggleStyle(.switch)
        }
    }
}
