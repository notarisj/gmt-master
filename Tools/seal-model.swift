#!/usr/bin/env swift
// Gets the 3D models ready for the app: compiles and encrypts them, so that it holds none that can be copied out and used on
// its own.
//
// Usage: swift Tools/seal-model.swift
//
// Reads   Sample Watch, and Model if there is one. In each:
//         *.rkassets             the model
//         watch-detail.usdz      a finer version of it, if there is one; detail.bin is made from it
//         watch-movement.usdz, watch-movement-detail.usdz, movement.json
//                                the watch with its movement in it, and how that moves; movement.bin and
//                                movement-detail.bin are made from them
//         parts.bin, detail.bin  smoother parts from Tools/make-detailed-parts.swift, if there are any for it
//         Model/key              the key, made the first time
// Writes  GMT Master/SampleWatch.model, Watch.model    the encrypted models
//         GMT Master/…Parts.model, …Detail.model       the encrypted parts
//         GMT Master App/…Movement.model, …MovementDetail.model
//                                                      the encrypted movements, only for the app
//         GMT Master/ModelKey.swift                    the key, for the app to be built with
//
// None of what it writes belongs in a public repository.
import CryptoKit
import Foundation

func fail(_ reason: String) -> Never {
    FileHandle.standardError.write(Data("error: \(reason)\n".utf8))
    exit(1)
}

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let keyFile = root.appending(path: "Model/key")
let files = FileManager.default
let work = files.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
try files.createDirectory(at: work, withIntermediateDirectories: true)

// The same key each time: a screen saver that was running during an update still has the old one.
let key: SymmetricKey
if files.fileExists(atPath: keyFile.path) {
    key = SymmetricKey(data: try Data(contentsOf: keyFile))
    guard key.bitCount == 256 else { fail("The key at \(keyFile.path) isn't 32 bytes long") }
} else {
    key = SymmetricKey(size: .bits256)
    try files.createDirectory(at: keyFile.deletingLastPathComponent(), withIntermediateDirectories: true)
    guard files.createFile(atPath: keyFile.path, contents: key.withUnsafeBytes { Data($0) },
                           attributes: [.posixPermissions: 0o600]) else { fail("Couldn't save \(keyFile.path)") }
}

/// Tells the model from any other. Parts made for another one don't fit it, and are left alone.
func mark(of model: URL) throws -> Data {
    let inside = try FileManager.default.contentsOfDirectory(at: model, includingPropertiesForKeys: nil)
    guard let file = inside.first(where: { ["usdz", "usdc", "usd"].contains($0.pathExtension) }) else { fail("There is no model in \(model.path)") }
    return Data(SHA256.hash(data: try Data(contentsOf: file)))
}

/// Runs a program of Xcode's.
func run(_ arguments: [String], orSay problem: String) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
    process.arguments = arguments
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else {
        try? files.removeItem(at: work)
        fail(problem)
    }
}

func date(of file: URL) -> Date? { (try? files.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date }

/// In blocks of 64 KB, each with its number; WatchScene.swift reads them.
func seal(_ plain: Data, as name: String, in folder: String = "GMT Master") throws {
    var sealed = Data()
    for (number, start) in stride(from: 0, to: plain.count, by: 65_536).enumerated() {
        let block = plain[start..<min(start + 65_536, plain.count)]
        sealed.append(try AES.GCM.seal(block, using: key, authenticating: Data("\(number)".utf8)).combined!)
    }
    try sealed.write(to: root.appending(path: "\(folder)/\(name).model"), options: .atomic)
}

/// Compressed, after how many bytes there are.
func sealParts(_ file: Data, as name: String, in folder: String = "GMT Master") throws {
    let plain = Data(file.dropFirst(32))
    let size = withUnsafeBytes(of: UInt32(plain.count)) { Data($0) }
    try seal(size + ((plain as NSData).compressed(using: .lzma) as Data), as: name, in: folder)
}

/// Makes the parts from a finer version, or one with a movement, unless that has been done.
func makeParts(_ parts: URL, from sources: [URL], for model: URL) throws {
    let dates = sources.compactMap(date(of:))
    guard dates.count == sources.count, let newest = dates.max() else { return }
    let isFor = (try? Data(contentsOf: parts))?.prefix(32) == (try mark(of: model))
    if isFor, (date(of: parts) ?? .distantPast) >= newest { return }
    let tool = work.appending(path: "make-detailed-parts")
    if !files.fileExists(atPath: tool.path) {
        try run(["swiftc", "-O", root.appending(path: "Tools/make-detailed-parts.swift").path, "-o", tool.path],
                orSay: "Tools/make-detailed-parts.swift couldn't be compiled")
    }
    try run([tool.path, sources[0].path, model.path] + sources.dropFirst().map(\.path), orSay: "\(sources[0].path) can't be used")
}

/// - Parameters:
///   - folder: where the model is.
///   - name: what its files in the app begin with, as in WatchModel.swift.
///   - kinds: which parts it can have.
///   - movements: which versions of a movement, likewise.
func prepare(_ folder: String, as name: String, kinds: [(file: String, suffix: String)],
             movements: [(file: String, suffix: String)] = []) throws {
    let folder = root.appending(path: folder)
    let inside = (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    guard let model = inside.first(where: { $0.pathExtension == "rkassets" }) else {
        // An empty file means none, for Xcode wants one.
        for suffix in [""] + kinds.map(\.suffix) {
            try Data().write(to: root.appending(path: "GMT Master/\(name)\(suffix).model"), options: .atomic)
        }
        for (_, suffix) in movements {
            try Data().write(to: root.appending(path: "GMT Master App/\(name)\(suffix).model"), options: .atomic)
        }
        print("\(name): none")
        return
    }
    let compiled = work.appending(path: "\(name).reality")
    // As Xcode does it.
    try run(["realitytool", "compile", "--platform", "macosx", "--deployment-target", "26.0", "-o", compiled.path, model.path],
            orSay: "The model in \(folder.path) couldn't be compiled")
    let plain = try Data(contentsOf: compiled)
    try seal(plain, as: name)
    print("\(name): \(plain.count) bytes")

    let own = try mark(of: model)
    try makeParts(folder.appending(path: "detail.bin"), from: [folder.appending(path: "watch-detail.usdz")], for: model)
    for (file, _) in movements {
        try makeParts(folder.appending(path: "\(file).bin"),
                      from: [folder.appending(path: "watch-\(file).usdz"), folder.appending(path: "movement.json")], for: model)
    }
    for (kinds, app) in [(kinds, "GMT Master"), (movements, "GMT Master App")] {
        for (file, suffix) in kinds {
            let parts = folder.appending(path: "\(file).bin")
            guard let file = try? Data(contentsOf: parts), file.prefix(32) == own else {
                try Data().write(to: root.appending(path: "\(app)/\(name)\(suffix).model"), options: .atomic)
                if files.fileExists(atPath: parts.path) { print("\(parts.lastPathComponent) was made for another model. Left out.") }
                continue
            }
            try sealParts(file, as: name + suffix, in: app)
        }
    }
}

try prepare("Model", as: "Watch", kinds: [("parts", "Parts"), ("detail", "Detail")])
try prepare("Sample Watch", as: "SampleWatch", kinds: [("detail", "Detail")],
            movements: [("movement", "Movement"), ("movement-detail", "MovementDetail")])
try files.removeItem(at: work)

let bytes = key.withUnsafeBytes { Array($0) }.map { String(format: "0x%02x", $0) }
let source = """
    // Made by Tools/seal-model.swift. Keep it out of any public repository.

    enum ModelKey {
        static let bytes: [UInt8] = [
            \(bytes[..<16].joined(separator: ", ")),
            \(bytes[16...].joined(separator: ", ")),
        ]
    }

    """
let keySource = root.appending(path: "GMT Master/ModelKey.swift")
if (try? String(contentsOf: keySource, encoding: .utf8)) != source {
    try source.write(to: keySource, atomically: true, encoding: .utf8)
}
