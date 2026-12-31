import Foundation
import AxiomPlot

/// A curve can have both the general sampling limitation and specific
/// problems. Only the shared limitation belongs under the disclosure.
struct NativePlotMessages: Sendable {
    private(set) var samplingDetails: [String] = []
    private(set) var immediate: [String] = []
    private var seen = Set<String>()

    mutating func append(_ warning: String, for title: String) {
        let message = title + "：" + warning
        guard seen.insert(message).inserted else { return }
        if warning == Curve2D.adaptiveSamplingNotice {
            samplingDetails.append(message)
        } else {
            immediate.append(message)
        }
    }
}
