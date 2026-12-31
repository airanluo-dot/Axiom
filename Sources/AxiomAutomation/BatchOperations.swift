import Foundation

/// One envelope is validated before any side effects. Once accepted, each
/// non-atomic request has exactly one response in the original input order.
enum BatchOperations {
    static let maximumCount = 1_000

    private struct InvalidItem: LocalizedError {
        let field: String
        let message: String
        var errorDescription: String? { message }
    }

    static func items(_ arguments: [String: JSONValue]) throws -> [JSONValue] {
        try Task.checkCancellation()
        guard let requests = arguments["requests"]?.arrayValue, requests.count <= maximumCount else {
            throw AutomationError.invalidArgument("requests must be an array containing at most \(maximumCount) requests")
        }
        return requests
    }

    static func decode(_ input: JSONValue) throws -> AutomationRequest {
        guard let object = input.objectValue else {
            throw InvalidItem(field: "request", message: "Each request must be an object")
        }
        guard let name = object["operation"]?.stringValue,
              !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw InvalidItem(field: "operation", message: "operation must be a nonempty string")
        }
        guard name != "batch" else {
            throw InvalidItem(field: "operation", message: "Nested batches are not supported")
        }
        guard let arguments = object["arguments"]?.objectValue else {
            throw InvalidItem(field: "arguments", message: "arguments must be an object")
        }
        return .init(operation: name, arguments: arguments)
    }

    static func success(_ result: JSONValue) -> JSONValue {
        .object(["ok": .bool(true), "result": result])
    }

    static func failure(_ error: Error, offset: Int) throws -> JSONValue {
        // Cancellation ends the sequence. In particular, do not continue
        // into a file operation after the caller withdrew the request.
        if error is CancellationError { throw error }
        try Task.checkCancellation()
        var fields: [String: JSONValue]
        if let invalid = error as? InvalidItem {
            fields = ["code": .string("invalid_batch_item"), "message": .string(invalid.message),
                      "field": .string(invalid.field)]
        } else {
            fields = AutomationService.errorValue(error).objectValue ?? [:]
        }
        fields["requestIndex"] = .number(Double(offset + 1))
        return .object(["ok": .bool(false), "error": .object(fields)])
    }

    static func response(_ rows: [JSONValue]) throws -> JSONValue {
        try Task.checkCancellation()
        return .object(["results": .array(rows), "atomic": .bool(false)])
    }
}

extension ToolRegistry {
    static var batchDescriptor: ToolDescriptor {
        let request: JSONValue = .object([
            "type": .string("object"), "required": .array([.string("operation"), .string("arguments")]),
            "properties": .object([
                "operation": .object(["type": .string("string"), "minLength": .number(1),
                                      "not": .object(["const": .string("batch")])]),
                "arguments": object
            ])
        ])
        let count = JSONValue.number(Double(BatchOperations.maximumCount))
        let error: JSONValue = .object([
            "type": .string("object"), "required": .array([.string("requestIndex"), .string("code"), .string("message")]),
            "properties": .object(["requestIndex": integer(1, BatchOperations.maximumCount),
                                   "code": string, "message": string, "field": string])
        ])
        let item: JSONValue = .object(["oneOf": .array([
            schema(["ok": .object(["const": .bool(true)]), "result": .object([:])], required: ["ok", "result"]),
            schema(["ok": .object(["const": .bool(false)]), "error": error], required: ["ok", "error"])
        ])])
        let result = schema([
            "atomic": .object(["const": .bool(false)]),
            "results": .object(["type": .string("array"), "maxItems": count, "items": item])
        ], required: ["atomic", "results"])
        return tool("batch", "Execute up to 1000 independent requests in order. Item errors include a one-based requestIndex and do not stop later items. A nested batch is rejected without executing it. Cancellation stops further execution. Completed writes are not rolled back.",
                    properties: ["requests": .object(["type": .string("array"), "maxItems": count, "items": request])],
                    required: ["requests"], writes: true, outputSchema: result)
    }
}
