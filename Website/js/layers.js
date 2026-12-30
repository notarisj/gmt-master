// How the watch comes apart in the Exploded view: the same as the app's Layers.swift.
//
// From the front to the back, each layer with how far it is behind the one before, in mm. What is in one layer lies side by
// side, or belongs together.
const layers = [
  [0, "Glass", "Lens", "Gaskets"],
  [11, "Bezel"],
  [14, "Case"],
  [13, "SecondHand", "Posts"],
  [5, "MinuteHand"],
  [5, "GmtHand"],
  [5, "HourHand"],
  [8, "Dial"],
  [13, "DateWheel", "DateJumper"],
  [9, "HourWheel", "CorrectorWheel"],
  [6, "GmtWheel", "DateDriver"],
  [6, "MinuteWheel", "CannonPinion", "SettingRocker"],
  [9, "MainPlate"],
  [14, "StopLever", "Barrel", "EscapeWheel", "Lever"],
  [9, "Mainspring", "CentreWheel", "LeverCock", "SettingLever"],
  [8, "ThirdWheel", "SettingWheel", "Yoke", "LeverJumper"],
  [8, "SecondsWheel", "Stem", "Crown", "SlidingPinion", "WindingPinion"],
  [7, "Balance"],
  [6, "Hairspring"],
  [9, "BarrelBridge", "TrainBridge"],
  [8, "BalanceCock", "RatchetWheel", "CrownWheel", "Click", "ClickSpring"],
  [8, "ReductionWheel", "Reverser1Pinion", "Reverser2Pinion"],
  [6, "WindingBridge"],
  [6, "Reverser1PawlA", "Reverser1PawlB", "Reverser2PawlA", "Reverser2PawlB"],
  [5, "Reverser1", "Reverser2"],
  [11, "Rotor"],
  [15, "Case_Back_Mesh", "Case_BackGlass_Mesh"],
];

const places = new Map();
let place = 0;
for (const [gap, ...parts] of layers) {
  place += gap;
  for (const part of parts) places.set(part, place);
}
/// The main plate stays where it is.
const middle = places.get("MainPlate");

/// How far from the first layer to the last, in metres, and where the middle of them all is.
export const spread = place / 1000;
export const centre = (middle - place / 2) / 1000;

/// How far a part moves when the watch comes apart, in mm away from the dial.
export const apart = (part) => (places.has(part) ? places.get(part) - middle : 0);
