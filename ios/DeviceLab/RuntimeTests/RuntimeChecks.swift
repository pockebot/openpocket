import Testing

@main
struct RuntimeChecks {
    static func main() async {
        await Testing.__swiftPMEntryPoint() as Never
    }
}
