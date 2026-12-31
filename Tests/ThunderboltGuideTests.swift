import Foundation

func testThunderboltGuide() {
    LiveAccess.allow(false)
    defer { LiveAccess.allow(true) }

    func check(_ models: [String], _ clues: String...) {
        for model in models {
            guard let hint = ThunderboltGuide.hint(for: model) else {
                preconditionFailure("Missing Thunderbolt guide for \(model)")
            }
            for clue in clues {
                precondition(hint.contains(clue), "Unexpected guidance for \(model): \(hint)")
            }
        }
    }
    check(["Mac16,10", "Mac16,11"], "three rear", "Thunderbolt 4 on M4", "Thunderbolt 5 on M4 Pro", "USB only")
    check(["Mac17,16"], "three rear", "Thunderbolt 5", "USB only")
    check(["Mac18,5"], "three rear", "Thunderbolt 4", "USB only")
    check(["Mac14,12"], "All four", "on the back", "Thunderbolt 4")
    check(["Mac14,3", "Macmini9,1"], "Both USB-C", "on the back", "Thunderbolt")
    check(["Mac13,1", "Mac14,13"], "four rear", "Thunderbolt 4", "USB only")
    check(["Mac13,2", "Mac14,14"], "two front and four rear", "Thunderbolt 4")
    check(["Mac16,9", "Mac17,14"], "four rear", "Thunderbolt 5", "USB only")
    check(["Mac15,14", "Mac17,15"], "two front and four rear", "Thunderbolt 5")
    check(["iMac21,1", "Mac15,5"], "lightning bolt", "USB 3 only")
    check(["iMac21,2", "Mac15,4", "Mac16,2", "Mac18,3"], "Both USB-C", "on the back", "Thunderbolt")
    check(["Mac16,3", "Mac18,4"], "All four", "on the back", "Thunderbolt 4")
    check(["MacBookAir10,1", "Mac14,2", "Mac14,15", "Mac15,12", "Mac15,13",
           "MacBookPro17,1", "Mac14,7", "Mac15,3"], "on the left", "USB 4")
    check(["Mac16,12", "Mac16,13", "Mac17,3", "Mac17,4"], "on the left", "Thunderbolt 4")
    check(["MacBookPro18,1", "MacBookPro18,2", "MacBookPro18,3", "MacBookPro18,4",
           "Mac14,5", "Mac14,6", "Mac14,9", "Mac14,10", "Mac15,6", "Mac15,7", "Mac15,8",
           "Mac15,9", "Mac15,10", "Mac15,11", "Mac16,1", "Mac17,2", "Mac18,1"],
          "on the left", "on the right", "Thunderbolt 4")
    check(["Mac16,5", "Mac16,6", "Mac16,7", "Mac16,8", "Mac17,6", "Mac17,7",
           "Mac17,8", "Mac17,9", "Mac17,10", "Mac17,11", "Mac17,12", "Mac17,13"],
          "on the left", "on the right", "Thunderbolt 5")
    for unknown in ["", "Mac16", "Mac16,100", "Mac16,10 ", "Mac16,10\0", "Mac99,1", "Mac Studio"] {
        precondition(ThunderboltGuide.hint(for: unknown) == nil)
    }
    print("PASS model-specific Thunderbolt socket locations and unknown-model fallback")
}
