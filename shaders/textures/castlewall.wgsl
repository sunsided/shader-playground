// Castle wall: coursed ashlar of big weathered blocks. Courses vary in height and blocks in
// length (irregularity also shifts and skews them); each block is a rounded box whose
// arrises are worn round and chipped (spalls step down from a sharp inner rim), with a
// pillowed face, faint diagonal tooling from the mason's chisel and pits where the stone
// has eroded. Every block takes its tone from a continuous grey-to-buff palette, a few dark
// or pale outliers, mottled at two scales. The lime mortar sits deep in eroded joints. One
// height field drives the normal (finite differences; its noise is evaluated once with its
// gradient and stepped to the taps), joint occlusion and grime: some
// blocks carry faint rain runs fading down from the joint above, block tops darken under
// the course above, damp rises from the wall foot with dark algae, and moss and lichen
// take hold in the joints and on the ledges. Detail fades with the pixel footprint.
// params: x = rows, y = irregularity, z = weathering, w = moss.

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

// Rounded box distance (negative inside).
fn sd_round_box(p: vec2<f32>, half: vec2<f32>, r: f32) -> f32 {
    let q = abs(p) - half + r;
    return length(max(q, vec2<f32>(0.0))) + min(max(q.x, q.y), 0.0) - r;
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

struct Block {
    // Surface height in course units.
    h: f32,
    // Signed distance to the block outline (negative inside).
    d: f32,
    // Position inside the block: x along, y down from its top edge (course units).
    local: vec2<f32>,
    half: vec2<f32>,
    id: vec2<f32>,
    // Height one step `e` along u and along v, for the slope.
    hx: f32,
    hy: f32,
};

// The noise layers of the wall around one point, each with its gradient in (warped) q.
struct WallNoise {
    ragged: vec3<f32>,
    chip_a: vec3<f32>,
    chip_b: vec3<f32>,
    dents: vec3<f32>,
    grain: vec3<f32>,
    tool: vec3<f32>,
    pit_a: vec3<f32>,
    pit_b: vec3<f32>,
    mortar: vec3<f32>,
};

// Height and outline distance of block `s` (centre, half size, turn) at q + dq, with the
// noise layers taken at q and stepped to first order.
fn block_h(q: vec2<f32>, dq: vec2<f32>, centre: vec2<f32>, half: vec2<f32>, turn: mat2x2<f32>, s: vec3<f32>, weather: f32, fw: f32, nz: WallNoise) -> vec2<f32> {
    let local = turn * (q + dq - centre);

    // Outline: mortar joint, worn round arrises, ragged edge and chipped bites.
    let joint = 0.045 + 0.02 * s.y;
    let rad = mix(0.02, 0.12, weather) * (0.6 + 0.8 * s.z);
    var d = sd_round_box(local, half - joint, rad);
    d += (0.008 + 0.02 * weather) * at(nz.ragged, dq);

    // Face: a soft shoulder into a pillowed face, with its own slight tilt.
    let inside = max(-d, 0.0);
    let shoulder = mix(0.05, 0.16, weather);
    let x = clamp(inside / shoulder, 0.0, 1.0);
    var face = 0.1 * sqrt(1.0 - (1.0 - x) * (1.0 - x));
    face -= 0.015 * dot(local / half, local / half);
    face += dot(local, (s.xz - 0.5) * 0.02);
    // Chipped arrises: spalls broken off the edge band, a sharp inner rim stepping down
    // to a rough, flatter scar. Off the face proper, so no pocks line up along the edges.
    let chip_n = at(nz.chip_a, dq) * 0.75 + at(nz.chip_b, dq) * 0.25;
    let chip_reach = (0.1 + 0.15 * weather) * smoothstep(0.55, 0.7, chip_n);
    let chip = (1.0 - smoothstep(chip_reach * 0.7, chip_reach, inside)) * step(0.01, chip_reach);
    face -= (0.02 + 0.04 * weather) * chip * (1.0 - x * 0.5);
    // Broad dents and the stone's grain.
    face += 0.07 * at(nz.dents, dq);
    face += (0.008 + 0.02 * weather) * at(nz.grain, dq);
    // Mason's tooling: fine diagonal batter lines, worn away by weathering.
    let tdir = normalize(vec2<f32>(1.0, select(-1.0, 1.0, s.y > 0.5) * (0.6 + 0.8 * s.z)));
    let tf = 26.0;
    let tool = pow(abs(sin(dot(local, tdir) * tf + 3.0 * at(nz.tool, dq))), 3.0);
    face -= 0.004 * tool * (1.0 - weather * 0.8) * (1.0 - smoothstep(0.15, 0.4, fw * tf * 0.32));
    // Erosion pits and scaling where the stone is soft.
    let pit = at(nz.pit_a, dq) * 0.65 + at(nz.pit_b, dq) * 0.35;
    face -= 0.015 * weather * smoothstep(0.55, 0.85, pit) * (1.0 - smoothstep(0.25, 0.5, fw * 15.0));

    // Mortar: recessed and eroded deeper with weathering.
    let mortar = -0.06 - 0.05 * weather + 0.03 * at(nz.mortar, dq);
    let hs = select(mortar - 1.0, face, d < 0.0);
    let hmax = max(hs, mortar);
    let k = 0.015;
    let h = hmax + k * 0.25 * pow(max(k - abs(hs - mortar), 0.0) / k, 2.0);
    return vec2<f32>(h, d);
}

// The wall at `q` (course units, v down): which block, its outline and the height, plus the
// height `e` further along u and along v. The noise is evaluated once with its gradient and
// stepped to the taps; only the block shape is evaluated at each tap.
fn wall(q0: vec2<f32>, irr: f32, weather: f32, fw: f32, e: f32) -> Block {
    let wa = noise3d(vec3<f32>(q0 * 0.3, 1.0));
    let wb = noise3d(vec3<f32>(q0 * 0.3, 9.0));
    let q = q0 + (vec2<f32>(wa.x, wb.x) - 0.5) * 0.25 * irr;
    // How the warp maps a step in q0 into q.
    let wk = 0.25 * irr * 0.3;
    let jac = mat2x2<f32>(1.0 + wk * wa.y, wk * wb.y, wk * wa.z, 1.0 + wk * wb.z);

    // Courses of varied height, blocks of varied length along each.
    let row = split(q.y, 7.0, 0.55 * irr);
    let rs = hash3(vec3<f32>(row.x, 5.0, 2.0));
    let len = mix(1.9, mix(1.3, 2.8, rs.x), irr);
    let off = rs.y * 9.0;
    let col = split(q.x / len + off, row.x + 23.0, 0.15 + 0.6 * irr);
    let id = vec2<f32>(col.x, row.x);
    let s = hash3(vec3<f32>(id, 13.0));
    let centre = vec2<f32>(((col.y + col.z) * 0.5 - off) * len, (row.y + row.z) * 0.5);
    let half = vec2<f32>((col.z - col.y) * 0.5 * len, (row.z - row.y) * 0.5);
    // Irregular blocks sit a little askew.
    let ang = (s.x - 0.5) * 0.06 * irr;
    let turn = mat2x2<f32>(cos(ang), sin(ang), -sin(ang), cos(ang));
    let local = turn * (q - centre);

    var nz: WallNoise;
    nz.ragged = fbm_aa_d(q * 2.5, s.x * 50.0, fw * 2.5, 3) * vec3<f32>(1.0, 2.5, 2.5);
    // Chips only bite into the edge band; deeper inside they are never reached.
    let edge_dist = -sd_round_box(local, half, 0.0);
    if edge_dist < 0.45 {
        nz.chip_a = noise3d(vec3<f32>(q * 2.2, s.y * 50.0)).xyz * vec3<f32>(1.0, 2.2, 2.2);
        nz.chip_b = noise3d(vec3<f32>(q * 9.0, s.y * 50.0)).xyz * vec3<f32>(1.0, 9.0, 9.0);
    }
    nz.dents = fbm_aa_d(q * 1.1, s.z * 70.0, fw * 1.1, 4) * vec3<f32>(1.0, 1.1, 1.1);
    nz.grain = fbm_aa_d(q * 9.0, s.x * 30.0, fw * 9.0, 3) * vec3<f32>(1.0, 9.0, 9.0);
    if fw * 26.0 * 0.32 < 0.4 {
        nz.tool = noise3d(vec3<f32>(q * 4.0, 2.0)).xyz * vec3<f32>(1.0, 4.0, 4.0);
    }
    if fw * 15.0 < 0.5 && weather > 0.0 {
        nz.pit_a = noise3d(vec3<f32>(q * 7.0, s.x * 13.0)).xyz * vec3<f32>(1.0, 7.0, 7.0);
        nz.pit_b = noise3d(vec3<f32>(q * 15.0, 5.0)).xyz * vec3<f32>(1.0, 15.0, 15.0);
    }
    nz.mortar = fbm_aa_d(q * 6.0, 3.0, fw * 6.0, 3) * vec3<f32>(1.0, 6.0, 6.0);

    let c = block_h(q, vec2<f32>(0.0), centre, half, turn, s, weather, fw, nz);
    let hx = block_h(q, jac * vec2<f32>(e, 0.0), centre, half, turn, s, weather, fw, nz).x;
    let hy = block_h(q, jac * vec2<f32>(0.0, e), centre, half, turn, s, weather, fw, nz).x;
    return Block(c.x, c.y, local + vec2<f32>(0.0, half.y), half, id, hx, hy);
}

// An overcast sky with the sun, for the faint sheen on damp stone.
fn sky(r: vec3<f32>) -> vec3<f32> {
    let up = clamp(r.y, -1.0, 1.0);
    var col = mix(vec3<f32>(0.32, 0.34, 0.37), vec3<f32>(0.12, 0.18, 0.3), smoothstep(0.0, 0.8, up));
    col = mix(col, vec3<f32>(0.08, 0.075, 0.07), smoothstep(0.0, -0.25, up));
    let sun = max(dot(r, scene.dir_direction.xyz), 0.0);
    return col + scene.dir_color.rgb * pow(sun, 12.0) * 0.12;
}

// GGX highlight of the sun (with Schlick Fresnel for F0 = 0.04) times N.L.
fn sun_spec(n: vec3<f32>, v: vec3<f32>, a: f32) -> f32 {
    let l = scene.dir_direction.xyz;
    let h = normalize(v + l);
    let nl = max(dot(n, l), 0.0);
    let nh = max(dot(n, h), 0.0);
    let lh = max(dot(l, h), 0.0);
    let a2 = a * a;
    let dd = nh * nh * (a2 - 1.0) + 1.0;
    let d = a2 / (3.14159 * dd * dd);
    let f = 0.04 + 0.96 * pow(1.0 - lh, 5.0);
    return d * f * nl / (4.0 * max(lh * lh, 0.1) * (1.0 + a));
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let rows = in.params.x;
    let irr = in.params.y;
    let weather = in.params.z;
    let moss_amt = in.params.w;

    let q = in.uv * rows;
    let fw = max(length(fwidth(q)), 1e-4);
    let n_geo = facing(in.normal, in.world);
    let view = normalize(scene.eye_time.xyz - in.world);

    let e = clamp(fw * 0.6, 0.003, 0.05);
    let b = wall(q, irr, weather, fw, e);
    let slope = vec2<f32>(b.hx - b.h, b.hy - b.h) / e;
    let n = bump_normal(n_geo, in.world, in.uv, slope);
    let kappa = length(fwidth(n));
    let s = hash3(vec3<f32>(b.id, 13.0));
    let stone = 1.0 - smoothstep(-fw, fw, b.d);

    // Per-block tone from a continuous palette (hash -> gradient): grey limestone through
    // buff to a muted warm sandstone, value varied; a few outliers of dark gritstone or a
    // pale replacement block.
    let o = hash3(vec3<f32>(b.id, 31.0));
    let warm = s.y * s.y;
    var tone = mix(vec3<f32>(0.2, 0.198, 0.188), vec3<f32>(0.24, 0.205, 0.165), warm);
    tone *= mix(vec3<f32>(0.97, 0.99, 1.03), vec3<f32>(1.03, 1.0, 0.97), o.z);
    tone *= 0.8 + 0.4 * s.z;
    tone = select(tone, vec3<f32>(0.13, 0.128, 0.122), o.x > 0.94);
    tone = select(tone, vec3<f32>(0.32, 0.31, 0.29), o.x < 0.04);
    // Mottling at three scales: broad stains, mid-scale clouding, fine grain below.
    tone *= 1.0 + 0.3 * fbm_aa(q * 1.3, s.x * 21.0, fw * 1.3, 3);
    tone *= 1.0 + 0.2 * fbm_aa(q * 5.0, s.z * 9.0, fw * 5.0, 3);
    // Weathering darkens the top of each block under the course above.
    tone *= 1.0 - 0.15 * weather * exp(-b.local.y * 5.0);
    // Darker grime settles in the hollows of the face.
    tone *= 1.0 - 0.35 * smoothstep(0.0, -0.06, b.h - 0.08);
    let grain_fade = 1.0 - smoothstep(0.25, 0.5, fw * 40.0);
    if grain_fade > 0.0 {
        tone *= 1.0 + 0.12 * (noise3(vec3<f32>(q * 40.0, s.x)) - 0.5) * grain_fade;
    }
    // Worn arrises catch the light; pits hold dirt.
    let arris = 1.0 - smoothstep(0.0, 0.08, -b.d);
    tone *= 1.0 + 0.03 * arris * stone;

    var mortar = vec3<f32>(0.34, 0.31, 0.26) * (0.7 + 0.6 * fbm3(vec3<f32>(q * 3.0, 8.0)));
    mortar *= 1.0 + 0.3 * fbm_aa(q * 20.0, 6.0, fw * 20.0, 2);
    var albedo = mix(mortar, tone, stone);

    // Occlusion: deep joints, cavities in the face.
    let depth = clamp(-b.h * 6.0, 0.0, 1.0);
    let ao = mix(1.0, 0.55, depth) * mix(0.75, 1.0, smoothstep(0.0, 0.12, -b.d + 0.04));
    albedo *= mix(1.0, 0.75, clamp(-b.h * 25.0, 0.0, 1.0) * stone);

    // Rain streaks: on some blocks only, water runs off the joint above and down the face,
    // in a few narrow runs that start at the top edge and fade downward. Low contrast.
    let wet_block = step(0.55, o.y);
    if wet_block * weather * stone > 0.0 {
        let run = smoothstep(0.55, 0.8, noise3(vec3<f32>(q.x * 9.0, b.id.y * 3.1, o.y * 20.0)) + 0.1 * noise3(vec3<f32>(q * 3.0, 5.0)));
        let fade = exp(-b.local.y / (0.25 + 0.6 * o.z));
        let streak = run * fade * wet_block * weather * stone;
        albedo *= 1.0 - 0.1 * streak;
    }
    // Rising damp: the wall foot is darker and greener, in a ragged tide line.
    let foot = clamp((0.35 - in.world.y) / 1.2, 0.0, 1.0);
    let tide = smoothstep(0.0, 0.15, foot + (fbm3(vec3<f32>(q * 0.9, 17.0)) - 0.5) * 0.4 - 0.15);
    let algae = tide * weather;
    albedo = mix(albedo, albedo * vec3<f32>(0.45, 0.55, 0.35), algae * 0.8);

    // Lichen spots on the faces.
    let lich_patch = smoothstep(0.55, 0.75, fbm3(vec3<f32>(q * 0.7, 31.0)) + 0.1 * weather);
    if lich_patch * stone * weather > 0.0 {
        let lich_n = noise3(vec3<f32>(q * 5.0, 44.0)) * 0.6 + noise3(vec3<f32>(q * 13.0, 45.0)) * 0.4;
        let lichen = smoothstep(0.66, 0.7, lich_n + 0.2 * lich_patch) * lich_patch * stone * weather;
        albedo = mix(albedo, vec3<f32>(0.4, 0.42, 0.33) * (0.8 + 0.4 * lich_n), lichen * 0.8);
    }

    // Moss: in the joints and along the ledges at the top of each block, thicker low down.
    let moss_patch = fbm3(vec3<f32>(q * 0.8, 51.0)) + 0.25 * foot;
    let ledge = (1.0 - smoothstep(0.0, 0.18, b.local.y)) * 0.6;
    var moss = 0.0;
    // The tuft adds at most 0.1 to `moss_where`: skip it where moss cannot reach.
    if (max(1.0 - stone, ledge) + 0.1) * (0.2 + moss_patch) + moss_amt * 0.45 - 0.45 > 0.55 && moss_amt > 0.0 {
        let moss_tuft = fbm_aa(q * 28.0, 9.0, fw * 28.0, 2);
        let moss_where = max(1.0 - stone, ledge) + moss_tuft * 0.25;
        moss = smoothstep(0.55, 0.65, moss_where * (0.2 + moss_patch) + moss_amt * 0.45 - 0.45)
            * smoothstep(0.0, 0.15, moss_amt);
        let moss_col = vec3<f32>(0.05, 0.08, 0.025) * (1.0 + 1.4 * moss_tuft) * (0.8 + 0.4 * moss_patch);
        albedo = mix(albedo, moss_col, moss);
    }

    // Roughness: dry stone, rougher mortar, damp foot slightly glossy.
    var r = 0.82 + 0.1 * (s.x - 0.5);
    r = mix(r, 0.95, 1.0 - stone);
    r = mix(r, 0.55, algae * 0.6);
    r = mix(r, 1.0, moss);
    let a = sqrt(r * r * r * r + min(2.0 * kappa * kappa, 0.18));

    let n_diff = normalize(mix(n, n_geo, 0.4 * moss));
    var col = albedo * scene_light(in.world, n_diff) * ao;
    let nv = max(dot(n, view), 0.0);
    let fres = 0.04 + 0.96 * pow(1.0 - nv, 5.0);
    col += sky(reflect(-view, n)) * fres * (1.0 - r) * (1.0 - r) * (1.0 - r) * ao;
    col += scene.dir_color.rgb * sun_spec(n, view, a) * ao * ao * (1.0 - moss);
    return vec4<f32>(scene_fog(in.world, col), 1.0);
}
