import Foundation

/// Only a whole, explicit request to enter and verify two digits. A failed
/// match is never interpreted as arithmetic or sent to another planner.
enum CalculatorGoal {
    static func parse(_ text: String) -> CalculatorPlan? {
        guard text.utf8.count <= 256, !text.contains(where: \.isNewline) else { return nil }
        let line = text.trimmingCharacters(in: .whitespaces)
        if let match = line.wholeMatch(of: #/请?在系统计算器(?:中|里)? *输入 *([0-9]{2}) *[，,]? *(?:并|然后)(?:核对|验证|确认)(?:读数|结果|显示结果)?[。！!]?/#) {
            return CalculatorPlan(String(match.1))
        }
        guard line.utf8.allSatisfy({ $0 < 128 }) else { return nil }
        let english = line.lowercased()
        if let match = english.wholeMatch(of: #/(?:please )?(?:enter|type|input) ([0-9]{2}) (?:in|into|on) (?:the )?system calculator,? (?:and |then )(?:verify|check)(?: (?:the )?(?:result|display|readout))?[.!]?/#) {
            return CalculatorPlan(String(match.1))
        }
        return nil
    }
}
