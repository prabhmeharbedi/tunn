import SwiftUI

/// Draws something blurry on a small canvas and enlarges it. It looks the same and costs a fraction of the pixels.
struct SoftCanvas: View {
    /// How much smaller the canvas is than the picture. 1 keeps every pixel.
    let shrink: CGFloat
    var blur: CGFloat = 0
    let draw: (inout GraphicsContext, CGSize) -> Void

    var body: some View {
        GeometryReader { geo in
            Canvas { context, _ in
                context.scaleBy(x: 1 / shrink, y: 1 / shrink)
                draw(&context, geo.size)
            }
            .frame(width: max(1, geo.size.width / shrink), height: max(1, geo.size.height / shrink))
            .blur(radius: blur / shrink)
            .scaleEffect(shrink, anchor: .topLeading)
        }
    }

    /// The more something is blurred, the smaller it can be drawn.
    static func shrink(forBlur blur: CGFloat) -> CGFloat {
        blur >= 12 ? 4 : (blur >= 4 ? 2 : 1)
    }
}
