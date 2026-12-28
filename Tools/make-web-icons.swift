// Makes the website's icons from the app's own, with Icon Composer's tool (part of Xcode):
//   swift Tools/make-web-icons.swift
import AppKit

let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let images = root.appending(path: "Website/images")
let work = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: work) }

@discardableResult func run(_ tool: String, _ arguments: [String]) throws -> String {
    let process = Process(), pipe = Pipe()
    process.executableURL = URL(filePath: tool)
    process.arguments = arguments
    process.standardOutput = pipe
    try process.run()
    let output = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { fatalError("\(tool) failed") }
    return String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
}

let size = 1024
let rendered = work.appending(path: "icon.png")
let developer = URL(filePath: try run("/usr/bin/xcode-select", ["-p"]))
try run(developer.deletingLastPathComponent().appending(path: "Applications/Icon Composer.app/Contents/Executables/ictool").path, [
    root.appending(path: "GMT Master App/AppIcon.icon").path, "--export-image", "--output-file", rendered.path,
    "--platform", "iOS", "--rendition", "Default", "--width", "\(size)", "--height", "\(size)", "--scale", "1",
])
let rounded = NSBitmapImageRep(data: try Data(contentsOf: rendered))!.cgImage!
let space = CGColorSpace(name: CGColorSpace.sRGB)!

/// - scale: of the picture within the square. nil keeps the round corners; otherwise the background goes to the edges.
func write(_ name: String, side: Int, scale: CGFloat?) throws {
    let alpha: CGImageAlphaInfo = scale == nil ? .premultipliedLast : .noneSkipLast
    let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: alpha.rawValue)!
    context.interpolationQuality = .high
    let full = CGRect(x: 0, y: 0, width: side, height: side)
    if let scale {
        // The background's own gradient, from a strip beside the watch and clear of the round corners, over the whole width.
        let inset = CGFloat(size) * 0.17
        let strip = rounded.cropping(to: CGRect(x: inset, y: 48, width: 4, height: CGFloat(size) - 96))!
        context.draw(strip, in: full)
        // Only the middle of the picture: its edge is lit like glass, which the system adds itself.
        let inner = full.insetBy(dx: full.width * 0.18, dy: full.width * 0.06)
        context.translateBy(x: full.midX, y: full.midY)
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -full.midX, y: -full.midY)
        context.clip(to: inner)
    }
    context.draw(rounded, in: full)
    let data = NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
    try data.write(to: images.appending(path: name))
}

try write("icon.png", side: 128, scale: nil)
try write("icon-180.png", side: 180, scale: 1)
try write("icon-192.png", side: 192, scale: nil)
try write("icon-512.png", side: 512, scale: nil)
// Android cuts these to a shape of its own and keeps only the middle.
try write("icon-maskable-512.png", side: 512, scale: 0.9)
