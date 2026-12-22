import AppKit
import SwiftUI

/// Colors for lights. Red, green and blue go from 0 to 1.
struct HueColor: Equatable {
    let red: Double
    let green: Double
    let blue: Double

    init(red: Double, green: Double, blue: Double) {
        self.red = red.clamped(to: 0...1)
        self.green = green.clamped(to: 0...1)
        self.blue = blue.clamped(to: 0...1)
    }

    /// Lights look washed out in pale colors, so album colors are made fuller and are never close to black.
    init(_ color: Color) {
        let rgb = NSColor(color).usingColorSpace(.sRGB) ?? .white
        let vivid = NSColor(hue: rgb.hueComponent, saturation: rgb.saturationComponent < 0.08 ? rgb.saturationComponent : min(1, rgb.saturationComponent * 1.35 + 0.1),
                            brightness: 1, alpha: 1).usingColorSpace(.sRGB) ?? .white
        self.init(red: vivid.redComponent, green: vivid.greenComponent, blue: vivid.blueComponent)
    }

    func scaled(_ amount: Double) -> HueColor { HueColor(red: red * amount, green: green * amount, blue: blue * amount) }

    func mixed(with other: HueColor, _ amount: Double) -> HueColor {
        HueColor(red: red + (other.red - red) * amount, green: green + (other.green - green) * amount, blue: blue + (other.blue - blue) * amount)
    }

    /// Flashing saturated red is the riskiest color for people with photosensitive epilepsy.
    var isStrongRed: Bool { red > 0.5 && red / max(red + green + blue, 0.001) >= 0.8 }

    /// The CIE color point that the bridge's commands use. The bridge moves it to the nearest color a lamp can show.
    var point: (x: Double, y: Double) {
        func linear(_ value: Double) -> Double { value > 0.04045 ? pow((value + 0.055) / 1.055, 2.4) : value / 12.92 }
        let r = linear(red), g = linear(green), b = linear(blue)
        let x = r * 0.664511 + g * 0.154324 + b * 0.162028
        let y = r * 0.283881 + g * 0.668433 + b * 0.047685
        let z = r * 0.000088 + g * 0.072310 + b * 0.986039
        let sum = x + y + z
        return sum > 0.0001 ? (x / sum, y / sum) : (0.3127, 0.3290)
    }
}
