import AxiomPlot
import Foundation
import XCTest
@testable import AxiomApp

final class NativePlotMessageTests: XCTestCase {
    func testTwoRealCurvesShareOneNoticeAndKeepBothRawSources() throws {
        var messages = NativePlotMessages()
        let curves = [
            ("抛物线", try PlotSampler2D.explicit(bounds: .init()) { ($0 * $0 - 4) / 2 }),
            ("直线", try PlotSampler2D.explicit(bounds: .init()) { $0 + 2 }),
        ]
        let text = "Finite adaptive samples cannot prove continuity or resolve all narrow features."
        for (name, curve) in curves {
            let decoded = try JSONDecoder().decode(Curve2D.self, from: JSONEncoder().encode(curve))
            XCTAssertEqual(decoded.warnings, [text])
            for warning in decoded.warnings { messages.append(warning, for: name) }
        }
        XCTAssertEqual(messages.samplingDetails, ["抛物线：" + text, "直线：" + text])
        XCTAssertTrue(messages.immediate.isEmpty)
    }

    func testActualDomainGapsRemainInTheVisibleMessages() throws {
        let curve = try PlotSampler2D.explicit(bounds: .init(), samples: 16) { 1 / $0 }
        var messages = NativePlotMessages()
        for notice in curve.warnings { messages.append(notice, for: "倒数") }
        XCTAssertEqual(messages.samplingDetails.count, 1)
        XCTAssertTrue(messages.immediate.contains { $0.contains("Split ") })
        XCTAssertTrue(messages.immediate.contains { $0.contains("Excluded ") })
        XCTAssertEqual(messages.immediate.count + messages.samplingDetails.count, curve.warnings.count)
        let component = "分量 [2]：" + Curve2D.adaptiveSamplingNotice
        messages.append(component, for: "列表")
        XCTAssertTrue(messages.immediate.contains("列表：" + component))
    }
}
