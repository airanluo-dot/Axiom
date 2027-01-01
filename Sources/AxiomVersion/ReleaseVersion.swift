import Foundation
import AxiomResources

public enum UpdateChannel: String, Codable, Sendable, CaseIterable { case beta, stable }

/// SemVer precedence. Build metadata is retained but does not affect precedence.
public struct SemanticVersion: Codable, Hashable, Sendable, Comparable, CustomStringConvertible {
    public let major: Int
    public let minor: Int
    public let patch: Int
    public let prerelease: [String]
    public let metadata: [String]

    public init(_ value: String) throws {
        let input = value.hasPrefix("v") ? String(value.dropFirst()) : value
        let metadataSplit = input.split(separator: "+", maxSplits: 1, omittingEmptySubsequences: false)
        let preSplit = metadataSplit[0].split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        let core = preSplit[0].split(separator: ".", omittingEmptySubsequences: false)
        func coreNumber(_ s: Substring) -> Int? {
            guard !s.isEmpty, s.allSatisfy({ $0.isASCII && $0.isNumber }), s.count == 1 || s.first != "0" else { return nil }
            return Int(s)
        }
        guard core.count == 3, let a = coreNumber(core[0]), let b = coreNumber(core[1]), let c = coreNumber(core[2]) else { throw VersionError.invalid(value) }
        let pre = preSplit.count == 2 ? preSplit[1].split(separator: ".", omittingEmptySubsequences: false).map(String.init) : []
        let meta = metadataSplit.count == 2 ? metadataSplit[1].split(separator: ".", omittingEmptySubsequences: false).map(String.init) : []
        for part in pre + meta {
            guard !part.isEmpty, part.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) else { throw VersionError.invalid(value) }
        }
        for part in pre where part.allSatisfy(\.isNumber) {
            guard part.count == 1 || part.first != "0" else { throw VersionError.invalid(value) }
        }
        major = a; minor = b; patch = c; prerelease = pre; metadata = meta
    }

    public var description: String {
        "\(major).\(minor).\(patch)" + (prerelease.isEmpty ? "" : "-" + prerelease.joined(separator: ".")) + (metadata.isEmpty ? "" : "+" + metadata.joined(separator: "."))
    }
    public var isPrerelease: Bool { !prerelease.isEmpty }
    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.major == rhs.major && lhs.minor == rhs.minor && lhs.patch == rhs.patch && lhs.prerelease == rhs.prerelease
    }
    public func hash(into hasher: inout Hasher) {
        hasher.combine(major); hasher.combine(minor); hasher.combine(patch); hasher.combine(prerelease)
    }
    public static func < (lhs: Self, rhs: Self) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }
        if lhs.prerelease.isEmpty { return false }
        if rhs.prerelease.isEmpty { return true }
        for (a, b) in zip(lhs.prerelease, rhs.prerelease) where a != b {
            let an = a.allSatisfy(\.isNumber), bn = b.allSatisfy(\.isNumber)
            if an && bn { return a.count == b.count ? a < b : a.count < b.count }
            if an != bn { return an }
            return a < b
        }
        return lhs.prerelease.count < rhs.prerelease.count
    }
    public func hasSamePrecedence(as other: Self) -> Bool { !(self < other) && !(other < self) }
    public func isUpdate(over installed: Self, channel: UpdateChannel) -> Bool {
        guard self > installed else { return false }
        if !isPrerelease { return true }
        // A valid SemVer prerelease may be an alpha, RC or private preview.
        // Only numbered Axiom Betas belong on the public Beta channel.
        guard channel == .beta, prerelease.count == 2, prerelease[0] == "beta",
              let first = prerelease[1].first, first != "0" else { return false }
        return prerelease[1].allSatisfy { $0.isASCII && $0.isNumber }
    }
}

public enum VersionError: Error, LocalizedError, Sendable {
    case invalid(String)
    public var errorDescription: String? { switch self { case .invalid(let s): return "Invalid semantic version: \(s)" } }
}

public struct ReleaseVersion: Codable, Sendable {
    public let major: Int
    public let minor: Int
    public let patch: Int
    public let prerelease: [String]
    public let build: Int
    public let product: String
    public static let current: ReleaseVersion = {
        guard let bundle = AxiomResourceBundle.module(named: "Axiom_AxiomVersion", development: { Bundle.module }),
              let url = bundle.url(forResource: "Version", withExtension: "json"),
              let data = try? Data(contentsOf: url), let value = try? JSONDecoder().decode(ReleaseVersion.self, from: data) else {
            preconditionFailure("Canonical Version.json is missing or invalid")
        }
        return value
    }()
    public var marketingVersion: String { "\(major).\(minor).\(patch)" }
    public var semver: String { marketingVersion + (prerelease.isEmpty ? "" : "-" + prerelease.joined(separator: ".")) }
    public var tag: String {
        #if os(Windows)
        return "windows-v" + semver
        #else
        return "v" + semver
        #endif
    }
    public var buildNumber: String { String(build) }
    public var channel: UpdateChannel { prerelease.isEmpty ? .stable : .beta }
    public var displayName: String {
        let suffix = prerelease.isEmpty ? "" : " " + prerelease.enumerated().map { $0.offset == 0 ? $0.element.capitalized : $0.element }.joined(separator: " ")
        return "\(product) \(marketingVersion)\(suffix)"
    }
    public var semanticVersion: SemanticVersion { try! SemanticVersion(semver) }
}

public struct ReleaseCandidate: Codable, Sendable {
    public var tag: String
    public var prerelease: Bool
    public var url: URL
    public init(tag: String, prerelease: Bool, url: URL) { self.tag = tag; self.prerelease = prerelease; self.url = url }
}

public enum UpdateSelector {
    /// Compare only the Windows tag namespace. Keep the original release URL
    /// and require a canonical tag under this repository before offering it.
    public static func newestWindows(_ releases: [ReleaseCandidate], installed: SemanticVersion,
                                     channel: UpdateChannel) -> ReleaseCandidate? {
        let root = "https://github.com/airanluo-dot/Axiom/releases/tag/"
        let candidates = releases.compactMap { item -> ReleaseCandidate? in
            guard item.tag.hasPrefix("windows-v"),
                  item.url.absoluteString == root + item.tag else { return nil }
            let tag = String(item.tag.dropFirst("windows-".count))
            guard let version = try? SemanticVersion(tag), version.metadata.isEmpty,
                  tag == "v" + version.description else { return nil }
            return .init(tag: tag, prerelease: item.prerelease, url: item.url)
        }
        guard var selected = newest(candidates, installed: installed, channel: channel) else { return nil }
        selected.tag = "windows-" + selected.tag
        return selected
    }

    public static func newest(_ releases: [ReleaseCandidate], installed: SemanticVersion, channel: UpdateChannel) -> ReleaseCandidate? {
        releases.compactMap { release -> (ReleaseCandidate, SemanticVersion)? in
            guard let version = try? SemanticVersion(release.tag), release.prerelease == version.isPrerelease,
                  version.isUpdate(over: installed, channel: channel) else { return nil }
            return (release, version)
        }.max { $0.1 < $1.1 }?.0
    }
}

