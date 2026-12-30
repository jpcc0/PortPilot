import Foundation

@main struct Runner {
    static func main() throws {
        try testHistory()
        try testWorkflow()
        try testEject()
        try inventoryChecks()
        try testExports()
        try testNetwork()
        try testIncidents()
        try testAtlas()
        try testTelemetry()
        try testProviders()
        try testConnection()
        try testLab()
        try testDirectory()
        try testCases()
        try testScopes()
        try testReplay()
        if CommandLine.arguments.contains("--live-check") { try liveCheck(); try testNetworkWatch(); try testLiveTelemetry() }
        print("PortPilot checks passed")
    }
}
