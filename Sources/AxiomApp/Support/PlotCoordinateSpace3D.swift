#if os(macOS)
import Foundation
import AxiomDocument
import AxiomPlot

/// A uniform affine transform keeps Metal's Float coordinates well-conditioned.
/// The mathematical sampler and exported coordinates remain in their original units.
struct PlotCoordinateSpace3D: Sendable {
    let bounds: PlotBounds3D
    let center: Point3D
    let span: Double

    init(settings: WorkspaceSettings) throws {
        bounds = PlotBounds3D(xMin: settings.xMin, xMax: settings.xMax,
                              yMin: settings.yMin, yMax: settings.yMax,
                              zMin: settings.zMin, zMax: settings.zMax)
        try bounds.validate()
        center = Point3D(x: settings.xMin / 2 + settings.xMax / 2,
                         y: settings.yMin / 2 + settings.yMax / 2,
                         z: settings.zMin / 2 + settings.zMax / 2)
        span = max(settings.xMax - settings.xMin, max(settings.yMax - settings.yMin, settings.zMax - settings.zMin))
    }

    func point(_ value: Point3D) throws -> Point3D {
        func coordinate(_ value: Double, _ origin: Double) -> Double {
            let difference = value - origin
            return difference.isFinite ? difference / span : value / span - origin / span
        }
        let result = Point3D(x: coordinate(value.x, center.x), y: coordinate(value.y, center.y), z: coordinate(value.z, center.z))
        guard result.isFinite, [result.x, result.y, result.z].allSatisfy({ abs($0) < Double(Float.greatestFiniteMagnitude) / 4 }) else {
            throw PlotError.invalidArgument("三维坐标超出当前视口的可渲染范围，请调整坐标范围。原始计算数据仍可通过 Agent 接口获取。")
        }
        return result
    }

    func mesh(_ mesh: Mesh3D) throws -> Mesh3D {
        Mesh3D(vertices: try mesh.vertices.map(point), normals: mesh.normals, triangles: mesh.triangles,
               evaluationCount: mesh.evaluationCount, warnings: mesh.warnings, parameters: mesh.parameters)
    }
}
#endif
