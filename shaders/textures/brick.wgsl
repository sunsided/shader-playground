// Brick wall: running bond in real proportions (a 215 mm brick and 10 mm joint over a 75 mm
// course), laid out in uv. Each brick is its own firing: orange to red to purple-brown, a
// few dark glassy clinkers, ends flashed darker, mottled within; lengths, seat and tilt vary
// a little. Arrises are bevelled and ragged, edges chipped back to paler clay, faces sanded
// with wire-cut drag lines and pits. Mortar is recessed, unevenly eroded and sandy. One
// height field drives the normal (finite differences), joint AO and cavity grime; salt
// bloom wicks out of the joints low on the wall and soot streaks run down it. On the cube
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
    let inv = inverseSqrt(max(max(dot(t, t), dot(b, b)), 1e-20));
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
    o.pit = smoothstep(0.8, 0.86, noise3(np * vec3<f32>(13.0, 13.0, 1.0) + 3.0)) * micro_fade * step(0.55, fract(seed.z * 3.1));
    // Inside a chip the broken clay is rough and lower.
    let broken = o.chip * (noise3(np * vec3<f32>(14.0, 14.0, 1.0)) - 0.5) * 0.04 * micro_fade;
    let h_brick = tilt + sand + drag - o.pit * 0.03 + broken;

    // Mortar: sunk, eroded unevenly, sandy.
    let erosion = noise3(vec3<f32>(q * 1.7, 5.0));
    let grains = (noise3(vec3<f32>(q * 40.0, 9.0)) - 0.5) * 0.008 * micro_fade;
    let h_mortar = -recess * (0.6 + 0.8 * erosion) + grains;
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
    let speck = smoothstep(0.78, 0.86, noise3(vec3<f32>(q * 28.0, s.x * 9.0))) * micro_fade;
    brick = mix(brick, brick * vec3<f32>(0.45, 0.4, 0.4), speck);
    brick = mix(brick, brick * 0.7, w.pit);
    // Chips show paler, unfired-looking clay.
    brick = mix(brick, brick * vec3<f32>(1.25, 1.3, 1.3) + vec3<f32>(0.03, 0.02, 0.01), w.chip * (1.0 - clinker));

    let mortar_n = noise3(vec3<f32>(q * 3.0, 2.0));
    var mortar_col = vec3<f32>(0.36, 0.34, 0.3) * (0.82 + 0.3 * mortar_n);
    let mg = noise3(vec3<f32>(q * 30.0, 4.0));
    mortar_col *= mix(1.0, 0.8 + 0.4 * mg, micro_fade);
    var albedo = mix(mortar_col, brick, w.face);

    // Weathering in world space so it runs across corners: salt bloom wicking out of the
    // joints, low on the wall; soot and grime washed down in streaks.
    let wp = in.world;
    let bloom_mask = smoothstep(0.58, 0.8, fbm3(wp * 2.2 + 3.0) + 0.12 - wp.y * 0.25) * wear;
    let near_joint = 1.0 - smoothstep(0.0, 0.3, -w.d) * 0.8;
    let bloom = bloom_mask * near_joint * smoothstep(0.3, 0.8, noise3(vec3<f32>(q * 5.0, 1.0)));
    albedo = mix(albedo, vec3<f32>(0.62, 0.61, 0.57), saturate(bloom) * 0.75);
    let streak = noise3(vec3<f32>(wp.x * 9.0 + wp.z * 9.0, wp.y * 0.7, 3.0)) * noise3(wp * 1.5 + 8.0);
    let grime = smoothstep(0.25, 0.5, streak) * wear * (0.6 + 0.4 * saturate(wp.y + 0.5));
    albedo *= 1.0 - 0.45 * grime;

    // Cavity: joints and pits sit in shadow and collect dirt.
    let cavity = saturate(-w.h / max(recess, 0.02));
    let ao = mix(1.0, 0.3, cavity) * (1.0 - 0.4 * w.pit);
    albedo *= mix(1.0, 0.8, cavity * wear);

    var rough = mix(0.97, 0.82 + 0.1 * s.y, w.face);
    rough = mix(rough, 0.42, clinker * w.face);
    rough = mix(rough, 1.0, saturate(bloom));
    // Normal variance to roughness, so the fine bump never sparkles from afar.
    let kappa = length(fwidth(n));
    rough = sqrt(rough * rough + min(2.0 * kappa * kappa, 0.18));

    let col = shade(albedo, n, rough, ao, in.world);
    return vec4<f32>(scene_fog(in.world, col), 1.0);
}
