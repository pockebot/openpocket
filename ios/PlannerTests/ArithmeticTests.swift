import Foundation

@main
enum ArithmeticTests {
    static func main() throws {
        let cases = [
            "(12+3)*4": "60", "0.1＋0.2": "0.3", "-3*-(5-1)": "12", "100/5/2":"10",
            " 7 乘以 8 等于多少":"56", "（12加上3）×4=":"60", ".25÷0.5":"0.5",
            "2+3*4":"14", "3.00 - 3":"0", "10-2-1":"7", "2*3+8/4":"8"
        ]
        for (expression, expected) in cases {
            let actual = try Arithmetic.result(expression)
            precondition(actual == expected, "\(expression): \(actual) != \(expected)")
        }
        let invalid = [
            "", " ", "4/0", "3÷(7-7)", "1.2.3", "1+2 x", "a.b()", "1e10", "(2+3", "2 )",
            "1 2", "1;2", ".", "4+", "5==", "()", String(repeating: "-", count: 40) + "3",
            String(repeating: "9", count: 100), String(repeating: "1+", count: 257) + "1"
        ]
        for expression in invalid {
            do {
                _ = try Arithmetic.result(expression)
                preconditionFailure("Expected rejection of \(expression)")
            } catch {}
        }
        print("PASS: \(cases.count + invalid.count) offline arithmetic cases")
    }
}
