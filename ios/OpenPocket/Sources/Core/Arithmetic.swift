import Foundation

/// A closed grammar: no scripting engine, variables, selectors or executable input.
enum Arithmetic {
    enum Failure: LocalizedError {
        case invalid, overflow, zero
        var errorDescription: String? {
            switch self {
            case .invalid: return "请输入算式，例如 (12+3)×4。支持加减乘除和括号。"
            case .overflow: return "算式超出可计算范围，请缩小数字或简化算式。"
            case .zero: return "除数不能为零。"
            }
        }
    }

    private static func normalized(_ expression: String) throws -> String {
        guard !expression.isEmpty, expression.utf8.count <= 512 else { throw Failure.invalid }
        let symbols = ["乘以":"*", "除以":"/", "加上":"+", "减去":"-", "加":"+", "减":"-",
                       "乘":"*", "除":"/", "÷":"/", "×":"*", "−":"-", "✕":"*", "等于多少":"", "是多少":""]
        let ascii = expression.folding(options: .widthInsensitive, locale: Locale(identifier: "en_US_POSIX"))
        return symbols.keys.sorted { $0.count > $1.count }.reduce(ascii) {
            $0.replacingOccurrences(of: $1, with: symbols[$1]!)
        }
    }

    static func clipboardText(_ expression: String) throws -> String {
        _ = try result(expression)
        return try normalized(expression).filter { !$0.isWhitespace && $0 != "=" }
    }

    static func result(_ expression: String) throws -> String {
        let cleaned = try normalized(expression)
        var parser = Parser(bytes: Array(cleaned.utf8))
        let value = try parser.sum(0)
        _ = parser.take(61)
        guard parser.pos == parser.bytes.count, !value.isNaN else { throw Failure.invalid }
        return NSDecimalNumber(decimal: value).stringValue
    }

    private struct Parser {
        let bytes: [UInt8]
        var pos = 0

        mutating func take(_ symbol: UInt8) -> Bool {
            while pos < bytes.count && [9, 10, 13, 32].contains(bytes[pos]) { pos += 1 }
            guard pos < bytes.count, bytes[pos] == symbol else { return false }
            pos += 1
            return true
        }

        mutating func sum(_ depth: Int) throws -> Decimal {
            var value = try product(depth)
            while true {
                if take(43) { value = try combine(value, product(depth), NSDecimalAdd) }
                else if take(45) { value = try combine(value, product(depth), NSDecimalSubtract) }
                else { return value }
            }
        }

        mutating func product(_ depth: Int) throws -> Decimal {
            var value = try atom(depth)
            while true {
                if take(42) { value = try combine(value, atom(depth), NSDecimalMultiply) }
                else if take(47) {
                    let divisor = try atom(depth)
                    guard divisor != 0 else { throw Failure.zero }
                    value = try combine(value, divisor, NSDecimalDivide)
                } else { return value }
            }
        }

        mutating func atom(_ depth: Int) throws -> Decimal {
            guard depth < 32 else { throw Failure.overflow }
            if take(45) { return try -atom(depth + 1) }
            if take(43) { return try atom(depth + 1) }
            if take(40) {
                let value = try sum(depth + 1)
                guard take(41) else { throw Failure.invalid }
                return value
            }
            let start = pos
            var digits = 0, sawPoint = false
            while pos < bytes.count {
                if (48...57).contains(bytes[pos]) { digits += 1 }
                else if bytes[pos] == 46 && !sawPoint { sawPoint = true }
                else { break }
                pos += 1
            }
            guard (1...36).contains(digits),
                  let value = Decimal(string: String(decoding: bytes[start..<pos], as: UTF8.self),
                                      locale: Locale(identifier: "en_US_POSIX")) else { throw Failure.invalid }
            return value
        }
    }

    private static func combine(_ left: Decimal, _ right: Decimal,
        _ operation: (UnsafeMutablePointer<Decimal>, UnsafePointer<Decimal>, UnsafePointer<Decimal>,
                      Decimal.RoundingMode) -> Decimal.CalculationError) throws -> Decimal {
        var a = left, b = right, result = Decimal()
        let status = operation(&result, &a, &b, .plain)
        guard status == .noError || status == .lossOfPrecision else { throw Failure.overflow }
        return result
    }
}
