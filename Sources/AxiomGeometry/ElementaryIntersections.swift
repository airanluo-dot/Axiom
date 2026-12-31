import Foundation
import AxiomMath

/// Elementary intersections use the exact rational values of the supplied
/// binary64 data for topology and path membership. Only the final coordinates
/// are rounded, by the shared GMP/MPFR evaluator. A tolerance cannot turn a
/// secant into a tangent or distinct supporting lines into coincident lines.
enum ElementaryIntersections {
    static func evaluate(_ first: GeometryValue, _ second: GeometryValue) throws -> [GeometryPoint]? {
        try Task.checkCancellation()
        guard let a = try Primitive(first), let b = try Primitive(second) else { return nil }
        guard let result = try candidates(a, b) else { return nil }
        return try projected(result)
    }

    static func evaluate(_ first: MathValue, _ second: MathValue) throws -> [MathPoint]? {
        try Task.checkCancellation()
        guard let a = try Primitive(first), let b = try Primitive(second) else { return nil }
        guard let result = try candidates(a, b) else { return nil }
        let inputExact = first.isExact && second.isExact
        var points: [MathPoint] = []
        for candidate in result {
            try Task.checkCancellation()
            let point = try MathPoint([candidate.x.mathValue(exact: inputExact), candidate.y.mathValue(exact: inputExact)])
            guard !points.contains(point) else {
                throw GeometryError.invalid("Distinct intersections cannot be separated by the available coordinate representation; no merged or incomplete point list is returned.")
            }
            points.append(point)
        }
        return points
    }

    private static func candidates(_ a: Primitive, _ b: Primitive) throws -> [QuadraticPoint]? {
        let candidates: [QuadraticPoint]
        switch (a, b) {
        case (.empty, _), (_, .empty): candidates = []
        case (.point(let p), .point(let q)):
            candidates = p == q ? [.rational(p)] : []
        case (.point(let p), .linear(let line)), (.linear(let line), .point(let p)):
            candidates = try line.contains(p) ? [.rational(p)] : []
        case (.point(let p), .circle(let circle)), (.circle(let circle), .point(let p)):
            let difference = p - circle.center
            candidates = difference.dot(difference) == circle.radiusSquared ? [.rational(p)] : []
        case (.linear(let a), .linear(let b)):
            candidates = try linearIntersections(a, b)
        case (.linear(let line), .circle(let circle)), (.circle(let circle), .linear(let line)):
            candidates = try lineCircleIntersections(line, circle)
        case (.circle(let a), .circle(let b)):
            candidates = try circleIntersections(a, b)
        case (.point(let p), .arc(let arc)), (.arc(let arc), .point(let p)):
            let delta = p - arc.circle.center
            if delta.dot(delta) == arc.circle.radiusSquared {
                candidates = try arc.contains(.rational(p)) ? [.rational(p)] : []
            } else { candidates = [] }
        case (.linear(let line), .arc(let arc)), (.arc(let arc), .linear(let line)):
            candidates = try lineCircleIntersections(line, arc.circle).filter { try arc.contains($0) }
        case (.circle(let circle), .arc(let arc)), (.arc(let arc), .circle(let circle)):
            if circle.center == arc.circle.center && circle.radiusSquared == arc.circle.radiusSquared {
                guard arc.kind == .singleton, let start = arc.start else { throw GeometryError.nonUniqueIntersection }
                candidates = [start.translated(by: circle.center)]
            } else { candidates = try circleIntersections(circle, arc.circle).filter { try arc.contains($0) } }
        case (.arc(let a), .arc(let b)):
            if a.circle.center == b.circle.center && a.circle.radiusSquared == b.circle.radiusSquared {
                candidates = try coincidentArcs(a, b)
            } else { candidates = try circleIntersections(a.circle, b.circle).filter { try a.contains($0) && b.contains($0) } }
        case (.point(let point), .conic(let conic)), (.conic(let conic), .point(let point)):
            candidates = conic.value(x: point.x, y: point.y).isZero ? [.rational(point)] : []
        case (.linear(let line), .conic(let conic)), (.conic(let conic), .linear(let line)):
            candidates = try lineConicIntersections(line, conic)
        case (.circle(let circle), .conic(let conic)), (.conic(let conic), .circle(let circle)):
            guard let result = try circleConicIntersections(circle, conic) else { return nil }
            candidates = result
        case (.arc(let arc), .conic(let conic)), (.conic(let conic), .arc(let arc)):
            guard let result = try circleConicIntersections(arc.circle, conic) else { return nil }
            candidates = try result.filter { try arc.contains($0) }
        case (.conic(let first), .conic(let second)):
            guard let result = try conicIntersections(first, second) else { return nil }
            candidates = result
        }
        return try candidates.sorted {
            let x = try $0.x.compared(to: $1.x)
            if x == 0 { return try $0.y.compared(to: $1.y) < 0 }
            return x < 0
        }
    }

    private static func projected(_ candidates: [QuadraticPoint]) throws -> [GeometryPoint] {
        var points: [GeometryPoint] = []
        for candidate in candidates {
            try Task.checkCancellation()
            let point = try candidate.projected()
            guard !points.contains(point) else {
                throw GeometryError.invalid("Distinct intersections cannot be separated by binary64 coordinates; no merged or incomplete point list is returned.")
            }
            points.append(point)
        }
        return points.sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
    }

    private struct ExactPoint: Equatable {
        var x: Rational
        var y: Rational
        init(_ x: Rational, _ y: Rational) { self.x = x; self.y = y }
        init(_ point: GeometryPoint) throws {
            guard point.isFinite else { throw GeometryError.invalid("Intersection coordinates must be finite.") }
            x = try Rational(exactBinary64: point.x)
            y = try Rational(exactBinary64: point.y)
        }
        init(_ point: MathPoint) throws {
            guard point.dimension == 2 else { throw GeometryError.invalid("An elementary planar intersection requires two-dimensional points.") }
            x = try ElementaryIntersections.rational(point.coordinates[0]); y = try ElementaryIntersections.rational(point.coordinates[1])
        }
        static func + (a: Self, b: Self) -> Self { Self(a.x + b.x, a.y + b.y) }
        static func - (a: Self, b: Self) -> Self { Self(a.x - b.x, a.y - b.y) }
        static func * (point: Self, scale: Rational) -> Self { Self(point.x * scale, point.y * scale) }
        func dot(_ other: Self) -> Rational { x * other.x + y * other.y }
        func cross(_ other: Self) -> Rational { x * other.y - y * other.x }
        var isZero: Bool { x.isZero && y.isZero }
    }

    private struct ParameterInterval {
        /// nil denotes the corresponding infinite bound.
        var lower: Rational?
        var upper: Rational?
        static let line = Self(lower: nil, upper: nil)
        static let ray = Self(lower: 0, upper: nil)
        static let segment = Self(lower: 0, upper: 1)
        func contains(_ value: QuadraticScalar) throws -> Bool {
            if let lower, try value.compared(to: lower) < 0 { return false }
            if let upper, try value.compared(to: upper) > 0 { return false }
            return true
        }
        func mapped(offset: Rational, factor: Rational) -> Self {
            let a = lower.map { offset + factor * $0 }
            let b = upper.map { offset + factor * $0 }
            return factor < 0 ? Self(lower: b, upper: a) : Self(lower: a, upper: b)
        }
    }

    private struct LinearPath {
        var origin: ExactPoint
        var direction: ExactPoint
        var interval: ParameterInterval
        /// This is only used after exact collinearity has been established.
        func parameter(of point: ExactPoint) throws -> Rational {
            let delta = point - origin
            if !direction.x.isZero { return try delta.x.divided(by: direction.x) }
            return try delta.y.divided(by: direction.y)
        }
        func contains(_ point: ExactPoint) throws -> Bool {
            guard (point - origin).cross(direction).isZero else { return false }
            let parameter = try parameter(of: point)
            return try interval.contains(.rational(parameter))
        }
    }

    private struct ExactCircle {
        var center: ExactPoint
        var radiusSquared: Rational
        var polynomial: RationalConicPolynomial {
            get throws { try RationalConicPolynomial(centerX: center.x, centerY: center.y, xSquared: 1, ySquared: 1, constant: -radiusSquared) }
        }
    }

    private enum Primitive {
        case empty, point(ExactPoint), linear(LinearPath), circle(ExactCircle), arc(ClosedArc), conic(RationalConicPolynomial)
        init(_ conic: RationalConicPolynomial) throws {
            if let finite = try conic.finiteLocus() {
                self = finite.first.map { .point(ExactPoint($0.x, $0.y)) } ?? .empty
                return
            }
            let c = conic.coefficients
            if c[1].isZero, c[0] == c[2], !c[0].isZero {
                let x = try (-c[3]).divided(by: 2*c[0]), y = try (-c[4]).divided(by: 2*c[0])
                let radiusSquared = try x*x + y*y - c[5].divided(by: c[0])
                self = .circle(ExactCircle(center: ExactPoint(x,y), radiusSquared: radiusSquared))
            } else { self = .conic(conic) }
        }
        init?(_ value: GeometryValue) throws {
            switch value {
            case .point(let point): self = .point(try ExactPoint(point))
            case .segment(let segment):
                let origin = try ExactPoint(segment.start), direction = try ExactPoint(segment.end) - origin
                self = direction.isZero ? .point(origin) : .linear(LinearPath(origin: origin, direction: direction, interval: .segment))
            case .ray(let ray):
                let origin = try ExactPoint(ray.origin), direction = try ExactPoint(ray.direction)
                guard !direction.isZero else { throw GeometryError.invalid("An intersection ray needs a nonzero direction.") }
                self = .linear(LinearPath(origin: origin, direction: direction, interval: .ray))
            case .line(let line):
                guard [line.a, line.b, line.c].allSatisfy(\.isFinite) else { throw GeometryError.invalid("Intersection line coefficients must be finite.") }
                let a = try Rational(exactBinary64: line.a), b = try Rational(exactBinary64: line.b), c = try Rational(exactBinary64: line.c)
                guard !a.isZero || !b.isZero else { throw GeometryError.invalid("An intersection line needs a nonzero normal.") }
                let origin: ExactPoint
                if !a.isZero { origin = try ExactPoint((-c).divided(by: a), 0) }
                else { origin = try ExactPoint(0, (-c).divided(by: b)) }
                self = .linear(LinearPath(origin: origin, direction: ExactPoint(-b, a), interval: .line))
            case .circle(let circle):
                guard circle.radius.isFinite, circle.radius >= 0 else { throw GeometryError.invalid("An intersection circle needs a finite nonnegative radius.") }
                let center = try ExactPoint(circle.center), radius = try Rational(exactBinary64: circle.radius)
                self = radius.isZero ? .point(center) : .circle(ExactCircle(center: center, radiusSquared: radius * radius))
            case .arc(let arc):
                let object: MathGeometryObject
                if let source = arc.source { object = try source.object() }
                else {
                    object = try MathGeometryObject(kind: .arc,
                        points: [MathPoint([.real(arc.center.x), .real(arc.center.y)])],
                        parameters: [.real(arc.radius), .real(arc.startAngle), .real(arc.sweepAngle)])
                }
                let descriptor = try MathArcDescriptor(arc: object)
                self = descriptor.radiusSquared.isZero ? .point(ExactPoint(descriptor.center[0], descriptor.center[1])) : .arc(try ClosedArc(descriptor))
            case .conic(let conic):
                guard let polynomial = try RationalConicPolynomial(conic) else { return nil }
                try self.init(polynomial)
            default: return nil
            }
        }
        init?(_ value: MathValue) throws {
            if let point = value.pointValue { self = .point(try ExactPoint(point)); return }
            if let segment = value.segmentValue {
                let origin = try ExactPoint(segment.start), direction = try ExactPoint(segment.end) - origin
                self = direction.isZero ? .point(origin) : .linear(LinearPath(origin: origin, direction: direction, interval: .segment))
                return
            }
            guard let geometry = value.geometryValue else { return nil }
            switch geometry.kind {
            case .line:
                let a = try ElementaryIntersections.rational(geometry.parameters[0]), b = try ElementaryIntersections.rational(geometry.parameters[1]), c = try ElementaryIntersections.rational(geometry.parameters[2])
                guard !a.isZero || !b.isZero else { throw GeometryError.invalid("An intersection line needs a nonzero normal.") }
                let origin: ExactPoint
                if !a.isZero { origin = try ExactPoint((-c).divided(by: a), 0) }
                else { origin = try ExactPoint(0, (-c).divided(by: b)) }
                self = .linear(LinearPath(origin: origin, direction: ExactPoint(-b, a), interval: .line))
            case .ray:
                let origin = try ExactPoint(geometry.points[0]), direction = try ExactPoint(geometry.points[1])
                guard !direction.isZero else { throw GeometryError.invalid("An intersection ray needs a nonzero direction.") }
                self = .linear(LinearPath(origin: origin, direction: direction, interval: .ray))
            case .circle:
                let center = try ExactPoint(geometry.points[0]), radius = try ElementaryIntersections.rational(geometry.parameters[0])
                guard radius >= 0 else { throw GeometryError.invalid("An intersection circle needs a nonnegative radius.") }
                self = radius.isZero ? .point(center) : .circle(ExactCircle(center: center, radiusSquared: radius * radius))
            case .arc:
                let descriptor = try MathArcDescriptor(arc: geometry)
                self = descriptor.radiusSquared.isZero ? .point(ExactPoint(descriptor.center[0], descriptor.center[1])) : .arc(try ClosedArc(descriptor))
            case .conic, .ellipse, .hyperbola, .parabola:
                guard let polynomial = try RationalConicPolynomial(geometry) else { return nil }
                try self.init(polynomial)
            default: return nil
            }
        }
    }

    /// Most intersections use a + b sqrt(d). A centered pair of parallel
    /// lines can add a second independent radical. Keep both exact until
    /// closed-path membership and coordinate ordering have been decided.
    private struct QuadraticScalar: Equatable {
        var constant: Rational
        var coefficient: Rational
        var radicand: Rational
        struct SecondRadical: Equatable {
            var coefficient: Rational
            let radicand: Rational
        }
        var extra: SecondRadical? = nil
        var isRational: Bool {
            trigonometric == nil && extra == nil && (coefficient.isZero || radicand.isZero)
        }
        struct Trigonometric: Equatable {
            var cosine: Rational
            var sine: Rational
            var angle: Rational
        }
        var trigonometric: Trigonometric? = nil
        static func rational(_ value: Rational) -> Self { Self(constant: value, coefficient: 0, radicand: 0) }
        static func trigonometric(cosine: Rational, sine: Rational, angle: Rational) -> Self {
            if angle.isZero { return .rational(cosine) }
            if cosine.isZero && sine.isZero { return .rational(0) }
            return Self(constant: 0, coefficient: 0, radicand: 0,
                trigonometric: Trigonometric(cosine: cosine, sine: angle < 0 ? -sine : sine, angle: angle < 0 ? -angle : angle))
        }
        func translated(by q: Rational) -> Self { var result = self; result.constant = result.constant + q; return result }
        func compared(to other: Self) throws -> Int {
            if self == other { return 0 }
            if let second = extra {
                if other.isRational { return translated(by: -other.constant).radicalSumSign() }
                if let right = other.extra, radicand == other.radicand, second.radicand == right.radicand {
                    let tail = SecondRadical(coefficient: second.coefficient - right.coefficient, radicand: second.radicand)
                    return Self(constant: constant - other.constant, coefficient: coefficient - other.coefficient,
                                radicand: radicand, extra: tail).radicalSumSign()
                }
            } else if isRational && other.extra != nil {
                return -(other.translated(by: -constant).radicalSumSign())
            }
            if let (a, b) = try Self.commonField(self, other) {
                return Self(constant: a.constant - b.constant, coefficient: a.coefficient - b.coefficient, radicand: a.radicand).quadraticSign()
            }
            var formula = PrecisionFormula()
            let lhs = formula.scalar(self), rhs = formula.scalar(other)
            return try formula.sign("(\(lhs))-(\(rhs))")
        }
        func compared(to value: Rational) throws -> Int { try compared(to: .rational(value)) }
        static func product(_ first: Self, _ second: Self) throws -> Self? {
            // Arc endpoints from a centered or three-point construction
            // are rational directions. Their cross products preserve this
            // same pair of radicals without numerical endpoint tests.
            if first.isRational, second.extra != nil { return second.scaledRadicals(by: first.constant) }
            if second.isRational, first.extra != nil { return first.scaledRadicals(by: second.constant) }
            guard let (a, b) = try commonField(first, second) else { return nil }
            let d = a.radicand
            return Self(constant: a.constant * b.constant + a.coefficient * b.coefficient * d,
                        coefficient: a.constant * b.coefficient + a.coefficient * b.constant, radicand: d)
        }
        /// Two positive nonsquare radicands generate the same quadratic field
        /// exactly when their ratio is a rational square. GMP square roots
        /// decide that condition without factoring an integer or rounding.
        static func commonField(_ first: Self, _ second: Self) throws -> (Self, Self)? {
            guard first.trigonometric == nil, second.trigonometric == nil,
                  first.extra == nil, second.extra == nil else { return nil }
            var a = first, b = second
            if a.coefficient.isZero { a.radicand = b.radicand; return (a, b) }
            if b.coefficient.isZero { b.radicand = a.radicand; return (a, b) }
            if a.radicand == b.radicand { return (a, b) }
            guard let scale = try ElementaryIntersections.rationalSquareRoot(b.radicand.divided(by: a.radicand)) else { return nil }
            b.coefficient = b.coefficient * scale
            b.radicand = a.radicand
            return (a, b)
        }
        private func scaledRadicals(by factor: Rational) -> Self {
            if factor.isZero { return .rational(0) }
            var result = self
            result.constant = constant * factor
            result.coefficient = coefficient * factor
            if let extra { result.extra?.coefficient = extra.coefficient * factor }
            return result
        }

        /// For opposite signs of p = a + b sqrt(d) and c sqrt(f), the
        /// sign of their sum is sign(p) times sign(p² − c² f). The latter
        /// is a single quadratic-field comparison with rational coefficients.
        private func radicalSumSign() -> Int {
            let first = quadraticSign()
            guard let second = extra, !second.coefficient.isZero else { return first }
            let tail = second.coefficient < 0 ? -1 : 1
            if first == 0 || first == tail { return tail }
            let difference = constant * constant + coefficient * coefficient * radicand
                - second.coefficient * second.coefficient * second.radicand
            return first * Self(constant: difference, coefficient: 2 * constant * coefficient,
                                radicand: radicand).quadraticSign()
        }
        private func quadraticSign() -> Int {
            let a = constant
            func sign(_ q: Rational) -> Int { q.isZero ? 0 : (q < 0 ? -1 : 1) }
            if coefficient.isZero || radicand.isZero { return sign(a) }
            if a.isZero { return sign(coefficient) }
            if sign(a) == sign(coefficient) { return sign(a) }
            let difference = a * a - coefficient * coefficient * radicand
            return sign(a) * sign(difference)
        }
        func projected() throws -> Double {
            try Task.checkCancellation()
            if trigonometric != nil || extra != nil {
                var formula = PrecisionFormula(); let source = formula.scalar(self)
                return try formula.value(source)
            }
            if coefficient.isZero || radicand.isZero { return try ElementaryIntersections.finiteProjection(constant) }
            if constant.isZero {
                let squared = coefficient * coefficient * radicand
                let magnitude = try squared.roundedBinary64(squareRoot: true)
                guard magnitude.isFinite, magnitude != 0 else { throw MathError.resourceLimit("A nonzero intersection coordinate is outside binary64 range.") }
                return coefficient < 0 ? -magnitude : magnitude
            }
            var engine = MathEngine()
            engine.constants = ["a": .exact(constant), "b": .exact(coefficient), "d": .exact(radicand)]
            return try engine.highPrecisionBinary64("a + b * builtin(sqrt, d)")
        }
        func mathValue(exact: Bool) throws -> MathValue {
            if exact && isRational { return .exact(constant) }
            return .real(try projected())
        }
    }

    private struct PrecisionFormula {
        var engine = MathEngine()
        var next = 0
        mutating func number(_ value: Rational) -> String {
            let name = "arc\(next)"; next += 1; engine.constants[name] = .exact(value); return name
        }
        mutating func scalar(_ value: QuadraticScalar) -> String {
            let constant = number(value.constant)
            if let trig = value.trigonometric {
                let cosine = number(trig.cosine), sine = number(trig.sine), angle = number(trig.angle)
                return "(\(constant)+\(cosine)*builtin(cos,\(angle))+\(sine)*builtin(sin,\(angle)))"
            }
            if value.isRational { return constant }
            let coefficient = number(value.coefficient), radicand = number(value.radicand)
            let first = "\(constant)+\(coefficient)*builtin(sqrt,\(radicand))"
            guard let second = value.extra else { return "(\(first))" }
            let factor = number(second.coefficient), square = number(second.radicand)
            return "(\(first)+\(factor)*builtin(sqrt,\(square)))"
        }
        func value(_ source: String) throws -> Double { try engine.highPrecisionBinary64(source) }
        func sign(_ source: String) throws -> Int {
            try Task.checkCancellation()
            return Int(try value("if((\(source))<0,-1,if((\(source))>0,1,0))"))
        }
    }

    private struct QuadraticPoint: Equatable {
        var x: QuadraticScalar
        var y: QuadraticScalar
        static func rational(_ point: ExactPoint) -> Self { Self(x: .rational(point.x), y: .rational(point.y)) }
        static func along(_ line: LinearPath, parameter: QuadraticScalar) -> Self {
            Self(x: QuadraticScalar(constant: line.origin.x + line.direction.x * parameter.constant,
                                    coefficient: line.direction.x * parameter.coefficient, radicand: parameter.radicand),
                 y: QuadraticScalar(constant: line.origin.y + line.direction.y * parameter.constant,
                                    coefficient: line.direction.y * parameter.coefficient, radicand: parameter.radicand))
        }
        func translated(by offset: ExactPoint) -> Self { Self(x: x.translated(by: offset.x), y: y.translated(by: offset.y)) }
        func projected() throws -> GeometryPoint { try GeometryPoint(x: x.projected(), y: y.projected()) }
    }

    private struct ClosedArc {
        enum Kind: Equatable { case full, singleton, proper }
        var circle: ExactCircle
        var kind: Kind
        /// For a proper arc these are always in counterclockwise set order.
        var start: QuadraticPoint?
        var end: QuadraticPoint?
        init(_ descriptor: MathArcDescriptor) throws {
            circle = ExactCircle(center: ExactPoint(descriptor.center[0], descriptor.center[1]), radiusSquared: descriptor.radiusSquared)
            switch descriptor.boundary {
            case .endpoints(let p, let q, let ccw):
                let first = QuadraticPoint.rational(ExactPoint(p[0], p[1])), last = QuadraticPoint.rational(ExactPoint(q[0], q[1]))
                kind = p == q ? .singleton : .proper
                start = ccw ? first : last; end = ccw ? last : first
            case .radians(let angle, let sweep, let radius, let m):
                var formula = PrecisionFormula()
                let magnitude = formula.number(sweep < 0 ? -sweep : sweep)
                if try formula.sign("\(magnitude)-2*pi") >= 0 { kind = .full; start = nil; end = nil; return }
                kind = sweep.isZero ? .singleton : .proper
                func direction(_ at: Rational) -> QuadraticPoint {
                    QuadraticPoint(x: .trigonometric(cosine: radius * m[0][0], sine: radius * m[0][1], angle: at),
                                   y: .trigonometric(cosine: radius * m[1][0], sine: radius * m[1][1], angle: at))
                }
                let ccw = (sweep >= 0) == (m[0][0] * m[1][1] - m[0][1] * m[1][0] > 0)
                let first = direction(angle), last = direction(angle + sweep)
                start = ccw ? first : last; end = ccw ? last : first
            }
        }
        func contains(_ point: QuadraticPoint, strictly: Bool = false) throws -> Bool {
            let direction = point.translated(by: ExactPoint(-circle.center.x, -circle.center.y))
            return try containsDirection(direction, strictly: strictly)
        }
        func containsDirection(_ point: QuadraticPoint, strictly: Bool = false) throws -> Bool {
            try Task.checkCancellation()
            if kind == .full { return true }
            guard let start, let end else { throw MathError.nonConvergence("The arc has no certified boundary") }
            let fromStart = try angularCompare(start, point), toEnd = try angularCompare(point, end)
            if fromStart == 0 || toEnd == 0 { return !strictly }
            if kind == .singleton { return false }
            if try angularCompare(start, end) < 0 { return fromStart < 0 && toEnd < 0 }
            return fromStart < 0 || toEnd < 0
        }
    }

    /// Standard cyclic direction order: half-plane followed by the sign of
    /// the oriented area. MPFR is used only when a raw-radian boundary needs
    /// transcendental values; an uncertain sign is never treated as zero.
    private static func angularCompare(_ a: QuadraticPoint, _ b: QuadraticPoint) throws -> Int {
        if a == b { return 0 }
        func half(_ p: QuadraticPoint) throws -> Int {
            let y = try p.y.compared(to: 0)
            if y > 0 { return 0 }
            if y == 0 { return try p.x.compared(to: 0) > 0 ? 0 : 1 }
            return 1
        }
        let firstHalf = try half(a), secondHalf = try half(b)
        if firstHalf != secondHalf { return firstHalf < secondHalf ? -1 : 1 }
        if let first = try QuadraticScalar.product(a.x, b.y), let second = try QuadraticScalar.product(a.y, b.x) {
            return -(try first.compared(to: second))
        }
        var formula = PrecisionFormula()
        let ax = formula.scalar(a.x), ay = formula.scalar(a.y), bx = formula.scalar(b.x), by = formula.scalar(b.y)
        let cross = try formula.sign("\(ax)*\(by)-\(ay)*\(bx)")
        return -cross
    }

    private static func coincidentArcs(_ a: ClosedArc, _ b: ClosedArc) throws -> [QuadraticPoint] {
        try Task.checkCancellation()
        if a.kind == .full || b.kind == .full {
            let other = a.kind == .full ? b : a
            if other.kind == .singleton, let point = other.start { return [point.translated(by: a.circle.center)] }
            throw GeometryError.nonUniqueIntersection
        }
        guard let p = a.start, let q = a.end, let r = b.start, let s = b.end else {
            throw MathError.nonConvergence("The coincident arcs have unresolved boundaries")
        }
        if a.kind == .singleton { return try b.containsDirection(p) ? [p.translated(by: a.circle.center)] : [] }
        if b.kind == .singleton { return try a.containsDirection(r) ? [r.translated(by: a.circle.center)] : [] }
        if try angularCompare(p, r) == 0 || angularCompare(q, s) == 0 { throw GeometryError.nonUniqueIntersection }
        if try b.containsDirection(p, strictly: true) || b.containsDirection(q, strictly: true)
            || a.containsDirection(r, strictly: true) || a.containsDirection(s, strictly: true) {
            throw GeometryError.nonUniqueIntersection
        }
        var endpoints: [QuadraticPoint] = []
        for point in [p, q] {
            try Task.checkCancellation()
            guard try b.containsDirection(point) else { continue }
            if try !endpoints.contains(where: { try angularCompare($0, point) == 0 }) { endpoints.append(point) }
        }
        return endpoints.map { $0.translated(by: a.circle.center) }
    }

    private static func finiteProjection(_ rational: Rational) throws -> Double {
        let value = try rational.roundedBinary64()
        guard value.isFinite, value != 0 || rational.isZero else { throw MathError.resourceLimit("A nonzero intersection coordinate is outside binary64 range.") }
        return value
    }

    private static func rational(_ value: MathValue) throws -> Rational {
        try Task.checkCancellation()
        let result: Rational
        if case .exact(let q) = value { result = q }
        else { result = try Rational(exactBinary64: value.requireReal()) }
        // Match the established native rational conversion's integer input
        // bound before forming a finite number of quadratic products.
        guard result.numerator.description.utf8.count <= 4096, result.denominator.description.utf8.count <= 4096 else {
            throw MathError.resourceLimit("Elementary intersections permit at most 4096 decimal bytes per input integer.")
        }
        return result
    }

    private static func rootPair(constant: Rational, coefficient: Rational, radicand: Rational) throws -> [QuadraticScalar] {
        try Task.checkCancellation()
        if radicand < 0 { return [] }
        if radicand.isZero { return [.rational(constant)] }
        if let root = try rationalSquareRoot(radicand) {
            let offset = coefficient * root
            return [.rational(constant - offset), .rational(constant + offset)]
        }
        return [QuadraticScalar(constant: constant, coefficient: -coefficient, radicand: radicand),
                QuadraticScalar(constant: constant, coefficient: coefficient, radicand: radicand)]
    }

    private static func rationalSquareRoot(_ value: Rational) throws -> Rational? {
        guard value >= 0 else { return nil }
        let n = try value.numerator.squareRoot(), d = try value.denominator.squareRoot()
        try Task.checkCancellation()
        guard n.remainder.isZero, d.remainder.isZero else { return nil }
        return try Rational(n.root, d.root)
    }

    private static func linearIntersections(_ first: LinearPath, _ second: LinearPath) throws -> [QuadraticPoint] {
        let delta = second.origin - first.origin, determinant = first.direction.cross(second.direction)
        if !determinant.isZero {
            let t = try delta.cross(second.direction).divided(by: determinant)
            let u = try delta.cross(first.direction).divided(by: determinant)
            guard try first.interval.contains(.rational(t)), try second.interval.contains(.rational(u)) else { return [] }
            return [.rational(first.origin + first.direction * t)]
        }
        guard delta.cross(first.direction).isZero else { return [] }
        let offset = try first.parameter(of: second.origin)
        let factor: Rational
        if !first.direction.x.isZero { factor = try second.direction.x.divided(by: first.direction.x) }
        else { factor = try second.direction.y.divided(by: first.direction.y) }
        let interval = second.interval.mapped(offset: offset, factor: factor)
        let lower = [first.interval.lower, interval.lower].compactMap { $0 }.max()
        let upper = [first.interval.upper, interval.upper].compactMap { $0 }.min()
        if let lower, let upper {
            if lower > upper { return [] }
            if lower == upper { return [.rational(first.origin + first.direction * lower)] }
        }
        throw GeometryError.nonUniqueIntersection
    }

    private static func lineCircleIntersections(_ line: LinearPath, _ circle: ExactCircle) throws -> [QuadraticPoint] {
        let delta = line.origin - circle.center
        let a = line.direction.dot(line.direction), b = 2 * delta.dot(line.direction)
        let c = delta.dot(delta) - circle.radiusSquared
        let discriminant = b * b - 4 * a * c
        let roots = try rootPair(constant: (-b).divided(by: 2 * a), coefficient: Rational(1).divided(by: 2 * a), radicand: discriminant)
        return try roots.filter { try line.interval.contains($0) }.map { QuadraticPoint.along(line, parameter: $0) }
    }

    private static func lineConicIntersections(_ line: LinearPath, _ conic: RationalConicPolynomial) throws -> [QuadraticPoint] {
        let c = conic.coefficients, p = line.origin, d = line.direction
        let a = c[0]*d.x*d.x + c[1]*d.x*d.y + c[2]*d.y*d.y
        let b = 2*c[0]*p.x*d.x + c[1]*(p.x*d.y+p.y*d.x) + 2*c[2]*p.y*d.y + c[3]*d.x + c[4]*d.y
        let constant = conic.value(x: p.x, y: p.y)
        let roots: [QuadraticScalar]
        if a.isZero {
            if b.isZero {
                if constant.isZero { throw GeometryError.nonUniqueIntersection }
                return []
            }
            roots = [try .rational((-constant).divided(by: b))]
        } else {
            roots = try rootPair(constant: (-b).divided(by: 2*a), coefficient: Rational(1).divided(by: 2*a), radicand: b*b - 4*a*constant)
        }
        return try roots.filter { try line.interval.contains($0) }.map { QuadraticPoint.along(line, parameter: $0) }
    }

    /// For a rank-one quadratic centered at the circle's center, write the
    /// equation in local coordinates z as (n·z)² = k. The perpendicular
    /// projection then has square |n|² r² − k. Each independent sign choice
    /// gives one point, with a single choice at zero. Retaining both radicals
    /// avoids turning nearby secants into tangencies in a rounded resultant.
    private static func circleConicIntersections(_ circle: ExactCircle,
                                                 _ conic: RationalConicPolynomial) throws -> [QuadraticPoint]? {
        try Task.checkCancellation()
        let c = conic.coefficients, center = circle.center
        guard 4*c[0]*c[2] == c[1]*c[1],
              (2*c[0]*center.x + c[1]*center.y + c[3]).isZero,
              (c[1]*center.x + 2*c[2]*center.y + c[4]).isZero else {
            return try conicIntersections(circle.polynomial, conic)
        }
        // Normalize by the larger diagonal so |n|² lies in [1,2] even
        // for negative, very large or very small common coefficient scales.
        let useX = (c[0] < 0 ? -c[0] : c[0]) >= (c[2] < 0 ? -c[2] : c[2])
        let pivot = useX ? c[0] : c[2]
        guard !pivot.isZero else { throw MathError.nonConvergence("The centered quadratic has no rank-one direction.") }
        let slope = try c[1].divided(by: 2 * pivot)
        let n = useX ? ExactPoint(1, slope) : ExactPoint(slope, 1)
        let s = n.dot(n)
        let k = try (-conic.value(x: center.x, y: center.y)).divided(by: pivot)
        let perpendicular = s * circle.radiusSquared - k
        guard k >= 0, perpendicular >= 0 else { return [] }
        let us = try rootPair(constant: 0, coefficient: 1, radicand: k.divided(by: s*s))
        let vs = try rootPair(constant: 0, coefficient: 1, radicand: perpendicular.divided(by: s*s))

        func coordinate(_ origin: Rational, _ a: Rational, _ u: QuadraticScalar,
                        _ b: Rational, _ v: QuadraticScalar) throws -> QuadraticScalar {
            let constant = origin + a*u.constant + b*v.constant
            let first = a*u.coefficient, last = b*v.coefficient
            if first.isZero { return .init(constant: constant, coefficient: last, radicand: v.radicand) }
            if last.isZero { return .init(constant: constant, coefficient: first, radicand: u.radicand) }
            if let (left, right) = try QuadraticScalar.commonField(u, v) {
                return .init(constant: constant, coefficient: a*left.coefficient + b*right.coefficient,
                             radicand: left.radicand)
            }
            return .init(constant: constant, coefficient: first, radicand: u.radicand,
                         extra: .init(coefficient: last, radicand: v.radicand))
        }
        var result: [QuadraticPoint] = []
        for u in us { for v in vs {
            try Task.checkCancellation()
            let x = try coordinate(center.x, n.x, u, -n.y, v)
            let y = try coordinate(center.y, n.y, u, n.x, v)
            result.append(.init(x: x, y: y))
        } }
        return result
    }

    /// Exact reductions and native factorable resultants precede coordinate
    /// projection. A nil result retains the numerical backend's stated limits.
    private static func conicIntersections(_ first: RationalConicPolynomial, _ second: RationalConicPolynomial) throws -> [QuadraticPoint]? {
        try Task.checkCancellation()
        let a = first.coefficients, b = second.coefficients
        if first.isProportional(to: second) { throw GeometryError.nonUniqueIntersection }

        // Equal quadratic parts up to scale leave a line or a nonzero constant.
        if let pivot = (0..<3).first(where: { !a[$0].isZero }), !b[pivot].isZero {
            let difference = (0..<6).map { b[$0]*a[pivot] - a[$0]*b[pivot] }
            if difference.prefix(3).allSatisfy(\.isZero) {
                let x = difference[3], y = difference[4], constant = difference[5]
                if x.isZero && y.isZero { return [] }
                let origin = try !x.isZero ? ExactPoint((-constant).divided(by: x), 0) : ExactPoint(0, (-constant).divided(by: y))
                let line = LinearPath(origin: origin, direction: ExactPoint(-y,x), interval: .line)
                return try lineConicIntersections(line, first)
            }
        }

        // Concentric, axis-aligned quadratics form a linear system in the two
        // squared coordinates. The tiny difference between A and C remains
        // exact, including tangency and empty versus four-point intersections.
        if a[1].isZero, b[1].isZero, !a[0].isZero, !a[2].isZero, !b[0].isZero, !b[2].isZero {
            let ax = try (-a[3]).divided(by: 2*a[0]), ay = try (-a[4]).divided(by: 2*a[2])
            let bx = try (-b[3]).divided(by: 2*b[0]), by = try (-b[4]).divided(by: 2*b[2])
            let determinant = a[0]*b[2] - b[0]*a[2]
            if ax == bx, ay == by, !determinant.isZero {
                let af = first.value(x: ax, y: ay), bf = second.value(x: bx, y: by)
                let xSquared = try (a[2]*bf - b[2]*af).divided(by: determinant)
                let ySquared = try (b[0]*af - a[0]*bf).divided(by: determinant)
                if xSquared < 0 || ySquared < 0 { return [] }
                let xs = try rootPair(constant: ax, coefficient: 1, radicand: xSquared)
                let ys = try rootPair(constant: ay, coefficient: 1, radicand: ySquared)
                return xs.flatMap { x in ys.map { y in QuadraticPoint(x: x, y: y) } }
            }
        }
        return try factoredResultantIntersections(first, second)
    }

    /// Every finite intersection projects to a root of each nonzero resultant.
    /// FLINT supplies all rational factors and verifies their product. If each
    /// factor with real roots has degree at most two, those roots are exhaustive
    /// here; exact Sturm counts may exclude higher factors with no real roots.
    /// Cartesian pairing plus exact original incidence
    /// removes leading-coefficient artifacts and unrelated coordinate roots.
    private static func factoredResultantIntersections(_ first: RationalConicPolynomial, _ second: RationalConicPolynomial) throws -> [QuadraticPoint]? {
        let xResultant = try RationalConicPolynomial.resultant(first, second)
        let yResultant = try RationalConicPolynomial.resultant(first.swappingAxes(), second.swappingAxes())
        if xResultant.allSatisfy(\.isZero) || yResultant.allSatisfy(\.isZero) {
            // Finite empty/singleton loci and proportional polynomials have
            // already been classified before entering this path.
            throw GeometryError.nonUniqueIntersection
        }
        let xs: [QuadraticScalar]?, ys: [QuadraticScalar]?
        do {
            xs = try rootsOfQuadraticFactors(xResultant)
            ys = try rootsOfQuadraticFactors(yResultant)
        } catch MathError.resourceLimit {
            // This optional exact path must not tighten the established
            // numerical backend's coefficient/projection resource boundary.
            return nil
        }
        if xs?.isEmpty == true || ys?.isEmpty == true { return [] }
        guard let xs, let ys else { return nil }
        var result: [QuadraticPoint] = []
        for x in xs { for y in ys {
            try Task.checkCancellation()
            let point = QuadraticPoint(x: x, y: y)
            if try liesOnConic(point, first), try liesOnConic(point, second) { result.append(point) }
        } }
        guard result.count <= 4 else { throw MathError.nonConvergence("Exact conic incidence exceeded the finite quadratic intersection bound.") }
        return result
    }

    private static func rootsOfQuadraticFactors(_ coefficients: [Rational]) throws -> [QuadraticScalar]? {
        let result = try RationalPolynomialFactorization.factor(coefficients)
        var roots: [QuadraticScalar] = []
        for factor in result.factors {
            let c = factor.coefficients
            if c.count > 3 {
                // A mature exact Sturm count may prove that an irreducible
                // higher factor has no real root. A positive count still
                // requires root isolation that this path does not implement.
                guard try factor.realRootCount() == 0 else { return nil }
                continue
            }
            // Multiplicity affects algebraic tangency, not point cardinality.
            // Distinct irreducible factors cannot share a coordinate root.
            if c.count == 2 { roots.append(try .rational((-c[0]).divided(by: c[1]))) }
            else {
                roots += try rootPair(constant: (-c[1]).divided(by: 2*c[2]), coefficient: Rational(1).divided(by: 2*c[2]), radicand: c[1]*c[1] - 4*c[2]*c[0])
            }
        }
        return roots
    }

    /// Exact zero in Q(sqrt(d),sqrt(f)), with at most four rational basis
    /// coefficients. The root constructor has already reduced rational square
    /// roots. A shared quadratic field is collapsed before testing zero; in
    /// distinct fields {1,sqrt(d),sqrt(f),sqrt(d*f)} is linearly independent.
    private static func liesOnConic(_ point: QuadraticPoint, _ conic: RationalConicPolynomial) throws -> Bool {
        let c = conic.coefficients
        var x = point.x, y = point.y
        let shared = try QuadraticScalar.commonField(x, y)
        if let (a, b) = shared { x = a; y = b }
        let rational = c[0]*(x.constant*x.constant + x.coefficient*x.coefficient*x.radicand)
            + c[1]*x.constant*y.constant
            + c[2]*(y.constant*y.constant + y.coefficient*y.coefficient*y.radicand)
            + c[3]*x.constant + c[4]*y.constant + c[5]
        let xRadical = x.coefficient * (2*c[0]*x.constant + c[1]*y.constant + c[3])
        let yRadical = y.coefficient * (c[1]*x.constant + 2*c[2]*y.constant + c[4])
        let productRadical = c[1]*x.coefficient*y.coefficient
        if shared != nil {
            return (rational + productRadical*x.radicand).isZero && (xRadical + yRadical).isZero
        }
        return rational.isZero && xRadical.isZero && yRadical.isZero && productRadical.isZero
    }

    private static func circleIntersections(_ first: ExactCircle, _ second: ExactCircle) throws -> [QuadraticPoint] {
        let delta = second.center - first.center, distanceSquared = delta.dot(delta)
        if distanceSquared.isZero {
            if first.radiusSquared == second.radiusSquared { throw GeometryError.nonUniqueIntersection }
            return []
        }
        let firstSquared = first.radiusSquared, secondSquared = second.radiusSquared
        let difference = distanceSquared + firstSquared - secondSquared
        let discriminant = 4 * firstSquared * distanceSquared - difference * difference
        let along = try difference.divided(by: 2 * distanceSquared)
        let center = first.center + delta * along
        let perpendicular = ExactPoint(-delta.y, delta.x)
        let offsets = try rootPair(constant: 0, coefficient: Rational(1).divided(by: 2 * distanceSquared), radicand: discriminant)
        let perpendicularLine = LinearPath(origin: center, direction: perpendicular, interval: .line)
        return offsets.map { QuadraticPoint.along(perpendicularLine, parameter: $0) }
    }
}

public extension GeometryOperations {
    /// Shared exact primitive path used before the automation adapter creates
    /// numerical render values. nil means that a conic or another object must
    /// use its existing backend. Rational outputs retain exact source data;
    /// irrational coordinates use the same certified binary64 projection.
    static func elementaryIntersections(_ first: MathValue, _ second: MathValue) throws -> [MathPoint]? {
        try ElementaryIntersections.evaluate(first, second)
    }
}
