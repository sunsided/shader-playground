// Cobblestones: rows of granite setts bedded in packed sand and dirt. Row heights, stone
// lengths and each row's bond phase vary, stones sit a few degrees askew, and a slow
// domain warp keeps the joints from running ruler-straight. Each sett is a rounded box
// whose height rises from below the joint fill through a quarter-round shoulder into a
// dome (1 - r^2), with its own height and tilt; bites are chipped out of the arrises.
// Tones come from a continuous palette of greys and warm sandstone; about 5 % are odd ones
// out (sunken, split, or a replacement stone of another colour). The one height field
// drives the normal (finite differences; its noise is evaluated once with its gradient and
// stepped to the taps), occlusion and grime grading into the joints,
// roughness (traffic-polished crowns, rough joints) and where water stands: with wetness
// the stones darken and turn glossy, and puddles fill the joints and low spots with flat
// water that mirrors the sky. Detail fades with the pixel footprint.
// params: x = stones across, y = rounding, z = moss, w = wetness.

// Integer PCG hash on the float's bits, and value noise and fbm on it.
fn pcg3d(v0: vec3<u32>) -> vec3<u32> {
    var v = v0 * 1664525u + 1013904223u;
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    v = v ^ (v >> vec3<u32>(16u));
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    return v;
}

fn hash3(p: vec3<f32>) -> vec3<f32> {
    return vec3<f32>(pcg3d(bitcast<vec3<u32>>(p))) / 4294967295.0;
}

fn noise3(p: vec3<f32>) -> f32 {
    let i = floor(p);
    let f = fract(p);
    let u = f * f * (3.0 - 2.0 * f);
    let a = mix(hash3(i).x, hash3(i + vec3<f32>(1.0, 0.0, 0.0)).x, u.x);
    let b = mix(hash3(i + vec3<f32>(0.0, 1.0, 0.0)).x, hash3(i + vec3<f32>(1.0, 1.0, 0.0)).x, u.x);
    // A whole-number z (a planar slice) leaves the upper corners unweighted: skip them.
    if f.z == 0.0 {
        return mix(a, b, u.y);
    }
    let c = mix(hash3(i + vec3<f32>(0.0, 0.0, 1.0)).x, hash3(i + vec3<f32>(1.0, 0.0, 1.0)).x, u.x);
    let d = mix(hash3(i + vec3<f32>(0.0, 1.0, 1.0)).x, hash3(i + vec3<f32>(1.0, 1.0, 1.0)).x, u.x);
    return mix(mix(a, b, u.y), mix(c, d, u.y), u.z);
}

// noise3 and its gradient (x = value, yzw = d/dp), from the same eight hashes.
fn noise3d(p: vec3<f32>) -> vec4<f32> {
    let i = floor(p);
    let f = fract(p);
    let u = f * f * (3.0 - 2.0 * f);
    let du = 6.0 * f * (1.0 - f);
    let a = hash3(i).x;
    let b = hash3(i + vec3<f32>(1.0, 0.0, 0.0)).x;
    let c = hash3(i + vec3<f32>(0.0, 1.0, 0.0)).x;
    let d = hash3(i + vec3<f32>(1.0, 1.0, 0.0)).x;
    if f.z == 0.0 {
        let k = a - b - c + d;
        let v0 = a + (b - a) * u.x + (c - a) * u.y + k * u.x * u.y;
        return vec4<f32>(v0, du.xy * vec2<f32>(b - a + k * u.y, c - a + k * u.x), 0.0);
    }
    let e = hash3(i + vec3<f32>(0.0, 0.0, 1.0)).x;
    let f1 = hash3(i + vec3<f32>(1.0, 0.0, 1.0)).x;
    let g = hash3(i + vec3<f32>(0.0, 1.0, 1.0)).x;
    let h = hash3(i + vec3<f32>(1.0, 1.0, 1.0)).x;
    let k1 = b - a;
    let k2 = c - a;
    let k3 = e - a;
    let k4 = a - b - c + d;
    let k5 = a - c - e + g;
    let k6 = a - b - e + f1;
    let k7 = -a + b + c - d + e - f1 - g + h;
    let v = a + k1 * u.x + k2 * u.y + k3 * u.z + k4 * u.x * u.y + k5 * u.y * u.z + k6 * u.z * u.x + k7 * u.x * u.y * u.z;
    let gr = du * vec3<f32>(
        k1 + k4 * u.y + k6 * u.z + k7 * u.y * u.z,
        k2 + k5 * u.z + k4 * u.x + k7 * u.z * u.x,
        k3 + k6 * u.x + k5 * u.y + k7 * u.x * u.y,
    );
    return vec4<f32>(v, gr);
}

fn fbm3(p0: vec3<f32>) -> f32 {
    var p = p0;
    var amp = 0.5;
    var sum = 0.0;
    for (var i = 0; i < 5; i++) {
        sum += amp * noise3(p);
        p = p * 2.03 + vec3<f32>(1.7, 9.2, 4.1);
        amp *= 0.5;
    }
    return sum;
}

// Tilts normal `n` by `slope` (height change per unit along u and v) using a tangent frame
// built from screen-space derivatives, so any mesh with uvs works without stored tangents.
// Call it from uniform control flow (before any discard or branch).
fn bump_normal(n: vec3<f32>, world: vec3<f32>, uv: vec2<f32>, slope: vec2<f32>) -> vec3<f32> {
    let dp1 = dpdx(world);
    let dp2 = dpdy(world);
    let duv1 = dpdx(uv);
    let duv2 = dpdy(uv);
    let dp2perp = cross(dp2, n);
    let dp1perp = cross(n, dp1);
    let t = dp2perp * duv1.x + dp1perp * duv2.x;
    let b = dp2perp * duv1.y + dp1perp * duv2.y;
    // The frame comes out scaled by dot(n, dp1 x dp2), which is negative on every surface
    // facing the camera (screen y points down): undo the sign, or bumps turn into dents.
    let flip = select(1.0, -1.0, dot(n, cross(dp1, dp2)) < 0.0);
    let inv = flip * inverseSqrt(max(max(dot(t, t), dot(b, b)), 1e-20));
    return normalize(n - (t * slope.x + b * slope.y) * inv);
}

// The normal facing the eye: both sides of a sheet are drawn.
fn facing(n: vec3<f32>, world: vec3<f32>) -> vec3<f32> {
    let n0 = normalize(n);
    return select(-n0, n0, dot(n0, scene.eye_time.xyz - world) > 0.0);
}

// Signed fbm (mean 0) on a plane whose octaves fade past half a cycle per pixel; the faded
// ones are not evaluated.
fn fbm_aa(p0: vec2<f32>, z: f32, fw: f32, octaves: i32) -> f32 {
    var p = p0;
    var f = 1.0;
    var amp = 0.5;
    var sum = 0.0;
    for (var i = 0; i < octaves; i++) {
        if f * fw >= 0.5 {
            break;
        }
        sum += amp * (noise3(vec3<f32>(p, z)) - 0.5) * (1.0 - smoothstep(0.25, 0.5, f * fw));
        p = mat2x2<f32>(1.6, 1.2, -1.2, 1.6) * p + vec2<f32>(3.1, 7.7);
        f *= 2.0;
        amp *= 0.5;
    }
    return sum;
}

// fbm_aa and its gradient (x = value, yz = d/dp0).
fn fbm_aa_d(p0: vec2<f32>, z: f32, fw: f32, octaves: i32) -> vec3<f32> {
    let rot = mat2x2<f32>(1.6, 1.2, -1.2, 1.6);
    var p = p0;
    var m = mat2x2<f32>(1.0, 0.0, 0.0, 1.0);
    var f = 1.0;
    var amp = 0.5;
    var sum = vec3<f32>(0.0);
    for (var i = 0; i < octaves; i++) {
        if f * fw >= 0.5 {
            break;
        }
        let n = noise3d(vec3<f32>(p, z));
        sum += amp * (1.0 - smoothstep(0.25, 0.5, f * fw)) * vec3<f32>(n.x - 0.5, transpose(m) * n.yz);
        p = rot * p + vec2<f32>(3.1, 7.7);
        m = rot * m;
        f *= 2.0;
        amp *= 0.5;
    }
    return sum;
}

// A layer taken with its gradient (x = value, yz = gradient), a step `dq` away (first order).
fn at(l: vec3<f32>, dq: vec2<f32>) -> f32 {
    return l.x + dot(l.yz, dq);
}

// Splits a line into pieces of about unit length with jittered borders: x = piece index,
// y = start, z = end (in the line's units).
fn split(x: f32, salt: f32, jitter: f32) -> vec3<f32> {
    var k = floor(x);
    let b0 = k + (hash3(vec3<f32>(k, salt, 3.0)).x - 0.5) * jitter;
    let b1 = k + 1.0 + (hash3(vec3<f32>(k + 1.0, salt, 3.0)).x - 0.5) * jitter;
    k = k - select(0.0, 1.0, x < b0) + select(0.0, 1.0, x >= b1);
    let s = k + (hash3(vec3<f32>(k, salt, 3.0)).x - 0.5) * jitter;
    let e = k + 1.0 + (hash3(vec3<f32>(k + 1.0, salt, 3.0)).x - 0.5) * jitter;
    return vec3<f32>(k, s, e);
}

struct Sett {
    // Surface height in stone units (stones about 1 tall row).
    h: f32,
    // Signed distance to the stone outline (negative inside).
    d: f32,
    // How far up the dome: 0 at the edge, 1 on the crown.
    crown: f32,
    // Stone height above the joint fill (negative where the fill buries it).
    above: f32,
    id: vec2<f32>,
    // Height one step `e` along u and along v, for the slope.
    hx: f32,
    hy: f32,
};

// One sett: its centre, half size, turn and hashes.
struct Cell {
    centre: vec2<f32>,
    half: vec2<f32>,
    turn: mat2x2<f32>,
    s: vec3<f32>,
    o: vec3<f32>,
};

// The noise layers of the pavement around one point, each with its gradient in (warped) q.
struct PaveNoise {
    lump: vec3<f32>,
    ragged: vec3<f32>,
    crack: vec3<f32>,
    wear: vec3<f32>,
    chip_a: vec3<f32>,
    chip_b: vec3<f32>,
    pit_a: vec3<f32>,
    pit_b: vec3<f32>,
    fill_a: vec3<f32>,
    fill_b: vec3<f32>,
};

// Sett `c` at q + dq, with the noise layers taken at q and stepped to first order:
// x = height, y = outline distance, z = crown, w = stone height above the fill.
fn sett_h(q: vec2<f32>, dq: vec2<f32>, c: Cell, rounding: f32, fw: f32, nz: PaveNoise) -> vec4<f32> {
    let s = c.s;
    let o = c.o;
    let local = c.turn * (q + dq - c.centre);

    // The outline: rounded box, shrunk by the joint, with a lumpy edge.
    let joint = 0.07 + 0.04 * s.x;
    let inner = max(c.half - joint, vec2<f32>(0.05));
    let rad = mix(0.05, 0.4, rounding) * min(c.half.x, c.half.y);
    // A box whose two slabs meet in a smooth max: corners round off outside and the dome
    // inside has no diagonal creases, and outline and dome share the same field.
    let qb = abs(local) - inner;
    let hk = clamp(0.5 + 0.5 * (qb.x - qb.y) / rad, 0.0, 1.0);
    let d_box = mix(qb.y, qb.x, hk) + rad * hk * (1.0 - hk);
    let d_noise = 0.08 * (at(nz.lump, dq) - 0.5) + 0.02 * at(nz.ragged, dq);
    let d = d_box + d_noise;

    // Height: a quarter-round shoulder rising out of the bedding sand into a dome (1 - r^2
    // from the centre), with the stone's own height and tilt. The foot starts below the
    // fill, so the fill buries it and no step (no outline) is left at the joint.
    let inside = max(-d, 0.0);
    let dome_w = mix(0.08, 0.3, rounding);
    let x = clamp(inside / dome_w, 0.0, 1.0);
    let shoulder = sqrt(1.0 - (1.0 - x) * (1.0 - x));
    let rn = local / inner;
    let dome = max(1.0 - 0.5 * dot(rn, rn), 0.0);
    let top = 0.1 + 0.08 * s.z;
    let base = -0.06;
    var stone_h = base + (top - base) * shoulder * mix(1.0, dome, 0.25 + 0.6 * rounding);
    stone_h += dot(local, (s.yz - 0.5) * 0.1) * x;
    // Outliers: a few setts sank, a few split across.
    stone_h -= 0.07 * step(o.x, 0.05) * x;
    let crack_dir = vec2<f32>(cos(o.y * 6.28), sin(o.y * 6.28));
    let crack_d = abs(dot(local, crack_dir) + (o.z - 0.5) * 0.3 + 0.03 * (at(nz.crack, dq) - 0.5));
    let cracked = step(0.05, o.x) * step(o.x, 0.1);
    stone_h -= 0.05 * cracked * (1.0 - smoothstep(0.0, 0.035 + fw * 0.5, crack_d));
    let crown = x * smoothstep(0.3, 0.9, dome);
    // Worn face: crowns smooth, edges pitted.
    stone_h += (0.005 + 0.012 * (1.0 - crown)) * at(nz.wear, dq);
    // Chipped arrises: bites taken out of the shoulder, never the crown.
    let chip = smoothstep(0.55, 0.72, at(nz.chip_a, dq) * 0.7 + at(nz.chip_b, dq) * 0.3);
    stone_h -= 0.05 * chip * (1.0 - smoothstep(0.0, 0.18, inside));
    // Small spalls and pits, kept off the polished crown.
    let pit = at(nz.pit_a, dq) * 0.6 + at(nz.pit_b, dq) * 0.4;
    stone_h -= 0.006 * smoothstep(0.66, 0.8, pit) * (1.0 - 0.7 * crown) * (1.0 - smoothstep(0.25, 0.5, fw * 19.0));

    // The joint: packed sand and dirt below the stones, with a little grit.
    let joint_h = -0.03 + 0.03 * at(nz.fill_a, dq) + 0.01 * at(nz.fill_b, dq);
    // Stones stand on the joint fill; d > 0 is outside the outline.
    let k = 0.03;
    let hs = select(joint_h - 1.0, stone_h, d < 0.0);
    let hmax = max(hs, joint_h);
    let hmin = min(hs, joint_h);
    let h = hmax + k * 0.25 * pow(max(k - (hmax - hmin), 0.0) / k, 2.0);
    return vec4<f32>(h, d, crown, hs - joint_h);
}

// The pavement at `q` (stone units): which sett, its outline and the surface height, plus
// the height `e` further along u and along v. The noise is evaluated once with its gradient
// and stepped to the taps; only the sett shape is evaluated at each tap.
fn pavement(q0: vec2<f32>, rounding: f32, fw: f32, e: f32) -> Sett {
    // A slow warp so joints wander a little.
    let wa = noise3d(vec3<f32>(q0 * 0.35, 1.0));
    let wb = noise3d(vec3<f32>(q0 * 0.35, 9.0));
    let q = q0 + (vec2<f32>(wa.x, wb.x) - 0.5) * 0.35;
    // How the warp maps a step in q0 into q.
    let wk = 0.35 * 0.35;
    let jac = mat2x2<f32>(1.0 + wk * wa.y, wk * wb.y, wk * wa.z, 1.0 + wk * wb.z);

    // Rows of varied height; each row breaks bond at its own phase and lays stones of its
    // own length, each stone varied again.
    let row = split(q.y, 11.0, 0.4);
    let rs = hash3(vec3<f32>(row.x, 5.0, 2.0));
    let len = 1.0 + 0.6 * rs.x;
    let col = split(q.x / len + rs.y * 7.0, row.x + 31.0, 0.6);
    let id = vec2<f32>(col.x, row.x);
    var c: Cell;
    c.s = hash3(vec3<f32>(id, 13.0));
    c.o = hash3(vec3<f32>(id, 29.0));
    c.centre = vec2<f32>((col.y + col.z) * 0.5 * len - rs.y * 7.0 * len, (row.y + row.z) * 0.5);
    c.half = vec2<f32>((col.z - col.y) * 0.5 * len, (row.z - row.y) * 0.5);
    // Each sett is laid a few degrees off square.
    let ang = (c.s.x - 0.5) * 0.16;
    c.turn = mat2x2<f32>(cos(ang), sin(ang), -sin(ang), cos(ang));
    let s = c.s;

    var nz: PaveNoise;
    nz.lump = noise3d(vec3<f32>(q * 2.1, s.y * 40.0)).xyz * vec3<f32>(1.0, 2.1, 2.1);
    nz.ragged = fbm_aa_d(q * 9.0, s.z * 40.0, fw * 9.0, 2) * vec3<f32>(1.0, 9.0, 9.0);
    if c.o.x >= 0.05 && c.o.x <= 0.1 {
        nz.crack = noise3d(vec3<f32>(q * 6.0, 7.0)).xyz * vec3<f32>(1.0, 6.0, 6.0);
    }
    nz.wear = fbm_aa_d(q * 12.0, s.x * 30.0, fw * 12.0, 4) * vec3<f32>(1.0, 12.0, 12.0);
    // Chips only bite into the shoulder band (inside < 0.18), never deeper in.
    let qb = abs(c.turn * (q - c.centre)) - max(c.half - (0.07 + 0.04 * s.x), vec2<f32>(0.05));
    let rad = mix(0.05, 0.4, rounding) * min(c.half.x, c.half.y);
    if -max(qb.x, qb.y) < 0.3 + 0.25 * rad {
        nz.chip_a = noise3d(vec3<f32>(q * 5.0, s.y * 17.0)).xyz * vec3<f32>(1.0, 5.0, 5.0);
        nz.chip_b = noise3d(vec3<f32>(q * 13.0, s.z * 17.0)).xyz * vec3<f32>(1.0, 13.0, 13.0);
    }
    if fw * 19.0 < 0.5 {
        let pr = mat2x2<f32>(0.8, 0.6, -0.6, 0.8);
        let pa = noise3d(vec3<f32>(pr * q * 16.0, s.y * 20.0));
        nz.pit_a = vec3<f32>(pa.x, transpose(pr) * pa.yz * 16.0);
        nz.pit_b = noise3d(vec3<f32>(q * 29.0, s.z * 20.0)).xyz * vec3<f32>(1.0, 29.0, 29.0);
    }
    nz.fill_a = fbm_aa_d(q * 5.0, 3.0, fw * 5.0, 3) * vec3<f32>(1.0, 5.0, 5.0);
    nz.fill_b = fbm_aa_d(q * 24.0, 4.0, fw * 24.0, 2) * vec3<f32>(1.0, 24.0, 24.0);

    let m = sett_h(q, vec2<f32>(0.0), c, rounding, fw, nz);
    let hx = sett_h(q, jac * vec2<f32>(e, 0.0), c, rounding, fw, nz).x;
    let hy = sett_h(q, jac * vec2<f32>(0.0, e), c, rounding, fw, nz).x;
    return Sett(m.x, m.y, m.z, m.w, id, hx, hy);
}

// A bright sky with the sun, for reflections in wet stone and puddles.
fn sky(r: vec3<f32>) -> vec3<f32> {
    let up = clamp(r.y, -1.0, 1.0);
    var col = mix(vec3<f32>(0.32, 0.34, 0.37), vec3<f32>(0.12, 0.18, 0.3), smoothstep(0.0, 0.8, up));
    col = mix(col, vec3<f32>(0.08, 0.075, 0.07), smoothstep(0.0, -0.25, up));
    // Soft cloud banks.
    col += vec3<f32>(0.15) * smoothstep(0.45, 0.75, noise3(vec3<f32>(r.xz / max(r.y + 0.3, 0.1) * 2.0, 0.0))) * smoothstep(0.0, 0.2, up);
    let sun = max(dot(r, scene.dir_direction.xyz), 0.0);
    return col + scene.dir_color.rgb * (pow(sun, 400.0) * 6.0 + pow(sun, 12.0) * 0.12);
}

// GGX highlight of the sun (with Schlick Fresnel for F0 = 0.04) times N.L.
fn sun_spec(n: vec3<f32>, v: vec3<f32>, a: f32, f0: f32) -> f32 {
    let l = scene.dir_direction.xyz;
    let h = normalize(v + l);
    let nl = max(dot(n, l), 0.0);
    let nh = max(dot(n, h), 0.0);
    let lh = max(dot(l, h), 0.0);
    let a2 = a * a;
    let dd = nh * nh * (a2 - 1.0) + 1.0;
    let d = a2 / (3.14159 * dd * dd);
    let f = f0 + (1.0 - f0) * pow(1.0 - lh, 5.0);
    return d * f * nl / (4.0 * max(lh * lh, 0.1) * (1.0 + a));
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let across = in.params.x;
    let rounding = in.params.y;
    let moss_amt = in.params.z;
    let wetness = in.params.w;

    let q = in.uv * across;
    let fw = max(length(fwidth(q)), 1e-4);
    let n_geo = facing(in.normal, in.world);
    let view = normalize(scene.eye_time.xyz - in.world);

    // Height and its slope by finite differences, the step widening with distance.
    let e = clamp(fw * 0.6, 0.004, 0.05);
    let c = pavement(q, rounding, fw, e);
    let slope = vec2<f32>(c.hx - c.h, c.hy - c.h) / e;
    let n_stone = bump_normal(n_geo, in.world, in.uv, slope);
    let s = hash3(vec3<f32>(c.id, 13.0));
    let o = hash3(vec3<f32>(c.id, 29.0));
    let stone = smoothstep(0.0, 0.006 + 0.02 * fw, c.above);

    // Per-stone tone from a continuous palette: grey granite to blue-grey basalt-ish, some
    // warm sandstone; a few replacement stones of another quarry (pink granite, pale
    // limestone, near-black basalt) stand out.
    var tone = mix(vec3<f32>(0.21, 0.205, 0.195), vec3<f32>(0.13, 0.135, 0.145), s.y);
    tone = mix(tone, vec3<f32>(0.26, 0.21, 0.155), smoothstep(0.65, 1.0, o.z) * 0.8);
    tone *= 0.8 + 0.4 * s.z;
    tone = select(tone, vec3<f32>(0.3, 0.19, 0.15), o.y > 0.97);
    tone = select(tone, vec3<f32>(0.4, 0.38, 0.34), o.y < 0.03);
    tone = select(tone, vec3<f32>(0.065, 0.065, 0.07), o.x > 0.97);
    // Low-frequency mottling inside the stone and fine granite speckle, faded with distance.
    tone *= 1.0 + 0.25 * fbm_aa(q * 3.0, s.x * 17.0, fw * 3.0, 3);
    let speck_fade = 1.0 - smoothstep(0.25, 0.5, fw * 30.0);
    if speck_fade > 0.0 {
        let qr = mat2x2<f32>(0.8, 0.6, -0.6, 0.8) * q;
        let speck = noise3(vec3<f32>(qr * 30.0, s.x * 9.0)) * 0.6 + noise3(vec3<f32>(q * 47.0, s.x * 9.0 + 3.0)) * 0.4;
        tone = mix(tone, tone * 1.5, smoothstep(0.7, 0.8, speck) * speck_fade * 0.4);
        tone = mix(tone, tone * 0.45, smoothstep(0.3, 0.2, speck) * speck_fade * 0.4);
    }
    // Crowns polished lighter by traffic; grime grades down the shoulder into the joint.
    tone *= 1.0 + 0.12 * c.crown;
    tone *= mix(0.6, 1.0, smoothstep(0.0, 0.08, c.above));

    // Joint fill: sand and dirt with lighter grit.
    var albedo = tone;
    if stone < 1.0 {
        let fill_n = fbm3(vec3<f32>(q * 1.7, 6.0));
        var fill = mix(vec3<f32>(0.2, 0.15, 0.1), vec3<f32>(0.33, 0.27, 0.19), smoothstep(0.35, 0.65, fill_n));
        fill *= 1.0 + 0.5 * fbm_aa(q * 26.0, 4.0, fw * 26.0, 2);
        albedo = mix(fill, tone, stone);
    }

    // Occlusion from the height: the fill sits in the shade of the stone shoulders beside it,
    // deepest right at their foot.
    let ao = mix(0.5, 1.0, smoothstep(-0.04, 0.06, c.h)) * mix(0.75, 1.0, smoothstep(0.0, 0.2, c.d));

    // Moss creeps out of the joints over the stone feet, patchy across the pavement.
    let moss_patch = fbm3(vec3<f32>(q * 0.6, 21.0));
    let moss_reach = 0.06 + 0.12 * moss_amt;
    let moss_mask = smoothstep(0.62 - 0.4 * moss_amt, 0.75 - 0.4 * moss_amt, moss_patch)
        * smoothstep(0.0, 0.15, moss_amt);
    var moss = 0.0;
    // The tuft shifts the reach by at most 0.06: skip it where moss cannot grow.
    if moss_mask > 0.0 && moss_reach + c.d + 0.06 > 0.0 {
        let moss_tuft = fbm_aa(q * 30.0, 8.0, fw * 30.0, 2);
        moss = smoothstep(0.0, 0.08, moss_reach + c.d + moss_tuft * 0.15) * moss_mask;
        let moss_col = vec3<f32>(0.05, 0.085, 0.025) * (1.0 + 1.5 * moss_tuft) * (0.8 + 0.4 * moss_patch);
        albedo = mix(albedo, moss_col, moss);
    }

    // Wetness: everything darkens and saturates; water stands where the surface is low.
    let damp = clamp(wetness * (1.2 - 0.4 * c.crown) + (1.0 - stone) * wetness * 0.5, 0.0, 1.0);
    albedo = mix(albedo, pow(albedo, vec3<f32>(1.4)) * 0.6, damp);
    var puddle = 0.0;
    // The level rises at most 0.025 above its mean: higher ground never floods.
    if wetness >= 0.05 && c.h < mix(-0.06, 0.09, wetness) + 0.025 {
        let level = mix(-0.06, 0.09, wetness) + 0.05 * (fbm3(vec3<f32>(q * 0.25, 41.0)) - 0.5);
        puddle = smoothstep(0.0, 0.01 + fw * 0.05, level - c.h);
    }

    // Roughness: crowns polished, edges and fill rough, moss velvet, water glassy.
    var r = mix(0.9, 0.42, smoothstep(0.02, 0.13, c.h) * stone) + 0.1 * (s.x - 0.5);
    r += 0.12 * fbm_aa(q * 4.0, 12.0, fw * 4.0, 2);
    r = mix(r, 0.95, 1.0 - stone);
    r = mix(r, 1.0, moss);
    r = mix(r, mix(r * 0.45, 0.12, wetness), damp);
    r = mix(r, 0.03, puddle);
    let kappa = length(fwidth(n_stone));
    let a = sqrt(r * r * r * r + min(2.0 * kappa * kappa, 0.18));

    // Puddles lie flat; ripples are left out on purpose: standing water.
    let n = normalize(mix(n_stone, n_geo, puddle));
    var col = albedo * scene_light(in.world, n) * ao * (1.0 - 0.6 * puddle);
    let nv = max(dot(n, view), 0.0);
    let f0 = mix(0.04, 0.02, puddle);
    let fres = f0 + (1.0 - f0) * pow(1.0 - nv, 5.0);
    // Rough surfaces see a blurred, dimmer sky; only glossy ones mirror it.
    let gloss = (1.0 - r) * (1.0 - r) * (1.0 - r);
    col += sky(reflect(-view, n)) * fres * gloss * ao;
    col += scene.dir_color.rgb * sun_spec(n, view, a, f0) * ao * (1.0 - moss);
    return vec4<f32>(scene_fog(in.world, col), 1.0);
}
