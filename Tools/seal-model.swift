#!/usr/bin/env swift
// Compiles the 3D model and encrypts it, so that the app holds no model that can be copied out and used on its own.
//
// Usage: swift Tools/seal-model.swift
//
// Reads   Model/Rolex.rkassets         the model
//         Model/key                    its key, made the first time
// Writes  GMT Master/Watch.model       the encrypted model
//         GMT Master/ModelKey.swift    the key, for the app to be built with
//
// None of the four belong in a public repository.
import CryptoKit
import Foundation

func fail(_ reason: String) -> Never {
    FileHandle.standardError.write(Data("error: \(reason)\n".utf8))
    exit(1)
}

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let model = root.appending(path: "Model/Rolex.rkassets")
let keyFile = root.appending(path: "Model/key")
let files = FileManager.default
guard files.fileExists(atPath: model.path) else { fail("There is no model at \(model.path)") }

// The same key each time: a screen saver that was running during an update still has the old one.
let key: SymmetricKey
if files.fileExists(atPath: keyFile.path) {
    key = SymmetricKey(data: try Data(contentsOf: keyFile))
    guard key.bitCount == 256 else { fail("The key at \(keyFile.path) isn't 32 bytes long") }
} else {
    key = SymmetricKey(size: .bits256)
    guard files.createFile(atPath: keyFile.path, contents: key.withUnsafeBytes { Data($0) },
                           attributes: [.posixPermissions: 0o600]) else { fail("Couldn't save \(keyFile.path)") }
}

let work = files.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
try files.createDirectory(at: work, withIntermediateDirectories: true)
let compiled = work.appending(path: "Rolex.reality")
let compiler = Process()
compiler.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
// As Xcode does it.
compiler.arguments = ["realitytool", "compile", "--platform", "macosx", "--deployment-target", "26.0",
                      "-o", compiled.path, model.path]
try compiler.run()
compiler.waitUntilExit()
guard compiler.terminationStatus == 0, let plain = try? Data(contentsOf: compiled) else {
    try? files.removeItem(at: work)
    fail("The model couldn't be compiled")
}
try files.removeItem(at: work)

// In blocks of 64 KB, each with its number; WatchScene.swift reads them.
var sealed = Data()
for (number, start) in stride(from: 0, to: plain.count, by: 65_536).enumerated() {
    let block = plain[start..<min(start + 65_536, plain.count)]
    sealed.append(try AES.GCM.seal(block, using: key, authenticating: Data("\(number)".utf8)).combined!)
}
try sealed.write(to: root.appending(path: "GMT Master/Watch.model"), options: .atomic)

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
print("Sealed \(plain.count) bytes")
