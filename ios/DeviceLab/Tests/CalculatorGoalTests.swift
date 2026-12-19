enum CalculatorGoalTests {
    static func run() {
        for n in 0...99 {
            let digits = n < 10 ? "0\(n)" : String(n)
            let plan = CalculatorPlan(digits)
            precondition(CalculatorGoal.parse("在系统计算器输入 \(digits) 并核对") == plan)
            precondition(CalculatorGoal.parse("Enter \(digits) in the system calculator and verify.") == plan)
        }
        for sentence in [
            "请在系统计算器中输入42，然后验证显示结果。",
            "在系统计算器里输入 42 并确认读数",
            "Please type 42 into the system calculator, then check the display.",
            "INPUT 42 ON SYSTEM CALCULATOR AND VERIFY THE RESULT!"
        ] {
            precondition(CalculatorGoal.parse(sentence)?.progression == "0 → 4 → 42")
        }
        for invalid in [
            "", "42", "输入 42 并核对", "在系统计算器输入 42", "在系统计算器计算 42 并核对",
            "在系统计算器输入 4+2 并核对", "在系统计算器输入 42 并核对，然后打开微信",
            "不要在系统计算器输入 42 并核对", "在系统计算器输入 42 并核对\n",
            "在系统计算器输入 42\u{2028}并核对", "在系统计算器输入 4 2 并核对",
            "在系统计算器输入 ４２ 并核对", "在系统计算器输入 42 并核对 77",
            "在系统计算器输入 123 并核对", "在系统计算器输入 6 并核对",
            "Enter 42 in the system calculator", "Enter 4+2 in the system calculator and verify.",
            "Enter 42 in the system calculator and verify. Then repeat.",
            "Enter 42 in the system calculator and verify 77", "Type 42 in Notes and verify.",
            "Enter 42 in the system calculator and verify." + String(repeating: " ", count: 256)
        ] {
            precondition(CalculatorGoal.parse(invalid) == nil, "Unbounded request: \(invalid)")
        }
        print("PASS: bounded calculator goals, both languages, 00–99 policy parity and invalid requests")
    }
}
