import Foundation

// Public function/angle/glider behavior:
// https://help.desmos.com/hc/en-us/articles/212235786-Supported-Functions
// https://help.desmos.com/hc/en-us/articles/25041924352909-Desmos-Geometry-Tool-User-Guide
// https://help.desmos.com/hc/en-us/articles/26816825639053-Advanced-Recursion-Techniques
// Geometry is independently implemented; no external object IDs or services
// participate in evaluation.
enum GeometryFunctions {
    static let names: Set<String> = [
        "line", "linecoefficients", "supportingline", "ray", "raydirection", "circle", "polygon", "arc", "arccenter", "arcradians", "arcaffine",
        "ellipse", "ellipseradians", "hyperbola", "hyperbolaradians", "parabola", "parabolaradians", "conic",
        "angle", "directedangle", "angleobject", "angles", "directedangles", "vertices", "segments", "radius", "center",
        "coterminal", "supplement", "measure", "signedarea", "parallel", "perpendicular", "perpendicularbisector", "anglebisector",
        "intersection", "intersections", "glider", "gliderradians", "circumcircle"
    ]
    static let properties: Set<String> = ["vertices", "segments", "angles", "directedangles", "radius", "center", "measure", "radians", "area", "signedarea", "perimeter", "length"]
    static let transforms: Set<String> = ["translate", "rotate", "dilate", "reflect"]
    static func broadcastMode(_ name: String) -> FunctionBroadcast { name.lowercased() == "polygon" ? .none : .all }
    static func containsGeometry(_ value: MathValue) -> Bool {
        if value.geometryValue != nil { return true }
        return value.listValue?.contains(where: containsGeometry) ?? false
    }

    static func apply(_ rawName: String, _ values: [MathValue], options: EvaluationOptions,
                      backend: GeometryBackend?) throws -> MathValue? {
        let name = rawName.lowercased()
        let overloaded = ["area", "perimeter", "length"].contains(name) || transforms.contains(name)
        guard names.contains(name) || overloaded && values.contains(where: containsGeometry) else { return nil }
        if name == "polygon" {
            let vertices = values.count == 1 ? (values[0].listValue ?? values) : values
            return .geometry(try MathGeometryObject(kind: .polygon, points: vertices.map(GeometryMath.point)))
        }
        let arity: ClosedRange<Int>
        switch name {
        case "linecoefficients", "angle", "directedangle", "arc", "circumcircle", "dilate", "rotate": arity = 3...3
        case "angleobject", "conic": arity = 6...6
        case "arcaffine": arity = 3...4
        case "arcradians", "arccenter", "ellipseradians", "hyperbolaradians": arity = 4...4
        case "ellipse", "hyperbola": arity = 3...4
        case "parabola": arity = 2...3
        case "parabolaradians": arity = 3...3
        case "intersection", "glider", "gliderradians", "translate": arity = 2...3
        case "anglebisector": arity = 1...2
        case "angles", "directedangles", "vertices", "segments", "radius", "center", "coterminal", "supplement", "measure", "area", "signedarea", "perimeter", "length", "supportingline": arity = 1...1
        default: arity = 2...2
        }
        try BuiltinFunctions.arity(name, values, arity)
        return try broadcastArguments(values) { args in
            try applyScalar(name, args, options: options, backend: backend)
        }
    }

    private static func applyScalar(_ name: String, _ a: [MathValue], options: EvaluationOptions,
                                    backend: GeometryBackend?) throws -> MathValue {
        func object(_ kind: MathGeometryKind, _ points: [MathPoint] = [], _ parameters: [MathValue] = []) throws -> MathValue {
            .geometry(try MathGeometryObject(kind: kind, points: points, parameters: parameters))
        }
        func radians(_ value: MathValue) throws -> MathValue {
            if let angle = value.geometryValue, angle.isAngle { return .real(try angle.radians) }
            let number = try value.requireReal()
            return .real(options.angleUnit == .degrees ? number * (Double.pi / 180) : number)
        }
        func run(_ operation: GeometryBackendOperation, _ arguments: [MathValue]) throws -> MathValue {
            guard let backend else { throw MathError.unsupported("The numerical geometry backend is required for \(operation.rawValue)") }
            return try checked(backend(operation, arguments))
        }
        switch name {
        case "line": return .geometry(try GeometryMath.line(GeometryMath.point(a[0]), GeometryMath.point(a[1])))
        case "linecoefficients": return try object(.line, [], a)
        case "supportingline": return .geometry(try GeometryMath.supportingLine(a[0]))
        case "ray":
            let origin = try GeometryMath.point(a[0]), through = try GeometryMath.point(a[1])
            return try object(.ray, [origin, SpatialMath.difference(through, origin)])
        case "raydirection": return try object(.ray, a.map(GeometryMath.point))
        case "circle":
            let center = try GeometryMath.point(a[0])
            let radius: MathValue
            if let point = a[1].pointValue { radius = try SpatialMath.distance(center, point) }
            else if a[1].segmentValue != nil || a[1].vectorValue != nil { radius = try SpatialMath.magnitude(a[1]) }
            else { radius = a[1] }
            return try object(.circle, [center], [radius])
        case "arc":
            return .geometry(try MathArcSource.through(start: GeometryMath.point(a[0]), middle: GeometryMath.point(a[1]), end: GeometryMath.point(a[2])).object())
        case "arccenter":
            return .geometry(try MathArcSource.centered(center: GeometryMath.point(a[0]), start: GeometryMath.point(a[1]),
                end: GeometryMath.point(a[2]), counterclockwise: truth(a[3])).object())
        case "arcaffine":
            guard let base = a[0].geometryValue, base.kind == .arc, let matrix = a[1].matrixValue else {
                throw MathError.domain("arcAffine requires an arc, a 2 by 2 similarity matrix and a translation point")
            }
            return .geometry(try MathArcSource.image(base: base, matrix: matrix, translation: GeometryMath.point(a[2]), inputExact: a.count == 4 ? truth(a[3]) : true).object())
        case "arcradians": return try object(.arc, [GeometryMath.point(a[0])], Array(a.dropFirst()))
        case "ellipse", "hyperbola", "ellipseradians", "hyperbolaradians":
            let kind: MathGeometryKind = name.hasPrefix("ellipse") ? .ellipse : .hyperbola
            let angle = a.count == 4 ? (name.hasSuffix("radians") ? a[3] : try radians(a[3])) : .integer(0)
            return try object(kind, [GeometryMath.point(a[0])], [a[1], a[2], angle])
        case "parabola", "parabolaradians":
            let angle = a.count == 3 ? (name.hasSuffix("radians") ? a[2] : try radians(a[2])) : .integer(0)
            return try object(.parabola, [GeometryMath.point(a[0])], [a[1], angle])
        case "conic": return try object(.conic, [], a)
        case "angle", "directedangle":
            return .geometry(try MathGeometryObject(kind: name == "angle" ? .angle : .directedAngle,
                points: a.map(GeometryMath.point), angleUnit: options.angleUnit))
        case "angleobject":
            let directed = try truth(a[3]), turns = try BuiltinFunctions.integer(a[4]), degrees = try truth(a[5])
            return .geometry(try MathGeometryObject(kind: directed ? .directedAngle : .angle,
                points: a.prefix(3).map(GeometryMath.point), angleUnit: degrees ? .degrees : .radians, turns: turns))
        case "parallel", "perpendicular":
            return .geometry(try GeometryMath.perpendicular(a[0], through: GeometryMath.point(a[1]), parallel: name == "parallel"))
        case "perpendicularbisector":
            let first = try GeometryMath.point(a[0]), second = try GeometryMath.point(a[1])
            return .geometry(try GeometryMath.perpendicular(.geometry(GeometryMath.line(first, second)), through: SpatialMath.midpoint(first, second), parallel: false))
        case "anglebisector":
            guard let angle = a[0].geometryValue, angle.isAngle else { throw MathError.domain("anglebisector requires an angle object") }
            return .geometry(try GeometryMath.angleBisector(angle, external: a.count == 2 ? truth(a[1]) : false))
        case "circumcircle": return .geometry(try GeometryMath.circumcircle(GeometryMath.point(a[0]), GeometryMath.point(a[1]), GeometryMath.point(a[2])))
        case "intersection", "intersections":
            let result: MathValue
            if backend != nil {
                result = try run(.intersections, Array(a.prefix(2)))
            } else if let first = a[0].geometryValue, let second = a[1].geometryValue, first.kind == .line, second.kind == .line {
                // Keep standalone MathEngine line intersections available;
                // installed geometry uses its shared primitive path instead.
                result = .list(try GeometryMath.lineIntersections(first, second).map(MathValue.point))
            } else { result = try run(.intersections, Array(a.prefix(2))) }
            guard a.count == 3 else { return result }
            let points = try result.requireList(), index = try BuiltinFunctions.integer(a[2])
            guard index >= 1, index <= points.count else { throw MathError.domain("The requested one-based intersection branch does not exist") }
            return points[index - 1]
        case "glider", "gliderradians":
            if let segment = a[0].segmentValue {
                guard a.count == 2 else { throw MathError.functionArity(name, expected: "two arguments for a segment", actual: a.count) }
                let t = try SpatialMath.rational(a[1])
                guard t >= 0, t <= 1 else { throw MathError.domain("A segment glider parameter must be in [0,1]") }
                return .point(try segment.interpolated(at: a[1]))
            }
            if let ray = a[0].geometryValue, ray.kind == .ray {
                guard a.count == 2 else { throw MathError.functionArity(name, expected: "two arguments for a ray", actual: a.count) }
                return .point(try GeometryMath.rayGlider(ray, parameter: a[1]))
            }
            var arguments = a
            if let geometry = a[0].geometryValue, geometry.kind == .circle || geometry.kind == .ellipse, name == "glider" {
                arguments[1] = try arithmetic("*", a[1], .real(2 * Double.pi))
            }
            return try run(.glider, arguments)
        case "coterminal":
            guard let angle = a[0].geometryValue, angle.isAngle else { throw MathError.domain("coterminal requires an angle object") }
            let orientation = try GeometryMath.angleProducts(angle)
            let negative = angle.turns < 0 || (angle.turns == 0 && angle.kind == .directedAngle && orientation.cross < 0)
            let turns = angle.turns + (negative ? 1 : -1)
            return .geometry(try MathGeometryObject(kind: angle.kind, points: angle.points, angleUnit: angle.angleUnit, turns: turns))
        case "supplement":
            guard let angle = a[0].geometryValue, angle.isAngle else { throw MathError.domain("supplement requires an angle object") }
            let vertex = angle.points[1]
            let opposite = try SpatialMath.add(vertex, SpatialMath.difference(vertex, angle.points[0]))
            // Keep an ordinary supplement unsigned. For a clockwise directed
            // input, π−α crosses the principal cut and needs one extra turn.
            let orientation = try GeometryMath.angleProducts(angle)
            let turns = (angle.kind == .directedAngle && orientation.cross < 0 ? 1 : 0) - angle.turns
            return .geometry(try MathGeometryObject(kind: angle.kind, points: [angle.points[2], vertex, opposite],
                                                    angleUnit: angle.angleUnit, turns: turns))
        case "translate", "rotate", "dilate", "reflect":
            return try GeometryTransforms.apply(name, a, options: options, backend: backend)
        default: return try property(name, a[0], options: options)
        }
    }

    static func property(_ name: String, _ value: MathValue, options: EvaluationOptions) throws -> MathValue {
        let object = value.geometryValue
        switch name {
        case "center":
            if let sphere = value.sphereValue { return .point(sphere.center) }
            guard let center = object?.center else { throw MathError.domain("center requires a circle, arc, ellipse or hyperbola") }
            return .point(center)
        case "radius":
            if let sphere = value.sphereValue { return sphere.radius }
            guard let radius = object?.radius else { throw MathError.domain("radius requires a circle or arc") }; return radius
        case "measure", "radians":
            guard let angle = object, angle.isAngle else { throw MathError.domain("An angle object is required") }
            return name == "radians" ? .real(try angle.radians) : try angle.measure
        case "vertices": return .list(try GeometryMath.polygon(value).map(MathValue.point))
        case "segments":
            let points = try GeometryMath.polygon(value), count = points.count == 2 ? 1 : points.count
            return .list(try (0..<count).map { .spatial(.segment(try MathSegment(start: points[$0], end: points[($0 + 1) % points.count]))) })
        case "angles", "directedangles":
            let points = try GeometryMath.polygon(value)
            guard points.count >= 3 else { throw MathError.domain("At least three vertices are required to measure polygon angles") }
            try GeometryMath.validateSimplePolygon(points)
            let signed = try GeometryMath.twiceSignedArea(points)
            guard !signed.isZero else { throw MathError.domain("A zero-area polygon has no oriented interior-angle list") }
            return .list(try points.indices.map { index in
                try Task.checkCancellation()
                let previous = points[(index + points.count - 1) % points.count], next = points[(index + 1) % points.count]
                let angle = try MathGeometryObject(kind: .directedAngle, points: [previous, points[index], next], angleUnit: options.angleUnit)
                var measure = try GeometryMath.angleMeasure(angle)
                if name == "angles" {
                    if !signed.numerator.isNegative { measure = -measure }
                    if measure < 0 { measure += options.angleUnit == .degrees ? 360 : 2 * Double.pi }
                }
                return .real(measure)
            })
        case "area", "signedarea":
            if let object, object.kind == .circle || object.kind == .ellipse {
                let a = try SpatialMath.rational(object.parameters[0])
                let b = try object.kind == .circle ? a : SpatialMath.rational(object.parameters[1])
                return try GeometryMath.piMultiple(a * b)
            }
            if let object, object.kind == .conic { return try GeometryMath.conicArea(object) }
            let polygon = try GeometryMath.polygon(value)
            if name == "area" { try GeometryMath.validateSimplePolygon(polygon) }
            let area = try GeometryMath.signedArea(polygon)
            if name == "signedarea" { return area }
            let rational = try SpatialMath.rational(area)
            return try SpatialMath.value(rational.numerator.isNegative ? -rational : rational, exact: area.isExact)
        case "perimeter", "length":
            if let object, object.kind == .ellipse || object.kind == .conic {
                return try GeometryMath.ellipsePerimeter(object)
            }
            if let object, object.kind == .circle {
                return try GeometryMath.piMultiple(2 * SpatialMath.rational(object.parameters[0]))
            }
            if object?.kind == .arc {
                if object!.arcSource != nil { return try MathArcDescriptor(arc: object!).length() }
                return try arithmetic("*", object!.parameters[0], .real(abs(try object!.parameters[2].requireReal())))
            }
            return try GeometryMath.perimeter(GeometryMath.polygon(value))
        default: throw MathError.unsupported("This geometric value has no .\(name) property")
        }
    }

    static func member(_ rawName: String, receiver: MathValue, arguments: [MathValue], options: EvaluationOptions) throws -> MathValue? {
        let name = rawName.lowercased()
        guard properties.contains(name), containsGeometry(receiver) || receiver.triangleValue?.dimension == 2 else { return nil }
        try BuiltinFunctions.arity(".\(rawName)", arguments, 0...0)
        return try broadcastArguments([receiver]) { try property(name, $0[0], options: options) }
    }
}

extension MathGeometryObject {
    /// Native geometry measurements share the typed evaluator's domains,
    /// orientation and final rounding without reparsing a display string.
    package func planarMeasurement(_ name: String) throws -> Double {
        try GeometryFunctions.property(name, .geometry(self), options: .init()).requireReal()
    }
}

extension MathGeometryObject {
    package static func circumcircle(_ a: MathPoint, _ b: MathPoint, _ c: MathPoint) throws -> Self {
        try GeometryMath.circumcircle(a, b, c)
    }

    package func bisectingLineDirection(external: Bool) throws -> MathPoint {
        guard isAngle else { throw MathError.domain("An angle is required") }
        let products = try GeometryMath.angleProducts(self)
        if products.cross.isZero && (external ? products.dot > 0 : products.dot < 0) {
            throw MathError.domain("The requested angle bisector has no unique direction")
        }
        return try GeometryMath.angleBisector(self, external: external).points[1]
    }
}
