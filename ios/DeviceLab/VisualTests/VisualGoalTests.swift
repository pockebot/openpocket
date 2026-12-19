enum VisualGoalTests {
    static func run() {
        var count = 0
        func expect(_ request: String, _ keys: String, _ result: Int) {
            guard let goal = VisualGoal.parse(request) else { preconditionFailure("Not parsed: \(request)") }
            precondition(goal.instruction == request)
            precondition(goal.keys.joined() == keys && goal.keys.allSatisfy { $0.count == 1 })
            precondition(goal.readings.count == keys.count + 1 && goal.readings.first == "0")
            for i in 1...keys.count {
                let expected = i == keys.count ? String(result) : String(keys.prefix(i))
                precondition(goal.readings[i] == expected, "Readout \(request) step \(i)")
            }
            precondition(goal.result == String(result))
            count += 1
        }
        func reject(_ request: String) {
            precondition(VisualGoal.parse(request) == nil, "Accepted: \(request)")
            count += 1
        }
        for (request, keys, result) in [
            ("请帮我用系统计算器算一下二十七加上十二，并核对结果。", "27+12=", 39),
            ("用计算器算一算 ９６ ÷ ８，然后验证一下结果！", "96/8=", 12),
            ("七乘以两等于多少？", "7*2=", 14),
            ("算算十减去十是多少呢", "10-10=", 0),
            ("请在系统计算器中输入四十二，然后核对读数。", "42", 42),
            ("请在手机自带计算器输入９０并验证结果", "90", 90),
            ("请用系统计算器帮我计算一下：３７＋５８＝", "37+58=", 95),
            ("Please type seventy-nine into the system calculator, then check the display.", "79", 79),
            ("Enter 63 in calculator and verify.", "63", 63),
            ("Please use the system calculator to calculate twenty-one plus thirty four and check the result.", "21+34=", 55),
            ("What's eighty divided by TEN?", "80/10=", 8),
            ("What’s thirty-three minus eight, then verify?", "33-8=", 25),
            ("帮我打开系统计算器，算一下 23 加 18 并核对。", "23+18=", 41),
            ("sixteen minus three", "16-3=", 13),
            ("Calculate 32 multiplied by eleven", "32*11=", 352),
            ("９９−９", "99-9=", 90),
            ("37x27", "37*27=", 999),
            ("21×10", "21*10=", 210),
            ("99 / 3", "99/3=", 33)
        ] {
            expect(request, keys, result)
        }
        for n in 1...99 {
            expect("\(n)+\(100 - n)", "\(n)+\(100 - n)=", 100)
            expect("计算 \(n) 除以 \(n)", "\(n)/\(n)=", 1)
            expect("\(n) - \(n)", "\(n)-\(n)=", 0)
            expect("\(n) * 10", "\(n)*10=", n * 10)
            if n >= 10 {
                expect("在系统计算器输入 \(n) 并核对", "\(n)", n)
            }
        }
        for request in [
            "", "20", "01+1", "100+1", "1+0", "99*11", "12-14", "3/2", "0/0", "1/0", "1.5+3",
            "two-three", "twenty-one", "twenty-one plus forty-two plus 4", "六除二", "二三加二",
            "2²+1", "1 2+3", "2+2=4", "①+1", "一百减去五", "2+2;3+3", "3-2 or 1",
            "不要计算 1+2", "请先打开银行再算1+2", "取历史结果加二", "在原值上加 3", "读取上次结果再乘以三",
            "输入 22", "在系统计算器输入44", "在系统计算器输入05并核对", "在系统计算器输入4 2并核对",
            "在系统计算器输入42并核对，然后转账", "在系统计算器输入42并核对验证码", "1+2\n", "1+\t2",
            "Calculate 2+2 and send", "Don't type 42 into the calculator and verify", "42\u{202E}+3",
            "8+1verify result", "3\u{200B}+2", "2+3\u{2028}", "3 + 2" + String(repeating: " ", count: 320)
        ] {
            reject(request)
        }
        print("PASS: \(count) visual goal and independent readback cases")
    }
}

#if OPENPOCKET_STANDALONE_GOAL_CHECK
@main
private enum CheckVisualGoal {
    static func main() { VisualGoalTests.run() }
}
#endif
