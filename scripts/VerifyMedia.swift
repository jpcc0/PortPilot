import Foundation
import ImageIO
import UniformTypeIdentifiers
import CryptoKit

let media = URL(fileURLWithPath: "docs/media", isDirectory: true)
let proofs = URL(fileURLWithPath: ".build/media-review", isDirectory: true)
let prepare = CommandLine.arguments.dropFirst().first == "--prepare"
let pngs = [
    "portpilot-icon", "settings", "menu-bar", "inventory", "trace", "thunderbolt", "replay", "connection", "before-after",
    "recheck", "topology", "security-review", "port-comparison", "network-topology", "network-services",
    "network-compare", "security", "logical", "switch-ports", "timeline", "interface", "activity", "environments"
]
let gifs = [
    "portpilot": 6, "fresh": 5, "hardware": 6, "network": 6, "overview": 6,
    "identify": 5, "expand": 5, "route": 5, "incident": 6, "menu": 5
]

func fail(_ message: String) -> Never {
    fputs("Media verification failed. " + message + "\n", stderr)
    exit(1)
}

func contents(_ name: String) -> Data {
    let url = media.appendingPathComponent(name)
    guard let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
          info.isRegularFile == true, info.isSymbolicLink != true,
          let size = info.fileSize, (1..<10_000_000).contains(size),
          let bytes = try? Data(contentsOf: url) else { fail("Missing or oversized file \(name)") }
    guard bytes.range(of: Data("/Users/".utf8)) == nil else { fail("Local path in \(name)") }
    return bytes
}

// Strip auxiliary metadata only in the scratch tree. --check leaves tracked
// images untouched and reports a discrepancy instead of silently repairing it.
func sanitizedPNG(_ bytes: Data, _ name: String) -> Data {
    guard bytes.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]) else { fail("Invalid PNG header in \(name)") }
    var output = Data(bytes.prefix(8))
    var cursor = 8
    while cursor + 12 <= bytes.count {
        let size = bytes[cursor..<(cursor + 4)].reduce(0) { ($0 << 8) | Int($1) }
        let kind = String(decoding: bytes[(cursor + 4)..<(cursor + 8)], as: UTF8.self)
        let end = cursor + 12 + size
        guard end <= bytes.count else { fail("Invalid PNG chunk in \(name)") }
        if !["tEXt", "iTXt", "zTXt", "eXIf", "tIME"].contains(kind) {
            output.append(bytes[cursor..<end])
        }
        if kind == "IEND", end == bytes.count { return output }
        cursor = end
    }
    fail("Incomplete PNG in \(name)")
}

func proof(_ frame: CGImage, _ name: String) {
    let url = proofs.appendingPathComponent(name + ".png")
    guard let output = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { fail("Cannot create review image \(name)") }
    CGImageDestinationAddImage(output, frame, nil)
    guard CGImageDestinationFinalize(output) else { fail("Cannot finish review image \(name)") }
}

let expected = Set(pngs.map { $0 + ".png" } + gifs.keys.map { $0 + ".gif" })
let actual = Set(try FileManager.default.contentsOfDirectory(atPath: media.path).filter { $0 != ".DS_Store" })
guard actual == expected else {
    fail("Missing \(expected.subtracting(actual).sorted()). Unexpected \(actual.subtracting(expected).sorted()).")
}
try FileManager.default.createDirectory(at: proofs, withIntermediateDirectories: true)
var menuSize = CGSize.zero
for name in pngs {
    let file = name + ".png"
    let bytes = contents(file)
    let output = sanitizedPNG(bytes, file)
    guard let source = CGImageSourceCreateWithData(output as CFData, nil),
          CGImageSourceGetCount(source) == 1,
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
          CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete else { fail("Invalid image \(file)") }
    let valid: Bool
    switch name {
    case "portpilot-icon": valid = image.width == 512 && image.height == 512
    case "settings": valid = image.width >= 960 && image.height >= 900
    case "menu-bar":
        valid = image.width >= 700 && image.height >= 1000
        menuSize = CGSize(width: image.width, height: image.height)
    default: valid = image.width == 2280 && image.height == 1470
    }
    guard valid else { fail("Unexpected dimensions in \(file) (\(image.width) × \(image.height))") }
    if output != bytes {
        guard prepare else { fail("Unexpected metadata in \(file)") }
        try output.write(to: media.appendingPathComponent(file), options: .atomic)
    }
}
print("Verified \(pngs.count) Retina PNGs")

for (name, count) in gifs.sorted(by: { $0.key < $1.key }) {
    let bytes = contents(name + ".gif")
    guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
          CGImageSourceGetType(source) as String? == UTType.gif.identifier,
          CGImageSourceGetCount(source) == count,
          let properties = CGImageSourceCopyProperties(source, nil) as? [String: Any],
          let gif = properties[kCGImagePropertyGIFDictionary as String] as? [String: Any],
          gif[kCGImagePropertyGIFLoopCount as String] as? Int == 0 else { fail("Invalid loop or frame count in \(name)") }
    var seconds = 0.0
    // ImageIO can return a transparent delta for an optimized GIF. Our
    // encoder starts from opaque screenshots and retains the previous frame.
    // Review and compare the composited playback, including unchanged areas.
    let canvasSize = name == "menu" ? menuSize : CGSize(width: 2280, height: 1470)
    let bounds = CGRect(x: 0, y: 0, width: canvasSize.width / 2, height: canvasSize.height / 2)
    guard let canvas = CGContext(data: nil, width: Int(bounds.width), height: Int(bounds.height),
                                 bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { fail("Cannot decode " + name) }
    var previous: SHA256.Digest?
    for index in 0..<count {
        guard let layer = CGImageSourceCreateImageAtIndex(source, index, nil),
              CGImageSourceGetStatusAtIndex(source, index) == .statusComplete,
              let values = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [String: Any],
              let info = values[kCGImagePropertyGIFDictionary as String] as? [String: Any],
              let delay = info[kCGImagePropertyGIFDelayTime as String] as? Double,
              (0.35...5).contains(delay) else { fail("Invalid frame \(index) in \(name)") }
        guard layer.width == canvas.width && layer.height == canvas.height else {
            fail("Unexpected frame dimensions in \(name)")
        }
        canvas.draw(layer, in: bounds)
        guard let frame = canvas.makeImage(), let data = frame.dataProvider?.data else {
            fail("Cannot composite \(name) at frame \(index)")
        }
        let digest = SHA256.hash(data: data as Data)
        guard digest != previous else { fail("No visible change in \(name) at frame \(index)") }
        previous = digest
        seconds += delay
        if index == 0 { proof(frame, name + "-first") }
        if index == count / 2 { proof(frame, name + "-middle") }
        if index == count - 1 { proof(frame, name + "-last") }
    }
    guard (8...15).contains(seconds) else { fail("Unexpected duration in \(name)") }
    let duration = String(format: "%.2f", seconds)
    print("Verified \(name) looping GIF (\(count) frames, \(duration) seconds, \(bytes.count) bytes)")
}
