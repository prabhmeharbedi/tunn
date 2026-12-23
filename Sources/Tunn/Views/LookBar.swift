import SwiftUI

/// One click changes the look. Shows the scenes, or the stages that go behind the cover and lyrics.
struct LookBar: View {
    @ObservedObject var settings: AppSettings
    let ink: Color
    let accent: Color
    let isLight: Bool
    let onPick: () -> Void

    /// The styles to go back to when switching between scenes and stages.
    @AppStorage("Tunn.lastScene") private var lastScene = LyricStyle.depth
    @AppStorage("Tunn.lastColumnStyle") private var lastColumnStyle = LyricStyle.classicKaraoke

    private var showsScenes: Bool { LyricStyle.scenes.contains(settings.lyricStyle) }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            bar(showsEveryLabel: true)
            // A narrow window shows icons only, with a label on the selected look.
            bar(showsEveryLabel: false)
        }
        .onAppear { remember(settings.lyricStyle) }
        .onChange(of: settings.lyricStyle) { remember($1) }
    }

    private func bar(showsEveryLabel: Bool) -> some View {
        HStack(spacing: 3) {
            if showsScenes {
                ForEach(LyricStyle.scenes) { style in
                    let isActive = settings.lyricStyle == style
                    item(style.shortName, style.icon, help: style.rawValue, isActive: isActive, showsLabel: showsEveryLabel || isActive) {
                        settings.lyricStyle = style
                    }
                }
                divider
                item("Stages", "rectangle.split.2x1", help: "Cover and lyrics side by side", isActive: false, showsLabel: showsEveryLabel) {
                    settings.lyricStyle = lastColumnStyle
                }
            } else {
                item("Scenes", "sparkles.tv", help: "Lyrics that fill the whole picture", isActive: false, showsLabel: showsEveryLabel) {
                    settings.lyricStyle = lastScene
                }
                divider
                ForEach(StageBackdropMode.allCases) { stage in
                    let isActive = settings.stageBackdrop == stage
                    item(stage.label, stage.icon, help: stage.label, isActive: isActive, showsLabel: showsEveryLabel || isActive) {
                        settings.stageBackdrop = stage
                    }
                }
            }
        }
        .padding(4)
        .liquidGlassCapsule(tint: isLight ? .white.opacity(0.45) : .black.opacity(0.22), interactive: true)
    }

    private var divider: some View {
        Capsule().fill(ink.opacity(0.2)).frame(width: 1, height: 16).padding(.horizontal, 3)
    }

    private func item(_ name: String, _ icon: String, help: String, isActive: Bool, showsLabel: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.spring(response: 0.30, dampingFraction: 0.85), action)
            onPick()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 11, weight: .semibold))
                if showsLabel {
                    Text(name).font(.system(size: 11.5, weight: isActive ? .semibold : .medium)).fixedSize()
                }
            }
            .foregroundStyle(isActive ? .white : ink.opacity(0.72))
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(isActive ? accent.opacity(isLight ? 0.85 : 0.48) : .clear, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    private func remember(_ style: LyricStyle) {
        if LyricStyle.scenes.contains(style) { lastScene = style } else { lastColumnStyle = style }
    }
}

private extension LyricStyle {
    var shortName: String {
        switch self {
        case .depth: return "Cover"
        case .constellation: return "Stars"
        case .wall: return "Wall"
        default: return rawValue
        }
    }

    var icon: String {
        switch self {
        case .depth: return "person.crop.rectangle"
        case .drift: return "wind"
        case .constellation: return "sparkles"
        case .wheel: return "dial.medium"
        case .wall: return "textformat.size"
        case .orbit: return "opticaldisc"
        case .flight: return "paperplane.fill"
        case .gravity: return "arrow.down.to.line"
        case .rain: return "cloud.rain.fill"
        case .concert: return "music.mic"
        case .sunset: return "sun.horizon.fill"
        case .window: return "macwindow"
        case .mosaic: return "square.grid.3x3.fill"
        case .echo: return "text.line.3.summary"
        default: return "quote.bubble"
        }
    }
}
