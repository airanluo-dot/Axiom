import Foundation

/// Independent GPT-2 byte-level decoding of the locked model vocabulary. A
/// character may span several model tokens, so UTF-8 is decoded only once.
struct FormulaByteTokenizer {
    let tokens: [String]
    let special: Int

    init(contents: String, special: Int = 23) throws {
        var lines = contents.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        guard lines.count == 50_000, special == 23 else {
            throw FormulaRecognitionEngineError("Unexpected formula model vocabulary dimensions.")
        }
        for token in lines.dropFirst(special) {
            guard token.unicodeScalars.allSatisfy({ Self.byteForScalar[$0.value] != nil }) else {
                throw FormulaRecognitionEngineError("The formula vocabulary contains an unmapped byte-level scalar.")
            }
        }
        tokens = lines
        self.special = special
    }

    func decoded(_ ids: [Int]) throws -> (text: String, validUTF8: Bool, bytes: Data) {
        var encoded: [String] = []
        for id in ids {
            guard tokens.indices.contains(id) else {
                throw FormulaRecognitionEngineError("The formula decoder emitted token outside vocabulary: \(id).")
            }
            if id >= special { encoded.append(tokens[id]) }
        }
        return try Self.decodeByteTokens(encoded)
    }

    static func decodeByteTokens(_ tokens: [String]) throws -> (text: String, validUTF8: Bool, bytes: Data) {
        var bytes = Data()
        for token in tokens {
            for scalar in token.unicodeScalars {
                guard let byte = byteForScalar[scalar.value] else {
                    throw FormulaRecognitionEngineError("Unmapped byte-level formula token scalar.")
                }
                bytes.append(byte)
            }
        }
        let valid = String(data: bytes, encoding: .utf8)
        return (valid ?? String(decoding: bytes, as: UTF8.self), valid != nil, bytes)
    }

    private static let byteForScalar: [UInt32: UInt8] = {
        var mapping: [UInt32: UInt8] = [:]
        for byte in Array(33...126) + Array(161...172) + Array(174...255) { mapping[UInt32(byte)] = UInt8(byte) }
        var extra: UInt32 = 256
        for byte in 0...255 where mapping[UInt32(byte)] == nil {
            mapping[extra] = UInt8(byte)
            extra += 1
        }
        return mapping
    }()
}

func formulaRepeatedSuffix(_ ids: [Int], times: Int = 8, longest: Int = 64) -> Int? {
    guard times >= 2 else { return nil }
    let limit = min(longest, ids.count / times)
    guard limit > 0 else { return nil }
    for length in 1...limit {
        let start = ids.count - length * times
        var identical = true
        for offset in length..<(length * times) where ids[start + offset] != ids[start + offset % length] {
            identical = false; break
        }
        if identical { return length }
    }
    return nil
}
