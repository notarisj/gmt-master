import CoreGraphics
import Foundation
import RealityKit

/// A photographer's light tent, drawn in code: soft boxes on black, which is what makes polished steel read as steel.
enum StudioLighting {
    /// A soft box on the surrounding sphere. Angles in degrees; elevation is up from the horizon.
    private struct SoftBox {
        var azimuth: Double
        var elevation: Double
        var width: Double
        var height: Double
        var softness: Double
        var brightness: Double
        /// 0 neutral, 1 cool.
        var coolness: Double = 0
    }

    private static let boxes: [SoftBox] = [
        // Large overhead key.
        SoftBox(azimuth: 0, elevation: 62, width: 130, height: 34, softness: 14, brightness: 3.4),
        // Tall strips either side, for the long highlights down the case and bracelet.
        SoftBox(azimuth: -74, elevation: 8, width: 26, height: 84, softness: 9, brightness: 3.6, coolness: 0.5),
        SoftBox(azimuth: 82, elevation: 4, width: 18, height: 92, softness: 8, brightness: 3.2, coolness: 0.25),
        // Low fill, so the lower links don't fall away into the background.
        SoftBox(azimuth: 14, elevation: -48, width: 110, height: 22, softness: 16, brightness: 1.1),
        // Behind: rims the edges.
        SoftBox(azimuth: 150, elevation: 24, width: 34, height: 60, softness: 12, brightness: 5.0, coolness: 0.6),
        SoftBox(azimuth: -150, elevation: 16, width: 30, height: 70, softness: 12, brightness: 4.0, coolness: 0.6),
    ]

    @MainActor
    static func environment() async throws -> EnvironmentResource {
        // Half a million points: not on the main thread, which everything on screen shares.
        guard let image = await Task.detached(operation: { image(width: 1024, height: 512) }).value else { throw CocoaError(.coderInvalidValue) }
        return try await EnvironmentResource(equirectangular: image, withName: "Studio")
    }

    /// The tent as an equirectangular image in linear light, with highlights well above 1.
    private static func image(width: Int, height: Int) -> CGImage? {
        var pixels = [Float](repeating: 1, count: width * height * 4)
        for y in 0..<height {
            let elevation = 90 - (Double(y) + 0.5) / Double(height) * 180
            for x in 0..<width {
                let azimuth = (Double(x) + 0.5) / Double(width) * 360 - 180
                // A trace of ambient, a little stronger from above.
                var value = SIMD3<Double>(repeating: 0.02 + 0.03 * max(0, elevation / 90))
                for box in boxes {
                    let dx = abs((azimuth - box.azimuth).remainder(dividingBy: 360)) - box.width / 2
                    let dy = abs(elevation - box.elevation) - box.height / 2
                    let edge = max(dx, dy)
                    let amount = 1 - Ease.smooth(edge, from: -box.softness, to: box.softness)
                    let tint = SIMD3(1 - 0.14 * box.coolness, 1 - 0.05 * box.coolness, 1 + 0.08 * box.coolness)
                    value += tint * box.brightness * amount
                }
                let i = (y * width + x) * 4
                pixels[i] = Float(value.x)
                pixels[i + 1] = Float(value.y)
                pixels[i + 2] = Float(value.z)
            }
        }
        let data = pixels.withUnsafeBytes { Data($0) }
        guard let provider = CGDataProvider(data: data as CFData),
              let space = CGColorSpace(name: CGColorSpace.extendedLinearSRGB) else { return nil }
        let info = CGBitmapInfo.floatComponents.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            | CGImageAlphaInfo.noneSkipLast.rawValue
        return CGImage(width: width, height: height, bitsPerComponent: 32, bitsPerPixel: 128, bytesPerRow: width * 16,
                       space: space, bitmapInfo: CGBitmapInfo(rawValue: info), provider: provider,
                       decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
