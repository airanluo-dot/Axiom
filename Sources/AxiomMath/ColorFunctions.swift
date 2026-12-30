import Foundation

// Oklab matrices and Okhsv definitions: Björn Ottosson (2020, 2021).
// https://bottosson.github.io/posts/oklab/
// https://bottosson.github.io/posts/colorpicker/
// This Swift implementation locates the cusp by independent bounded bisection,
// rather than the fitted saturation polynomial in the reference implementation.
// The published Oklab matrices are public-domain / MIT; Okhsv is MIT licensed.
//
// Copyright (c) 2020, 2021 Björn Ottosson
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
// The above copyright notice and this permission notice shall be included in
// all copies or substantial portions of the Software.
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
// SOFTWARE.

enum ColorConversion {
    private struct Triple {
        let r: Double, g: Double, b: Double
        var minimum: Double { min(r, g, b) }
        var maximum: Double { max(r, g, b) }
        var values: [Double] { [r, g, b] }
    }

    static func convert(space: MathColorSpace, components: [Double]) throws -> [Double] {
        switch space {
        case .rgb: return components.map { $0 / 255 }
        case .hsv: return hsv(components[0], components[1], components[2])
        case .okhsv: return try okhsv(components[0], components[1], components[2])
        case .oklab: return linearRGB(lightness: components[0], a: components[1], b: components[2]).values.map(encodeSRGB)
        case .oklch:
            let angle = components[2] * .pi / 180
            return linearRGB(lightness: components[0], a: components[1] * cos(angle), b: components[1] * sin(angle)).values.map(encodeSRGB)
        }
    }

    private static func hsv(_ hue: Double, _ saturation: Double, _ value: Double) -> [Double] {
        if saturation == 0 { return [value, value, value] }
        let sector = hue / 60, chroma = saturation * value
        let secondary = chroma * (1 - abs(sector.truncatingRemainder(dividingBy: 2) - 1))
        let offset = value - chroma
        let channels: [Double]
        switch Int(sector) {
        case 0: channels = [chroma, secondary, 0]
        case 1: channels = [secondary, chroma, 0]
        case 2: channels = [0, chroma, secondary]
        case 3: channels = [0, secondary, chroma]
        case 4: channels = [secondary, 0, chroma]
        default: channels = [chroma, 0, secondary]
        }
        return channels.map { $0 + offset }
    }

    /// The D65 Oklab inverse, using the published 2021-01-25 matrices.
    private static func linearRGB(lightness: Double, a: Double, b: Double) -> Triple {
        let l = lightness + 0.3963377774 * a + 0.2158037573 * b
        let m = lightness - 0.1055613458 * a - 0.0638541728 * b
        let s = lightness - 0.0894841775 * a - 1.2914855480 * b
        let l3 = l * l * l, m3 = m * m * m, s3 = s * s * s
        return Triple(
            r: 4.0767416621 * l3 - 3.3077115913 * m3 + 0.2309699292 * s3,
            g: -1.2684380046 * l3 + 2.6097574011 * m3 - 0.3413193965 * s3,
            b: -0.0041960863 * l3 - 0.7034186147 * m3 + 1.7076147010 * s3)
    }

    /// Odd extension of the sRGB transfer curve preserves out-of-gamut values
    /// for inspection; only MathColor's display-channel properties clip them.
    private static func encodeSRGB(_ linear: Double) -> Double {
        let magnitude = abs(linear)
        if magnitude <= 0.0031308 { return 12.92 * linear }
        let encoded = 1.055 * pow(magnitude, 1 / 2.4) - 0.055
        return linear < 0 ? -encoded : encoded
    }

    private static func toeInverse(_ value: Double) -> Double {
        let k = 1.206 / 1.03
        return value * (value + 0.206) / (k * (value + 0.03))
    }

    /// At fixed unit lightness, find the first sRGB channel reaching zero as
    /// chroma increases in a fixed hue direction, then scale the RGB maximum
    /// to one. This is the cusp defined by the public Okhsv model.
    private static func cusp(a: Double, b: Double) throws -> (lightness: Double, chroma: Double) {
        var lower = 0.0, upper = 1.0
        for _ in 0..<16 {
            if linearRGB(lightness: 1, a: a * upper, b: b * upper).minimum < 0 { break }
            upper *= 2
        }
        guard linearRGB(lightness: 1, a: a * upper, b: b * upper).minimum < 0 else { throw MathError.nonConvergence("Unable to bracket the Okhsv gamut cusp") }
        for iteration in 0..<64 {
            if iteration & 15 == 0 { try Task.checkCancellation() }
            let middle = lower + (upper - lower) / 2
            if middle == lower || middle == upper { break }
            if linearRGB(lightness: 1, a: a * middle, b: b * middle).minimum >= 0 { lower = middle }
            else { upper = middle }
        }
        let maximum = linearRGB(lightness: 1, a: a * lower, b: b * lower).maximum
        let lightness = cbrt(1 / maximum)
        guard lightness > 0, lightness < 1, lower > 0 else { throw MathError.nonConvergence("The Okhsv cusp lies outside the supported sRGB domain") }
        return (lightness, lower * lightness)
    }

    private static func okhsv(_ hue: Double, _ saturation: Double, _ value: Double) throws -> [Double] {
        if value == 0 { return [0, 0, 0] }
        if saturation == 0 {
            let lightness = toeInverse(value)
            let gray = encodeSRGB(lightness * lightness * lightness)
            return [gray, gray, gray]
        }
        let angle = hue * .pi / 180, a = cos(angle), b = sin(angle)
        let boundary = try cusp(a: a, b: b)
        let maximumS = boundary.chroma / boundary.lightness
        let maximumT = boundary.chroma / (1 - boundary.lightness)
        let baseS = 0.5, curvature = 1 - baseS / maximumS
        let denominator = baseS + maximumT - maximumT * curvature * saturation
        let lightnessAtOne = 1 - saturation * baseS / denominator
        let chromaAtOne = saturation * maximumT * baseS / denominator
        let correctedAtOne = toeInverse(lightnessAtOne)
        let correctedChroma = chromaAtOne * correctedAtOne / lightnessAtOne
        let calibration = linearRGB(lightness: correctedAtOne, a: a * correctedChroma, b: b * correctedChroma)
        let scale = cbrt(1 / calibration.maximum)
        let lightness = toeInverse(value * lightnessAtOne)
        let chroma = chromaAtOne * lightness / lightnessAtOne
        return linearRGB(lightness: lightness * scale, a: a * chroma * scale, b: b * chroma * scale).values.map(encodeSRGB)
    }
}

enum ColorFunctions {
    static let names = Set(MathColorSpace.allCases.map(\.rawValue))
    static func apply(_ rawName: String, _ values: [MathValue]) throws -> MathValue? {
        guard let space = MathColorSpace(rawValue: rawName.lowercased()) else { return nil }
        guard values.count == 1 || values.count == 3 else { throw MathError.functionArity(rawName, expected: "three components or one 3D point", actual: values.count) }
        return try broadcastArguments(values) { arguments in
            let components: [MathValue]
            if arguments.count == 1 {
                guard let point = arguments[0].pointValue, point.dimension == 3 else { throw MathError.domain("A color's single input must be a 3D point; ordinary lists remain lists") }
                components = point.coordinates
            } else { components = arguments }
            return .color(try MathColor(space: space, components: components.map { try $0.requireReal() }))
        }
    }

    static func member(_ rawName: String, receiver: MathValue, arguments: [MathValue]) throws -> MathValue? {
        let name = rawName.lowercased()
        guard ["r", "g", "b", "red", "green", "blue", "alpha", "x", "y", "z"].contains(name) else { return nil }
        try BuiltinFunctions.arity(".\(rawName)", arguments, 0...0)
        return try broadcastArguments([receiver]) { values in
            switch values[0] {
            case .color(let color):
                switch name {
                case "r", "red": return .real(color.red * 255)
                case "g", "green": return .real(color.green * 255)
                case "b", "blue": return .real(color.blue * 255)
                case "alpha": return .integer(1)
                default: throw MathError.domain("A color has RGB channels; point coordinates require a point")
                }
            case .point(let point):
                guard let index = ["x": 0, "y": 1, "z": 2][name], index < point.dimension else { throw MathError.domain("This point has no .\(rawName) coordinate") }
                return point.coordinates[index]
            default: throw MathError.domain(".\(rawName) requires a color channel or point coordinate")
            }
        }
    }
}
