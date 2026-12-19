import Foundation

/// Produce the same bytes on each device instead of depending on locally installed fonts.
@main
enum Render {
    static func main() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for number in [0, 2, 3, 4, 5] + Array(24...55) {
            let png = CalculatorFixture(display: String(number)).png()
            try png.write(to: root.appending(path: "read-\(number).png"), options: .atomic)
        }
    }
}
