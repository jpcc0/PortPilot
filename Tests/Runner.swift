import Foundation

@main struct Runner {
    static func main() throws {
        try testHistory()
        try testThunderbolt()
        try testThunderboltReader()
        testThunderboltGuide()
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
        try HardwareRefreshTests.run()
        try LoginTests.run()
        AppearanceTests.run()
        testMonitoring()
        try testHistoryLease()
        if CommandLine.arguments.contains("--live-check") { try liveCheck(); try testNetworkWatch(); try testLiveTelemetry(); testLiveMonitor() }
        print("PortPilot checks passed")
    }
}
