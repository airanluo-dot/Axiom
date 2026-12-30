import Foundation

/// The unit of the actual angular input supplied to a polar radius callback.
/// Hue units belong to the color model and are independent of this setting.
public enum PlotAngleUnit: String, Codable, Equatable, Sendable {
    case radians, degrees
}

enum PlotParameterKind: String, Codable, Hashable { case curve, polar, surface }

/// Provenance of an original, finite function sample. These values are captured
/// when the callback runs, never reconstructed from a rendered position. Two
/// samples at the same x/y/z can therefore retain different parameter values.
public enum PlotSampleParameters: Equatable, Sendable, Codable {
    case curve(t: Double)
    case polar(theta: Double, radius: Double, angleUnit: PlotAngleUnit)
    case surface(u: Double, v: Double)

    var kind: PlotParameterKind {
        switch self {
        case .curve: return .curve
        case .polar: return .polar
        case .surface: return .surface
        }
    }

    /// Names used by the shared mathematical color evaluator. A polar radius
    /// retains its sign; theta is not wrapped or converted to another unit.
    public func bindings() throws -> [String: Double] {
        let result: [String: Double]
        switch self {
        case .curve(let t): result = ["t": t]
        case .polar(let theta, let radius, _): result = ["theta": theta, "r": radius]
        case .surface(let u, let v): result = ["u": u, "v": v]
        }
        guard result.values.allSatisfy(\.isFinite) else {
            throw PlotError.invalidArgument("Plot parameter provenance must contain finite original sample values.")
        }
        return result
    }

    private enum CodingKeys: String, CodingKey { case kind, t, theta, radius, angleUnit, u, v }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        switch try values.decode(PlotParameterKind.self, forKey: .kind) {
        case .curve:
            self = .curve(t: try values.decode(Double.self, forKey: .t))
        case .polar:
            self = .polar(theta: try values.decode(Double.self, forKey: .theta),
                          radius: try values.decode(Double.self, forKey: .radius),
                          angleUnit: try values.decode(PlotAngleUnit.self, forKey: .angleUnit))
        case .surface:
            self = .surface(u: try values.decode(Double.self, forKey: .u), v: try values.decode(Double.self, forKey: .v))
        }
        _ = try bindings()
    }
    public func encode(to encoder: Encoder) throws {
        _ = try bindings()
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(kind, forKey: .kind)
        switch self {
        case .curve(let t): try values.encode(t, forKey: .t)
        case .polar(let theta, let radius, let angleUnit):
            try values.encode(theta, forKey: .theta)
            try values.encode(radius, forKey: .radius)
            try values.encode(angleUnit, forKey: .angleUnit)
        case .surface(let u, let v):
            try values.encode(u, forKey: .u)
            try values.encode(v, forKey: .v)
        }
    }
}

func validateParameterSegments(_ parameters: [[PlotSampleParameters]]?, lengths: [Int], kinds: Set<PlotParameterKind>) throws {
    guard let parameters else { return }
    guard parameters.count == lengths.count else {
        throw PlotError.invalidArgument("Parameter provenance must have exactly one array for each curve segment.")
    }
    var commonKind: PlotParameterKind?
    var commonUnit: PlotAngleUnit?
    for (index, segment) in parameters.enumerated() {
        guard segment.count == lengths[index] else {
            throw PlotError.invalidArgument("Parameter provenance must match every retained vertex, including breaks and isolated points.")
        }
        for parameter in segment {
            guard kinds.contains(parameter.kind), commonKind == nil || commonKind == parameter.kind else {
                throw PlotError.invalidArgument("Parameter provenance has an incompatible or mixed parameterization kind.")
            }
            commonKind = parameter.kind
            if case .polar(_, _, let unit) = parameter {
                guard commonUnit == nil || commonUnit == unit else {
                    throw PlotError.invalidArgument("One polar curve cannot mix degree and radian sample provenance.")
                }
                commonUnit = unit
            }
            _ = try parameter.bindings()
        }
    }
}
