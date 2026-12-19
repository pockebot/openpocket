import Foundation

// Host-only adapter for the real iOS importer + planner, without task execution.
@main
enum PlanProbe {
    static func main() async throws {
        let skill = try MobileSkill(json: CommandLine.arguments[1])
        print(MobileSkill.schema)
        print(skill.name)
        print(skill.instruction)
        do {
            let steps = try await PocketPlanner.plan(skill.instruction)
            for step in steps {
                switch step {
                case .addNote(let value): print("NOTE " + value)
                case .addTask(let value): print("TODO " + value)
                case .search(let value): print("SEARCH " + value)
                case .calculate(let expr): print("CALCULATE " + (try PocketPlanner.calculate(expr)))
                default: preconditionFailure("Expected only offline workspace steps")
                }
            }
        } catch {
            print("REJECT")
        }
    }
}
