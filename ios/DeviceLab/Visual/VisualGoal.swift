import Foundation

/// A local contract for a single calculator instruction. It authorizes no
/// coordinates and contains no screen data. The model must still locate the
/// requested key on each new frame, including the final readback.
struct VisualGoal: Sendable, Equatable {
    let instruction: String
    let keys: [String]
    let result: String
    let readings: [String]

    private init(_ instruction: String, expression: String, answer: Int?) {
        self.instruction = instruction
        keys = (expression + (answer == nil ? "" : "=")).map(String.init)
        result = answer.map(String.init) ?? expression
        readings = ["0"] + expression.indices.map { String(expression[...$0]) }
            + (answer == nil ? [] : [result])
    }

    static func parse(_ text: String) -> VisualGoal? {
        guard (1...320).contains(text.utf8.count) else { return nil }
        // Width conversion only. Compatibility folding could turn 2² into 22.
        var line = ""
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x3000: line.append(" ")
            case 0x2019: line.append("'")
            case 0xFF01...0xFF5E: line.unicodeScalars.append(Unicode.Scalar(scalar.value - 0xFEE0)!)
            case 0x20...0x7E, 0x4E00...0x9FFF, 0x3002, 0x00D7, 0x00F7, 0x2212:
                line.unicodeScalars.append(scalar)
            default: return nil
            }
        }
        line = line.lowercased().split(separator: " ").joined(separator: " ")
        let instruction = text.trimmingCharacters(in: .whitespaces)
        if let direct = captures(enterChinese, line) ?? captures(enterEnglish, line),
           let value = numbers[direct[0]], value >= 10 {
            return VisualGoal(instruction, expression: String(value), answer: nil)
        }
        guard let parts = captures(arithmetic, line),
              let lhs = numbers[parts[0]], let rhs = numbers[parts[2]] else { return nil }
        let op: String, answer: Int
        switch parts[1] {
        case "+", "加", "加上", "plus": op = "+"; answer = lhs + rhs
        case "-", "−", "减", "减去", "minus":
            // An isolated "twenty-one" must never authorize 20 minus 1.
            guard parts[1] != "-" || parts[0].rangeOfCharacter(from: .lowercaseLetters) == nil else { return nil }
            op = "-"; answer = lhs - rhs
        case "*", "×", "x", "乘", "乘以", "times", "multiplied by": op = "*"; answer = lhs * rhs
        case "/", "÷", "除以", "divided by":
            guard lhs % rhs == 0 else { return nil }
            op = "/"; answer = lhs / rhs
        default: return nil
        }
        guard (0...999).contains(answer) else { return nil }
        return VisualGoal(instruction, expression: "\(lhs)\(op)\(rhs)", answer: answer)
    }

    private static let number = #"([1-9][0-9]?|[一二三四五六七八九十两]{1,3}|[a-z]{3,9}(?:[ -][a-z]{3,9})?)"#
    private static let polite = #"(?:请你?|麻烦)? *(?:帮我|给我)? *"#
    private static let chineseApp = #"(?:(?:使用|用|打开|在)? *(?:手机|系统|自带|苹果|手机自带|系统自带)? *计算器(?:里|中|上)? *[,:]? *(?:帮我|给我)? *)"#
    private static let englishApp = #"(?:(?:the )?(?:system |phone )?calculator)"#
    private static let enterChinese = pattern(polite + chineseApp + #"输入 *"# + number
        + #" *,? *(?:并且|然后|并|再) *(?:核对|验证|检查|确认)(?:一下)?(?:读数|结果|显示结果)?[。.!?]?"#)
    private static let enterEnglish = pattern(#"(?:please )?(?:enter|type|input) "# + number
        + #" (?:in|into|on) "# + englishApp + #",? (?:and |then )(?:check|verify)(?: (?:the )?(?:result|display|readout))?[.!?]?"#)
    private static let arithmetic = pattern(
        "(?:" + polite + chineseApp + #"?(?:(?:算一下|算一算|算算|计算一下|计算|算) *:? *)?"#
        + #"|(?:please )?(?:(?:use|open) "# + englishApp + #"(?: to| and|,|:)? )?(?:calculate|compute|what is|what's|how much is|evaluate) )"#
        + number + #" *(加上?|减去?|乘以?|除以|[-+*/×÷−]|x|\bplus\b|\bminus\b|\btimes\b|\bmultiplied by\b|\bdivided by\b) *"# + number
        + #" *(?:等于多少|是多少呢?|等于几|的结果|=)? *(?:,? *(?:(?:然后|并且|并|再)? *(?:核对|检查|验证|确认)(?:一下)?(?:(?:计算)?结果|读数)?|\b(?:and |then )?(?:check|verify)(?: (?:the )?result)?))?[。.!?]?"#)

    private static func pattern(_ body: String) -> NSRegularExpression {
        // All regexes are source constants, never constructed from user text.
        try! NSRegularExpression(pattern: #"\A"# + body + #"\z"#)
    }

    private static func captures(_ pattern: NSRegularExpression, _ line: String) -> [String]? {
        let input = line as NSString
        guard let match = pattern.firstMatch(in: line, range: NSRange(location: 0, length: input.length)) else { return nil }
        return (1..<match.numberOfRanges).map { input.substring(with: match.range(at: $0)) }
    }

    private static let numbers: [String: Int] = {
        let digits = Array("零一二三四五六七八九").map(String.init)
        let small = "zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen".components(separatedBy: " ")
        let tens = "zero ten twenty thirty forty fifty sixty seventy eighty ninety".components(separatedBy: " ")
        var values = ["两": 2]
        for n in 1...99 {
            let t = n / 10, u = n % 10
            values[String(n)] = n
            let zh = (t == 0 ? "" : (t == 1 ? "" : digits[t]) + "十") + (u == 0 ? "" : digits[u])
            values[zh] = n
            let en = n < 20 ? small[n] : tens[t] + (u == 0 ? "" : " " + small[u])
            values[en] = n
            values[en.replacingOccurrences(of: " ", with: "-")] = n
        }
        return values
    }()
}
