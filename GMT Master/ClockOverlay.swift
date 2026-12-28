import CoreText
import SwiftUI

/// What the clock needs from the choreography. Changes a few times a shot, not every frame.
@Observable
final class ClockModel {
    var side: Shot.Side = .left
    var content = Content.watchAndClock
    var isVisible = false
    /// The place the bezel is turned to.
    var secondPlace: Place?
}

/// The time and date, on the part of the screen the watch leaves free.
struct ClockOverlay: View {
    let model: ClockModel

    var body: some View {
        GeometryReader { geometry in
            // Sized from the screen, so it looks the same on a laptop, a 6K display and the small preview.
            let layout = ScreenLayout(aspect: geometry.size.width / max(geometry.size.height, 1), content: model.content)
            let centre = layout.clockCentre(side: model.side)
            let unit = layout.clockUnit(in: geometry.size)
            TimelineView(.everyMinute) { context in
                VStack(spacing: unit * 0.024) {
                    time(context.date, in: .current, size: unit * 0.115)
                    Rectangle()
                        .fill(.white.opacity(0.35))
                        .frame(width: unit * 0.13, height: max(1, unit * 0.001))
                    date(context.date, in: .current, size: unit * 0.024)
                    if let place = model.secondPlace, let zone = TimeZone(identifier: place.id) {
                        secondTime(context.date, place: place, zone: zone, unit: unit)
                            .padding(.top, unit * 0.05)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .accessibilityElement(children: .combine)
            }
            .frame(width: geometry.size.width * layout.clockWidth)
            // Comes into focus as it appears.
            .opacity(model.isVisible ? 1 : 0)
            .blur(radius: model.isVisible ? 0 : unit * 0.012)
            .animation(.easeInOut(duration: 1.6), value: model.isVisible)
            .position(x: geometry.size.width * centre.x, y: geometry.size.height * centre.y)
        }
        // The watch keeps its side in every language, so the clock must too.
        .environment(\.layoutDirection, .leftToRight)
    }

    /// The place the bezel is turned to, with its own date: it may already be tomorrow there.
    private func secondTime(_ moment: Date, place: Place, zone: TimeZone, unit: CGFloat) -> some View {
        VStack(spacing: unit * 0.014) {
            Text(place.name)
                .font(ClockFont.text(size: unit * 0.026))
                .tracking(unit * 0.003)
                .foregroundStyle(.white.opacity(0.8))
            time(moment, in: zone, size: unit * 0.056)
            date(moment, in: zone, size: unit * 0.02)
        }
    }

    private func time(_ moment: Date, in zone: TimeZone, size: CGFloat) -> some View {
        Text(numerals(moment, in: zone, size: size))
            .contentTransition(.numericText())
            .animation(.smooth(duration: 0.8), value: moment)
            .foregroundStyle(.white.opacity(0.92))
    }

    private func date(_ moment: Date, in zone: TimeZone, size: CGFloat) -> some View {
        var style = Date.FormatStyle.dateTime.weekday(.wide).day().month(.wide)
        style.timeZone = zone
        return Text(moment, format: style)
            .font(ClockFont.text(size: size))
            .tracking(size * 0.125)
            .foregroundStyle(.white.opacity(0.62))
    }

    /// The time in the watch's own numerals. They have no letters, so AM or PM is set small in the text font.
    private func numerals(_ date: Date, in zone: TimeZone, size: CGFloat) -> AttributedString {
        var style = Date.FormatStyle.dateTime.hour().minute()
        style.timeZone = zone
        var time = date.formatted(style.attributedStyle)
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
    /// The letters around them, drawn for this app by Tools/make-text-font.py.
    private static let textName = register("Zulu Slab", type: "ttf", postScriptName: "ZuluSlab-Regular")

    static func numerals(size: CGFloat) -> Font { font(numeralsName, size: size) }
    static func text(size: CGFloat) -> Font { font(textName, size: size) }

    private static func font(_ name: String?, size: CGFloat) -> Font {
        name.map { .custom($0, fixedSize: size) } ?? .system(size: size, design: .serif)
    }

    /// Makes a bundled font available to this process; nil if that fails.
    private static func register(_ file: String, type: String, postScriptName: String) -> String? {
        if let url = Bundle(for: WatchRenderView.self).resource(file, withExtension: type) {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        return NSFont(name: postScriptName, size: 12) == nil ? nil : postScriptName
    }
}
