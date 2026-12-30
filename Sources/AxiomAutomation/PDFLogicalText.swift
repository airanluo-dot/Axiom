import Foundation
#if os(macOS)
import CoreGraphics
#endif

/// Preserve the logical text of Axiom's own vector PDFs. Quartz can split one
/// Core Text line into separately positioned text objects (notably around an
/// underscore in a variable system font). PDFKit then orders their ink bounds
/// as separate lines even when the glyph positions are correct. The companion
/// text-run normalizer coalesces only compatible real glyph operations.
///
/// Keep native per-glyph ActualText: it disambiguates shared glyphs such as 文
/// and the Kangxi radical ⽂. A whole-line replacement around those tags is
/// ignored by PDFKit and can duplicate text in other readers. Complete source
/// text remains in the original structure tree. This is not a general PDF
/// importer or repair API; only freshly generated Axiom PDFs pass through it.
enum PDFLogicalText {
    struct StreamRewrite {
        let data: Data
        let markedContentIDs: Set<Int>
    }

    /// Locate source spans using PDF tokens. Remove an old whole-span inline
    /// replacement if one exists, but leave Core Text's inner glyph tags and
    /// every drawing operator intact. The corresponding structure-tree source
    /// string remains the authoritative metadata for the complete visible line.
    static func sourceTextSpans(in data: Data, replacements: [Int: Data]) throws -> StreamRewrite {
        if replacements.isEmpty { return .init(data: data, markedContentIDs: []) }
        var parser = ContentParser(bytes: Array(data))
        var previous: [ContentToken] = []
        var edits: [(range: Range<Int>, bytes: [UInt8])] = []
        var found = Set<Int>()
        var textScopes: [Bool] = []
        while let token = try parser.next() {
            if case .word("BI") = token.kind {
                throw failure("Unexpected inline image in a generated PDF content stream")
            }
            if case .word("BDC") = token.kind {
                let insideSourceText = textScopes.last ?? false
                var coversSourceText = insideSourceText
                var identifier: Int?
                var oldActualText: Range<Int>?
                if previous.count == 2, case .name = previous[0].kind,
                   case .dictionary(let attributes) = previous[1].kind {
                    var index = 0
                    while index < attributes.count {
                        guard index + 1 < attributes.count, case .name(let key) = attributes[index].kind else {
                            throw failure("Malformed marked-content property dictionary")
                        }
                        let value = attributes[index + 1]
                        if key == "MCID", case .word(let spelling) = value.kind { identifier = Int(spelling) }
                        if key == "ActualText" { oldActualText = attributes[index].range.lowerBound..<value.range.upperBound }
                        index += 2
                    }
                    if let identifier, replacements[identifier] != nil {
                        guard !insideSourceText else { throw failure("Generated source-text spans overlap") }
                        guard found.insert(identifier).inserted else { throw failure("Repeated marked-content identifier on one page") }
                        if let oldActualText { edits.append((oldActualText, [])) }
                        coversSourceText = true
                    }
                }
                textScopes.append(coversSourceText)
            } else if case .word("BMC") = token.kind {
                textScopes.append(textScopes.last ?? false)
            } else if case .word("EMC") = token.kind {
                guard !textScopes.isEmpty else { throw failure("Unbalanced generated marked-content operators") }
                textScopes.removeLast()
            }
            previous.append(token)
            if previous.count > 2 { previous.removeFirst() }
        }
        guard textScopes.isEmpty else { throw failure("Unterminated generated marked-content operators") }
        return .init(data: try apply(edits: edits, to: parser.bytes), markedContentIDs: found)
    }

    static func apply(edits: [(range: Range<Int>, bytes: [UInt8])], to original: [UInt8]) throws -> Data {
        var output = Data()
        var copied = 0
        for edit in edits.sorted(by: { $0.range.lowerBound < $1.range.lowerBound }) {
            guard edit.range.lowerBound >= copied, edit.range.upperBound <= original.count else { throw failure("Overlapping PDF text edits") }
            output.append(contentsOf: original[copied..<edit.range.lowerBound])
            output.append(contentsOf: edit.bytes)
            copied = edit.range.upperBound
        }
        output.append(contentsOf: original[copied...])
        return output
    }

    static func hexString(_ bytes: Data) -> String {
        let digits = Array("0123456789ABCDEF".utf8)
        var result: [UInt8] = [60]
        result.reserveCapacity(bytes.count * 2 + 2)
        for byte in bytes { result.append(digits[Int(byte >> 4)]); result.append(digits[Int(byte & 15)]) }
        result.append(62)
        return String(decoding: result, as: UTF8.self)
    }

    /// PDF real-number syntax has no exponent. Expanding Swift's shortest
    /// round-trip representation preserves the actual parsed binary64 value.
    static func number(_ value: Double) throws -> String {
        guard value.isFinite else { throw PDFLogicalText.failure("A PDF numeric object is not finite") }
        if value == 0 { return "0" }
        let source = String(value).lowercased()
        let parts = source.split(separator: "e", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return source }
        guard let exponent = Int(parts[1]) else { throw PDFLogicalText.failure("Invalid PDF numeric object") }
        let negative = parts[0].first == "-"
        let unsigned = negative ? parts[0].dropFirst() : parts[0][...]
        let decimal = unsigned.split(separator: ".", omittingEmptySubsequences: false)
        let digits = decimal.joined()
        let position = decimal[0].count + exponent
        let result: String
        if position <= 0 { result = "0." + String(repeating: "0", count: -position) + digits }
        else if position >= digits.count { result = digits + String(repeating: "0", count: position - digits.count) }
        else {
            let boundary = digits.index(digits.startIndex, offsetBy: position)
            result = String(digits[..<boundary]) + "." + String(digits[boundary...])
        }
        return (negative ? "-" : "") + result
    }

    static func failure(_ message: String) -> AutomationError {
        .invalidArgument("PDF logical text could not be preserved: " + message)
    }

    struct ContentToken {
        indirect enum Kind { case name(String), word(String), dictionary([ContentToken]), array([ContentToken]), string(Data) }
        let kind: Kind
        let range: Range<Int>
    }

    struct ContentParser {
        let bytes: [UInt8]
        var position = 0
        var work = 0

        mutating func next(depth: Int = 0) throws -> ContentToken? {
            guard depth < 128 else { throw PDFLogicalText.failure("PDF content nesting is excessive") }
            work += 1
            if work & 255 == 0 { try Task.checkCancellation() }
            skipSpace()
            guard position < bytes.count else { return nil }
            let start = position, first = bytes[position]
            position += 1
            if first == 40 {
                var parentheses = 1
                var decoded: [UInt8] = []
                while position < bytes.count && parentheses > 0 {
                    let byte = bytes[position]; position += 1
                    if byte == 92 {
                        guard position < bytes.count else { break }
                        let escaped = bytes[position]; position += 1
                        if escaped == 13 || escaped == 10 {
                            if escaped == 13 && position < bytes.count && bytes[position] == 10 { position += 1 }
                        } else if (48...55).contains(escaped) {
                            var value = Int(escaped - 48), count = 1
                            while count < 3 && position < bytes.count && (48...55).contains(bytes[position]) {
                                value = value * 8 + Int(bytes[position] - 48); position += 1; count += 1
                            }
                            decoded.append(UInt8(value & 255))
                        } else {
                            let controls: [UInt8: UInt8] = [110: 10, 114: 13, 116: 9, 98: 8, 102: 12]
                            decoded.append(controls[escaped] ?? escaped)
                        }
                    } else if byte == 40 { parentheses += 1; decoded.append(byte) }
                    else if byte == 41 { parentheses -= 1; if parentheses > 0 { decoded.append(byte) } }
                    else if byte == 13 {
                        if position < bytes.count && bytes[position] == 10 { position += 1 }
                        decoded.append(10)
                    } else { decoded.append(byte) }
                }
                guard parentheses == 0 else { throw PDFLogicalText.failure("Unterminated PDF string") }
                return .init(kind: .string(Data(decoded)), range: start..<position)
            }
            if first == 60 {
                if position < bytes.count && bytes[position] == 60 {
                    position += 1
                    var children: [ContentToken] = []
                    while true {
                        skipSpace()
                        guard position + 1 < bytes.count else { throw PDFLogicalText.failure("Unterminated PDF dictionary") }
                        if bytes[position] == 62 && bytes[position + 1] == 62 { position += 2; break }
                        guard let child = try next(depth: depth + 1) else { throw PDFLogicalText.failure("Unterminated PDF dictionary") }
                        children.append(child)
                    }
                    return .init(kind: .dictionary(children), range: start..<position)
                }
                var decoded: [UInt8] = [], high: UInt8?
                while position < bytes.count && bytes[position] != 62 {
                    let byte = bytes[position]; position += 1
                    if Self.space(byte) { continue }
                    guard let value = Self.hex(byte) else { throw PDFLogicalText.failure("Invalid PDF hexadecimal string") }
                    if let upper = high { decoded.append(upper * 16 + value); high = nil }
                    else { high = value }
                }
                guard position < bytes.count else { throw PDFLogicalText.failure("Unterminated PDF hexadecimal string") }
                position += 1
                if let high { decoded.append(high * 16) }
                return .init(kind: .string(Data(decoded)), range: start..<position)
            }
            if first == 91 {
                var children: [ContentToken] = []
                while true {
                    skipSpace()
                    guard position < bytes.count else { throw PDFLogicalText.failure("Unterminated PDF array") }
                    if bytes[position] == 93 { position += 1; break }
                    guard let child = try next(depth: depth + 1) else { throw PDFLogicalText.failure("Unterminated PDF array") }
                    children.append(child)
                }
                return .init(kind: .array(children), range: start..<position)
            }
            if first == 47 {
                let nameStart = position
                while position < bytes.count && !Self.delimiter(bytes[position]) { position += 1 }
                var decoded: [UInt8] = []
                var index = nameStart
                while index < position {
                    if bytes[index] == 35, index + 2 < position,
                       let high = Self.hex(bytes[index + 1]), let low = Self.hex(bytes[index + 2]) {
                        decoded.append(high * 16 + low); index += 3
                    } else { decoded.append(bytes[index]); index += 1 }
                }
                return .init(kind: .name(String(decoding: decoded, as: UTF8.self)), range: start..<position)
            }
            guard ![41, 62, 93, 123, 125].contains(first) else { throw PDFLogicalText.failure("Unexpected PDF content delimiter") }
            while position < bytes.count && !Self.delimiter(bytes[position]) { position += 1 }
            return .init(kind: .word(String(decoding: bytes[start..<position], as: UTF8.self)), range: start..<position)
        }

        mutating func skipSpace() {
            while position < bytes.count {
                if Self.space(bytes[position]) { position += 1 }
                else if bytes[position] == 37 {
                    while position < bytes.count && bytes[position] != 10 && bytes[position] != 13 { position += 1 }
                } else { break }
            }
        }
        static func space(_ b: UInt8) -> Bool { b == 0 || b == 9 || b == 10 || b == 12 || b == 13 || b == 32 }
        static func delimiter(_ b: UInt8) -> Bool { space(b) || [40, 41, 60, 62, 91, 93, 123, 125, 47, 37].contains(b) }
        static func hex(_ b: UInt8) -> UInt8? {
            if b >= 48 && b <= 57 { return b - 48 }
            if b >= 65 && b <= 70 { return b - 55 }
            if b >= 97 && b <= 102 { return b - 87 }
            return nil
        }
    }

    #if os(macOS)
    static func preserveGeneratedPDF(_ data: Data) throws -> Data {
        guard let provider = CGDataProvider(data: data as CFData), let document = CGPDFDocument(provider),
              !document.isEncrypted, document.numberOfPages > 0, let catalog = document.catalog else {
            throw PDFLogicalText.failure("The generated PDF cannot be read")
        }
        let writer = ObjectWriter(document: document)
        try writer.collectText(catalog: catalog)
        if writer.pageText.isEmpty { return data }
        try writer.prepareContentStreams()
        return try writer.write(catalog: catalog)
    }

    /// All composite references are memoized before descending. The page-tree
    /// Parent/Pages and structure-tree P/K references otherwise form cycles.
    private final class ObjectWriter {
        enum Composite {
            case dictionary(CGPDFDictionaryRef), array(CGPDFArrayRef), stream(CGPDFStreamRef)
            var key: ObjectKey {
                switch self {
                case .dictionary(let p): return .dictionary(p)
                case .array(let p): return .array(p)
                case .stream(let p): return .stream(p)
                }
            }
        }
        enum ObjectKey: Hashable { case dictionary(CGPDFDictionaryRef), array(CGPDFArrayRef), stream(CGPDFStreamRef) }
        struct Entry { let name: [UInt8]; let object: CGPDFObjectRef }
        final class Entries { var values: [Entry] = [] }
        let document: CGPDFDocument
        var pageText: [CGPDFDictionaryRef: [Int: Data]] = [:]
        var rewrittenStreams: [CGPDFStreamRef: Data] = [:]
        var streamPages: [CGPDFStreamRef: CGPDFDictionaryRef] = [:]
        var identifiers: [ObjectKey: Int] = [:]
        var objects: [Composite] = []
        var visitedStructure = Set<CGPDFDictionaryRef>()
        var copiedStreamBytes = 0

        init(document: CGPDFDocument) { self.document = document }

        func collectText(catalog: CGPDFDictionaryRef) throws {
            guard let structure = dictionary(catalog, "StructTreeRoot"), let children = object(structure, "K") else { return }
            try visitStructure(children, page: nil, depth: 0)
        }

        func visitStructure(_ value: CGPDFObjectRef, page: CGPDFDictionaryRef?, depth: Int) throws {
            try Task.checkCancellation()
            guard depth < 256 else { throw PDFLogicalText.failure("The PDF structure tree is too deep") }
            if let array = array(value) {
                for index in 0..<CGPDFArrayGetCount(array) {
                    if let child = arrayObject(array, index) { try visitStructure(child, page: page, depth: depth + 1) }
                }
                return
            }
            guard let node = dictionary(value) else { return }
            guard visitedStructure.insert(node).inserted else { return }
            let nodePage = dictionary(node, "Pg") ?? page
            if let string = string(node, "ActualText") {
                guard let children = object(node, "K") else { throw PDFLogicalText.failure("ActualText has no marked page content") }
                let references = try contentReferences(children, page: nodePage, depth: 0)
                guard references.count == 1, let reference = references.first else {
                    throw PDFLogicalText.failure("A generated text span does not identify exactly one marked-content item")
                }
                let data = try stringData(string)
                if let previous = pageText[reference.page]?[reference.identifier], previous != data {
                    throw PDFLogicalText.failure("Conflicting ActualText for one marked-content item")
                }
                pageText[reference.page, default: [:]][reference.identifier] = data
            }
            if let children = object(node, "K") { try visitStructure(children, page: nodePage, depth: depth + 1) }
        }

        func contentReferences(_ value: CGPDFObjectRef, page: CGPDFDictionaryRef?, depth: Int) throws -> [(page: CGPDFDictionaryRef, identifier: Int)] {
            guard depth < 128 else { throw PDFLogicalText.failure("Marked-content references are too deep") }
            if CGPDFObjectGetType(value) == .integer {
                var identifier: CGPDFInteger = 0
                guard let page, CGPDFObjectGetValue(value, .integer, &identifier), identifier >= 0 else {
                    throw PDFLogicalText.failure("Marked content has no valid page or identifier")
                }
                return [(page, identifier)]
            }
            if let array = array(value) {
                var references: [(page: CGPDFDictionaryRef, identifier: Int)] = []
                for index in 0..<CGPDFArrayGetCount(array) {
                    guard let child = arrayObject(array, index) else { throw PDFLogicalText.failure("Missing marked-content reference") }
                    references += try contentReferences(child, page: page, depth: depth + 1)
                }
                return references
            }
            if let node = dictionary(value) {
                let nodePage = dictionary(node, "Pg") ?? page
                if let mcid = object(node, "MCID") { return try contentReferences(mcid, page: nodePage, depth: depth + 1) }
                if let children = object(node, "K") { return try contentReferences(children, page: nodePage, depth: depth + 1) }
            }
            throw PDFLogicalText.failure("Unsupported generated marked-content reference")
        }

        func prepareContentStreams() throws {
            var seenPages = Set<CGPDFDictionaryRef>()
            for index in 1...document.numberOfPages {
                try Task.checkCancellation()
                guard let page = document.page(at: index), let pageDictionary = page.dictionary else { throw PDFLogicalText.failure("Missing generated PDF page") }
                let pageKey = pageDictionary
                guard let replacements = pageText[pageKey] else { continue }
                seenPages.insert(pageKey)
                guard let contents = object(pageDictionary, "Contents") else { throw PDFLogicalText.failure("A text-bearing page has no contents") }
                let streams = try contentStreams(contents)
                let fonts = try textFontMetrics(pageDictionary)
                var found = Set<Int>()
                for stream in streams {
                    let key = stream
                    if let existing = streamPages[key], existing != pageKey { throw PDFLogicalText.failure("Text-bearing content streams are shared between generated pages") }
                    streamPages[key] = pageKey
                    var format = CGPDFDataFormat.raw
                    guard let raw = CGPDFStreamCopyData(stream, &format), format == .raw else { throw PDFLogicalText.failure("Generated page operators cannot be decoded") }
                    let rewrite = try PDFLogicalText.sourceTextSpans(in: raw as Data, replacements: replacements)
                    guard found.isDisjoint(with: rewrite.markedContentIDs) else { throw PDFLogicalText.failure("A marked-content identifier is repeated across page streams") }
                    found.formUnion(rewrite.markedContentIDs)
                    rewrittenStreams[key] = try PDFLogicalText.normalizeTextRuns(in: rewrite.data, sourceIDs: rewrite.markedContentIDs, fonts: fonts)
                }
                guard found == Set(replacements.keys) else { throw PDFLogicalText.failure("Some source text has no matching marked-content operators") }
            }
            guard seenPages == Set(pageText.keys) else { throw PDFLogicalText.failure("Some source text refers to an unknown page") }
        }

        func textFontMetrics(_ page: CGPDFDictionaryRef) throws -> [String: FontMetrics] {
            // Page resources may be inherited from the Pages tree. Do not
            // change their fonts, outlines, encodings, or ToUnicode mappings.
            var node: CGPDFDictionaryRef? = page
            var resources: CGPDFDictionaryRef?
            var visited = Set<CGPDFDictionaryRef>()
            while let current = node, visited.insert(current).inserted {
                if let value = dictionary(current, "Resources") { resources = value; break }
                node = dictionary(current, "Parent")
            }
            guard let resources, let fonts = dictionary(resources, "Font") else { return [:] }
            let entries = Entries()
            CGPDFDictionaryApplyFunction(fonts, { key, object, context in
                guard let context else { return }
                let entries = Unmanaged<Entries>.fromOpaque(context).takeUnretainedValue()
                entries.values.append(.init(name: Array(String(cString: key).utf8), object: object))
            }, Unmanaged.passUnretained(entries).toOpaque())
            var result: [String: FontMetrics] = [:]
            for entry in entries.values {
                try Task.checkCancellation()
                guard let font = dictionary(entry.object), let subtype = object(font, "Subtype").flatMap(name),
                      subtype == "TrueType" || subtype == "Type1" || subtype == "MMType1",
                      let widthObject = object(font, "Widths"), let widths = array(widthObject) else { continue }
                var first: CGPDFInteger = 0
                let count = CGPDFArrayGetCount(widths)
                guard CGPDFDictionaryGetInteger(font, "FirstChar", &first), first >= 0, count > 0,
                      count <= 256, first <= 256 - count else { continue }
                var values: [Double] = []
                for index in 0..<count {
                    var width: CGPDFReal = 0
                    guard CGPDFArrayGetNumber(widths, index, &width), width.isFinite else {
                        throw PDFLogicalText.failure("A generated font has invalid glyph advances")
                    }
                    values.append(Double(width))
                }
                result[String(decoding: entry.name, as: UTF8.self)] = .init(firstCharacter: first, widths: values)
            }
            return result
        }

        func contentStreams(_ value: CGPDFObjectRef) throws -> [CGPDFStreamRef] {
            if let stream = stream(value) { return [stream] }
            if let array = array(value) {
                return try (0..<CGPDFArrayGetCount(array)).map { index in
                    guard let item = arrayObject(array, index), let stream = stream(item) else { throw PDFLogicalText.failure("Invalid PDF page content stream array") }
                    return stream
                }
            }
            throw PDFLogicalText.failure("Invalid generated PDF page content")
        }

        func reference(_ composite: Composite) throws -> String {
            if let identifier = identifiers[composite.key] { return "\(identifier) 0 R" }
            guard objects.count < 1_000_000 else { throw PDFLogicalText.failure("Generated PDF object budget exceeded") }
            objects.append(composite)
            let identifier = objects.count
            identifiers[composite.key] = identifier
            return "\(identifier) 0 R"
        }

        func write(catalog: CGPDFDictionaryRef) throws -> Data {
            let root = try reference(.dictionary(catalog))
            let info = try document.info.map { try reference(.dictionary($0)) }
            var output = Data("%PDF-1.7\n".utf8)
            output.append(contentsOf: [37, 226, 227, 207, 211, 10])
            var offsets: [Int] = [0]
            var index = 0
            while index < objects.count {
                try Task.checkCancellation()
                offsets.append(output.count)
                output.append(Data("\(index + 1) 0 obj\n".utf8))
                output.append(try body(objects[index]))
                output.append(Data("\nendobj\n".utf8))
                index += 1
                guard output.count < 1_073_741_824 else { throw PDFLogicalText.failure("Generated PDF exceeds the one-gibibyte export budget") }
            }
            let xref = output.count
            output.append(Data("xref\n0 \(offsets.count)\n0000000000 65535 f \n".utf8))
            for offset in offsets.dropFirst() {
                let digits = String(offset)
                guard digits.count <= 10 else { throw PDFLogicalText.failure("PDF cross-reference offset is too large") }
                output.append(Data((String(repeating: "0", count: 10 - digits.count) + digits + " 00000 n \n").utf8))
            }
            let information = info.map { " /Info " + $0 } ?? ""
            output.append(Data("trailer\n<< /Size \(offsets.count) /Root \(root)\(information) >>\nstartxref\n\(xref)\n%%EOF\n".utf8))
            return output
        }

        func body(_ composite: Composite) throws -> Data {
            switch composite {
            case .dictionary(let value): return Data(try dictionaryBody(value).utf8)
            case .array(let value):
                var items: [String] = []
                for index in 0..<CGPDFArrayGetCount(value) {
                    if index & 255 == 0 { try Task.checkCancellation() }
                    guard let child = arrayObject(value, index) else { throw PDFLogicalText.failure("Missing generated PDF array element") }
                    items.append(try literal(child))
                }
                return Data(("[" + items.joined(separator: " ") + "]").utf8)
            case .stream(let value):
                guard let dictionary = CGPDFStreamGetDictionary(value) else { throw PDFLogicalText.failure("Missing stream dictionary") }
                var format = CGPDFDataFormat.raw
                let data: Data
                if let rewritten = rewrittenStreams[value] { data = rewritten }
                else {
                    guard let copied = CGPDFStreamCopyData(value, &format) else { throw PDFLogicalText.failure("A generated PDF resource stream cannot be decoded") }
                    data = copied as Data
                }
                copiedStreamBytes += data.count
                guard copiedStreamBytes < 1_073_741_824 else { throw PDFLogicalText.failure("Decoded PDF resources exceed the export budget") }
                var additional = ["/Length \(data.count)"]
                switch format {
                case .raw: break // Core Graphics has decoded filters and predictors.
                case .jpegEncoded, .JPEG2000:
                    let filter = format == .jpegEncoded ? "DCTDecode" : "JPXDecode"
                    additional.append("/Filter /" + filter)
                    if let parameters = try encodedImageParameters(dictionary, filter: filter) { additional.append("/DecodeParms " + parameters) }
                @unknown default: throw PDFLogicalText.failure("Unknown PDF resource stream encoding")
                }
                let header = try dictionaryBody(dictionary, excluding: ["Length", "Filter", "DecodeParms"], additional: additional)
                var result = Data((header + "\nstream\n").utf8)
                result.append(data)
                result.append(Data("\nendstream".utf8))
                return result
            }
        }

        func encodedImageParameters(_ dictionary: CGPDFDictionaryRef, filter expected: String) throws -> String? {
            guard let parameters = object(dictionary, "DecodeParms") else { return nil }
            guard let filter = object(dictionary, "Filter") else { throw PDFLogicalText.failure("Encoded image has no filter") }
            if let name = name(filter), name == expected { return try literal(parameters) }
            if let filters = array(filter), let parameterArray = array(parameters) {
                for index in 0..<CGPDFArrayGetCount(filters) {
                    if let item = arrayObject(filters, index), name(item) == expected,
                       let parameter = arrayObject(parameterArray, index) { return try literal(parameter) }
                }
            }
            throw PDFLogicalText.failure("Encoded image decode parameters cannot be matched to their filter")
        }

        func dictionaryBody(_ dictionary: CGPDFDictionaryRef, excluding: Set<String> = [], additional: [String] = []) throws -> String {
            let box = Entries()
            CGPDFDictionaryApplyFunction(dictionary, { key, object, context in
                guard let context else { return }
                let box = Unmanaged<Entries>.fromOpaque(context).takeUnretainedValue()
                var bytes: [UInt8] = []
                var index = 0
                while key[index] != 0 { bytes.append(UInt8(bitPattern: key[index])); index += 1 }
                box.values.append(.init(name: bytes, object: object))
            }, Unmanaged.passUnretained(box).toOpaque())
            var entries: [String] = []
            for entry in box.values.sorted(by: { $0.name.lexicographicallyPrecedes($1.name) }) {
                if excluding.contains(String(decoding: entry.name, as: UTF8.self)) { continue }
                entries.append(pdfName(entry.name) + " " + (try literal(entry.object)))
            }
            return "<< " + (entries + additional).joined(separator: " ") + " >>"
        }

        func literal(_ object: CGPDFObjectRef) throws -> String {
            switch CGPDFObjectGetType(object) {
            case .null: return "null"
            case .boolean:
                var value: CGPDFBoolean = 0
                guard CGPDFObjectGetValue(object, .boolean, &value) else { throw PDFLogicalText.failure("Invalid PDF boolean") }
                return value == 0 ? "false" : "true"
            case .integer:
                var value: CGPDFInteger = 0
                guard CGPDFObjectGetValue(object, .integer, &value) else { throw PDFLogicalText.failure("Invalid PDF integer") }
                return String(value)
            case .real:
                var value: CGPDFReal = 0
                guard CGPDFObjectGetValue(object, .real, &value) else { throw PDFLogicalText.failure("Invalid PDF number") }
                return try PDFLogicalText.number(Double(value))
            case .name:
                var value: UnsafePointer<CChar>?
                guard CGPDFObjectGetValue(object, .name, &value), let value else { throw PDFLogicalText.failure("Invalid PDF name") }
                var bytes: [UInt8] = [], index = 0
                while value[index] != 0 { bytes.append(UInt8(bitPattern: value[index])); index += 1 }
                return pdfName(bytes)
            case .string:
                var value: CGPDFStringRef?
                guard CGPDFObjectGetValue(object, .string, &value), let value else { throw PDFLogicalText.failure("Invalid PDF string") }
                return try PDFLogicalText.hexString(stringData(value))
            case .array:
                guard let value = array(object) else { throw PDFLogicalText.failure("Invalid PDF array") }
                return try reference(.array(value))
            case .dictionary:
                guard let value = dictionary(object) else { throw PDFLogicalText.failure("Invalid PDF dictionary") }
                return try reference(.dictionary(value))
            case .stream:
                guard let value = stream(object) else { throw PDFLogicalText.failure("Invalid PDF stream") }
                return try reference(.stream(value))
            @unknown default: throw PDFLogicalText.failure("Unknown PDF object type")
            }
        }

        func pdfName(_ bytes: [UInt8]) -> String {
            let hex = Array("0123456789ABCDEF".utf8)
            var result: [UInt8] = [47]
            for byte in bytes {
                if byte < 33 || byte > 126 || [35, 37, 40, 41, 47, 60, 62, 91, 93, 123, 125].contains(byte) {
                    result += [35, hex[Int(byte >> 4)], hex[Int(byte & 15)]]
                } else { result.append(byte) }
            }
            return String(decoding: result, as: UTF8.self)
        }
        func stringData(_ string: CGPDFStringRef) throws -> Data {
            let length = CGPDFStringGetLength(string)
            if length == 0 { return Data() }
            guard let bytes = CGPDFStringGetBytePtr(string) else { throw PDFLogicalText.failure("Missing PDF string bytes") }
            return Data(bytes: bytes, count: length)
        }
        func object(_ dictionary: CGPDFDictionaryRef, _ key: String) -> CGPDFObjectRef? {
            var result: CGPDFObjectRef?
            return CGPDFDictionaryGetObject(dictionary, key, &result) ? result : nil
        }
        func arrayObject(_ array: CGPDFArrayRef, _ index: Int) -> CGPDFObjectRef? {
            guard index >= 0 && index < CGPDFArrayGetCount(array) else { return nil }
            var result: CGPDFObjectRef?
            return CGPDFArrayGetObject(array, index, &result) ? result : nil
        }
        func dictionary(_ parent: CGPDFDictionaryRef, _ key: String) -> CGPDFDictionaryRef? {
            var result: CGPDFDictionaryRef?
            return CGPDFDictionaryGetDictionary(parent, key, &result) ? result : nil
        }
        func string(_ parent: CGPDFDictionaryRef, _ key: String) -> CGPDFStringRef? {
            var result: CGPDFStringRef?
            return CGPDFDictionaryGetString(parent, key, &result) ? result : nil
        }
        func dictionary(_ object: CGPDFObjectRef) -> CGPDFDictionaryRef? {
            var result: CGPDFDictionaryRef?
            return CGPDFObjectGetValue(object, .dictionary, &result) ? result : nil
        }
        func array(_ object: CGPDFObjectRef) -> CGPDFArrayRef? {
            var result: CGPDFArrayRef?
            return CGPDFObjectGetValue(object, .array, &result) ? result : nil
        }
        func stream(_ object: CGPDFObjectRef) -> CGPDFStreamRef? {
            var result: CGPDFStreamRef?
            return CGPDFObjectGetValue(object, .stream, &result) ? result : nil
        }
        func name(_ object: CGPDFObjectRef) -> String? {
            var result: UnsafePointer<CChar>?
            guard CGPDFObjectGetValue(object, .name, &result), let result else { return nil }
            return String(cString: result)
        }
    }
    #endif
}
