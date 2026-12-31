import Foundation

func testThunderboltReader() throws {
    // No utility launch, physical ports or access to the live machine.
    func readPipe(_ bytes: String, closeWriter: Bool = true) throws -> Data {
        let pipe = Pipe()
        defer {
            if !closeWriter { try? pipe.fileHandleForWriting.close() }
            try? pipe.fileHandleForReading.close()
        }
        try pipe.fileHandleForWriting.write(contentsOf: Data(bytes.utf8))
        if closeWriter { try pipe.fileHandleForWriting.close() }
        let deadline = DispatchTime.now() + .milliseconds(closeWriter ? 2_000 : 25)
        return try ThunderboltReader.collect(pipe.fileHandleForReading, deadline: deadline, limit: 4)
    }
    let report = try readPipe("abcd")
    precondition(report == Data("abcd".utf8))
    do {
        _ = try readPipe("abcde")
        preconditionFailure("Oversized Thunderbolt report accepted")
    } catch ThunderboltReader.Failure.tooLarge {}
    do {
        _ = try readPipe("")
        preconditionFailure("Empty Thunderbolt report accepted")
    } catch ThunderboltReader.Failure.unavailable {}
    do {
        _ = try readPipe("ab", closeWriter: false)
        preconditionFailure("Partial Thunderbolt report accepted without EOF")
    } catch ThunderboltReader.Failure.timedOut {}
    print("PASS bounded Thunderbolt report, size cap, missing data and stalled writer")
}
