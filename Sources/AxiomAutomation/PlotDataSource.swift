import Foundation
import AxiomMath
import AxiomPlot

/// A plot-only connection directive around ordinary, shared-engine point data.
/// The mathematical values stay typed points; numeric nested lists never turn
/// into coordinates implicitly. A user-defined `polyline` keeps its meaning.
public enum PlotDataSource {
    public static let maximumPointCount = 100_000

    struct Evaluated {
        let points: [MathPoint]
        let connected: Bool

        func coordinates(dimension: Int) throws -> [[Double]] {
            try points.enumerated().map { index, point in
                if index & 255 == 0 { try Task.checkCancellation() }
                guard point.dimension == dimension else {
                    throw PlotError.invalidArgument("This plot needs \(dimension)D points; point \(index + 1) has \(point.dimension) coordinates")
                }
                return try point.coordinates.map { coordinate in
                    let number = try coordinate.requireReal()
                    guard number.isFinite else { throw PlotError.invalidArgument("Point coordinates must be finite in the numerical plotting range") }
                    return number
                }
            }
        }

        var warnings: [String] {
            if points.isEmpty { return ["The point data contains no samples."] }
            if connected, points.count > 1 {
                return ["Straight segments connect the supplied points in their original order. No additional mathematical solution samples are generated."]
            }
            return []
        }

        func curve2D() throws -> Curve2D {
            let points = try coordinates(dimension: 2).map { Point2D(x: $0[0], y: $0[1]) }
            let segments = connected ? (points.isEmpty ? [] : [points]) : points.map { [$0] }
            return Curve2D(segments: segments, evaluationCount: 1, warnings: warnings)
        }

        func curve3D() throws -> Curve3D {
            let points = try coordinates(dimension: 3).map { Point3D(x: $0[0], y: $0[1], z: $0[2]) }
            let segments = connected ? (points.isEmpty ? [] : [points]) : points.map { [$0] }
            return Curve3D(segments: segments, evaluationCount: 1, warnings: warnings)
        }
    }

    static func evaluate(_ expression: MathExpression, engine: MathEngine) throws -> Evaluated? {
        let value: MathValue
        let connected: Bool
        if case .call("polyline", let arguments) = expression, !engine.functionNames.contains("polyline") {
            guard arguments.count == 1 else { throw PlotError.invalidArgument("Plot syntax: polyline(one point or one list of points)") }
            // An explicit data directive must resolve completely. It never
            // turns missing independent variables into zero or a fake sample.
            value = try engine.evaluate(arguments[0])
            connected = true
        } else {
            let unresolved = expression.symbols.subtracting(engine.constants.keys).subtracting(MathEngine.builtinConstantNames)
            guard unresolved.isEmpty else { return nil }
            do { value = try engine.evaluate(expression) }
            catch MathError.undefinedSymbol { return nil } // A user function can contain a free plotting parameter.
            connected = false
        }
        let points: [MathPoint]
        switch value {
        case .point(let point): points = [point]
        case .list(let values):
            guard values.count <= maximumPointCount else {
                throw PlotError.invalidArgument("Point plots support at most \(maximumPointCount) supplied points per expression")
            }
            points = try values.enumerated().map { index, value in
                if index & 255 == 0 { try Task.checkCancellation() }
                guard let point = value.pointValue else {
                    throw PlotError.invalidArgument("Point data entry \(index + 1) must be a typed (x,y) or (x,y,z) point")
                }
                return point
            }
        default:
            if connected { throw PlotError.invalidArgument("polyline needs a typed point or list of points") }
            return nil
        }
        return Evaluated(points: points, connected: connected)
    }
}
