import Foundation

public enum PlotDragMode: String, Codable, Sendable, CaseIterable { case automatic, none, x, y, xy }

public struct PlotInteractionConfiguration: Codable, Equatable, Sendable {
    public var dragMode: PlotDragMode
    public var xTarget: String?
    public var yTarget: String?
    public var clickAction: String?
    public init(dragMode: PlotDragMode = .automatic, xTarget: String? = nil, yTarget: String? = nil, clickAction: String? = nil) {
        self.dragMode = dragMode; self.xTarget = xTarget; self.yTarget = yTarget; self.clickAction = clickAction
    }
    private enum CodingKeys: String, CodingKey { case dragMode, xTarget, yTarget, clickAction }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        dragMode = try values.decodeIfPresent(PlotDragMode.self, forKey: .dragMode) ?? .automatic
        xTarget = try values.decodeIfPresent(String.self, forKey: .xTarget)
        yTarget = try values.decodeIfPresent(String.self, forKey: .yTarget)
        clickAction = try values.decodeIfPresent(String.self, forKey: .clickAction)
    }
    public func validated() throws -> Self {
        for text in [xTarget, yTarget, clickAction].compactMap({ $0 }) {
            guard text.utf8.count <= 65_536 else { throw DocumentError.invalid("A plot interaction expression exceeds 65536 UTF-8 bytes") }
        }
        return self
    }
}
