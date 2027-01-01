// Builds the built-in sedan 3D model shaped after the 2023 Toyota Camry LE (USA):
// 4.885 m long, 1.840 m wide, 1.445 m high, 2.825 m wheelbase, 17-inch wheels.
// No maker badges or logos. Y is up, Z is forward, X is right, metres.
//
// The body and glasshouse are lofted: a cross-section is drawn at each station
// along the car and neighbouring sections are joined, so the mesh is one clean grid.
//
//   node models/camry.mjs <output.glb>
import { writeFileSync } from 'node:fs';
import * as THREE from 'three';
import { GLTFExporter } from 'three/examples/jsm/exporters/GLTFExporter.js';
import { mergeVertices } from 'three/examples/jsm/utils/BufferGeometryUtils.js';

// Node has Blob but no FileReader; the exporter only needs readAsArrayBuffer.
globalThis.FileReader ??= class {
  readAsArrayBuffer(blob) {
    blob.arrayBuffer().then((buffer) => {
      this.result = buffer;
      this.onloadend?.();
      this.onload?.({ target: this });
    });
  }
};

const NOSE = 2.4425, TAIL = -2.4425;
const FRONT_AXLE = 1.4575, REAR_AXLE = -1.3675; // 0.985 m front overhang, 2.825 m wheelbase
const AXLE_Y = 0.34, ARCH = 0.395, TIRE_R = 0.338, TIRE_W = 0.215, TRACK = 0.795;

const mat = (name, color, metalness, roughness, extra = {}) =>
  new THREE.MeshStandardMaterial({ name, color, metalness, roughness, ...extra });
const M = {
  paint: mat('BodyPaint', '#f2f3f4', 0.45, 0.3),
  glass: mat('Glass', '#18222c', 0.3, 0.05),
  trim: mat('BlackTrim', '#141618', 0.1, 0.6),
  gloss: mat('GlossBlack', '#0c0d0f', 0.1, 0.32),
  chrome: mat('Chrome', '#dfe3e8', 1.0, 0.1),
  grille: mat('Grille', '#1b1e22', 0.25, 0.5),
  tire: mat('Tire', '#1b1c1e', 0.0, 0.92),
  rim: mat('Rim', '#a7aeb5', 0.9, 0.25),
  rimDark: mat('RimDark', '#34393f', 0.6, 0.4),
  lamp: mat('HeadLight', '#2b3138', 0.9, 0.12),
  led: mat('DaytimeLight', '#ffffff', 0.0, 0.2, { emissive: '#ffffff', emissiveIntensity: 1.5 }),
  tail: mat('TailLight', '#9a0f18', 0.3, 0.12, { emissive: '#4a0308', emissiveIntensity: 0.7 }),
  tailDark: mat('TailLightDark', '#3a0a0e', 0.4, 0.15),
  amber: mat('Indicator', '#e0901a', 0.2, 0.2),
  under: mat('Underbody', '#0f1011', 0.0, 0.95),
  disc: mat('BrakeDisc', '#70757a', 0.8, 0.45),
};

// ---- profiles ---------------------------------------------------------------

/** Smooth curve through (z, value) points, read at z. */
function profile(points) {
  const curve = new THREE.SplineCurve(points.map(([z, v]) => new THREE.Vector2(z, v)));
  const samples = curve.getPoints(600);
  return (z) => {
    for (let i = 1; i < samples.length; i++) {
      const a = samples[i - 1], b = samples[i];
      if ((z - a.x) * (z - b.x) <= 0 && a.x !== b.x) return a.y + ((b.y - a.y) * (z - a.x)) / (b.x - a.x);
    }
    return z < samples[0].x ? samples[0].y : samples.at(-1).y;
  };
}

// Top of the lower body: bumper, hood, belt line, trunk lid.
const top = profile([
  [TAIL, 0.84], [-2.425, 0.92], [-2.38, 0.968], [-2.3, 0.995], [-2.0, 1.012], [-1.7, 1.012], [-1.45, 0.998],
  [-1.0, 0.982], [0, 0.966], [0.8, 0.952], [1.15, 0.935], [1.5, 0.892], [1.85, 0.842],
  [2.15, 0.795], [2.32, 0.745], [2.4, 0.69], [NOSE, 0.63],
]);
// Bottom edge: chin and rear valance rise at the ends.
const bottom = profile([
  [TAIL, 0.4], [-2.42, 0.31], [-2.36, 0.25], [-2.2, 0.215], [-1.9, 0.2], [0, 0.195], [1.9, 0.2],
  [2.2, 0.215], [2.38, 0.26], [NOSE, 0.3],
]);
/** Plan view: the nose and tail corners are rounded. */
function plan(z) {
  if (z > 1.9) return 1 - 0.16 * ((z - 1.9) / (NOSE - 1.9)) ** 2.2;
  if (z < -1.95) return 1 - 0.13 * ((-1.95 - z) / (-1.95 - TAIL)) ** 2.4;
  return 1;
}
const HALF = 0.92;
const width = (z) => HALF * plan(z);
/** Top of each wheel opening at z, or the bottom edge where there is none. */
function archTop(z) {
  for (const axle of [FRONT_AXLE, REAR_AXLE]) {
    const dz = z - axle;
    if (Math.abs(dz) < ARCH) return Math.max(bottom(z), AXLE_Y + Math.sqrt(ARCH * ARCH - dz * dz));
  }
  return bottom(z);
}
// Roof and glass line: windshield, roof, sloping rear glass.
const roof = profile([
  [-1.56, 1.0], [-1.3, 1.135], [-1.0, 1.29], [-0.72, 1.395], [-0.35, 1.44], [0.05, 1.445],
  [0.32, 1.415], [0.48, 1.345], [0.8, 1.17], [1.16, 0.95],
]);
const ROOF_FROM = -1.55, ROOF_TO = 1.15;

// ---- loft -------------------------------------------------------------------

/** Stations along the car, closer together where the shape turns. */
function stations(from, to, marks) {
  const set = new Set();
  const n = 140;
  for (let i = 0; i <= n; i++) {
    const t = i / n, s = 0.5 - 0.5 * Math.cos(Math.PI * t); // denser at the ends
    set.add(+(from + (to - from) * (0.35 * t + 0.65 * s)).toFixed(4));
  }
  for (const axle of [FRONT_AXLE, REAR_AXLE]) {
    for (let i = -14; i <= 14; i++) set.add(+(axle + (ARCH * i) / 14).toFixed(4));
    for (const e of [-1, 1]) set.add(+(axle + e * (ARCH + 0.004)).toFixed(4));
  }
  for (const m of marks) set.add(m);
  return [...set].filter((z) => z >= from && z <= to).sort((a, b) => a - b);
}

/**
 * Join rings (each a list of [x, y, label] from the bottom centre round the right side to the top
 * centre) into a mirrored, closed surface. `paint(label, z)` picks each quad's material.
 */
function loft(zs, ring, paint, name) {
  const positions = [], rings = [];
  for (const z of zs) {
    const half = ring(z);
    const full = [...half, ...half.slice(1, -1).reverse().map(([x, y, l]) => [-x, y, l])];
    rings.push({ z, full, start: positions.length / 3 });
    for (const [x, y] of full) positions.push(x, y, z);
  }
  const groups = new Map();
  for (let i = 0; i + 1 < rings.length; i++) {
    const a = rings[i], b = rings[i + 1], n = a.full.length;
    for (let j = 0; j < n; j++) {
      const k = (j + 1) % n;
      const material = paint(a.full[j][2], (a.z + b.z) / 2, a.full[j], a.full[k]);
      if (!material) continue;
      if (!groups.has(material)) groups.set(material, []);
      groups.get(material).push(a.start + j, b.start + k, b.start + j, a.start + j, a.start + k, b.start + k);
    }
  }
  const shared = new THREE.BufferGeometry();
  shared.setAttribute('position', new THREE.Float32BufferAttribute(positions, 3));
  const all = [...groups.values()].flat();
  shared.setIndex(all);
  shared.computeVertexNormals();
  const meshes = [...groups].map(([material, index]) => {
    const g = new THREE.BufferGeometry();
    g.setAttribute('position', shared.attributes.position);
    g.setAttribute('normal', shared.attributes.normal);
    g.setIndex(index);
    const mesh = new THREE.Mesh(g, material);
    mesh.name = `${name}-${material.name}`;
    return mesh;
  });
  return { meshes, rings, shared };
}

/** Points along a quarter circle from a to b around a centre. */
function corner(cx, cy, r, from, to, steps, label) {
  const out = [];
  for (let i = 0; i <= steps; i++) {
    const t = from + ((to - from) * i) / steps;
    out.push([cx + r * Math.cos(t), cy + r * Math.sin(t), label]);
  }
  return out;
}

// Lower body cross-section.
function bodyRing(z) {
  const w = width(z), yb = bottom(z), yt = top(z), ya = archTop(z);
  const inner = 0.6 * plan(z);
  const shoulder = Math.min(0.72, yt - 0.12);
  const sideX = (y) => (y < shoulder
    ? w * (1 - 0.075 * ((shoulder - y) / Math.max(0.2, shoulder - 0.2)) ** 2)
    : w * (1 - 0.085 * ((y - shoulder) / Math.max(0.1, yt - shoulder)) ** 1.6));
  const r = 0.075; // rounded edge between side and top
  const crown = z > ROOF_TO ? 0.03 : 0.012;
  const pts = [[0, yb, 'floor'], [inner, yb, 'floor']];
  if (ya > yb + 0.002) pts.push([inner, ya, 'well']); // wheel-well wall
  // Lower edge rounds in under the side.
  const start = Math.max(yb, ya);
  const low = sideX(start + 0.05) - 0.035;
  pts.push([low, start, ya > yb + 0.002 ? 'well' : 'floor']);
  const n = 16;
  for (let i = 0; i <= n; i++) {
    const y = start + 0.03 + ((yt - r - start - 0.03) * i) / n;
    pts.push([sideX(y), y, 'side']);
  }
  const edgeX = sideX(yt - r) - r;
  pts.push(...corner(edgeX, yt - r, r, 0, Math.PI / 2, 6, 'edge').slice(1));
  for (let i = 1; i <= 8; i++) {
    const x = edgeX * (1 - i / 8);
    pts.push([x, yt + crown * (1 - (x / edgeX) ** 2), 'top']);
  }
  return pts;
}

function bodyPaint(label) {
  return label === 'floor' || label === 'well' ? M.under : M.paint;
}

const zsBody = stations(TAIL, NOSE, [ROOF_FROM, ROOF_TO]);
const body = loft(zsBody, bodyRing, bodyPaint, 'Body');

// Glasshouse cross-section: from just inside the belt line up to the roof.
const PILLAR_A = 0.4, ROOF_BACK = -0.74, PILLAR_C = -1.0, PILLAR_B = [-0.135, -0.035];
function houseRing(z) {
  const yt = top(z), yr = Math.max(yt + 0.004, roof(z));
  const base = width(z) * (1 - 0.085) - 0.12;
  const topW = Math.min(base - 0.02, 0.6);
  const r = Math.min(0.11, (yr - yt) * 0.45);
  const pts = [[0, yt - 0.03, 'hidden'], [base, yt - 0.03, 'hidden']];
  const n = 10;
  for (let i = 0; i <= n; i++) {
    const t = i / n, y = yt + (yr - r - yt) * t;
    pts.push([base + (topW + r * 0.3 - base) * t ** 0.9, y, 'side']);
  }
  const cx = topW + r * 0.3 - r;
  pts.push(...corner(cx, yr - r, r, 0, Math.PI / 2, 6, 'corner').slice(1));
  for (let i = 1; i <= 8; i++) {
    const x = cx * (1 - i / 8);
    pts.push([x, yr + 0.03 * (1 - (x / Math.max(cx, 0.01)) ** 2) * Math.min(1, (yr - yt) / 0.3), 'roof']);
  }
  return pts;
}
function housePaint(label, z) {
  if (label === 'hidden') return null;
  const roofPart = z > ROOF_BACK && z < PILLAR_A - 0.02;
  if (label === 'roof') return roofPart ? M.paint : M.glass;
  if (label === 'corner') return M.paint; // window frame: A, roof rail and C pillars
  if (z < PILLAR_C) return M.paint; // C pillar
  if (z > PILLAR_B[0] && z < PILLAR_B[1]) return M.gloss; // B pillar
  return M.glass;
}
const zsHouse = stations(ROOF_FROM, ROOF_TO, [PILLAR_A, PILLAR_A - 0.02, ROOF_BACK, PILLAR_C, ...PILLAR_B]);
const house = loft(zsHouse, houseRing, housePaint, 'Glasshouse');

const car = new THREE.Group();
car.name = 'Sedan';
const add = (mesh, name) => { if (name) mesh.name = name; car.add(mesh); return mesh; };
[...body.meshes, ...house.meshes].forEach((m) => add(m));

/** Close an end of the body with a flat face. */
function cap(ringInfo, facing) {
  const pts = ringInfo.full.map(([x, y]) => new THREE.Vector3(x, y, ringInfo.z));
  const centre = pts.reduce((a, p) => a.add(p), new THREE.Vector3()).divideScalar(pts.length);
  const positions = [];
  for (let i = 0; i < pts.length; i++) {
    const a = pts[i], b = pts[(i + 1) % pts.length];
    if (facing > 0) positions.push(centre.x, centre.y, centre.z, a.x, a.y, a.z, b.x, b.y, b.z);
    else positions.push(centre.x, centre.y, centre.z, b.x, b.y, b.z, a.x, a.y, a.z);
  }
  const g = new THREE.BufferGeometry();
  g.setAttribute('position', new THREE.Float32BufferAttribute(positions, 3));
  g.computeVertexNormals();
  return add(new THREE.Mesh(g, M.paint), facing > 0 ? 'FrontFace' : 'RearFace');
}
const frontCap = cap(body.rings.at(-1), 1);
const rearCap = cap(body.rings[0], -1);

// ---- details placed on the body surface ---------------------------------------

const surfaceMeshes = [...body.meshes, ...house.meshes, frontCap, rearCap];
car.updateMatrixWorld(true);
const ray = new THREE.Raycaster();
const DIRS = { 'z+': [0, 0, -1], 'z-': [0, 0, 1], 'x+': [-1, 0, 0], 'x-': [1, 0, 0] };

/** A flat outline (u along the surface, v up) laid onto the body along an axis. */
function decal(outline, axis, material, name, lift = 0.003, grid = 0.02) {
  const dir = new THREE.Vector3(...DIRS[axis]);
  const cache = new Map();
  const project = (u, v) => {
    const key = `${u.toFixed(5)},${v.toFixed(5)}`;
    if (cache.has(key)) return cache.get(key);
    const origin = axis[0] === 'z' ? new THREE.Vector3(u, v, -dir.z * 5) : new THREE.Vector3(-dir.x * 5, v, u);
    ray.set(origin, dir);
    const hit = ray.intersectObjects(surfaceMeshes, false)[0];
    const point = hit ? hit.point.clone().addScaledVector(dir, -lift) : null;
    cache.set(key, point);
    return point;
  };
  const flat = new THREE.ShapeGeometry(new THREE.Shape(outline.map(([u, v]) => new THREE.Vector2(u, v))));
  const fp = flat.attributes.position, fi = flat.index.array;
  const positions = [];
  for (let t = 0; t < fi.length; t += 3) {
    const [A, B, C] = [fi[t], fi[t + 1], fi[t + 2]].map((k) => new THREE.Vector2(fp.getX(k), fp.getY(k)));
    // Even pieces about 3.5 cm long follow the body's curves.
    const n = Math.max(1, Math.ceil(Math.max(A.distanceTo(B), B.distanceTo(C), C.distanceTo(A)) / Math.max(grid, 0.035)));
    const at = (a, b) => {
      const p = A.clone().addScaledVector(B.clone().sub(A), a / n).addScaledVector(C.clone().sub(A), b / n);
      return project(p.x, p.y);
    };
    const tri = (p, q, r) => { if (p && q && r) positions.push(p.x, p.y, p.z, q.x, q.y, q.z, r.x, r.y, r.z); };
    for (let a = 0; a < n; a++) {
      for (let b = 0; a + b < n; b++) {
        tri(at(a, b), at(a + 1, b), at(a, b + 1));
        if (a + b < n - 1) tri(at(a + 1, b), at(a + 1, b + 1), at(a, b + 1));
      }
    }
  }
  const g = new THREE.BufferGeometry();
  g.setAttribute('position', new THREE.Float32BufferAttribute(positions, 3));
  const merged = mergeVertices(g, 1e-5);
  merged.computeVertexNormals();
  // Turn the decal outwards (against the projection direction).
  const nn = merged.attributes.normal;
  let dot = 0;
  for (let k = 0; k < nn.count; k++) dot += nn.getX(k) * dir.x + nn.getY(k) * dir.y + nn.getZ(k) * dir.z;
  if (dot > 0) {
    const idx = merged.index.array;
    for (let k = 0; k < idx.length; k += 3) [idx[k + 1], idx[k + 2]] = [idx[k + 2], idx[k + 1]];
    merged.computeVertexNormals();
  }
  if (process.env.CAMRY_DEBUG) console.error(name, cache.size, 'rays', Math.round(performance.now()));
  return add(new THREE.Mesh(merged, material), name);
}
const mirrorU = (points) => points.map(([u, v]) => [-u, v]).reverse();
const pair = (outline, axis, material, name, lift, grid) => {
  decal(outline, axis, material, name, lift, grid);
  decal(mirrorU(outline), axis, material, name, lift, grid);
};

// Front: slim swept headlights with an LED line, black upper grille bar,
// wide lower grille with horizontal bars, black corner intakes.
pair([[0.42, 0.655], [0.66, 0.66], [0.8, 0.69], [0.86, 0.73], [0.83, 0.75], [0.66, 0.73], [0.44, 0.705]], 'z+', M.lamp, 'HeadLights', 0.003, 0.012);
pair([[0.47, 0.693], [0.68, 0.712], [0.81, 0.738], [0.8, 0.746], [0.67, 0.724], [0.47, 0.703]], 'z+', M.led, 'DaytimeLights', 0.006, 0.008);
decal([[-0.42, 0.62], [0.42, 0.62], [0.4, 0.66], [-0.4, 0.66]], 'z+', M.gloss, 'UpperGrille', 0.003, 0.015);
decal([[-0.62, 0.32], [0.62, 0.32], [0.58, 0.5], [0.4, 0.545], [-0.4, 0.545], [-0.58, 0.5]], 'z+', M.grille, 'LowerGrille', 0.003, 0.015);
for (let i = 0; i < 5; i++) {
  const y = 0.35 + i * 0.038, s = 0.57 - i * 0.012;
  decal([[-s, y], [s, y], [s, y + 0.007], [-s, y + 0.007]], 'z+', M.gloss, 'GrilleBars', 0.006, 0.007);
}
pair([[0.64, 0.34], [0.72, 0.345], [0.73, 0.47], [0.66, 0.49]], 'z+', M.gloss, 'CornerIntakes', 0.003, 0.012);

// Rear: wide wraparound tail lights, plate recess, black lower valance, reflectors.
pair([[0.36, 0.84], [0.62, 0.83], [0.86, 0.83], [0.87, 0.9], [0.66, 0.935], [0.36, 0.915]], 'z-', M.tail, 'TailLights', 0.003, 0.012);
pair([[0.38, 0.865], [0.6, 0.86], [0.6, 0.875], [0.38, 0.88]], 'z-', M.tailDark, 'TailLightInner', 0.006, 0.006);
decal([[-0.7, 0.28], [0.7, 0.28], [0.66, 0.37], [-0.66, 0.37]], 'z-', M.trim, 'RearValance', 0.003, 0.015);
pair([[0.62, 0.4], [0.76, 0.4], [0.76, 0.42], [0.62, 0.42]], 'z-', M.tail, 'Reflectors', 0.005, 0.006);

// Sides: door seams, chrome window line, door handles, side indicators, black sills.
for (const side of ['x+', 'x-']) {
  for (const z of [ROOF_TO - 0.06, -0.08, PILLAR_C - 0.14]) {
    decal([[z - 0.004, 0.31], [z + 0.004, 0.31], [z + 0.004, top(z) - 0.03], [z - 0.004, top(z) - 0.03]], side, M.trim, 'DoorSeams', 0.0015, 0.004);
  }
  decal([[PILLAR_C - 0.05, top(-1.1) - 0.045], [ROOF_TO - 0.12, top(1.0) - 0.045], [ROOF_TO - 0.12, top(1.0) - 0.032], [PILLAR_C - 0.05, top(-1.1) - 0.032]], side, M.chrome, 'WindowLine', 0.002, 0.01);
  for (const z of [0.36, -0.68]) decal([[z - 0.08, 0.84], [z + 0.08, 0.84], [z + 0.08, 0.868], [z - 0.08, 0.868]], side, M.chrome, 'DoorHandles', 0.006, 0.01);
  decal([[1.86, 0.765], [2.0, 0.772], [2.0, 0.786], [1.86, 0.779]], side, M.amber, 'SideIndicators', 0.003, 0.008);
  decal([[REAR_AXLE + ARCH + 0.03, 0.21], [FRONT_AXLE - ARCH - 0.03, 0.21], [FRONT_AXLE - ARCH - 0.03, 0.29], [REAR_AXLE + ARCH + 0.03, 0.29]], side, M.trim, 'Sills', 0.002, 0.015);
}

// Door mirrors with body-coloured caps and black bases.
for (const s of [1, -1]) {
  const base = new THREE.Mesh(new THREE.BoxGeometry(0.08, 0.05, 0.13), M.trim);
  base.position.set(s * 0.8, 1.0, 0.97);
  add(base, 'MirrorBases');
  const capMesh = new THREE.Mesh(new THREE.SphereGeometry(0.1, 24, 14), M.paint);
  capMesh.scale.set(0.95, 0.62, 0.6);
  capMesh.position.set(s * 0.9, 1.035, 0.95);
  add(capMesh, 'Mirrors');
  const glass = new THREE.Mesh(new THREE.CircleGeometry(0.08, 24), M.chrome);
  glass.scale.set(1.05, 0.55, 1);
  glass.rotation.y = Math.PI;
  glass.position.set(s * 0.9, 1.035, 0.893);
  add(glass, 'MirrorGlass');
}

// Shark-fin aerial.
const fin = new THREE.Mesh(new THREE.ConeGeometry(0.03, 0.065, 14), M.gloss);
fin.scale.set(0.7, 1, 2.4);
fin.position.set(0, roof(-0.62) + 0.04, -0.62);
add(fin, 'Aerial');

// ---- wheels: 215/55R17 tyres on split five-spoke alloys -----------------------

function wheel() {
  const group = new THREE.Group();
  const tyre = [];
  for (let i = 0; i <= 20; i++) {
    const t = (i / 20) * Math.PI;
    tyre.push(new THREE.Vector2(0.22 + (TIRE_R - 0.22) * (i === 0 || i === 20 ? 0.0 : 1) - 0.028 * (1 - Math.sin(t)), -TIRE_W / 2 + (TIRE_W * i) / 20));
  }
  const tread = new THREE.LatheGeometry(tyre, 48);
  tread.rotateZ(-Math.PI / 2);
  group.add(new THREE.Mesh(tread, M.tire));
  const barrel = new THREE.Mesh(new THREE.CylinderGeometry(0.218, 0.218, TIRE_W - 0.02, 40, 1, true), M.rimDark);
  barrel.rotation.z = Math.PI / 2;
  group.add(barrel);
  const back = new THREE.Mesh(new THREE.CircleGeometry(0.218, 40), M.rimDark);
  back.rotation.y = Math.PI / 2;
  back.position.x = -0.02;
  group.add(back);
  const disc = new THREE.Mesh(new THREE.CylinderGeometry(0.165, 0.165, 0.03, 32), M.disc);
  disc.rotation.z = Math.PI / 2;
  disc.position.x = 0.0;
  group.add(disc);
  const lip = new THREE.Mesh(new THREE.RingGeometry(0.196, 0.22, 48), M.rim);
  lip.rotation.y = Math.PI / 2;
  lip.position.x = TIRE_W / 2 - 0.008;
  group.add(lip);
  for (let i = 0; i < 10; i++) {
    const angle = (Math.floor(i / 2) * 2 * Math.PI) / 5 + (i % 2 ? 0.12 : -0.12);
    const spoke = new THREE.Mesh(new THREE.BoxGeometry(0.03, 0.15, 0.028), M.rim);
    spoke.position.set(TIRE_W / 2 - 0.022, Math.cos(angle) * 0.128, Math.sin(angle) * 0.128);
    spoke.rotation.x = angle;
    group.add(spoke);
  }
  const hub = new THREE.Mesh(new THREE.CylinderGeometry(0.058, 0.064, 0.04, 28), M.rim);
  hub.rotation.z = Math.PI / 2;
  hub.position.x = TIRE_W / 2 - 0.025;
  group.add(hub);
  const centre = new THREE.Mesh(new THREE.CircleGeometry(0.032, 24), M.gloss);
  centre.rotation.y = Math.PI / 2;
  centre.position.x = TIRE_W / 2 - 0.004;
  group.add(centre);
  return group;
}
for (const z of [FRONT_AXLE, REAR_AXLE]) {
  for (const s of [1, -1]) {
    const w = wheel();
    w.name = 'Wheel';
    w.position.set(s * TRACK, AXLE_Y, z);
    if (s < 0) w.rotation.y = Math.PI;
    car.add(w);
  }
}

// ---- export -------------------------------------------------------------------

car.updateMatrixWorld(true);
let triangles = 0;
car.traverse((o) => { if (o.isMesh) triangles += (o.geometry.index ? o.geometry.index.count : o.geometry.attributes.position.count) / 3; });
const box = new THREE.Box3().setFromObject(car);
const size = box.getSize(new THREE.Vector3());
console.error(`triangles ${Math.round(triangles)}; L ${size.z.toFixed(3)} W ${size.x.toFixed(3)} H ${size.y.toFixed(3)}; ground ${box.min.y.toFixed(3)}`);

const scene = new THREE.Scene();
scene.add(car);
new GLTFExporter().parse(scene, (glb) => {
  writeFileSync(process.argv[2] || 'camry.glb', Buffer.from(glb));
}, (error) => { console.error(error); process.exit(1); }, { binary: true });
