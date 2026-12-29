import Foundation

@main struct Runner {
    static func main() throws {
        try testHistory()
        try testWorkflow()
        try testEject()
        try inventoryChecks()
        try testExports()
        if CommandLine.arguments.contains("--live-check") { try liveCheck() }
        print("PortPilot checks passed")
    }
}
