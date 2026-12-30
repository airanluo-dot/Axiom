import Foundation

public enum UnitConversions {
    struct Unit: Sendable { let dimension: String; let scale: Double; let offset: Double }
    static let units: [String: Unit] = [
        "m": Unit(dimension: "length", scale: 1, offset: 0), "cm": Unit(dimension: "length", scale: 0.01, offset: 0), "mm": Unit(dimension: "length", scale: 0.001, offset: 0), "km": Unit(dimension: "length", scale: 1000, offset: 0), "in": Unit(dimension: "length", scale: 0.0254, offset: 0), "ft": Unit(dimension: "length", scale: 0.3048, offset: 0), "yd": Unit(dimension: "length", scale: 0.9144, offset: 0), "mi": Unit(dimension: "length", scale: 1609.344, offset: 0),
        "kg": Unit(dimension: "mass", scale: 1, offset: 0), "g": Unit(dimension: "mass", scale: 0.001, offset: 0), "mg": Unit(dimension: "mass", scale: 1e-6, offset: 0), "lb": Unit(dimension: "mass", scale: 0.45359237, offset: 0),
        "s": Unit(dimension: "time", scale: 1, offset: 0), "ms": Unit(dimension: "time", scale: 0.001, offset: 0), "min": Unit(dimension: "time", scale: 60, offset: 0), "h": Unit(dimension: "time", scale: 3600, offset: 0), "day": Unit(dimension: "time", scale: 86400, offset: 0),
        "rad": Unit(dimension: "angle", scale: 1, offset: 0), "deg": Unit(dimension: "angle", scale: .pi / 180, offset: 0), "turn": Unit(dimension: "angle", scale: 2 * .pi, offset: 0),
        "K": Unit(dimension: "temperature", scale: 1, offset: 0), "C": Unit(dimension: "temperature", scale: 1, offset: 273.15), "F": Unit(dimension: "temperature", scale: 5.0 / 9, offset: 255.3722222222222),
        "m/s": Unit(dimension: "speed", scale: 1, offset: 0), "km/h": Unit(dimension: "speed", scale: 1 / 3.6, offset: 0), "mph": Unit(dimension: "speed", scale: 0.44704, offset: 0),
        "m2": Unit(dimension: "area", scale: 1, offset: 0), "cm2": Unit(dimension: "area", scale: 0.0001, offset: 0), "ha": Unit(dimension: "area", scale: 10000, offset: 0),
        "m3": Unit(dimension: "volume", scale: 1, offset: 0), "L": Unit(dimension: "volume", scale: 0.001, offset: 0), "mL": Unit(dimension: "volume", scale: 1e-6, offset: 0),
        "Pa": Unit(dimension: "pressure", scale: 1, offset: 0), "kPa": Unit(dimension: "pressure", scale: 1000, offset: 0), "bar": Unit(dimension: "pressure", scale: 100000, offset: 0), "atm": Unit(dimension: "pressure", scale: 101325, offset: 0),
        "J": Unit(dimension: "energy", scale: 1, offset: 0), "kJ": Unit(dimension: "energy", scale: 1000, offset: 0), "Wh": Unit(dimension: "energy", scale: 3600, offset: 0), "kWh": Unit(dimension: "energy", scale: 3_600_000, offset: 0)
    ]
    public static var supportedUnits: [String] { units.keys.sorted() }
    public static func convert(_ value: Double, from source: String, to target: String) throws -> Double {
        guard value.isFinite, let a = units[source], let b = units[target], a.dimension == b.dimension else { throw AutomationError.invalidArgument("Units must be known and dimensionally compatible") }
        let base = value * a.scale + a.offset
        if a.dimension == "temperature", base < -1e-10 { throw AutomationError.invalidArgument("Temperature is below absolute zero") }
        let output = (base - b.offset) / b.scale
        guard output.isFinite else { throw AutomationError.invalidArgument("Unit conversion overflow") }
        return output
    }
    static func convert(_ a: [String: JSONValue]) throws -> JSONValue {
        let from = try a.string("from"), to = try a.string("to")
        return .object(["value": .number(try convert(a.number("value"), from: from, to: to)), "unit": .string(to)])
    }
}

