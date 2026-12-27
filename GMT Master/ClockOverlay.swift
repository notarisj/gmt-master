import CoreText
import SwiftUI

/// What the clock needs from the choreography. Changes a few times a shot, not every frame.
@Observable
final class ClockModel {
    var side: Shot.Side = .left
    var isVisible = false
}

/// The time and date, on the half of the screen the watch leaves free.
struct ClockOverlay: View {
    let model: ClockModel

    var body: some View {
        GeometryReader { geometry in
            // Sized from the screen, so it looks the same on a laptop, a 6K display and the small preview.
            let unit = min(geometry.size.height, geometry.size.width / 1.6)
            TimelineView(.everyMinute) { context in
                VStack(spacing: unit * 0.024) {
                    Text(time(context.date, size: unit * 0.115))
                        .contentTransition(.numericText())
                        .animation(.smooth(duration: 0.8), value: context.date)
                        .foregroundStyle(.white.opacity(0.92))
                    Rectangle()
                        .fill(.white.opacity(0.35))
                        .frame(width: unit * 0.13, height: max(1, unit * 0.001))
                    Text(context.date, format: .dateTime.weekday(.wide).day().month(.wide))
                        .font(ClockFont.text(size: unit * 0.024))
                        .tracking(unit * 0.003)
                        .foregroundStyle(.white.opacity(0.62))
                }
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .accessibilityElement(children: .combine)
            }
            .frame(width: geometry.size.width * 0.42)
            // Comes into focus as it appears.
            .opacity(model.isVisible ? 1 : 0)
            .blur(radius: model.isVisible ? 0 : unit * 0.012)
            .animation(.easeInOut(duration: 1.6), value: model.isVisible)
            .position(x: geometry.size.width * (model.side == .left ? 0.74 : 0.26), y: geometry.size.height / 2)
        }
    }

    /// The time in the watch's own numerals. They have no letters, so AM or PM is set small in the text font.
    private func time(_ date: Date, size: CGFloat) -> AttributedString {
        var time = date.formatted(.dateTime.hour().minute().attributedStyle)
        time.font = ClockFont.numerals(size: size)
        for run in time.runs where run.dateField == .amPM {
            time[run.range].font = ClockFont.text(size: size * 0.36)
        }
        return time
    }
}

enum ClockFont {
    /// The digits of the watch's date wheel, taken from the model by Tools/make-numerals.py.
    private static let numeralsName = register("Watch Numerals", type: "ttf", postScriptName: "WatchNumerals-Regular")
    private static let textName = register("Egyptian 505 Regular", type: "otf", postScriptName: "Egyptian505BT-Roman")

    static func numerals(size: CGFloat) -> Font { font(numeralsName, size: size) }
    static func text(size: CGFloat) -> Font { font(textName, size: size) }

    private static func font(_ name: String?, size: CGFloat) -> Font {
        name.map { .custom($0, fixedSize: size) } ?? .system(size: size, design: .serif)
    }

    /// Makes a bundled font available to this process; nil if that fails.
    private static func register(_ file: String, type: String, postScriptName: String) -> String? {
        if let url = Bundle(for: WatchRenderView.self).url(forResource: file, withExtension: type) {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        return NSFont(name: postScriptName, size: 12) == nil ? nil : postScriptName
    }
}
