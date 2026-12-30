import Foundation

/// What each part of the watch is called and what it does: the same as Website/js/parts.js.
struct PartName: Equatable {
    var name: String
    var about: String

    static func of(_ part: String) -> PartName? {
        all[part].map { PartName(name: String(localized: $0.name), about: String(localized: $0.about)) }
    }

    private static let all: [String: (name: LocalizedStringResource, about: LocalizedStringResource)] = [
        "Glass": ("Crystal", "The sapphire glass over the dial."),
        "Lens": ("Date Lens", "Enlarges the date below it."),
        "Gaskets": ("Gaskets", "Seal the crystal against water."),
        "Bezel": ("Bezel", "Turns in 24 clicks, to read a second time zone."),
        "Case": ("Case", "Holds everything together and carries the bracelet."),
        "SecondHand": ("Seconds Hand", "Goes round once a minute, in eight beats a second."),
        "Posts": ("Hand Posts", "What the hands sit on, in the middle of the dial."),
        "MinuteHand": ("Minute Hand", "Goes round once an hour."),
        "GmtHand": ("24-Hour Hand", "Goes round once a day. Read it against the bezel."),
        "HourHand": ("Hour Hand", "Goes round twice a day."),
        "Dial": ("Dial", "The face of the watch, with a window for the date."),
        "DateWheel": ("Date Ring", "Has the 31 days on it, and moves on by one at midnight."),
        "DateJumper": ("Date Jumper", "Springs between the teeth of the date ring, to hold each day in the window."),
        "HourWheel": ("Hour Wheel", "Carries the hour hand, once round in 12 hours."),
        "CorrectorWheel": ("Corrector Wheel", "Lets the crown reach the date or the hands, depending on where it’s swung to."),
        "GmtWheel": ("24-Hour Wheel", "Carries the 24-hour hand, once round a day."),
        "DateDriver": ("Date Driver", "Goes round once a day, and pushes the date ring on at midnight."),
        "MinuteWheel": ("Minute Wheel", "Takes the turning of the minute hand to the hour and 24-hour wheels."),
        "CannonPinion": ("Cannon Pinion", "Carries the minute hand. It slips on its wheel while the hands are set."),
        "SettingRocker": ("Setting Rocker", "Swings the corrector wheel over to the date or to the hands."),
        "MainPlate": ("Main Plate", "What the whole movement is built on."),
        "StopLever": ("Stop Lever", "Holds the balance still while the crown is all the way out."),
        "Barrel": ("Barrel", "Holds the mainspring, and drives all the wheels as it unwinds."),
        "EscapeWheel": ("Escape Wheel", "Goes on by half a tooth at every beat, and gives the balance a push."),
        "Lever": ("Pallet Lever", "Holds the escape wheel and lets it go, eight times a second."),
        "Mainspring": ("Mainspring", "Stores the power. Winding makes it tighter."),
        "CentreWheel": ("Centre Wheel", "Goes round once an hour, and drives the minute hand."),
        "LeverCock": ("Pallet Bridge", "Holds the pallet lever in place."),
        "SettingLever": ("Setting Lever", "Moves with the stem, and steers what the crown does."),
        "ThirdWheel": ("Third Wheel", "Links the centre wheel to the seconds wheel, eight turns an hour."),
        "SettingWheel": ("Setting Wheel", "Takes the turning of the crown to the corrector wheel."),
        "Yoke": ("Yoke", "Slides the sliding pinion from winding to setting."),
        "LeverJumper": ("Setting Lever Spring", "Gives the crown its three positions, with a click between them."),
        "SecondsWheel": ("Seconds Wheel", "Carries the seconds hand, once round a minute."),
        "Stem": ("Winding Stem", "Joins the crown to the movement."),
        "Crown": ("Crown", "Winds the watch, and sets the date and the time."),
        "SlidingPinion": ("Sliding Pinion", "Turns with the stem, and joins it to winding or to setting."),
        "WindingPinion": ("Winding Pinion", "Takes the turning of the crown to the crown wheel. Its slanted teeth slip one way."),
        "Balance": ("Balance Wheel", "Swings to and fro four times a second. This is what keeps the time."),
        "Hairspring": ("Hairspring", "Brings the balance back after every swing."),
        "BarrelBridge": ("Barrel Bridge", "Holds the barrel from above."),
        "TrainBridge": ("Train Bridge", "Holds the wheels between the barrel and the escapement."),
        "BalanceCock": ("Balance Cock", "Holds the balance and its hairspring from above."),
        "RatchetWheel": ("Ratchet Wheel", "Winds the mainspring, from the crown or the rotor."),
        "CrownWheel": ("Crown Wheel", "Takes winding from the crown to the ratchet wheel."),
        "Click": ("Click", "Stops the ratchet wheel from turning back. It’s what you hear while winding."),
        "ClickSpring": ("Click Spring", "Presses the click against the ratchet wheel."),
        "ReductionWheel": ("Reduction Wheel", "Slows the turning of the rotor down, so that it’s strong enough to wind."),
        "Reverser1Pinion": ("Reverser Pinion", "Is turned by its reverser one way only."),
        "Reverser2Pinion": ("Reverser Pinion", "Is turned by its reverser one way only."),
        "WindingBridge": ("Winding Bridge", "Holds the wheels between the rotor and the ratchet wheel."),
        "Reverser1PawlA": ("Reverser Pawl", "Holds its reverser one way, and clicks over the teeth the other."),
        "Reverser1PawlB": ("Reverser Pawl", "Holds its reverser one way, and clicks over the teeth the other."),
        "Reverser2PawlA": ("Reverser Pawl", "Holds its reverser one way, and clicks over the teeth the other."),
        "Reverser2PawlB": ("Reverser Pawl", "Holds its reverser one way, and clicks over the teeth the other."),
        "Reverser1": ("Reverser", "One of two that let the rotor wind the watch whichever way it swings."),
        "Reverser2": ("Reverser", "One of two that let the rotor wind the watch whichever way it swings."),
        "Rotor": ("Rotor", "Swings as you turn the watch, and winds it."),
        "Case_Back_Mesh": ("Case Back", "Closes the case from behind."),
        "Case_BackGlass_Mesh": ("Back Crystal", "Sapphire, to see the movement through."),
    ]
}
