// Brick wall: running bond in real proportions (a 215 mm brick and 10 mm joint over a 75 mm
// course), laid out in uv. Each brick is its own firing: orange to red to purple-brown, a
// few dark glassy clinkers, ends flashed darker, mottled within; lengths, seat and tilt vary
// a little. Arrises are bevelled and ragged, edges chipped back to paler clay, faces sanded
// with wire-cut drag lines and pores (their number per brick varies, many small, few large).
// Mortar is grey-beige lime and sand, struck concave so its lip under each brick catches the
// light, recessed and unevenly eroded. One height field drives the normal (finite
// differences), AO and cavity grime; salt bloom crusts the joints and the brick just below
// them low on the wall, and grime washes out of the bed joints down the bricks. On the cube
// the courses run on around the corners (whole bricks per face, the corner brick shared),
// alternating which face shows the long side. Fine detail fades with the pixel footprint.
// params: x = rows (courses up the face), y = mortar (joint width and recess), z = variation, w = wear.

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
    let c = mix(hash3(i + vec3<f32>(0.0, 0.0, 1.0)).x, hash3(i + vec3<f32>(1.0, 0.0, 1.0)).x, u.x);
    let d = mix(hash3(i + vec3<f32>(0.0, 1.0, 1.0)).x, hash3(i + vec3<f32>(1.0, 1.0, 1.0)).x, u.x);
    return mix(mix(a, b, u.y), mix(c, d, u.y), u.z);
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

// The normal facing the eye: both sides of a sheet are drawn.
fn facing(n: vec3<f32>, world: vec3<f32>) -> vec3<f32> {
    let n0 = normalize(n);
    return select(-n0, n0, dot(n0, scene.eye_time.xyz - world) > 0.0);
}

// Diffuse scene light plus a GGX sun highlight and a dim sky reflection, for a rough
// dielectric (F0 0.04). `ao` darkens the ambient-lit share and the reflections.
fn shade(albedo: vec3<f32>, n: vec3<f32>, rough: f32, ao: f32, world: vec3<f32>) -> vec3<f32> {
    let v = normalize(scene.eye_time.xyz - world);
    let l = scene.dir_direction.xyz;
    let h = normalize(v + l);
    let nl = max(dot(n, l), 0.0);
    let nv = max(dot(n, v), 1e-3);
    let a = max(rough * rough, 0.002);
    let a2 = a * a;
    let nh = max(dot(n, h), 0.0);
    let dd = nh * nh * (a2 - 1.0) + 1.0;
    let ggx = a2 / (3.14159 * dd * dd);
    let vis = 0.5 / (nl * sqrt(nv * nv * (1.0 - a2) + a2) + nv * sqrt(nl * nl * (1.0 - a2) + a2) + 1e-4);
    let f = 0.04 + 0.96 * pow(1.0 - max(dot(h, v), 0.0), 5.0);
    var sun = vec3<f32>(0.0);
    if nl > 0.0 {
        sun = scene.dir_color.rgb * (ggx * vis * f * nl) * scene_dir_lit(world, n);
    }
    let light = scene_light(world, n);
    let diffuse = albedo * (light - scene.ambient.rgb * (1.0 - ao));
    let fenv = 0.04 + 0.96 * pow(1.0 - nv, 5.0) * (1.0 - rough) * (1.0 - rough);
    let sky = mix(scene.ambient.rgb * 0.6, scene.ambient.rgb * 2.0 + scene.dir_color.rgb * 0.05, saturate(reflect(-v, n).y * 0.5 + 0.5));
    return diffuse + (sun + sky * fenv) * ao * ao;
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

// Brick length per course height (215 mm brick + 10 mm joint over a 75 mm course).
const BRICK_LEN: f32 = 3.0;

struct Wall {
    // Height in course heights (brick face at about 0, mortar below).
    h: f32,
    // Signed distance to the brick outline (negative inside), course heights.
    d: f32,
    // 0 in the joint, 1 on the brick face.
    face: f32,
    // Chipped share of the brick edge.
    chip: f32,
    // Pits in the brick face.
    pit: f32,
    // Position inside the brick, relative to its centre, and the brick's half size.
    local: vec2<f32>,
    half: vec2<f32>,
    // Per-brick random values.
    seed: vec3<f32>,
}

fn round_box(p: vec2<f32>, b: vec2<f32>, r: f32) -> f32 {
    let q = abs(p) - b + r;
    return length(max(q, vec2<f32>(0.0))) + min(max(q.x, q.y), 0.0) - r;
}

// Where along a course (in brick lengths) joint `i` of row `row` sits: jittered so bricks
// differ in length. `wrap` brick lengths make one turn around the shape.
fn joint_at(i: f32, row: f32, wrap: f32, var_amt: f32) -> f32 {
    let gi = i - wrap * floor(i / wrap);
    return i + (hash3(vec3<f32>(gi, row, 3.0)).x - 0.5) * 0.12 * var_amt;
}

// The wall at `q` (course heights; x along the course, y down). `bw` is the brick length
// in course heights for this face, `face_col` the number of bricks before this face on the
// way around the shape, `wrap` the bricks per turn; `joint` and `recess` in course heights.
fn wall(q: vec2<f32>, bw: f32, face_col: f32, wrap: f32, joint: f32, recess: f32, var_amt: f32, wear: f32, fw: f32) -> Wall {
    var o: Wall;
    let row = floor(q.y);
    // Running bond, shifted a quarter so courses alternate which face a corner brick shows.
    let off = select(0.25, 0.75, fract(row * 0.5) > 0.25);
    let xb = q.x / bw + off + face_col;
    var col = floor(xb);
    if xb - col < joint_at(col, row, wrap, var_amt) - col {
        col -= 1.0;
    } else if xb - col > joint_at(col + 1.0, row, wrap, var_amt) - col {
        col += 1.0;
    }
    let left = joint_at(col, row, wrap, var_amt);
    let right = joint_at(col + 1.0, row, wrap, var_amt);
    let gcol = col - wrap * floor(col / wrap);
    let seed = hash3(vec3<f32>(gcol, row, 11.0));
    o.seed = seed;

    // Per-brick size and seat: a little shorter or lower, a little up or down.
    let shrink = vec2<f32>(seed.y - 0.5, seed.z - 0.5) * vec2<f32>(0.04, 0.05) * var_amt;
    o.half = vec2<f32>((right - left) * 0.5 * bw - joint * 0.5, 0.5 - joint * 0.5) + shrink;
    o.local = vec2<f32>(xb * bw - (left + right) * 0.5 * bw, fract(q.y) - 0.5 + (seed.x - 0.5) * 0.03 * var_amt);
    let np = vec3<f32>(q, seed.x * 31.0);

    // Ragged arrises and chips: the outline eats into the brick where noise is high.
    var d = round_box(o.local, o.half, 0.03 + 0.04 * seed.y);
    let ragged = (noise3(np * vec3<f32>(6.0, 6.0, 1.0)) - 0.5) * 0.02;
    let chip_n = noise3(np * vec3<f32>(2.2, 2.2, 1.0) + 7.0);
    let chip = smoothstep(0.62 - 0.2 * wear, 0.9 - 0.15 * wear, chip_n) * (0.3 + wear);
    d += ragged + chip * 0.1;
    o.d = d;
    o.chip = chip * (1.0 - smoothstep(0.0, 0.2, -d));

    // Face: a soft bevel up from the joint, a slight per-brick tilt and bow.
    let bevel = 0.05 + 0.04 * seed.z;
    o.face = smoothstep(-fw, bevel + fw, -d);
    let tilt = dot(o.local, (seed.zx - 0.5) * vec2<f32>(0.015, 0.04)) * var_amt;
    let micro_fade = 1.0 - smoothstep(0.015, 0.045, fw);
    // Sand-faced texture plus wire-cut drag lines along the brick on some bricks.
    let sand = (noise3(np * vec3<f32>(22.0, 22.0, 1.0)) - 0.5) * 0.012 * micro_fade;
    let drag = (noise3(vec3<f32>(q.x * 1.2, q.y * 26.0, seed.z * 40.0)) - 0.5) * 0.012 * step(0.5, seed.y) * micro_fade;
    // Pores: how many differs per brick; many small ones and a few large ones.
    // Pore domain turned off the brick axes, so the noise lattice never lines up with them.
    let porous = fract(seed.z * 3.1);
    let pq = vec3<f32>(q.x * 0.8 + q.y * 0.6, q.y * 0.8 - q.x * 0.6, seed.x * 31.0);
    let big_pit = smoothstep(0.93 - 0.12 * porous, 0.96 - 0.12 * porous, noise3(pq * vec3<f32>(11.0, 11.0, 1.0) + 3.0));
    let small_pit = smoothstep(0.92 - 0.2 * porous, 0.95 - 0.2 * porous, noise3(pq * vec3<f32>(34.0, 34.0, 1.0) + 5.0)) * 0.6;
    o.pit = max(big_pit, small_pit * (1.0 - smoothstep(0.008, 0.02, fw))) * micro_fade;
    // Inside a chip the broken clay is rough and lower.
    let broken = o.chip * (noise3(np * vec3<f32>(14.0, 14.0, 1.0)) - 0.5) * 0.04 * micro_fade;
    let h_brick = tilt + sand + drag - o.pit * 0.03 + broken;

    // Mortar: struck concave (deepest mid-joint, rising to meet each brick, so the lip
    // under a brick catches the light), eroded unevenly, sandy.
    let erosion = noise3(vec3<f32>(q * 1.7, 5.0));
    let grains = (noise3(vec3<f32>(q * 40.0, 9.0)) - 0.5) * 0.01 * micro_fade;
    let mid = saturate(max(d, 0.0) / max(joint * 0.5, 1e-3));
    let h_mortar = -recess * (0.6 + 0.8 * erosion) * (0.45 + 0.55 * sqrt(mid)) + grains;
    o.h = mix(h_mortar, h_brick, o.face);
    return o;
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let rows = in.params.x;
    let mortar = in.params.y;
    let var_amt = in.params.z;
    let wear = in.params.w;
    let n_geo = facing(in.normal, in.world);

    // Which shape: the pane and the cube's faces are flat; the cube's side faces continue
    // the courses around the corners, so the brick count per face is whole and the bricks
    // on either side of a corner are one brick.
    let flat = in.data.w > 0.5;
    let side = flat && abs(n_geo.y) < 0.5;
    let face_idx = select(0.0, round(atan2(n_geo.x, n_geo.z) / 1.5707963), side);
    let face_idx4 = face_idx - 4.0 * floor(face_idx / 4.0);
    // On the sphere and torus u runs around twice as far as v.
    let u_scale = select(2.0, 1.0, flat);
    let q = in.uv * vec2<f32>(rows * u_scale, rows);
    let bricks = max(round(rows * u_scale / BRICK_LEN), 1.0);
    let bw = rows * u_scale / bricks;
    let turns = select(1.0, 4.0, side && abs(abs(n_geo.x) + abs(n_geo.z) - 1.0) < 0.1);
    let wrap = bricks * turns;
    let face_col = select(0.0, face_idx4 * bricks, side);

    let fw = max(length(dpdx(q)), length(dpdy(q)));
    let joint = mix(0.05, 0.26, mortar);
    let recess = mix(0.02, 0.16, mortar);

    let w = wall(q, bw, face_col, wrap, joint, recess, var_amt, wear, fw);
    let e = max(fw * 0.75, 0.006);
    let hx = wall(q + vec2<f32>(e, 0.0), bw, face_col, wrap, joint, recess, var_amt, wear, fw).h;
    let hy = wall(q + vec2<f32>(0.0, e), bw, face_col, wrap, joint, recess, var_amt, wear, fw).h;
    let slope = vec2<f32>(hx - w.h, hy - w.h) / e;
    let n = bump_normal(n_geo, in.world, q, slope);

    // Brick colour: kiln position moves it between orange, red and purple-brown; a few are
    // dark overburnt clinkers with a glassy skin; ends are flashed darker.
    let s = w.seed;
    let orange = vec3<f32>(0.42, 0.17, 0.08);
    let red = vec3<f32>(0.31, 0.095, 0.055);
    let purple = vec3<f32>(0.19, 0.075, 0.065);
    var brick = mix(orange, red, smoothstep(0.2, 0.8, s.x));
    brick = mix(brick, purple, smoothstep(0.7, 1.0, fract(s.y * 7.13)) * 0.9);
    // Some came from the cooler end of the kiln: paler, yellower.
    brick = mix(brick, vec3<f32>(0.47, 0.27, 0.13), smoothstep(0.8, 1.0, fract(s.x * 3.71)) * 0.8);
    brick = mix(vec3<f32>(0.3, 0.13, 0.07), brick, 0.35 + 0.65 * var_amt);
    brick *= 1.0 + (s.z - 0.5) * 0.6 * var_amt;
    let clinker = step(fract(s.z * 13.7), 0.07 * var_amt);
    brick = mix(brick, vec3<f32>(0.075, 0.042, 0.036), clinker);
    let ends = smoothstep(0.55, 1.0, abs(w.local.x) / max(w.half.x, 1e-3)) * fract(s.x * 5.3);
    brick *= 1.0 - 0.35 * ends * var_amt;
    let mottle = noise3(vec3<f32>(q * vec2<f32>(1.4, 2.0), s.y * 20.0));
    brick *= 0.88 + 0.24 * mottle;
    let micro_fade = 1.0 - smoothstep(0.02, 0.06, fw);
    // Pores read dark brown; the AO below does the rest.
    brick = mix(brick, brick * vec3<f32>(0.62, 0.52, 0.46), w.pit);
    // Chips show paler, unfired-looking clay.
    brick = mix(brick, brick * vec3<f32>(1.25, 1.3, 1.3) + vec3<f32>(0.03, 0.02, 0.01), w.chip * (1.0 - clinker));

    // Lime-sand mortar: grey-beige, patchy, with dark and pale sand grains.
    let mortar_n = noise3(vec3<f32>(q * 3.0, 2.0));
    var mortar_col = mix(vec3<f32>(0.4, 0.38, 0.33), vec3<f32>(0.5, 0.46, 0.39), mortar_n);
    let mg = noise3(vec3<f32>(q * 30.0, 4.0));
    let sand_grain = smoothstep(0.25, 0.1, mg) * 0.35 - smoothstep(0.75, 0.9, mg) * 0.3;
    mortar_col *= 1.0 - sand_grain * micro_fade;
    var albedo = mix(mortar_col, brick, w.face);

    // Weathering, its extent in world space so it runs across corners. Salt bloom: crisp
    // crusts on the mortar and just below each bed joint, low on the wall. Grime: washed
    // out of the joints, starting at the bed joint above and fading down the brick.
    let wp = in.world;
    let area = fbm3(wp * 2.2 + 3.0);
    let bloom_mask = smoothstep(0.55, 0.75, area + 0.12 - wp.y * 0.25) * wear;
    let below = w.local.y + w.half.y;
    let joint_zone = max(1.0 - w.face, (1.0 - smoothstep(0.0, 0.12, below)) * smoothstep(0.0, -0.05, w.d + 0.08));
    let crust = noise3(vec3<f32>(q * vec2<f32>(4.0, 7.0), 1.0)) + 0.4 * noise3(vec3<f32>(q * 16.0, 6.0));
    let bloom = smoothstep(0.15 + bloom_mask * 0.6, 0.1 + bloom_mask * 0.6, crust);
    let bloom_amt = bloom * saturate(bloom_mask * 4.0) * joint_zone;
    albedo = mix(albedo, vec3<f32>(0.62, 0.61, 0.57), saturate(bloom_amt) * 0.7);
    let run = noise3(vec3<f32>(q.x * 2.2 / bw, q.y * 0.15, 3.0));
    let streak = smoothstep(0.55, 0.62, run) * exp(-below * 2.5) * w.face;
    let grime = streak * wear * smoothstep(0.35, 0.6, area);
    albedo *= 1.0 - 0.3 * grime;

    // Cavity: joints and pits sit in shadow and collect dirt.
    let cavity = saturate(-w.h / max(recess, 0.02));
    let ao = mix(1.0, 0.45, cavity * cavity) * (1.0 - 0.45 * w.pit);
    albedo *= mix(1.0, 0.85, cavity * wear);

    var rough = mix(0.97, 0.82 + 0.1 * s.y, w.face);
    rough = mix(rough, 0.42, clinker * w.face);
    rough = mix(rough, 1.0, saturate(bloom_amt));
    // Normal variance to roughness, so the fine bump never sparkles from afar.
    let kappa = length(fwidth(n));
    rough = sqrt(rough * rough + min(2.0 * kappa * kappa, 0.18));

    let col = shade(albedo, n, rough, ao, in.world);
    return vec4<f32>(scene_fog(in.world, col), 1.0);
}
