import Foundation

public enum SliderAnimationMode: String, Codable, CaseIterable, Sendable {
    case loop, pingPong, once
}

public enum SliderAnimationDirection: String, Codable, CaseIterable, Sendable {
    case forward, reverse
}

/// Editable, portable slider data. Runtime clocks and running/paused animation
/// state are intentionally not part of the document: opening a file never plays it.
public struct SliderConfiguration: Codable, Equatable, Sendable {
    public var variable: String
    public var minimum: Double
    public var maximum: Double
    public var step: Double
    public var value: Double
    /// Seconds for one traversal of the resolved range. A ping-pong cycle takes
    /// twice this duration; the direction setting selects the initial leg.
    public var period: Double
    /// A nonblank expression supersedes its numeric fallback and is evaluated
    /// by the workspace's shared mathematics context at each edit or animation tick.
    public var minimumExpression: String?
    public var maximumExpression: String?
    public var stepExpression: String?
    /// Missing values preserve the original forward-loop document behavior.
    public var animationMode: SliderAnimationMode?
    public var animationDirection: SliderAnimationDirection?

    public init(variable: String = "a", minimum: Double = -10, maximum: Double = 10,
                step: Double = 0.1, value: Double = 1, period: Double = 4,
                minimumExpression: String? = nil, maximumExpression: String? = nil,
                stepExpression: String? = nil, animationMode: SliderAnimationMode? = nil,
                animationDirection: SliderAnimationDirection? = nil) {
        self.variable = variable; self.minimum = minimum; self.maximum = maximum
        self.step = step; self.value = value; self.period = period
        self.minimumExpression = minimumExpression; self.maximumExpression = maximumExpression
        self.stepExpression = stepExpression; self.animationMode = animationMode
        self.animationDirection = animationDirection
    }

    public var resolvedMode: SliderAnimationMode { animationMode ?? .loop }
    public var resolvedDirection: SliderAnimationDirection { animationDirection ?? .forward }

    /// Readable source metadata for rendered exports. Expressions are labeled as
    /// formulas; an export never reports numeric fallbacks as resolved bounds.
    public var sourceDescription: String {
        func field(_ name: String, _ expression: String?, _ fallback: Double) -> String {
            if let source = Self.expression(expression) { return "\(name) formula: \(source)" }
            return "\(name): \(fallback)"
        }
        let fields = [field("minimum", minimumExpression, minimum),
                      field("maximum", maximumExpression, maximum),
                      field("step", stepExpression, step)]
        return "\(variable) = \(value); " + fields.joined(separator: "; ")
            + "; animation: \(resolvedMode.rawValue), \(resolvedDirection.rawValue); one traversal: \(period) s"
    }

    /// Structural validation does not invent an expression evaluator in the
    /// document module. Dynamic bounds are checked after the entire workspace
    /// transaction is evaluated by WorkspaceSliders.
    public func validated() throws -> Self {
        let values = [minimum, maximum, step, value, period]
        guard !variable.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              values.allSatisfy(\.isFinite), minimum < maximum,
              (maximum - minimum).isFinite, step > 0, period > 0 else {
            throw DocumentError.invalid("Invalid slider numeric fallback range, value, step or timing")
        }
        for expression in [minimumExpression, maximumExpression, stepExpression] {
            if let expression, expression.utf8.count > 65_536 {
                throw DocumentError.invalid("A slider bound or step formula may contain at most 65536 UTF-8 bytes")
            }
        }
        if Self.expression(minimumExpression) == nil, value < minimum {
            throw DocumentError.invalid("Slider value is below its minimum")
        }
        if Self.expression(maximumExpression) == nil, value > maximum {
            throw DocumentError.invalid("Slider value is above its maximum")
        }
        return self
    }

    public static func expression(_ source: String?) -> String? {
        guard let source else { return nil }
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
