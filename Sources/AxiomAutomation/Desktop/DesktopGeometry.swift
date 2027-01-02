import Foundation
import AxiomDocument
import AxiomGeometry

extension DesktopStudio {
    /// IDs, constraints, claims and expression dependencies stay in the shared
    /// GeometryDocument. A failed construction never replaces the previous graph.
    static func construct(_ original: WorkspaceDocument, args a: Arguments, focus: inout UUID?) throws -> WorkspaceDocument {
        var doc = original
        let index: Int
        if a["newGroup"]?.boolValue != true,
           let existing = doc.blocks.firstIndex(where: { $0.id == focus && $0.kind == .geometry }) {
            index = existing
        } else {
            index = doc.blocks.count
            let source = try WorkspaceGeometryBindings.encode(GeometryDocument())
            let block = MathBlock(kind: .geometry, source: source)
            doc.blocks.append(block); focus = block.id
        }
        var geometry = try WorkspaceGeometryBindings.decode(doc.blocks[index])
        let ids = try a["nodes"]?.decode([String].self) ?? []
        func node(_ i: Int) throws -> String {
            guard ids.indices.contains(i), geometry.nodes.contains(where: { $0.id == ids[i] }) else {
                throw AutomationError.invalidArgument("Select the required geometry objects first.")
            }
            return ids[i]
        }
        let shape: GeometryConstruction
        switch try a.string("kind") {
        case "point": shape = try .freePoint(.init(x: a.number("x"), y: a.number("y")))
        case "segment": shape = try .segment(from: node(0), to: node(1))
        case "line": shape = try .line(through: node(0), and: node(1))
        case "ray": shape = try .ray(origin: node(0), through: node(1))
        case "vector": shape = try .vector(from: node(0), to: node(1))
        case "midpoint": shape = try .midpoint(node(0), node(1))
        case "circle": shape = try .circle(center: node(0), through: node(1))
        case "angle": shape = try .angle(first: node(0), vertex: node(1), second: node(2), directed: false)
        case "perpendicular": shape = try .perpendicular(line: node(0), through: node(1))
        case "parallel": shape = try .parallel(line: node(0), through: node(1))
        case "bisector": shape = try .perpendicularBisector(node(0), node(1))
        case "arc": shape = try .arc(center: node(0), start: node(1), end: node(2), counterclockwise: a["ccw"]?.boolValue ?? true)
        case "circumcircle": shape = try .circumcircle(node(0),node(1),node(2))
        case "polygon":
            guard ids.count >= 3 else { throw AutomationError.invalidArgument("A polygon requires at least three points.") }
            shape = .polygon(ids)
        case "intersection":
            shape = try .intersection(first: node(0), second: node(1), branch: a.integer("branch", default: 0, range: 0...1))
        case "reflect": shape = try .reflect(object: node(0), line: node(1))
        case "rotate": shape = try .rotate(object: node(0), center: node(1), angle: a.number("angle"))
        case "dilate": shape = try .dilate(object: node(0), center: node(1), factor: a.number("factor"))
        default: throw AutomationError.invalidArgument("Unsupported construction")
        }
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        var ordinal = geometry.nodes.count
        var label: String
        repeat {
            label = String(alphabet[ordinal % alphabet.count])
            if ordinal >= alphabet.count { label += String(ordinal/alphabet.count) }
            ordinal += 1
        } while geometry.nodes.contains(where: { $0.label == label })
        geometry.nodes.append(.init(label: try a.string("label", default: label), construction: shape))
        doc.blocks[index].source = try WorkspaceGeometryBindings.encode(geometry)
        _ = try WorkspaceGeometryEvaluator.evaluate(blockID: doc.blocks[index].id, in: doc)
        return doc
    }
}
