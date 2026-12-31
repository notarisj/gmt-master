// Draws the watch with WebGL 2: the app's materials under the app's studio lighting, and its lens over the date.
import key from "../watch-key.js";
import { act, clamp, dot, inverse, normalize, cross, subtract, length } from "./vector.js";
import { halfView } from "./choreography.js";
import { apart } from "./layers.js";
import { diffuseLight, studio } from "./studio.js";
import { Spring } from "./works.js";

// In the order of Tools/pack-web-model.swift.
const [, DIAL, GLASS, LENS, HOUR, MINUTE, SECOND, GMT, BEZEL, DATE_WHEEL, BRACELET, BACK] = Array(15).keys();
/// Their names in layers.js.
const groupNames = ["Case", "Dial", "Glass", "Lens", "HourHand", "MinuteHand", "SecondHand", "GmtHand", "Bezel", "DateWheel", "Bracelet", "Back", "Crown", "Gaskets", "Posts"];
/// The parts of a movement have numbers of their own, from here on.
const firstOfMovement = 100;

/// The app's finishes. Colours as in sRGB; `coat` is a layer of clear lacquer.
const finishes = [
  { color: [0.76, 0.77, 0.785], metallic: 1, roughness: 0.12 }, // Polished steel
  { color: [0.62, 0.63, 0.645], metallic: 1, roughness: 0.32 }, // Brushed steel
  { color: [0.86, 0.86, 0.85], metallic: 1, roughness: 0.38 }, // Platinum
  { color: [0.03, 0.03, 0.035], metallic: 0, roughness: 0.16, coat: 1 }, // Black ceramic
  { color: [0.012, 0.012, 0.014], metallic: 0, roughness: 0.55, specular: 0.12 }, // The dial's black lacquer
  { color: [0.02, 0.42, 0.18], metallic: 0, roughness: 0.3 }, // Green lacquer
  { color: [0.9, 0.9, 0.88], metallic: 0, roughness: 0.6 }, // White print
  { color: [0.9, 0.92, 0.88], metallic: 0, roughness: 0.55, glows: true }, // Luminous markers
  { color: [0.93, 0.93, 0.91], metallic: 0, roughness: 0.6 }, // Date wheel
  { color: [0.02, 0.02, 0.02], metallic: 0, roughness: 0.6 }, // Its ink
  { color: [0.62, 0.63, 0.65], metallic: 1, roughness: 0.22 }, // Inner ring
  { color: [1, 1, 1], metallic: 0, roughness: 0.02, specular: 0.1, isClear: true }, // Sapphire
  { color: [0.88, 0.7, 0.4], metallic: 1, roughness: 0.28 }, // Brass
  { color: [0.62, 0.03, 0.14], metallic: 0, roughness: 0.1, coat: 1 }, // Ruby
  { color: [0.16, 0.28, 0.62], metallic: 1, roughness: 0.22 }, // Blued steel
];
const coatRoughness = 0.04;

/// What hides the movement from the front and can be made clear, from the back forwards.
const frontParts = ["MainPlate", "DateWheel", "Dial"];
/// The print, the markers, the ring round the dial and the days stay, to read the time and the date by.
const isOfFront = ({ name, finish }) => name === "MainPlate" || (name === "DateWheel" && finish !== finishes[9]) || (name === "Dial" && finish === finishes[4]);
/// One picture of the studio for each, blurred as a surface that rough would show it.
const roughnesses = [0.02, 0.05, 0.08, 0.12, 0.16, 0.22, 0.32, 0.45, 0.6, 0.8];

/// What a screen shows of an amount of light, from 12 stops under 1 to 2 over it in quarters: RealityKit's own curve,
/// measured, as sRGB values.
const film = [
  0.0003, 0.0004, 0.0005, 0.0006, 0.0008, 0.0010, 0.0012, 0.0015, 0.0019, 0.0024, 0.0030, 0.0038,
  0.0048, 0.0061, 0.0076, 0.0096, 0.0121, 0.0153, 0.0193, 0.0242, 0.0306, 0.0385, 0.0479, 0.0584,
  0.0698, 0.0826, 0.0964, 0.1115, 0.1287, 0.1470, 0.1673, 0.1898, 0.2144, 0.2401, 0.2669, 0.2954,
  0.3254, 0.3573, 0.3911, 0.4275, 0.4658, 0.5073, 0.5520, 0.5975, 0.6438, 0.6914, 0.7402, 0.7882,
  0.8356, 0.8811, 0.9248, 0.9646, 0.9987, 1.0000, 1.0000, 1.0000, 1.0000,
];

const degrees = 180 / Math.PI;
const linear = (value) => (value <= 0.04045 ? value / 12.92 : ((value + 0.055) / 1.055) ** 2.4);

// MARK: - Shaders

const everywhere = `#version 300 es
precision highp float;
precision highp sampler2DArray;
const float PI = 3.14159265;
vec2 onPicture(vec3 d) {
  return vec2(atan(d.x, -d.z) / (2.0 * PI) + 0.5, acos(clamp(d.y, -1.0, 1.0)) / PI);
}`;

const watchVertex = `${everywhere}
layout(location = 0) in vec3 point;
layout(location = 1) in vec2 folded;
uniform vec4 box;       // The piece's middle and scale.
uniform mat4 part;      // Where it is, and which way it's turned.
uniform mat4 camera;
// At the edge of a triangle, not beyond it.
centroid out vec3 place;
centroid out vec3 normal;
void main() {
  vec3 n = vec3(folded, 1.0 - abs(folded.x) - abs(folded.y));
  float under = max(-n.z, 0.0);
  n.xy += vec2(n.x >= 0.0 ? -under : under, n.y >= 0.0 ? -under : under);
  normal = mat3(part) * normalize(n);
  place = (part * vec4(point * box.w + box.xyz, 1.0)).xyz;
  gl_Position = camera * vec4(place, 1.0);
}`;

const watchFragment = `${everywhere}
uniform sampler2DArray studio;
uniform sampler2D film;
const float roughnesses[LAYERS] = float[](${roughnesses.map((value) => value.toFixed(3)).join()});
uniform vec3 matt[9];
uniform vec3 eye;
uniform vec2 lamps;     // The cosine and sine of how far the studio is turned round the watch.
uniform float exposure;
uniform vec3 color;
uniform vec3 surface;   // Metallic, roughness, and reflectance straight on.
uniform vec2 coat;      // Its strength and roughness.
uniform vec3 glow;
uniform bool isClear;
uniform float opacity;
centroid in vec3 place;
centroid in vec3 normal;
out vec4 result;

vec3 inStudio(vec3 d) { return vec3(lamps.x * d.x - lamps.y * d.z, d.y, lamps.y * d.x + lamps.x * d.z); }
vec3 reflection(vec3 d, float roughness) {
  vec2 at = onPicture(inStudio(d));
  int i = 1;
  while (i < LAYERS - 1 && roughnesses[i] < roughness) i++;
  float part = clamp((roughness - roughnesses[i - 1]) / (roughnesses[i] - roughnesses[i - 1]), 0.0, 1.0);
  return mix(textureLod(studio, vec3(at, float(i - 1)), 0.0).rgb, textureLod(studio, vec3(at, float(i)), 0.0).rgb, part);
}
/// An edge too thin for the screen reflects many directions at once within one point, as a rougher surface would.
float widened(float roughness, vec3 n) {
  vec3 x = dFdx(n), y = dFdy(n);
  float a = roughness * roughness;
  return sqrt(sqrt(a * a + min(SPREAD * (dot(x, x) + dot(y, y)), 0.18)));
}
vec3 received(vec3 n) {
  vec3 d = inStudio(n);
  return max(vec3(0.0), matt[0] * 0.282095 + 0.488603 * (matt[1] * d.y + matt[2] * d.z + matt[3] * d.x)
    + 1.092548 * (matt[4] * d.x * d.y + matt[5] * d.y * d.z + matt[7] * d.x * d.z)
    + 0.315392 * matt[6] * (3.0 * d.z * d.z - 1.0) + 0.546274 * matt[8] * (d.x * d.x - d.y * d.y));
}
/// How much of the reflection survives, for a surface reflecting f0 straight on.
vec3 strength(vec3 f0, float roughness, float facing) {
  vec4 r = roughness * vec4(-1.0, -0.0275, -0.572, 0.022) + vec4(1.0, 0.0425, 1.04, -0.04);
  float a = min(r.x * r.x, exp2(-9.28 * facing)) * r.x + r.y;
  vec2 s = vec2(-1.04, 1.04) * a + r.zw;
  return f0 * s.x + s.y * clamp(50.0 * f0.g, 0.0, 1.0);
}
float shown(float light) {
  float stops = log2(max(light, 1e-6)) + 12.0;
  return texture(film, vec2((clamp(stops, 0.0, 14.0) * 4.0 + 0.5) / 57.0, 0.5)).r * min(1.0, light * 4096.0);
}
/// From light to what a screen shows, rolling off the highlights like film. As in RealityKit, each of the primaries of
/// Display P3 does so on its own.
vec3 developed(vec3 c) {
  c = mat3(0.8225, 0.0332, 0.0171, 0.1774, 0.9669, 0.0724, 0.0, 0.0, 0.9108) * c;
  return vec3(shown(c.r), shown(c.g), shown(c.b));
}
void main() {
  vec3 n = normalize(normal), v = normalize(eye - place);
  float facing = clamp(dot(n, v), 0.0, 1.0);
  vec3 mirrored = reflect(-v, n);
  // Under lacquer, ceramic hardly reflects anything itself.
  vec3 f0 = mix(vec3(surface.z * (1.0 - coat.x)), color, surface.x);
  float roughness = widened(surface.y, n);
  vec3 light = reflection(mirrored, roughness) * strength(f0, roughness, facing);
  if (isClear) {
    light = developed(light * exposure);
    result = vec4(light, max(light.r, max(light.g, light.b)));
    return;
  }
  light += received(n) * color * (1.0 - surface.x);
  if (coat.x > 0.0) {
    float f = coat.x * (0.04 + 0.96 * pow(1.0 - facing, 5.0));
    light = light * (1.0 - f) + reflection(mirrored, widened(coat.y, n)) * f;
  }
  result = vec4(developed(light * exposure + glow) * opacity, opacity);
}`.replaceAll("LAYERS", roughnesses.length).replace("SPREAD", "0.5");

/// The lens shows a picture of the dial under it, each point looking up what a thin lens would show there: a
/// translation of the app's Magnifier.swift.
const lensFragment = `${everywhere}
uniform sampler2D picture;
uniform mat4 pictureCamera;
uniform vec3 eye;
uniform vec4 lens;      // Its middle, and half its length and width.
uniform float opacity;
centroid in vec3 place;
out vec4 result;
const float magnification = 1.25, slide = 0.85, date = -0.0004;
void main() {
  vec2 offset = place.xy - lens.xy;
  vec3 ray = place - eye;
  vec2 slid = ray.xy * ((date - place.z) / min(ray.z, -0.001));
  // Nothing is bent at the rim, so that a hand passing under it isn't broken in two.
  vec2 across = offset / lens.zw;
  float rim = min(1.0, dot(across, across));
  vec4 seen = pictureCamera * vec4(lens.xy + offset * mix(1.0 / magnification, 1.0, rim) + slid * mix(slide, 1.0, rim), date, 1.0);
  result = vec4(texture(picture, clamp(seen.xy / seen.w * 0.5 + 0.5, 0.0, 1.0)).rgb * opacity, opacity);
}`;

const wholeVertex = `${everywhere}
out vec2 at;
void main() {
  at = vec2(gl_VertexID & 1, gl_VertexID >> 1) * 2.0;
  gl_Position = vec4(at * 2.0 - 1.0, 0.0, 1.0);
}`;

/// Blurs the studio as a surface of some roughness would reflect it, from every side.
const blurFragment = `${everywhere}
uniform sampler2D studio;
uniform float roughness;
in vec2 at;
out vec4 result;
const int count = 256;
void main() {
  float azimuth = (at.x - 0.5) * 2.0 * PI, down = at.y * PI;
  vec3 n = vec3(sin(azimuth) * sin(down), cos(down), -cos(azimuth) * sin(down));
  vec3 side = normalize(cross(abs(n.y) < 0.99 ? vec3(0, 1, 0) : vec3(1, 0, 0), n)), up = cross(n, side);
  float a = roughness * roughness;
  vec4 sum = vec4(0.0);
  for (int i = 0; i < count; i++) {
    uint bits = uint(i);
    bits = (bits << 16u) | (bits >> 16u);
    bits = ((bits & 0x55555555u) << 1u) | ((bits & 0xAAAAAAAAu) >> 1u);
    bits = ((bits & 0x33333333u) << 2u) | ((bits & 0xCCCCCCCCu) >> 2u);
    bits = ((bits & 0x0F0F0F0Fu) << 4u) | ((bits & 0xF0F0F0F0u) >> 4u);
    bits = ((bits & 0x00FF00FFu) << 8u) | ((bits & 0xFF00FF00u) >> 8u);
    float turn = 2.0 * PI * float(i) / float(count), u = float(bits) * 2.3283064365386963e-10;
    float lean = sqrt((1.0 - u) / (1.0 + (a * a - 1.0) * u)), out_ = sqrt(max(0.0, 1.0 - lean * lean));
    vec3 h = side * cos(turn) * out_ + up * sin(turn) * out_ + n * lean;
    vec3 l = 2.0 * dot(n, h) * h - n;
    float weight = dot(n, l);
    if (weight > 0.0) sum += vec4(textureLod(studio, onPicture(l), 0.0).rgb * weight, weight);
  }
  result = vec4(sum.rgb / sum.w, 1.0);
}`;

// MARK: - The model

async function opened(url) {
  const answer = await fetch(url);
  if (!answer.ok) throw new Error(`The model couldn't be loaded (${answer.status})`);
  const sealed = await answer.arrayBuffer();
  const secret = await crypto.subtle.importKey("raw", new Uint8Array(key), "AES-GCM", false, ["decrypt"]);
  const packed = await crypto.subtle.decrypt({ name: "AES-GCM", iv: sealed.slice(0, 12) }, secret, sealed.slice(12));
  const stream = new Blob([packed]).stream().pipeThrough(new DecompressionStream("deflate-raw"));
  return new Response(stream).arrayBuffer();
}

/// Undoes `planes` of Tools/pack-web-model.swift.
function values(bytes, start, count, into, stride, offset) {
  let last = 0;
  for (let i = 0; i < count; i++) {
    last = (last + bytes[start + i] + (bytes[start + count + i] << 8)) & 0xffff;
    into[i * stride + offset] = last;
  }
  return start + count * 2;
}

/// Undoes `folded` there: a direction from a point on an octahedron laid flat.
function unfolded(x, y) {
  const n = [x, y, 1 - Math.abs(x) - Math.abs(y)];
  const under = Math.max(-n[2], 0);
  return normalize([n[0] + (n[0] >= 0 ? -under : under), n[1] + (n[1] >= 0 ? -under : under), n[2]]);
}

// MARK: - Where the parts are

// The model's file has the watch on its back, in mm: x, y and z there are x, -z and y here.

/// Something turned clockwise by some radians, and moved towards the back by some mm.
function turnedPart(angle, back) {
  const [c, s] = [Math.cos(angle), Math.sin(angle)];
  return new Float32Array([c, -s, 0, 0, s, c, 0, 0, 0, 0, 1, 0, 0, 0, -back / 1000, 1]);
}

/// The steps that works.js gives for a part, one after the other.
function movedPart(steps, back) {
  // Three rows of a turn, each with how far it moves.
  let rows = [[1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0]];
  const mixRows = (i, j, c, s, a, b) => {
    // Turns rows i and j about the point a, b of theirs.
    const [p, q] = [rows[i], rows[j]];
    rows = [...rows];
    rows[i] = p.map((value, n) => c * value + s * q[n]);
    rows[j] = p.map((value, n) => c * q[n] - s * value);
    rows[i][3] += a - c * a - s * b;
    rows[j][3] += b - c * b + s * a;
  };
  for (const [kind, ...step] of steps) {
    if (kind === "slide") {
      rows[0] = [...rows[0]];
      rows[0][3] += step[0] / 1000;
      continue;
    }
    const [c, s] = [Math.cos(step[2] / degrees), Math.sin(step[2] / degrees)];
    if (kind === "y") mixRows(0, 1, c, s, step[0] / 1000, step[1] / 1000);
    else mixRows(1, 2, c, s, step[1] / 1000, -step[0] / 1000);
  }
  rows[2][3] -= back / 1000;
  return new Float32Array([0, 1, 2, 3].flatMap((column) => [...rows.map((row) => row[column]), column === 3 ? 1 : 0]));
}

const still = turnedPart(0, 0);

/// How far along a ray the first triangle of a shape is, if that's nearer than `limit`.
function rayHits(shape, place, eye, ray, limit) {
  const { points, stride, box, triangles } = shape;
  // The ray as the shape's own numbers have it.
  const away = [0, 1, 2].map((i) => eye[i] - place[12 + i]);
  const turned = (v) => [0, 1, 2].map((i) => v[0] * place[i * 4] + v[1] * place[i * 4 + 1] + v[2] * place[i * 4 + 2]);
  const from = turned(away).map((value, i) => (value - box[i]) / box[3]);
  const [dx, dy, dz] = turned(ray).map((value) => value / box[3]);
  // The springs bend, but never out of this.
  shape.edges ??= edgesOf(points, stride).flat();
  const [ox, oy, oz] = from;
  const [sx, sy, sz] = [dx, dy, dz].map((step) => 1 / (step || 1e-12));
  /// Whether the ray meets the box whose six edges start at `at`, nearer than `nearest`.
  const meets = (edges, at) => {
    const ax = (edges[at] - ox) * sx, bx = (edges[at + 1] - ox) * sx;
    const ay = (edges[at + 2] - oy) * sy, by = (edges[at + 3] - oy) * sy;
    const az = (edges[at + 4] - oz) * sz, bz = (edges[at + 5] - oz) * sz;
    return Math.max(0, Math.min(ax, bx), Math.min(ay, by), Math.min(az, bz)) <= Math.min(nearest, Math.max(ax, bx), Math.max(ay, by), Math.max(az, bz));
  };
  let nearest = limit;
  if (!meets(shape.edges, 0)) return Infinity;
  // Most of a big piece is nowhere near the ray. The springs' points move, so theirs has no boxes.
  if (stride !== 5) shape.boxes ??= boxesOf(shape);
  for (let i = 0; i < triangles.length; i += 3) {
    if (shape.boxes && i % boxed === 0 && !meets(shape.boxes, (i / boxed) * 6)) {
      i += boxed - 3;
      continue;
    }
    const [a, b, c] = [triangles[i] * stride, triangles[i + 1] * stride, triangles[i + 2] * stride];
    const ax = points[a], ay = points[a + 1], az = points[a + 2];
    const ux = points[b] - ax, uy = points[b + 1] - ay, uz = points[b + 2] - az;
    const vx = points[c] - ax, vy = points[c + 1] - ay, vz = points[c + 2] - az;
    const px = dy * vz - dz * vy, py = dz * vx - dx * vz, pz = dx * vy - dy * vx;
    const size = ux * px + uy * py + uz * pz;
    if (size === 0) continue;
    const tx = ox - ax, ty = oy - ay, tz = oz - az;
    const u = (tx * px + ty * py + tz * pz) / size;
    if (u < 0 || u > 1) continue;
    const qx = ty * uz - tz * uy, qy = tz * ux - tx * uz, qz = tx * uy - ty * ux;
    const v = (dx * qx + dy * qy + dz * qz) / size;
    if (v < 0 || u + v > 1) continue;
    const far = (vx * qx + vy * qy + vz * qz) / size;
    if (far > 0 && far < nearest) nearest = far;
  }
  return nearest < limit ? nearest : Infinity;
}

/// How many corners share a box: 64 triangles, which are mostly near one another.
const boxed = 192;

function boxesOf({ points, stride, triangles }) {
  const boxes = new Float32Array(Math.ceil(triangles.length / boxed) * 6);
  for (let first = 0, at = 0; first < triangles.length; first += boxed, at += 6) {
    const last = Math.min(first + boxed, triangles.length);
    for (let axis = 0; axis < 3; axis++) {
      let [low, high] = [Infinity, -Infinity];
      for (let i = first; i < last; i++) {
        const value = points[triangles[i] * stride + axis];
        if (value < low) low = value;
        if (value > high) high = value;
      }
      boxes[at + axis * 2] = low;
      boxes[at + axis * 2 + 1] = high;
    }
  }
  return boxes;
}

function edgesOf(points, stride) {
  return [0, 1, 2].map((axis) => {
    let [low, high] = [Infinity, -Infinity];
    for (let i = axis; i < points.length; i += stride) {
      low = Math.min(low, points[i]);
      high = Math.max(high, points[i]);
    }
    // A little more, for a spring that bends.
    const more = (high - low) * (stride === 5 ? 0.1 : 0);
    return [low - more, high + more];
  });
}

// MARK: - Cameras

/// A matrix for WebGL, column by column.
function cameraMatrix(position, orientation, near, far, halfWidth, halfHeight) {
  const back = inverse(orientation);
  const columns = [[1, 0, 0], [0, 1, 0], [0, 0, 1]].map((axis) => act(back, axis));
  const moved = act(back, position.map((value) => -value));
  const depth = (far + near) / (near - far);
  const m = new Float32Array(16);
  [...columns, moved].forEach(([x, y, z], i) => {
    m[i * 4] = x / halfWidth;
    m[i * 4 + 1] = y / halfHeight;
    m[i * 4 + 2] = z * depth + (i === 3 ? (2 * far * near) / (near - far) : 0);
    m[i * 4 + 3] = -z;
  });
  return m;
}

/// The turn of something at `eye` that looks at `target`.
function looking(eye, target, up) {
  const z = normalize(subtract(eye, target));
  const x = normalize(cross(up, z));
  const y = cross(z, x);
  const w = Math.sqrt(Math.max(0, 1 + x[0] + y[1] + z[2])) / 2;
  if (w > 1e-3) return [(y[2] - z[1]) / (4 * w), (z[0] - x[2]) / (4 * w), (x[1] - y[0]) / (4 * w), w];
  // Half a turn, or nearly.
  const i = Math.sqrt(Math.max(0, 1 + x[0] - y[1] - z[2])) / 2;
  if (i > 1e-3) return [i, (x[1] + y[0]) / (4 * i), (z[0] + x[2]) / (4 * i), (y[2] - z[1]) / (4 * i)];
  return [0, 1, 0, 0];
}

const pictureSize = 512;

export class Renderer {
  #gl;
  #pieces = [];
  /// The movement inside, once someone has asked for it.
  #movement = [];
  #programs;
  #studio;
  #film;
  #matt = diffuseLight();
  #lens;
  #picture;
  #chosen = null;
  /// The finish that's set for drawing.
  #dressed = null;
  /// What was drawn last: the pieces, where they were, and the camera. For `partAt`.
  #shown = null;
  /// What the lens's picture was last drawn for.
  #drawn = null;

  constructor(canvas) {
    const gl = canvas.getContext("webgl2", { alpha: false, antialias: true, powerPreference: "high-performance" });
    if (!gl) throw new Error("This browser can't draw in 3D");
    this.#gl = gl;
  }

  async load(url) {
    const model = await opened(url);
    this.#build(model);
  }

  /// Shows another version of the model from now on, unless `isWanted` says by then that it's no longer wanted.
  async change(url, isWanted) {
    const model = await opened(url);
    if (!isWanted() || !this.#picture || this.#gl.isContextLost()) return;
    const old = this.#pieces;
    this.#pieces = this.#unpack(model);
    this.#delete(old);
    this.#drawn = null;
  }

  /// Puts a movement into the watch, in place of any other.
  /// - Returns: how it moves; nothing if it's no longer wanted.
  async open(url, isWanted) {
    const model = await opened(url);
    if (!isWanted() || !this.#picture || this.#gl.isContextLost()) return undefined;
    const length = new DataView(model).getUint32(0, true);
    const { parts, motion } = JSON.parse(new TextDecoder().decode(new Uint8Array(model, 4, length)));
    this.close();
    this.#movement = this.#unpack(model, 4 + length, parts, motion);
    return motion;
  }

  /// Takes it out again.
  close() {
    this.#delete(this.#movement);
    this.#movement = [];
  }

  #delete(pieces) {
    for (const { array, buffers } of pieces) {
      this.#gl.deleteVertexArray(array);
      for (const buffer of buffers) this.#gl.deleteBuffer(buffer);
    }
  }

  #build(model) {
    const gl = this.#gl;
    this.#picture = undefined;
    this.#drawn = null;
    this.#movement = [];
    if (!gl.getExtension("EXT_color_buffer_float") && !gl.getExtension("EXT_color_buffer_half_float")) {
      throw new Error("This device can't draw the lighting");
    }
    this.#programs = {
      watch: this.#program(watchVertex, watchFragment),
      lens: this.#program(watchVertex, lensFragment),
      blur: this.#program(wholeVertex, blurFragment),
    };
    this.#pieces = this.#unpack(model);
    this.#light();
    this.#preparePicture();
  }

  #program(vertex, fragment) {
    const gl = this.#gl;
    const program = gl.createProgram();
    for (const [type, source] of [[gl.VERTEX_SHADER, vertex], [gl.FRAGMENT_SHADER, fragment]]) {
      const shader = gl.createShader(type);
      gl.shaderSource(shader, source);
      gl.compileShader(shader);
      gl.attachShader(program, shader);
      gl.deleteShader(shader);
    }
    gl.linkProgram(program);
    if (!gl.getProgramParameter(program, gl.LINK_STATUS)) {
      const shaders = gl.getAttachedShaders(program) ?? [];
      throw new Error([gl.getProgramInfoLog(program), ...shaders.map((shader) => gl.getShaderInfoLog(shader))].join("\n"));
    }
    const uniforms = {};
    for (let i = 0; i < gl.getProgramParameter(program, gl.ACTIVE_UNIFORMS); i++) {
      const name = gl.getActiveUniform(program, i).name.replace("[0]", "");
      uniforms[name] = gl.getUniformLocation(program, name);
    }
    return { program, uniforms };
  }

  /// - start: where the pieces begin. parts, motion: only of a movement.
  #unpack(buffer, start = 0, parts = [], motion = null) {
    const gl = this.#gl;
    const view = new DataView(buffer);
    const bytes = new Uint8Array(buffer);
    const pieces = [];
    let at = start + 4;
    for (let n = view.getUint32(start, true); n > 0; n--) {
      const [group, finish, points, corners] = [0, 4, 8, 12].map((i) => view.getUint32(at + i, true));
      const box = [16, 20, 24, 28].map((i) => view.getFloat32(at + i, true));
      at += 32;
      // Three numbers for the place, a spare one, and two for the direction.
      const vertices = new Uint16Array(points * 6);
      for (const offset of [0, 1, 2, 4, 5]) at = values(bytes, at, points, vertices, 6, offset);
      const triangles = new Uint16Array(corners);
      at = values(bytes, at, corners, triangles, 1, 0);

      const name = groupNames[group] ?? parts[group - firstOfMovement];
      if (motion && name in motion.springs) {
        pieces.push(this.#spring(name, motion, vertices, box, triangles, finishes[finish]));
        continue;
      }
      const array = gl.createVertexArray();
      const buffers = [gl.createBuffer(), gl.createBuffer()];
      gl.bindVertexArray(array);
      gl.bindBuffer(gl.ARRAY_BUFFER, buffers[0]);
      gl.bufferData(gl.ARRAY_BUFFER, vertices, gl.STATIC_DRAW);
      gl.enableVertexAttribArray(0);
      gl.vertexAttribPointer(0, 3, gl.SHORT, true, 12, 0);
      gl.enableVertexAttribArray(1);
      gl.vertexAttribPointer(1, 2, gl.SHORT, true, 12, 8);
      gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER, buffers[1]);
      gl.bufferData(gl.ELEMENT_ARRAY_BUFFER, triangles, gl.STATIC_DRAW);
      gl.bindVertexArray(null);
      const shape = { points: new Int16Array(vertices.buffer), stride: 6, box: [...box.slice(0, 3), box[3] / 32767], triangles };
      pieces.push({ group, name, finish: finishes[finish], box, array, buffers, corners, shape });

      if (group === LENS) {
        const signed = new Int16Array(vertices.buffer);
        const edges = [0, 1].map((axis) => {
          let [low, high] = [Infinity, -Infinity];
          for (let i = axis; i < signed.length; i += 6) {
            low = Math.min(low, signed[i]);
            high = Math.max(high, signed[i]);
          }
          return [low, high].map((value) => (value / 32767) * box[3] + box[axis]);
        });
        const reach = edges.map(([low, high]) => (high - low) / 2);
        this.#lens = { centre: [...edges.map(([low, high]) => (low + high) / 2), 0], reach, radius: Math.max(...reach) * 1.5 };
      }
    }
    // Those of the same finish one after the other, which saves setting it for each.
    return pieces.sort((a, b) => finishes.indexOf(a.finish) - finishes.indexOf(b.finish));
  }

  /// A piece whose points move among themselves.
  #spring(name, motion, vertices, box, triangles, finish) {
    const gl = this.#gl;
    const signed = new Int16Array(vertices.buffer);
    const count = signed.length / 6;
    const [points, normals] = [new Float32Array(count * 3), new Float32Array(count * 3)];
    for (let i = 0; i < count; i++) {
      const [x, y, z] = [0, 1, 2].map((axis) => ((signed[i * 6 + axis] / 32767) * box[3] + box[axis]) * 1000);
      points.set([x, -z, y], i * 3);
      const normal = unfolded(signed[i * 6 + 4] / 32767, signed[i * 6 + 5] / 32767);
      normals.set([normal[0], -normal[2], normal[1]], i * 3);
    }
    const data = new Float32Array(count * 5);
    const array = gl.createVertexArray();
    const buffers = [gl.createBuffer(), gl.createBuffer()];
    gl.bindVertexArray(array);
    gl.bindBuffer(gl.ARRAY_BUFFER, buffers[0]);
    gl.bufferData(gl.ARRAY_BUFFER, data.byteLength, gl.DYNAMIC_DRAW);
    gl.enableVertexAttribArray(0);
    gl.vertexAttribPointer(0, 3, gl.FLOAT, false, 20, 0);
    gl.enableVertexAttribArray(1);
    gl.vertexAttribPointer(1, 2, gl.FLOAT, false, 20, 12);
    gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER, buffers[1]);
    gl.bufferData(gl.ELEMENT_ARRAY_BUFFER, triangles, gl.STATIC_DRAW);
    gl.bindVertexArray(null);
    const spring = new Spring(name, motion, points, normals);
    const bend = (amount) => {
      if (!spring.bend(amount, points, normals)) return;
      for (let i = 0; i < count; i++) {
        data[i * 5] = points[i * 3] / 1000;
        data[i * 5 + 1] = points[i * 3 + 2] / 1000;
        data[i * 5 + 2] = -points[i * 3 + 1] / 1000;
        // The other way round from `unfolded`. It happens for every frame, so it makes nothing to be cleared away.
        const x = normals[i * 3];
        const y = normals[i * 3 + 2];
        const z = -normals[i * 3 + 1];
        const sum = Math.abs(x) + Math.abs(y) + Math.abs(z);
        data[i * 5 + 3] = z >= 0 ? x / sum : (1 - Math.abs(y) / sum) * (x >= 0 ? 1 : -1);
        data[i * 5 + 4] = z >= 0 ? y / sum : (1 - Math.abs(x) / sum) * (y >= 0 ? 1 : -1);
      }
      gl.bindBuffer(gl.ARRAY_BUFFER, buffers[0]);
      gl.bufferSubData(gl.ARRAY_BUFFER, 0, data);
    };
    return { group: firstOfMovement, name, finish, box: [0, 0, 0, 1], array, buffers, corners: triangles.length, bend, shape: { points: data, stride: 5, box: [0, 0, 0, 1], triangles } };
  }

  #light() {
    const gl = this.#gl;
    this.#film = gl.createTexture();
    gl.bindTexture(gl.TEXTURE_2D, this.#film);
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.R16F, film.length, 1, 0, gl.RED, gl.FLOAT, new Float32Array(film));
    this.#filter(gl.TEXTURE_2D, gl.CLAMP_TO_EDGE);

    const [width, height] = [512, 256];
    const source = gl.createTexture();
    gl.bindTexture(gl.TEXTURE_2D, source);
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA16F, width, height, 0, gl.RGBA, gl.FLOAT, studio(width, height));
    this.#filter(gl.TEXTURE_2D, gl.REPEAT);

    const [w, h] = [256, 128];
    this.#studio = gl.createTexture();
    gl.bindTexture(gl.TEXTURE_2D_ARRAY, this.#studio);
    gl.texStorage3D(gl.TEXTURE_2D_ARRAY, 1, gl.RGBA16F, w, h, roughnesses.length);
    this.#filter(gl.TEXTURE_2D_ARRAY, gl.REPEAT);

    const { program, uniforms } = this.#programs.blur;
    const frame = gl.createFramebuffer();
    gl.bindFramebuffer(gl.FRAMEBUFFER, frame);
    gl.viewport(0, 0, w, h);
    gl.useProgram(program);
    gl.disable(gl.DEPTH_TEST);
    gl.disable(gl.BLEND);
    roughnesses.forEach((roughness, layer) => {
      gl.framebufferTextureLayer(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, this.#studio, 0, layer);
      gl.uniform1f(uniforms.roughness, roughness);
      gl.drawArrays(gl.TRIANGLES, 0, 3);
    });
    gl.bindFramebuffer(gl.FRAMEBUFFER, null);
    gl.deleteFramebuffer(frame);
    gl.deleteTexture(source);
    gl.deleteProgram(program);
  }

  #filter(target, across) {
    const gl = this.#gl;
    gl.texParameteri(target, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
    gl.texParameteri(target, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
    gl.texParameteri(target, gl.TEXTURE_WRAP_S, across);
    gl.texParameteri(target, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
  }

  #preparePicture() {
    const gl = this.#gl;
    const texture = gl.createTexture();
    gl.bindTexture(gl.TEXTURE_2D, texture);
    gl.texStorage2D(gl.TEXTURE_2D, 1, gl.RGBA8, pictureSize, pictureSize);
    this.#filter(gl.TEXTURE_2D, gl.CLAMP_TO_EDGE);
    const samples = Math.min(4, gl.getParameter(gl.MAX_SAMPLES));
    const [smooth, plain] = [gl.createFramebuffer(), gl.createFramebuffer()];
    gl.bindFramebuffer(gl.FRAMEBUFFER, smooth);
    for (const [format, place] of [[gl.RGBA8, gl.COLOR_ATTACHMENT0], [gl.DEPTH_COMPONENT24, gl.DEPTH_ATTACHMENT]]) {
      const store = gl.createRenderbuffer();
      gl.bindRenderbuffer(gl.RENDERBUFFER, store);
      gl.renderbufferStorageMultisample(gl.RENDERBUFFER, samples, format, pictureSize, pictureSize);
      gl.framebufferRenderbuffer(gl.FRAMEBUFFER, place, gl.RENDERBUFFER, store);
    }
    gl.bindFramebuffer(gl.FRAMEBUFFER, plain);
    gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, texture, 0);
    gl.bindFramebuffer(gl.FRAMEBUFFER, null);
    this.#picture = { texture, smooth, plain, matrix: null };
  }

  // MARK: - Every frame

  /// - angles: of the hands, the bezel and the date wheel, in radians clockwise.
  /// - light: 0 dark, 1 fully lit; lightAngle: degrees the studio is turned; lume: 0 to 1.
  /// - inside: the works of the movement, if it can be seen; how far it is apart, 1 being the usual; how much of the bracelet is
  ///   there, 0 to 1; how clear the front is, 0 to 1; and the name of the part that stands out, if any.
  draw({ camera, angles, light, lightAngle, lume, inside = null }) {
    const gl = this.#gl;
    if (!this.#picture || gl.isContextLost()) return;
    const isOpen = inside !== null && this.#movement.length > 0;
    const spreading = isOpen ? inside.apart : 0;
    const turns = { HourHand: angles.hour, MinuteHand: angles.minute, SecondHand: angles.second, GmtHand: angles.gmt, Bezel: angles.bezel, DateWheel: angles.date };
    /// Where each part is, by its name.
    const places = new Map();
    for (const piece of isOpen ? [...this.#pieces, ...this.#movement] : this.#pieces) {
      const { name } = piece;
      if (places.has(name)) continue;
      const back = spreading > 0 ? spreading * apart(name) : 0;
      const steps = isOpen && !(name in turns) ? inside.works.steps(name) : [];
      places.set(name, steps.length > 0 ? movedPart(steps, back) : name in turns || back !== 0 ? turnedPart(turns[name] ?? 0, back) : still);
    }
    const look = { eye: camera.position, up: act(camera.orientation, [0, 1, 0]), light, lightAngle, lume, angles };
    gl.enable(gl.DEPTH_TEST);
    // As soon as the glass leaves the dial, its lens has nothing left to enlarge.
    // It shows a solid dial, so it goes as the dial gets clear.
    const clearness = isOpen ? inside.clearness : 0;
    const lensOpacity = (1 - clamp(spreading / 0.04, 0, 1)) * (1 - clamp(clearness / 0.15, 0, 1));
    if (lensOpacity > 0) this.#updatePicture(look, turns);

    const { drawingBufferWidth: width, drawingBufferHeight: height } = gl;
    const away = length(camera.position);
    const reach = 0.08 + 0.14 * spreading;
    const matrix = cameraMatrix(camera.position, camera.orientation, Math.max(0.005, away - reach), away + reach,
      (halfView * width) / height, halfView);
    gl.bindFramebuffer(gl.FRAMEBUFFER, null);
    gl.viewport(0, 0, width, height);
    this.#clear();
    this.#use(look, matrix);
    const bracelet = isOpen ? inside.bracelet : 1;
    // With the movement inside, there's a back that can be seen through.
    const isFading = clearness > 0 ? isOfFront : () => false;
    const solid = this.#pieces.filter((piece) => !isFading(piece)).filter(({ group, finish }) => !finish.isClear && !(isOpen && group === BACK) && (group !== BRACELET || bracelet === 1));
    this.#shown = { camera, places, seesThrough: clearness > 0.3 ? isOfFront : () => false, pieces: isOpen ? [...this.#pieces.filter(({ group }) => group !== BACK && group !== BRACELET), ...this.#movement] : [] };
    this.#chosen = isOpen ? inside.chosen : null;
    for (const piece of solid) this.#drawPiece(piece, places.get(piece.name));
    if (isOpen) {
      const { springs } = inside.works.pose;
      for (const piece of this.#movement) {
        piece.bend?.(springs[piece.name]);
        if (!piece.finish.isClear && !isFading(piece)) this.#drawPiece(piece, places.get(piece.name));
      }
      if (bracelet > 0 && bracelet < 1) this.#drawFading(this.#pieces.filter(({ group }) => group === BRACELET), bracelet, places);
      if (clearness > 0) {
        // The farthest first, whichever side they're seen from.
        const layers = camera.position[2] > 0 ? frontParts : frontParts.toReversed();
        for (const name of layers) {
          this.#drawFading([...this.#pieces, ...this.#movement].filter((piece) => piece.name === name && isOfFront(piece)), 1 - 0.94 * clearness, places);
        }
      }
    }

    // What the lens shows, then the reflections on the glass and on the lens itself.
    if (lensOpacity > 0) this.#drawLens(camera, matrix, places.get("Lens"), lensOpacity);
    this.#use(look, matrix);
    this.#drawClear(places, [...this.#pieces, ...(isOpen ? this.#movement : [])].filter(({ finish }) => finish.isClear));
    gl.bindVertexArray(null);
  }

  /// Which part is there, of a watch that shows its movement. What can be seen through only counts if nothing is behind it.
  /// - point: from -1 to 1 across and up the view. reach: how far off a small part may be, in the same.
  partAt(point, aspect, reach) {
    if (!this.#shown) return null;
    const hit = this.#partOn(point, aspect);
    if (hit) return hit;
    for (const part of [0.5, 1]) {
      for (let i = 0; i < 8; i++) {
        const angle = (i / 4) * Math.PI;
        const near = this.#partOn([point[0] + Math.cos(angle) * part * reach / aspect, point[1] + Math.sin(angle) * part * reach], aspect);
        if (near) return near;
      }
    }
    return null;
  }

  #partOn([x, y], aspect) {
    const { camera, places, pieces, seesThrough } = this.#shown;
    const ray = act(camera.orientation, [x * halfView * aspect, y * halfView, -1]);
    let [solid, clear] = [{ far: Infinity, name: null }, { far: Infinity, name: null }];
    for (const piece of pieces) {
      const { name, finish, shape } = piece;
      const nearest = finish.isClear || seesThrough(piece) ? clear : solid;
      const far = rayHits(shape, places.get(name) ?? still, camera.position, ray, nearest.far);
      if (far < nearest.far) Object.assign(nearest, { far, name });
    }
    return solid.name ?? clear.name;
  }

  #drawLens(camera, matrix, place, opacity) {
    const gl = this.#gl;
    const lens = this.#pieces.find((piece) => piece.group === LENS);
    const { program, uniforms } = this.#programs.lens;
    gl.useProgram(program);
    gl.activeTexture(gl.TEXTURE1);
    gl.bindTexture(gl.TEXTURE_2D, this.#picture.texture);
    gl.uniform1i(uniforms.picture, 1);
    gl.uniformMatrix4fv(uniforms.camera, false, matrix);
    gl.uniformMatrix4fv(uniforms.pictureCamera, false, this.#picture.matrix);
    gl.uniform3fv(uniforms.eye, camera.position);
    gl.uniform4f(uniforms.lens, ...this.#lens.centre.slice(0, 2), ...this.#lens.reach);
    gl.uniform4fv(uniforms.box, lens.box);
    gl.uniformMatrix4fv(uniforms.part, false, place);
    gl.uniform1f(uniforms.opacity, opacity);
    gl.enable(gl.CULL_FACE);
    if (opacity < 1) this.#blend();
    gl.bindVertexArray(lens.array);
    gl.drawElements(gl.TRIANGLES, lens.corners, gl.UNSIGNED_SHORT, 0);
    gl.disable(gl.BLEND);
    gl.disable(gl.CULL_FACE);
  }

  #blend() {
    const gl = this.#gl;
    gl.enable(gl.BLEND);
    gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA);
  }

  /// Something that is only partly there. Of itself, only what is in front shows.
  #drawFading(pieces, opacity, places) {
    const gl = this.#gl;
    gl.colorMask(false, false, false, false);
    for (const piece of pieces) this.#drawPiece(piece, places.get(piece.name));
    gl.colorMask(true, true, true, true);
    this.#blend();
    gl.depthFunc(gl.LEQUAL);
    gl.uniform1f(this.#programs.watch.uniforms.opacity, opacity);
    for (const piece of pieces) this.#drawPiece(piece, places.get(piece.name));
    gl.uniform1f(this.#programs.watch.uniforms.opacity, 1);
    gl.depthFunc(gl.LESS);
    gl.disable(gl.BLEND);
  }

  #clear() {
    const gl = this.#gl;
    gl.clearColor(0, 0, 0, 1);
    gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
  }

  /// Gets the watch's own shader ready for a camera.
  #use(look, matrix) {
    const gl = this.#gl;
    const { program, uniforms } = this.#programs.watch;
    gl.useProgram(program);
    gl.activeTexture(gl.TEXTURE0);
    gl.bindTexture(gl.TEXTURE_2D_ARRAY, this.#studio);
    gl.uniform1i(uniforms.studio, 0);
    gl.activeTexture(gl.TEXTURE2);
    gl.bindTexture(gl.TEXTURE_2D, this.#film);
    gl.uniform1i(uniforms.film, 2);
    gl.uniform3fv(uniforms.matt, this.#matt);
    gl.uniform3fv(uniforms.eye, look.eye);
    gl.uniform2f(uniforms.lamps, Math.cos(look.lightAngle / degrees), Math.sin(look.lightAngle / degrees));
    gl.uniform1f(uniforms.exposure, look.light);
    gl.uniformMatrix4fv(uniforms.camera, false, matrix);
    gl.uniform1f(uniforms.opacity, 1);
    this.#lume = look.lume;
    this.#dressed = null;
  }

  #lume = 0;

  #drawPiece(piece, place, specular = piece.finish.specular ?? 0.5) {
    const gl = this.#gl;
    const { uniforms } = this.#programs.watch;
    gl.uniform4fv(uniforms.box, piece.box);
    gl.uniformMatrix4fv(uniforms.part, false, place);
    const isChosen = piece.name === this.#chosen;
    const { finish } = piece;
    if (this.#dressed?.finish !== finish || this.#dressed.isChosen !== isChosen || this.#dressed.specular !== specular) {
      this.#dress(finish, isChosen, specular);
      this.#dressed = { finish, isChosen, specular };
    }
    gl.bindVertexArray(piece.array);
    gl.drawElements(gl.TRIANGLES, piece.corners, gl.UNSIGNED_SHORT, 0);
  }

  #dress({ color, metallic, roughness, coat = 0, glows, isClear = false }, isChosen, specular) {
    const gl = this.#gl;
    const { uniforms } = this.#programs.watch;
    gl.uniform3fv(uniforms.color, color.map(linear));
    gl.uniform3f(uniforms.surface, metallic, roughness, 0.08 * specular);
    gl.uniform2f(uniforms.coat, coat, coatRoughness);
    // Chromalight: off-white by day, blue in the dark.
    const more = isChosen ? (isClear ? 0.03 : 0.12) : 0;
    gl.uniform3fv(uniforms.glow, [0.16, 0.6, 1].map((value) => (glows ? linear(value) * this.#lume * 1.1 : 0) + more));
    gl.uniform1i(uniforms.isClear, isClear ? 1 : 0);
  }

  #drawClear(places, pieces) {
    const gl = this.#gl;
    this.#blend();
    gl.enable(gl.CULL_FACE);
    gl.depthMask(false);
    // The lens has just been drawn at exactly this depth.
    gl.depthFunc(gl.LEQUAL);
    // It isn't coated, so it reflects like plain sapphire.
    for (const piece of pieces) this.#drawPiece(piece, places.get(piece.name) ?? still, piece.group === LENS ? 0.2 : 0.1);
    gl.depthFunc(gl.LESS);
    gl.depthMask(true);
    gl.disable(gl.CULL_FACE);
    gl.disable(gl.BLEND);
  }

  // MARK: - Under the lens

  /// Draws the dial under the lens on its own, from where the camera stands, but only when it would look different:
  /// mostly while the seconds hand passes.
  #updatePicture(look, turns) {
    const { centre, radius } = this.#lens;
    const last = this.#drawn;
    const turned = (from, to) => (length(subtract(from, to)) / length(subtract(to, centre))) * degrees;
    const hasMoved = !last || turned(last.eye, look.eye) > 0.6 || dot(last.up, look.up) < 0.9999;
    if (!hasMoved && !looksDifferent(last, look)) return;

    const gl = this.#gl;
    if (hasMoved) {
      const away = length(subtract(look.eye, centre));
      const half = radius / away;
      this.#picture.matrix = cameraMatrix(look.eye, looking(look.eye, centre, look.up), Math.max(0.005, away - 0.03), away + 0.03, half, half);
    }
    // The camera stays where it is until it has to move.
    const shown = hasMoved ? look : { ...look, eye: last.eye, up: last.up };
    gl.bindFramebuffer(gl.FRAMEBUFFER, this.#picture.smooth);
    gl.viewport(0, 0, pictureSize, pictureSize);
    this.#clear();
    this.#use(shown, this.#picture.matrix);
    for (const piece of this.#pieces) {
      if (piece.group === DIAL) this.#drawPiece(piece, still);
      else if (piece.group >= HOUR && piece.group <= DATE_WHEEL && piece.group !== BEZEL) this.#drawPiece(piece, turnedPart(turns[piece.name], 0));
    }
    this.#drawClear(new Map(), this.#pieces.filter((piece) => piece.group === GLASS));
    gl.bindFramebuffer(gl.READ_FRAMEBUFFER, this.#picture.smooth);
    gl.bindFramebuffer(gl.DRAW_FRAMEBUFFER, this.#picture.plain);
    gl.blitFramebuffer(0, 0, pictureSize, pictureSize, 0, 0, pictureSize, pictureSize, gl.COLOR_BUFFER_BIT, gl.NEAREST);
    this.#drawn = shown;
  }
}

function looksDifferent(last, look) {
  const between = (a, b) => Math.abs(degrees * (a - b - 2 * Math.PI * Math.round((a - b) / (2 * Math.PI))));
  const isUnderLens = (angle) => between(angle, Math.PI / 2) < 38;
  const stops = (light) => Math.max(Math.log2(Math.max(light, 1e-6)), -12);
  return Math.abs(stops(last.light) - stops(look.light)) > 0.02
    || Math.abs(last.lightAngle - look.lightAngle) > 0.5
    || Math.abs(last.lume - look.lume) >= 0.005
    || (last.lume !== look.lume && (look.lume === 0 || look.lume === 1))
    || between(last.angles.date, look.angles.date) > 0.05
    || ["hour", "minute", "second", "gmt"].some((hand) => {
      const [now, before] = [look.angles[hand], last.angles[hand]];
      return between(now, before) > 0.15 && (isUnderLens(now) || isUnderLens(before));
    });
}
