import SwiftUI

/// A small still of each lyric style for the settings picker.
struct LyricStyleThumbnail: View {
    let style: LyricStyle
    let pal: AlbumPalette
    let uiInk: Color

    var body: some View {
        switch style {
        case .ship3D:
            VStack(alignment: .leading, spacing: 2) {
                Text("Feel the beat").font(.system(size: 7, weight: .medium)).foregroundStyle(uiInk.opacity(0.35))
                Text("In my prime").font(.system(size: 11, weight: .heavy)).foregroundStyle(uiInk)
                    .shadow(color: pal.accent.opacity(0.7), radius: 5)
            }
            .rotation3DEffect(.degrees(14), axis: (x: 0, y: 1, z: 0))

        case .messages:
            VStack(spacing: 4) {
                HStack {
                    Text("feel it").font(.system(size: 7)).foregroundStyle(uiInk.opacity(0.65))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(uiInk.opacity(0.14), in: Capsule())
                    Spacer()
                }
                HStack {
                    Spacer()
                    Text("In my prime").font(.system(size: 8.5, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(LinearGradient(colors: [pal.primary, pal.secondary], startPoint: .leading, endPoint: .trailing), in: Capsule())
                }
            }

        case .fisheye:
            VStack(spacing: 1.5) {
                Text("before").font(.system(size: 6.5)).foregroundStyle(uiInk.opacity(0.30))
                Text("IN MY PRIME").font(.system(size: 11.5, weight: .black)).foregroundStyle(uiInk)
                Text("next line").font(.system(size: 6.5)).foregroundStyle(uiInk.opacity(0.30))
            }

        case .depth, .drift, .constellation, .wheel, .wall, .orbit, .flight, .gravity, .rain, .concert, .sunset, .window, .mosaic, .echo:
            if let scene = style.scene { SceneThumbnail(scene: scene, palette: pal) }
        case .classicKaraoke:
            VStack(alignment: .leading, spacing: 2.5) {
                Text("Dabb naal jhoolda").font(.system(size: 6.5)).foregroundStyle(uiInk.opacity(0.28))
                HStack(spacing: 3) {
                    Text("I know").font(.system(size: 9.5, weight: .bold)).foregroundStyle(uiInk)
                    Text("prime").font(.system(size: 9.5, weight: .bold)).foregroundStyle(pal.accent)
                }
                Text("Tell me I'm the one").font(.system(size: 6.5)).foregroundStyle(uiInk.opacity(0.32))
            }

        case .glassPill:
            HStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 3).fill(LinearGradient(colors: [pal.primary, pal.secondary], startPoint: .top, endPoint: .bottom)).frame(width: 12, height: 12)
                Text("In my prime").font(.system(size: 8.5, weight: .semibold)).foregroundStyle(uiInk)
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(uiInk.opacity(0.14), in: Capsule())

        case .editorialSerif:
            VStack(alignment: .leading, spacing: 2) {
                Text("NOW PLAYING").font(.system(size: 5.5, weight: .bold, design: .monospaced)).tracking(1.2).foregroundStyle(pal.accent)
                Text("In my prime").font(.system(size: 12, weight: .regular, design: .serif)).italic().foregroundStyle(uiInk)
            }

        case .typewriter:
            HStack(spacing: 2) {
                Text("in_my_prime").font(.system(size: 8.5, weight: .medium, design: .monospaced)).foregroundStyle(uiInk)
                Rectangle().fill(pal.accent).frame(width: 2, height: 10)
            }
            .padding(.horizontal, 7).padding(.vertical, 4)
            .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 5))

        case .cinematicSubtitles:
            Text("I know I'm in my prime")
                .font(.system(size: 8, weight: .medium))
                .foregroundStyle(Color(red: 0.99, green: 0.96, blue: 0.88))
                .padding(.horizontal, 7).padding(.vertical, 3)
                .background(Color.black.opacity(0.68), in: RoundedRectangle(cornerRadius: 4))

        case .neonGlow:
            Text("IN MY PRIME")
                .font(.system(size: 11, weight: .black, design: .rounded))
                .foregroundStyle(.white)
                .shadow(color: pal.primary, radius: 6)
                .shadow(color: pal.accent, radius: 3, x: -1, y: 0)

        case .posterEditorial:
            ZStack(alignment: .leading) {
                Text("02:14")
                    .font(.system(size: 20, weight: .ultraLight, design: .serif)).italic()
                    .foregroundStyle(uiInk.opacity(0.12))
                Text("In my prime")
                    .font(.system(size: 11.5, weight: .semibold, design: .serif)).italic()
                    .foregroundStyle(uiInk)
            }
        }
    }
}

/// The real scene, standing still in the middle of a short line.
private struct SceneThumbnail: NSViewRepresentable {
    let scene: LyricScene.Type
    let palette: AlbumPalette
    @ObservedObject private var covers = SceneCovers.shared

    private static let time = 1.62
    private static let lines = [SceneLine(start: 0, end: 2.4, words: [
        SceneWord(text: "Sing", start: 0.1, end: 0.6, symbol: nil),
        SceneWord(text: "it", start: 0.6, end: 1, symbol: nil),
        SceneWord(text: "loud", start: 1, end: 1.6, symbol: nil)
    ])]

    func makeNSView(context: Context) -> SceneHostView {
        let view = ThumbnailHost(frame: .zero)
        view.moment = { SceneMoment(time: Self.time) }
        return view
    }

    func updateNSView(_ view: SceneHostView, context: Context) {
        (view as? ThumbnailHost)?.make = { [scene, palette, cover = covers.cover] host in
            host.show(scene, on: SceneStage(
                size: host.bounds.size, scale: 2, songID: "thumbnail", title: "", artist: "", lines: Self.lines,
                palette: ScenePalette(palette), textScale: 1.3, cover: cover, reducesMotion: true
            ))
        }
    }

    private final class ThumbnailHost: SceneHostView {
        var make: ((SceneHostView) -> Void)? { didSet { make?(self) } }
        override func layout() {
            super.layout()
            make?(self)
        }
    }
}
