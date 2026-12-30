import Foundation

/// A genuine component failure, translated at the shared-engine boundary.
/// Expected holes in a function's domain are not whole-component failures.
public struct PlotComponentError: Codable, Equatable, Sendable, Error, LocalizedError {
    public let code: String
    public let message: String

    public init(code: String, message: String) {
        self.code = code
        self.message = message
    }

    public var errorDescription: String? { message }

    public func validate() throws {
        guard !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw PlotError.invalidArgument("A component failure must retain its actual error code and message")
        }
    }

    private enum CodingKeys: String, CodingKey { case code, message }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        code = try values.decode(String.self, forKey: .code)
        message = try values.decode(String.self, forKey: .message)
        try validate()
    }

    public func encode(to encoder: Encoder) throws {
        try validate()
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(code, forKey: .code)
        try values.encode(message, forKey: .message)
    }
}

/// One list leaf, with its own complete geometry and topology. Paths are
/// one-based mathematical list indices; [] identifies an ordinary scalar.
///
/// No geometry and no componentError means that this sampling produced no
/// finite geometry. A diagnostic is required in that case. It is not evidence
/// that the underlying equation has no solutions. An empty geometry value may
/// also preserve a sampler's own detailed warnings and evaluation count.
public struct PlotSeriesMember<Geometry: Codable & Sendable>: Codable, Sendable {
    public let path: [Int]
    public let geometry: Geometry?
    public let componentError: PlotComponentError?
    public let diagnostics: [String]

    public init(path: [Int], geometry: Geometry? = nil, componentError: PlotComponentError? = nil,
                diagnostics: [String] = []) {
        self.path = path
        self.geometry = geometry
        self.componentError = componentError
        self.diagnostics = diagnostics
    }

    public func validate() throws {
        guard path.allSatisfy({ $0 > 0 }) else {
            throw PlotError.invalidArgument("Plot component paths use positive, one-based list indices")
        }
        guard geometry == nil || componentError == nil else {
            throw PlotError.invalidArgument("A plot member cannot simultaneously contain geometry and a component failure")
        }
        try componentError?.validate()
        guard geometry != nil || componentError != nil || diagnostics.contains(where: {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }) else {
            throw PlotError.invalidArgument("A plot member without finite geometry requires a diagnostic explaining the sampling outcome")
        }
    }

    private enum CodingKeys: String, CodingKey { case path, geometry, componentError, diagnostics }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        path = try values.decode([Int].self, forKey: .path)
        geometry = try values.decodeIfPresent(Geometry.self, forKey: .geometry)
        componentError = try values.decodeIfPresent(PlotComponentError.self, forKey: .componentError)
        diagnostics = try values.decodeIfPresent([String].self, forKey: .diagnostics) ?? []
        try validate()
    }

    public func encode(to encoder: Encoder) throws {
        try validate()
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(path, forKey: .path)
        try values.encodeIfPresent(geometry, forKey: .geometry)
        try values.encodeIfPresent(componentError, forKey: .componentError)
        try values.encode(diagnostics, forKey: .diagnostics)
    }
}

extension PlotSeriesMember: Equatable where Geometry: Equatable {}

/// A list-aware plotting result shared by native views, transports and export.
/// Members retain their mathematical paths when another member has no samples
/// or fails. They must never be concatenated into one continuous curve or mesh.
///
/// isList distinguishes a scalar from a one-element or empty list. evaluationCount
/// is the caller's actual aggregate work count, not a fabricated product of a
/// per-member sample target and the number of members.
public struct PlotSeries<Geometry: Codable & Sendable>: Codable, Sendable {
    public let isList: Bool
    public let members: [PlotSeriesMember<Geometry>]
    public let evaluationCount: Int
    public let diagnostics: [String]

    public init(isList: Bool, members: [PlotSeriesMember<Geometry>], evaluationCount: Int,
                diagnostics: [String] = []) {
        self.isList = isList
        self.members = members
        self.evaluationCount = evaluationCount
        self.diagnostics = diagnostics
    }

    public func validate() throws {
        guard evaluationCount >= 0 else {
            throw PlotError.invalidArgument("A plot series evaluation count cannot be negative")
        }
        if isList {
            guard members.allSatisfy({ !$0.path.isEmpty }) else {
                throw PlotError.invalidArgument("List plot members must retain their nonempty component paths")
            }
        } else {
            guard members.count == 1, members[0].path.isEmpty else {
                throw PlotError.invalidArgument("A scalar plot series has exactly one member with an empty component path")
            }
        }
        var previous: [Int]?
        for member in members {
            try Task.checkCancellation()
            try member.validate()
            if let previous {
                guard previous.lexicographicallyPrecedes(member.path), !member.path.starts(with: previous) else {
                    throw PlotError.invalidArgument("Plot component paths must be unique list leaves in numeric index order")
                }
            }
            previous = member.path
        }
    }

    private enum CodingKeys: String, CodingKey { case isList, members, evaluationCount, diagnostics }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        isList = try values.decode(Bool.self, forKey: .isList)
        members = try values.decode([PlotSeriesMember<Geometry>].self, forKey: .members)
        evaluationCount = try values.decode(Int.self, forKey: .evaluationCount)
        diagnostics = try values.decodeIfPresent([String].self, forKey: .diagnostics) ?? []
        try validate()
    }

    public func encode(to encoder: Encoder) throws {
        try validate()
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(isList, forKey: .isList)
        try values.encode(members, forKey: .members)
        try values.encode(evaluationCount, forKey: .evaluationCount)
        try values.encode(diagnostics, forKey: .diagnostics)
    }
}

extension PlotSeries: Equatable where Geometry: Equatable {}
