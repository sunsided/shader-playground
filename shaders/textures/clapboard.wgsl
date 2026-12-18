// Clapboard siding: overlapping horizontal boards (laid out in uv, for the pane and the
// cube's faces). Each board is a wedge, thin under the board above and thick at its butt,
// so every butt edge faces down and throws a shadow line onto the board below; butt joints
// are staggered course to course. Paint covers the boards but has weathered: it chalks
// and fades, cracks along the grain and peels in flakes whose edges lift, exposing silver-
// grey weathered wood with raised grain. Nail heads at each stud bleed rust streaks down
// the wall, and grime and mildew collect in the shadow under each overlap. Height drives
// the normal and cavity shading; paint and wood each have their own roughness.
// params: x = boards (courses on the wall), y = weathering, z = paint coverage, w = hue.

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

// The normal facing the eye: both sides of a sheet are drawn.
fn facing(n: vec3<f32>, world: vec3<f32>) -> vec3<f32> {
    let n0 = normalize(n);
    return select(-n0, n0, dot(n0, scene.eye_time.xyz - world) > 0.0);
}

// GGX specular for light direction `l`, scaled by pi to match scene_light (whose diffuse
// carries no 1/pi), Schlick Fresnel with F0 0.04, clamped against fireflies.
fn ggx(n: vec3<f32>, v: vec3<f32>, l: vec3<f32>, rough: f32) -> f32 {
    let h = normalize(v + l);
    let nl = max(dot(n, l), 0.0);
    let nv = max(dot(n, v), 1e-3);
    let nh = max(dot(n, h), 0.0);
    let a = max(rough * rough, 0.002);
    let a2 = a * a;
    let dd = nh * nh * (a2 - 1.0) + 1.0;
    let k = a * 0.5;
    let vis = 0.25 / ((nl * (1.0 - k) + k) * (nv * (1.0 - k) + k));
    let f = 0.04 + 0.96 * pow(1.0 - max(dot(v, h), 0.0), 5.0);
    return min(a2 / (dd * dd) * vis * f * nl, 40.0);
}

// Fresnel for the environment reflection, dimmed for rough surfaces.
fn env_fresnel(nv: f32, rough: f32) -> f32 {
    return (0.04 + 0.96 * pow(1.0 - max(nv, 0.0), 5.0)) * (1.0 - 0.7 * rough);
}

// Drying checks: at most one tapered split per cell, running along the grain (`a.x`), its
// centre line wandering a little across. `cell` is (along, across) size, `fp` the pixel
// footprint in the same units, `odds` the share of cells holding a check. Returns 0..1.
fn checks(a: vec2<f32>, cell: vec2<f32>, width: f32, fp: f32, odds: f32, salt: f32) -> f32 {
    let row = floor(a.y / cell.y);
    let shift = hash3(vec3<f32>(row, salt, 3.0)).x * cell.x;
    let c = vec2<f32>(floor((a.x + shift) / cell.x), row);
    let h = hash3(vec3<f32>(c, salt));
    let f = vec2<f32>((a.x + shift) / cell.x - c.x, a.y / cell.y - row);
    let half_len = 0.3 + 0.18 * h.y;
    let t = (f.x - 0.5) / half_len;
    let centre = 0.25 + 0.5 * h.z + 0.08 * sin(f.x * 9.0 + h.x * 20.0);
    let w = width * (0.5 + h.x) * max(1.0 - t * t * t * t, 0.0) * (0.6 + 0.4 * sin(f.x * 23.0 + h.y * 9.0));
    let d = abs(f.y - centre) * cell.y;
    return (1.0 - smoothstep(w * 0.5, w * 0.5 + fp, d)) * step(1.0 - odds, h.x) * min(1.0, w / max(fp, 1e-5) + 0.3) * step(abs(t), 1.0);
}

/// Board length in courses, and stud spacing (nail columns) in courses.
const BOARD_LENGTH: f32 = 9.0;
const STUD: f32 = 3.2;

/// Paint colour from a hue: a fairly muted house paint, in linear rgb.
fn paint_colour(hue: f32) -> vec3<f32> {
    let k = vec3<f32>(0.0, 2.0 / 3.0, 1.0 / 3.0);
    let rgb = clamp(abs(fract(vec3<f32>(hue) + k) * 6.0 - 3.0) - 1.0, vec3<f32>(0.0), vec3<f32>(1.0));
    let srgb = mix(vec3<f32>(1.0), rgb, 0.42) * 0.64;
    return pow(srgb, vec3<f32>(2.2));
}

/// The wall at one point (in courses): height, paint cover, flake edge, crack, joint.
struct Siding {
    h: f32,
    paint: f32,
    lift: f32,
    under: f32,
    crack: f32,
    joint: f32,
    t: f32,
    board: f32,
};

fn siding(p: vec2<f32>, weathering: f32, cover: f32, fw_m: f32, fade: f32) -> Siding {
    let row = floor(p.y);
    let t = fract(p.y);
    // Wedge profile, then the rounded butt edge turning down to the next course.
    let wedge = 0.02 + t * 0.09;
    let butt = smoothstep(0.955, 1.0, t);
    var h = wedge - butt * 0.11 - (1.0 - smoothstep(0.0, 0.04, t)) * 0.01;
    // Staggered butt joints.
    let off = hash3(vec3<f32>(row, 2.0, 5.0)).x * BOARD_LENGTH;
    let bx = (p.x + off) / BOARD_LENGTH;
    let board = floor(bx) + row * 57.0;
    let jd = abs(fract(bx) - 0.5) * 2.0;
    let jdist = (1.0 - jd) * 0.5 * BOARD_LENGTH;
    let joint = 1.0 - smoothstep(0.004, 0.012 + fw_m, jdist);
    h -= joint * 0.02;
    // Raised grain on bare wood.
    let g = noise3(vec3<f32>(p.x * 0.8, p.y * 30.0 + noise3(vec3<f32>(p * vec2<f32>(0.3, 4.0), 3.0)) * 3.0, board));
    let grain = pow(1.0 - abs(g * 2.0 - 1.0), 4.0) * fade;

    // Paint: peels in flakes stretched along the grain, worst low on each board.
    let m = fbm3(vec3<f32>(p * vec2<f32>(0.5, 3.5), 1.0)) + (noise3(vec3<f32>(p * vec2<f32>(5.0, 22.0), 2.0)) - 0.5) * 0.22;
    let th = mix(0.64, 0.24, cover) + weathering * 0.08 + (t - 0.5) * 0.08;
    let fw = fw_m * 2.0 + 0.004;
    let paint = smoothstep(th - fw, th + fw, m);
    let lift = (1.0 - smoothstep(0.0, 0.03 + fw, m - th)) * paint;
    let under = (1.0 - smoothstep(0.0, 0.02 + fw, th - m)) * (1.0 - paint);
    // Alligator cracks in the paint, along the grain.
    let c = noise3(vec3<f32>(p.x * 1.6, p.y * 18.0, 4.0 + board));
    let crack = smoothstep(0.03, 0.01, abs(c - 0.5)) * paint * weathering * fade;
    h += paint * 0.004 + lift * 0.006 - under * 0.002 + (1.0 - paint) * grain * 0.004 * (0.4 + weathering) - crack * 0.003;
    return Siding(h, paint * (1.0 - crack * 0.8), lift, under, crack, joint, t, board);
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let boards = in.params.x;
    let weathering = in.params.y;
    let cover = in.params.z;
    let p = in.uv * boards;
    let fp = max(length(dpdx(p)), length(dpdy(p)));
    let fade = 1.0 - smoothstep(0.004, 0.02, fp);
    // The paint mask moves about twice per course: its footprint, for soft flake edges.
    let fw_m = fp * 2.0;

    let s = siding(p, weathering, cover, fw_m, fade);
    let e = clamp(fp * 0.75, 0.002, 0.03);
    let hx = siding(p + vec2<f32>(e, 0.0), weathering, cover, fw_m, fade).h;
    let hy = siding(p + vec2<f32>(0.0, e), weathering, cover, fw_m, fade).h;
    let slope = vec2<f32>(hx - s.h, hy - s.h) / e;
    let n_geo = facing(in.normal, in.world);
    let n = bump_normal(n_geo, in.world, in.uv, slope);

    // Weathered wood: grey, darker in the grain, a little brown left on some boards.
    let bh = hash3(vec3<f32>(s.board, 4.0, 1.0));
    let grain = noise3(vec3<f32>(p.x * 1.2, p.y * 40.0, s.board));
    var wood = mix(vec3<f32>(0.33, 0.315, 0.29), vec3<f32>(0.34, 0.24, 0.15), (1.0 - weathering) * 0.7 * bh.x);
    wood *= (0.85 + 0.25 * bh.y) * (0.75 + 0.5 * grain * fade + 0.25 * (1.0 - fade));
    // Paint: faded and chalky with weather, a touch different board to board.
    var paint = paint_colour(in.params.w) * (0.92 + 0.16 * bh.z);
    let chalk = weathering * (0.25 + 0.35 * fbm3(vec3<f32>(p * vec2<f32>(0.3, 1.0), 9.0)));
    paint = mix(paint, vec3<f32>(0.55, 0.55, 0.53), chalk * 0.5);
    var albedo = mix(wood, paint, s.paint);
    // Flake edges: a pale lifted lip, and a dark gap under it on the wood side.
    albedo = mix(albedo, paint * 1.15 + 0.03, s.lift * 0.5);
    albedo *= 1.0 - 0.45 * s.under;
    albedo = mix(albedo, vec3<f32>(0.05, 0.045, 0.04), s.crack * 0.7);

    // Nails at each stud, low on each board, bleeding rust down the wall.
    let col_x = (floor(p.x / STUD) + 0.5) * STUD;
    let nail_row = floor(p.y - 0.86);
    let below = p.y - (nail_row + 0.86);
    let nh = hash3(vec3<f32>(col_x, nail_row, 6.0));
    let nail_x = col_x + (nh.x - 0.5) * 0.1;
    let dx = p.x - nail_x;
    let head = 1.0 - smoothstep(0.022, 0.03 + fp, length(vec2<f32>(dx, below)));
    let head_up = 1.0 - smoothstep(0.022, 0.03 + fp, length(vec2<f32>(dx, below - 1.0)));
    let wobble = (noise3(vec3<f32>(p.x * 8.0, p.y * 1.5, 3.0)) - 0.5) * 0.05;
    let streak = exp(-pow((dx + wobble) / (0.02 + below * 0.03), 2.0)) * (1.0 - smoothstep(0.1, 0.9 + nh.y * 0.6, below)) * smoothstep(0.0, 0.04, below);
    let rust = streak * weathering * (0.4 + 0.6 * nh.z) * noise3(vec3<f32>(p.x * 20.0, p.y * 3.0, 1.0)) * 1.6;
    albedo = mix(albedo, vec3<f32>(0.28, 0.1, 0.035), clamp(rust, 0.0, 0.75));
    let nail = max(head, head_up);
    albedo = mix(albedo, vec3<f32>(0.09, 0.05, 0.03), nail);

    // Grime and mildew in the shadow under each overlap; joints dark.
    let tuck = 1.0 - smoothstep(0.0, 0.18, s.t);
    let mildew = tuck * (0.4 + 0.6 * weathering) * (0.5 + 0.5 * noise3(vec3<f32>(p * vec2<f32>(3.0, 10.0), 5.0)));
    albedo = mix(albedo, vec3<f32>(0.06, 0.065, 0.05), mildew * 0.6);
    albedo *= 1.0 - 0.7 * s.joint;

    // Shadow line under each butt edge, and the joint gaps.
    let ao = mix(0.22, 1.0, smoothstep(0.0, 0.14, s.t)) * (1.0 - 0.5 * s.joint);
    let view = normalize(scene.eye_time.xyz - in.world);
    let l = scene.dir_direction.xyz;
    let sun = scene.dir_color.rgb * scene_dir_lit(in.world, n_geo);
    var col = albedo * scene_light(in.world, n) * ao;
    let rough = mix(0.9, mix(0.45, 0.85, chalk * 1.5), s.paint) - 0.4 * nail;
    col += sun * ggx(n, view, l, rough) * ao;
    let sky = scene.ambient.rgb * (1.2 + 0.8 * smoothstep(-0.2, 0.6, reflect(-view, n).y));
    col += sky * env_fresnel(dot(n, view), rough) * ao * ao;
    return vec4<f32>(scene_fog(in.world, col), 1.0);
}
