import SwiftUI

struct ContentView: View {
    @State private var timeManager = TimeManager()

    var body: some View {
        GeometryReader { geo in
            ZStack {
                // Clock — fades out before switching sides, fades back in after.
                textPanel
                    .frame(width: geo.size.width / 2, height: geo.size.height)
                    .offset(x: timeManager.isWatchOnRight
                                ? -geo.size.width / 4
                                :  geo.size.width / 4)
                    .opacity(timeManager.clockOpacity)

                // 3D watch — fades in at its resting position, holds, fades out to black.
                WatchView(isWatchOnRight: timeManager.isWatchOnRight,
                          yawStart: timeManager.watchYawStart,
                          yawDuration: timeManager.slideInDuration)
                    .frame(width: geo.size.width / 2, height: geo.size.height)
                    .offset(x: timeManager.watchXFraction * geo.size.width)
                    .opacity(timeManager.watchOpacity)
                    .zIndex(1)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .background(Color.black)
        .ignoresSafeArea()
    }

    // MARK: - Text panel

    @ViewBuilder
    private var textPanel: some View {
        VStack(spacing: 20) {
            Text(timeManager.displayTime)
                .font(rolexFont(size: 68))
                .foregroundStyle(.white)
                .monospacedDigit()

            Rectangle()
                .fill(Color.white.opacity(0.35))
                .frame(width: 110, height: 0.5)

            Text("ROLEX")
                .font(rolexFont(size: 13))
                .foregroundStyle(Color(white: 0.80))
                .tracking(9)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Font

    // Checked once; NSFont allocation on every body render is unnecessary.
    private static let hasEgyptian505 = NSFont(name: "Egyptian505-Regular", size: 12) != nil

    private func rolexFont(size: CGFloat) -> Font {
        if Self.hasEgyptian505 { return .custom("Egyptian505-Regular", size: size) }
        return .system(size: size, weight: .light, design: .serif)
    }
}
