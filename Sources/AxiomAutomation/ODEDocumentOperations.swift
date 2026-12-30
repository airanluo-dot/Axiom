import Foundation
import AxiomDocument

extension AutomationService {
    /// Computes with the same ODE engine before building an editable document.
    /// Externally supplied result numbers are not presented as a calculation.
    func odeDocumentOperation(_ arguments: [String: JSONValue]) throws -> JSONValue {
        guard let documentValue = arguments["document"],
              let calculation = arguments["calculation"]?.objectValue else {
            throw AutomationError.invalidArgument("ode.document needs a document and a calculation object containing ordinary ode arguments")
        }
        guard calculation["document"] == nil, arguments["request"] == nil, arguments["result"] == nil else {
            throw AutomationError.invalidArgument("Supply one document context and calculation arguments; this operation computes its own ODE result")
        }
        let document = try documentValue.decode(WorkspaceDocument.self)
        try document.validate()
        if let value = arguments["fitBounds"], value.boolValue == nil {
            throw AutomationError.invalidArgument("fitBounds must be a boolean")
        }
        let plot = try arguments["plot"]?.decode(ODEPlotSelection.self) ?? .none
        var sourceArguments = calculation
        sourceArguments["document"] = documentValue
        let request = AutomationRequest(operation: "ode", arguments: sourceArguments)
        let result = try execute(request)
        try Task.checkCancellation()
        let solution = try ODEWorkspaceSolution(value: result, request: request)
        let insertion = try solution.insertion(in: document, plot: plot, fitBounds: arguments["fitBounds"]?.boolValue ?? false)
        let updated = try insertion.applying(to: document)
        return .object(["document": try .from(updated),
                        "baseRevision": .string(document.revision.uuidString),
                        "generatedBlockIDs": .array(insertion.blocks.map { .string($0.id.uuidString) }),
                        "request": try .from(request), "result": result])
    }
}
