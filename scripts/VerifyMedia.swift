import Foundation
import ImageIO

let media = URL(fileURLWithPath: "docs/media", isDirectory: true)
let pngs = ["inventory", "replay", "connection", "before-after", "recheck", "topology", "security-review", "port-comparison", "menu-bar", "network-topology", "network-services", "network-compare", "security", "logical", "switch-ports", "timeline", "interface", "activity", "environments", "portpilot-icon"]
for name in pngs {
    let url = media.appendingPathComponent(name + ".png")
    let bytes = try Data(contentsOf: url)
    // ImageIO can insert an eXIf block with pixel dimensions. Discard auxiliary
    // text, timestamps and EXIF while preserving the rendered pixels and color.
    var output = Data(bytes.prefix(8))
    var cursor = 8
    while cursor < bytes.count {
        precondition(cursor + 12 <= bytes.count)
        let size = bytes[cursor..<(cursor+4)].reduce(0) { ($0 << 8) | Int($1) }
        let kind = String(decoding: bytes[(cursor+4)..<(cursor+8)], as: UTF8.self)
        let end = cursor + 12 + size
        precondition(end <= bytes.count)
        if !["tEXt", "iTXt", "zTXt", "eXIf", "tIME"].contains(kind) {
            output.append(bytes[cursor..<end])
        }
        cursor = end
    }
    guard let source = CGImageSourceCreateWithData(output as CFData, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
          image.width >= (name == "portpilot-icon" ? 512 : name == "menu-bar" ? 700 : 2000) else { fatalError("Invalid PNG: " + name) }
    try output.write(to: url, options: .atomic)
}
print("Verified \(pngs.count) PNGs")
for name in ["portpilot", "hardware", "network", "overview", "identify", "expand", "route", "incident", "menu"] {
    let file = media.appendingPathComponent(name + ".gif")
    let bytes = try Data(contentsOf: file)
    let source = CGImageSourceCreateWithData(bytes as CFData, nil)!
    let properties = CGImageSourceCopyProperties(source, nil) as? [String: Any]
    let gif = properties?[kCGImagePropertyGIFDictionary as String] as? [String: Any]
    precondition(gif?[kCGImagePropertyGIFLoopCount as String] as? Int == 0)
    let count = CGImageSourceGetCount(source)
    var seconds = 0.0
    for index in 0..<count {
        let frame = CGImageSourceCreateImageAtIndex(source, index, nil)!
        precondition(name == "menu" ? frame.width == 350 : (1000...1200).contains(frame.width))
        let values = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as! [String: Any]
        let frameInfo = values[kCGImagePropertyGIFDictionary as String] as! [String: Any]
        seconds += frameInfo[kCGImagePropertyGIFDelayTime as String] as! Double
    }
    precondition(count >= 5 && (8...15).contains(seconds) && bytes.count < 10_000_000)
    print("Verified \(name) looping GIF (\(count) frames, \(seconds) seconds, \(bytes.count) bytes)")
}
