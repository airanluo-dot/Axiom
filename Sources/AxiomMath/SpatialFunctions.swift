import Foundation

// Public behavior references, independently implemented using exact affine
// algebra, the Euclidean inner product, and Rodrigues' rotation formula:
// https://help.desmos.com/hc/en-us/articles/20846515614861-Vectors-and-Point-Operations
// https://help.desmos.com/hc/en-us/articles/212235786-Supported-Functions
// The constructors retain degenerate data. Negative sphere radii are errors.
// Generic matrix images of spheres require a proved uniform similarity.
enum SpatialFunctions {
    static let names: Set<String> = ["distance", "midpoint", "segment", "triangle", "sphere", "vector", "dot", "cross", "norm", "normalize", "translate", "dilate", "rotate", "rotate3d", "reflect", "area", "perimeter"]
    static func broadcastMode(_ rawName: String) -> FunctionBroadcast { names.contains(rawName.lowercased()) ? .all : .none }

    static func point(_ value: MathValue) throws -> MathPoint {
        guard let point = value.pointValue else { throw MathError.domain("An explicit point is required; ordinary lists are not points") }
        return point
    }
    static func vector(_ arguments: [MathValue]) throws -> MathVector {
        switch arguments.count {
        case 1:
            if let input = arguments[0].vectorValue { return try MathVector(displacement: input.displacement) }
            return try MathVector(displacement: point(arguments[0]))
        case 2:
            if let start = arguments[0].pointValue {
                if let input = arguments[1].vectorValue { return try MathVector(start: start, end: SpatialMath.addDisplacement(start, from: input.start, to: input.end)) }
                return try MathVector(start: start, end: point(arguments[1]))
            }
            return try MathVector(displacement: MathPoint(arguments))
        case 3: return try MathVector(displacement: MathPoint(arguments))
        default: throw MathError.functionArity("vector", expected: "a point/vector, two endpoints, a point and vector, or two/three coordinates", actual: arguments.count)
        }
    }
    static func apply(_ rawName: String, _ values: [MathValue], options: EvaluationOptions) throws -> MathValue? {
        let name = rawName.lowercased()
        if name == "abs" || name == "length" {
            guard values.contains(where: { $0.pointValue != nil || $0.spatialValue != nil }) else { return nil }
            try BuiltinFunctions.arity(name, values, 1...1)
            return try SpatialMath.magnitude(values[0])
        }
        guard names.contains(name) else { return nil }
        let arity: ClosedRange<Int>
        switch name {
        case "vector": arity = 1...3
        case "midpoint": arity = 1...2
        case "translate": arity = 2...3
        case "triangle", "dilate", "rotate", "rotate3d": arity = 3...3
        case "norm", "normalize", "area", "perimeter": arity = 1...1
        default: arity = 2...2
        }
        try BuiltinFunctions.arity(name, values, arity)
        return try broadcastArguments(values) { args in
            switch name {
            case "segment": return .spatial(.segment(try MathSegment(start: point(args[0]), end: point(args[1]))))
            case "triangle": return .spatial(.triangle(try MathTriangle(vertices: args.map(point))))
            case "sphere": return .spatial(.sphere(try MathSphere(center: point(args[0]), radius: args[1])))
            case "vector": return .spatial(.vector(try vector(args)))
            case "distance": return try SpatialMath.distance(point(args[0]), point(args[1]))
            case "midpoint":
                if args.count == 1 {
                    guard let segment = args[0].segmentValue else { throw MathError.domain("A one-argument midpoint requires a segment") }
                    return .point(try SpatialMath.midpoint(segment.start, segment.end))
                }
                return .point(try SpatialMath.midpoint(point(args[0]), point(args[1])))
            case "norm": return try SpatialMath.magnitude(args[0])
            case "normalize": return try SpatialMath.normalized(args[0])
            case "dot", "cross":
                guard (args[0].pointValue != nil && args[1].pointValue != nil) || (args[0].vectorValue != nil && args[1].vectorValue != nil) else {
                    throw MathError.domain("dot/cross requires two points or two origin-based vectors of matching dimensions")
                }
                let a = try SpatialMath.freePoint(args[0]), b = try SpatialMath.freePoint(args[1])
                try SpatialMath.sameDimension(a, b)
                let x = try a.coordinates.map(SpatialMath.rational), y = try b.coordinates.map(SpatialMath.rational)
                if name == "dot" { return try SpatialMath.value(SpatialMath.dotRationals(x, y), exact: a.isExact && b.isExact) }
                let result = try SpatialMath.point(SpatialMath.crossRationals(x, y), exact: a.isExact && b.isExact)
                return args[0].vectorValue == nil ? .point(result) : .spatial(.vector(try MathVector(displacement: result)))
            case "translate":
                if args.count == 3 { return try SpatialMath.translate(args[0], from: point(args[1]), to: point(args[2])) }
                if let vector = args[1].vectorValue { return try SpatialMath.translate(args[0], from: vector.start, to: vector.end) }
                return try SpatialMath.translate(args[0], by: point(args[1]))
            case "dilate": return try SpatialMath.dilate(args[0], center: point(args[1]), factor: args[2])
            case "rotate": return try SpatialMath.rotate(args[0], center: point(args[1]), angle: args[2], options: options)
            case "rotate3d":
                let axis: MathVector
                if let vector = args[1].vectorValue { axis = vector }
                else if let segment = args[1].segmentValue { axis = try MathVector(start: segment.start, end: segment.end) }
                else { throw MathError.domain("A 3D rotation requires a nonzero vector or segment as its axis") }
                return try SpatialMath.rotate3d(args[0], axis: axis, angle: args[2], options: options)
            case "reflect":
                if let segment = args[1].segmentValue { return try SpatialMath.reflect(args[0], start: segment.start, end: segment.end) }
                if let vector = args[1].vectorValue { return try SpatialMath.reflect(args[0], start: vector.start, end: vector.end) }
                throw MathError.domain("Reflection requires a nondegenerate 2D segment or vector to define its line")
            case "area":
                guard let triangle = args[0].triangleValue else { throw MathError.domain("area requires a triangle") }
                return try SpatialMath.area(triangle)
            case "perimeter":
                guard let triangle = args[0].triangleValue else { throw MathError.domain("perimeter requires a triangle") }
                return try SpatialMath.perimeter(triangle)
            default: throw MathError.unknownFunction(rawName)
            }
        }
    }

    static func member(_ rawName: String, receiver: MathValue, arguments: [MathValue], options: EvaluationOptions) throws -> MathValue? {
        let name = rawName.lowercased()
        guard ["dot", "start", "end", "displacement", "vertices", "center", "radius", "x", "y", "z", "length", "magnitude", "area", "perimeter"].contains(name) else { return nil }
        func hasGeometry(_ value: MathValue) -> Bool {
            if let list = value.listValue { return list.contains(where: hasGeometry) }
            return value.pointValue != nil || value.spatialValue != nil
        }
        // Preserve other namespaces (notably distribution properties).
        guard hasGeometry(receiver) || receiver.listValue?.isEmpty == true else { return nil }
        if name == "dot" {
            // A method on two drawn vectors explicitly uses their displacements.
            // Keep the existing free-vector dot(a,b) and mixed-type contracts.
            try BuiltinFunctions.arity(".\(rawName)", arguments, 1...1)
            return try broadcastArguments([receiver, arguments[0]]) { pair in
                guard let first = pair[0].vectorValue, let second = pair[1].vectorValue else {
                    throw MathError.domain("The vector dot method requires two vectors")
                }
                let a = try SpatialMath.differences(first.end, first.start)
                let b = try SpatialMath.differences(second.end, second.start)
                return try SpatialMath.value(SpatialMath.dotRationals(a, b), exact: first.isExact && second.isExact)
            }
        }
        try BuiltinFunctions.arity(".\(rawName)", arguments, 0...0)
        return try broadcastArguments([receiver]) { values in
            let value = values[0]
            if ["x", "y", "z"].contains(name) {
                let point = try SpatialMath.freePoint(value)
                let coordinate = name == "x" ? 0 : (name == "y" ? 1 : 2)
                guard coordinate < point.dimension else { throw MathError.dimensionMismatch("This point/vector has no .\(rawName) coordinate") }
                return point.coordinates[coordinate]
            }
            if name == "length" || name == "magnitude" { return try SpatialMath.magnitude(value) }
            if let segment = value.segmentValue {
                switch name {
                case "start": return .point(segment.start)
                case "end": return .point(segment.end)
                case "vertices": return .list(segment.vertices.map(MathValue.point))
                default: break
                }
            }
            if let vector = value.vectorValue {
                switch name {
                case "start": return .point(vector.start)
                case "end": return .point(vector.end)
                case "displacement": return .point(try vector.displacement)
                default: break
                }
            }
            if let triangle = value.triangleValue {
                switch name {
                case "vertices": return .list(triangle.vertices.map(MathValue.point))
                case "area": return try SpatialMath.area(triangle)
                case "perimeter": return try SpatialMath.perimeter(triangle)
                default: break
                }
            }
            if let sphere = value.sphereValue {
                switch name { case "center": return .point(sphere.center); case "radius": return sphere.radius; default: break }
            }
            throw MathError.unsupported("This geometric value has no .\(rawName) property")
        }
    }
}
