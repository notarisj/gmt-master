// The photographer's light tent from the app's StudioLighting.swift: soft boxes on black, which is what makes polished
// steel read as steel. Angles in degrees; coolness is 0 for neutral light, 1 for cool.
import { remainder, smoothBetween } from "./vector.js";

const boxes = [
  // Large overhead key.
  { azimuth: 0, elevation: 62, width: 130, height: 34, softness: 14, brightness: 3.4, coolness: 0 },
  // Tall strips either side, for the long highlights down the case and bracelet.
  { azimuth: -74, elevation: 8, width: 26, height: 84, softness: 9, brightness: 3.6, coolness: 0.5 },
  { azimuth: 82, elevation: 4, width: 18, height: 92, softness: 8, brightness: 3.2, coolness: 0.25 },
  // Low fill, so the lower links don't fall away into the background.
  { azimuth: 14, elevation: -48, width: 110, height: 22, softness: 16, brightness: 1.1, coolness: 0 },
  // Behind: rims the edges.
  { azimuth: 150, elevation: 24, width: 34, height: 60, softness: 12, brightness: 5, coolness: 0.6 },
  { azimuth: -150, elevation: 16, width: 30, height: 70, softness: 12, brightness: 4, coolness: 0.6 },
];

/// The tent as a picture of everything around, in linear light, top row first, four numbers a point.
export function studio(width, height) {
  const pixels = new Float32Array(width * height * 4).fill(1);
  for (let y = 0; y < height; y++) {
    const elevation = 90 - ((y + 0.5) / height) * 180;
    for (let x = 0; x < width; x++) {
      const azimuth = ((x + 0.5) / width) * 360 - 180;
      // A trace of ambient, a little stronger from above.
      const ambient = 0.02 + 0.03 * Math.max(0, elevation / 90);
      const value = [ambient, ambient, ambient];
      for (const box of boxes) {
        const edge = Math.max(
          Math.abs(remainder(azimuth - box.azimuth, 360)) - box.width / 2,
          Math.abs(elevation - box.elevation) - box.height / 2,
        );
        const amount = box.brightness * (1 - smoothBetween(edge, -box.softness, box.softness));
        value[0] += amount * (1 - 0.14 * box.coolness);
        value[1] += amount * (1 - 0.05 * box.coolness);
        value[2] += amount * (1 + 0.08 * box.coolness);
      }
      pixels.set(value, (y * width + x) * 4);
    }
  }
  return pixels;
}

/// Towards a point of that picture. The middle of it lies behind the watch, on its z axis.
function direction(x, y, width, height) {
  const azimuth = ((x + 0.5) / width) * 2 * Math.PI - Math.PI;
  const elevation = Math.PI / 2 - ((y + 0.5) / height) * Math.PI;
  return [Math.sin(azimuth) * Math.cos(elevation), Math.sin(elevation), -Math.cos(azimuth) * Math.cos(elevation)];
}

/// What a matt surface receives from every side, as nine colours to be weighted by its direction.
export function diffuseLight() {
  const [width, height] = [128, 64];
  const pixels = studio(width, height);
  const sums = Array.from({ length: 9 }, () => [0, 0, 0]);
  // How much each of the three orders counts, spread over a matt surface.
  const spread = [1, 2 / 3, 2 / 3, 2 / 3, 1 / 4, 1 / 4, 1 / 4, 1 / 4, 1 / 4];
  for (let y = 0; y < height; y++) {
    const area = (2 * Math.PI ** 2 * Math.cos(Math.PI / 2 - ((y + 0.5) / height) * Math.PI)) / (width * height);
    for (let x = 0; x < width; x++) {
      const weights = harmonics(direction(x, y, width, height));
      const i = (y * width + x) * 4;
      weights.forEach((weight, order) => {
        for (let c = 0; c < 3; c++) sums[order][c] += pixels[i + c] * weight * area * spread[order];
      });
    }
  }
  return new Float32Array(sums.flat());
}

/// The shader has the same nine.
const harmonics = ([x, y, z]) => [
  0.282095, 0.488603 * y, 0.488603 * z, 0.488603 * x, 1.092548 * x * y, 1.092548 * y * z,
  0.315392 * (3 * z * z - 1), 1.092548 * x * z, 0.546274 * (x * x - y * y),
];
