import Foundation

public enum MathColorSpace: String, Codable, Sendable, CaseIterable {
    case rgb, hsv, okhsv, oklab, oklch
}

/// A color is a structured value, not a scalar. Components retain the user's
/// inputs. Render channels are transfer-encoded sRGB in 0...1; opacity belongs
/// to the graph style. Axiom explicitly clips nominal component ranges and
/// display gamut, rather than claiming undocumented third-party edge behavior.
public struct MathColor: Codable, Sendable, Equatable, CustomStringConvertible {
    public let space: MathColorSpace
    public let components: [Double]
    public let effectiveComponents: [Double]
    public let extendedSRGB: [Double]
    public let wasInputClamped: Bool
    public let wasHueWrapped: Bool

    public init(space: MathColorSpace, components: [Double]) throws {
        try Task.checkCancellation()
        guard components.count == 3, components.allSatisfy(\.isFinite) else { throw MathError.domain("A color requires three finite components") }
        var effective = components, clipped = false, wrapped = false
        func clamp(_ index: Int, _ lower: Double, _ upper: Double) {
            let bounded = max(lower, min(upper, effective[index]))
            clipped = clipped || bounded != effective[index]; effective[index] = bounded
        }
        func hue(_ index: Int) {
            var degrees = effective[index].truncatingRemainder(dividingBy: 360)
            if degrees < 0 { degrees += 360 }
            if degrees == 0 { degrees = 0 }
            wrapped = degrees != effective[index]; effective[index] = degrees
        }
        switch space {
        case .rgb: for index in 0..<3 { clamp(index, 0, 255) }
        case .hsv, .okhsv: hue(0); clamp(1, 0, 1); clamp(2, 0, 1)
        case .oklab: clamp(0, 0, 1); clamp(1, -0.4, 0.4); clamp(2, -0.4, 0.4)
        case .oklch: clamp(0, 0, 1); clamp(1, 0, 0.4); hue(2)
        }
        let srgb = try ColorConversion.convert(space: space, components: effective)
        guard srgb.count == 3, srgb.allSatisfy(\.isFinite) else { throw MathError.domain("Color conversion produced an undefined component") }
        self.space = space; self.components = components; effectiveComponents = effective
        extendedSRGB = srgb; wasInputClamped = clipped; wasHueWrapped = wrapped
    }

    public var red: Double { max(0, min(1, extendedSRGB[0])) }
    public var green: Double { max(0, min(1, extendedSRGB[1])) }
    public var blue: Double { max(0, min(1, extendedSRGB[2])) }
    public var alpha: Double { 1 }
    /// Ignore matrix-rounding noise at the boundary; channels are still clipped
    /// exactly for rendering. Genuine out-of-gamut inputs retain this diagnostic.
    public var wasGamutClipped: Bool { extendedSRGB.contains { $0 < -1e-7 || $0 > 1 + 1e-7 } }
    public var hex: String {
        let digits = Array("0123456789ABCDEF")
        return "#" + [red, green, blue].map { component in
            let byte = Int((255 * component).rounded(.toNearestOrAwayFromZero))
            return String(digits[byte / 16]) + String(digits[byte % 16])
        }.joined()
    }
    public var description: String { space.rawValue + "(" + components.map { String($0) }.joined(separator: ", ") + ")" }

    private enum CodingKeys: String, CodingKey {
        case space, components, effectiveComponents, extendedSRGB, red, green, blue, alpha, hex, wasInputClamped, wasHueWrapped, wasGamutClipped
    }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        // Derived fields are read-only cache data. Recompute them so editing the
        // source components cannot leave a stale or forged rendered color.
        try self.init(space: values.decode(MathColorSpace.self, forKey: .space), components: values.decode([Double].self, forKey: .components))
    }
    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(space, forKey: .space); try values.encode(components, forKey: .components)
        try values.encode(effectiveComponents, forKey: .effectiveComponents); try values.encode(extendedSRGB, forKey: .extendedSRGB)
        try values.encode(red, forKey: .red); try values.encode(green, forKey: .green); try values.encode(blue, forKey: .blue)
        try values.encode(alpha, forKey: .alpha); try values.encode(hex, forKey: .hex)
        try values.encode(wasInputClamped, forKey: .wasInputClamped); try values.encode(wasHueWrapped, forKey: .wasHueWrapped)
        try values.encode(wasGamutClipped, forKey: .wasGamutClipped)
    }
}
