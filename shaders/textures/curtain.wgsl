// Lace curtain: sheer bobbin-style lace hanging in folds that sway in a breeze. The vertex
// stage folds the mesh, rebuilds its normals and hands the fold depth on. The fragment
// draws the lace as threads, each a distance field with its own width: a fine hexagonal
// tulle net; rosettes whose petals are filled with dense cloth stitch (a close woven
// grid), split by open veins and outlined by a raised cord; a ring of picots (tiny
// loops); leaves in half stitch in the corners; a heading tape at the top and a
// scalloped, corded border at the bottom, below which nothing is drawn. Threads are
// anti-aliased, and a net or weave finer than a pixel blends into its mean coverage
// instead of shimmering. Thread profiles bump the normal; fold troughs are shaded; light
// from behind scatters warm through the threads, strongest in the dense cloth.
// Use `MaterialBlend::Transparent`; best on the pane.
// params: x = wind, y = folds, z = motifs across, w = opacity.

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

fn folds(p: vec3<f32>, t: f32, count: f32) -> f32 {
    let hang = clamp(1.0 - p.y, 0.0, 2.0) * 0.5;
    let breeze = noise3(vec3<f32>(p.x * 0.8, p.y * 0.5, t * 0.6)) - 0.5;
    return sin(p.x * count + breeze * 3.0 * hang) * (0.06 + 0.04 * hang) + breeze * 0.25 * hang;
}

@vertex
fn vs_main(in: MeshVertexIn) -> VsOut {
    let t = scene.eye_time.w * in.params.x;
    let count = in.params.y;
    let p = in.pos;
    let e = 0.01;
    let d = folds(p, t, count);
    let grad = vec3<f32>(
        folds(p + vec3<f32>(e, 0.0, 0.0), t, count) - folds(p - vec3<f32>(e, 0.0, 0.0), t, count),
        folds(p + vec3<f32>(0.0, e, 0.0), t, count) - folds(p - vec3<f32>(0.0, e, 0.0), t, count),
        folds(p + vec3<f32>(0.0, 0.0, e), t, count) - folds(p - vec3<f32>(0.0, 0.0, e), t, count),
    ) / (2.0 * e);
    let tangential = grad - dot(grad, in.normal) * in.normal;

    var moved = in;
    moved.pos = p + in.normal * d;
    moved.normal = normalize(in.normal - tangential);
    var out = mesh_vertex(moved);
    // Fold depth along the rest normal, for trough shading (barycentrics are unused here).
    out.data.x = d;
    return out;
}
/// Thread coverage for distance `d` and half width `w` at `px` units per pixel: smooth
/// edges, and thinner than a pixel fades by area. Returns (coverage, height).
fn thread(d: f32, w: f32, px: f32) -> vec2<f32> {
    let we = max(w, px * 0.75);
    let cover = (1.0 - smoothstep(we - px, we + px * 0.5, d)) * (w / we);
    let h = sqrt(max(1.0 - (d / we) * (d / we), 0.0)) * (w / we);
    return vec2<f32>(cover, h);
}

fn add(a: vec2<f32>, b: vec2<f32>) -> vec2<f32> {
    return max(a, b);
}

/// A regular thread pattern of period `1 / freq` cells: exact threads up close, blended
/// into `mean` coverage once the period nears two pixels.
fn fade_to_mean(exact: vec2<f32>, mean: f32, freq: f32, px: f32) -> vec2<f32> {
    let k = smoothstep(0.25, 0.6, px * freq);
    return mix(exact, vec2<f32>(mean, 0.4 * mean), k);
}

/// Hexagonal tulle: distance to the nearest edge of a honeycomb of `freq` cells per unit.
fn hex_net(p0: vec2<f32>, freq: f32) -> f32 {
    let p = p0 * freq;
    let s = vec2<f32>(1.0, 1.7320508);
    let a = p - s * floor(p / s) - s * 0.5;
    let b = p - s * floor((p - s * 0.5) / s) - s;
    let g = select(b, a, dot(a, a) < dot(b, b));
    let g_abs = abs(g);
    let hex = max(dot(g_abs, vec2<f32>(0.5, 0.8660254)), g_abs.x);
    return (0.5 - hex) / freq;
}

/// Woven fill at `freq` threads per unit, threads `fill` of the period wide: (cover, h).
fn weave(p: vec2<f32>, freq: f32, fill: f32, px: f32) -> vec2<f32> {
    let w = fill * 0.5 / freq;
    let a = thread(abs(fract(p.x * freq) - 0.5) / freq, w, px);
    let b = thread(abs(fract(p.y * freq) - 0.5) / freq, w, px);
    let mean = 1.0 - (1.0 - fill) * (1.0 - fill);
    return fade_to_mean(max(a, b), mean, freq, px);
}

// The lace at `p` (motif cells), with `px` cell units per pixel: (coverage, height).
fn lace(p: vec2<f32>, px: f32) -> vec2<f32> {
    // Half-drop repeat: every other row shifts half a cell.
    let row = floor(p.y);
    let q = vec2<f32>(p.x + 0.5 * (row - 2.0 * floor(row * 0.5)), p.y);
    let c = fract(q) - 0.5;
    let r = length(c);
    let a = atan2(c.y, c.x);

    // Tulle: a fine honeycomb of thin threads.
    let net_freq = 70.0;
    let net_w = 0.06 / net_freq;
    let net_mean = 1.0 - pow(1.0 - 2.0 * net_w * net_freq / 0.866, 2.0);
    var lace = fade_to_mean(thread(hex_net(p, net_freq), net_w, px), net_mean, net_freq, px) * vec2<f32>(0.85, 0.4);

    // Petals: six lobes of dense cloth stitch, split by open veins, outlined by a cord.
    let lobes = 0.12 + 0.14 * pow(abs(cos(a * 3.0)), 0.7);
    let cloth = weave(c * mat2x2<f32>(0.7071, -0.7071, 0.7071, 0.7071), 90.0, 0.6, px) * vec2<f32>(1.0, 0.55);
    let vein = abs(fract(a / 1.0472 + 0.5) - 0.5) * 1.0472 * r;
    let open_vein = smoothstep(0.004, 0.004 + px, vein);
    let petal = (1.0 - smoothstep(lobes - px, lobes, r)) * smoothstep(0.05, 0.05 + px, r);
    lace = add(lace, cloth * petal * open_vein);
    lace = add(lace, thread(abs(r - lobes), 0.012, px));

    // Heart: a corded ring around a disc of cloth stitch.
    lace = add(lace, thread(abs(r - 0.045), 0.007, px));
    lace = add(lace, cloth * (1.0 - smoothstep(0.038 - px, 0.038, r)));

    // Outer ring with picots.
    lace = add(lace, thread(abs(r - 0.33), 0.006, px));
    let seg = 6.28318 / 28.0;
    let pa = (floor(a / seg) + 0.5) * seg;
    let picot = abs(length(c - 0.355 * vec2<f32>(cos(pa), sin(pa))) - 0.012);
    lace = add(lace, thread(picot, 0.0035, px));

    // Leaves in the corners: half stitch (a looser weave), an open midrib, a cord outline.
    let corner = abs(c) - vec2<f32>(0.5);
    let lc = vec2<f32>(corner.x + corner.y, corner.x - corner.y) * 0.7071;
    let leaf = length(lc * vec2<f32>(1.0, 2.6)) - 0.13;
    let in_leaf = (1.0 - smoothstep(-px, 0.0, leaf)) * smoothstep(0.004, 0.004 + px, abs(lc.y));
    lace = add(lace, weave(lc, 70.0, 0.4, px) * vec2<f32>(0.9, 0.45) * in_leaf);
    lace = add(lace, thread(abs(leaf) * 0.6, 0.006, px));
    return lace;
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let motifs = in.params.z;
    let p = in.uv * motifs;
    let px = max(length(dpdx(p)), length(dpdy(p)));
    var l = lace(p, px);

    // Heading tape along the top: dense woven band.
    let top = 1.0 - smoothstep(0.035, 0.035 + px / motifs, in.uv.y);
    l = max(l, vec2<f32>(top, 0.6 * top));

    // Scalloped border: semicircles along the bottom, corded, nothing below them.
    let sx = fract(in.uv.x * motifs * 2.0) - 0.5;
    let edge = 0.94 + 0.035 * sqrt(max(1.0 - 4.0 * sx * sx, 0.0));
    let below = (in.uv.y - edge) * motifs;
    let band = smoothstep(edge - 0.06, edge - 0.055, in.uv.y);
    l = max(l, thread(abs(below), 0.012, px));
    l = max(l, thread(abs(below + 0.03), 0.005, px) * band);
    let inside = 1.0 - smoothstep(-px, px, below);
    l *= inside;

    // Thread relief bends the normal (folds come from the vertex stage): the height's
    // screen-space gradient, taken back into uv space through the inverse uv Jacobian.
    let n_geo = facing(in.normal, in.world);
    let du = vec2<f32>(dpdx(in.uv.x), dpdy(in.uv.x));
    let dv = vec2<f32>(dpdx(in.uv.y), dpdy(in.uv.y));
    let dh = vec2<f32>(dpdx(l.y), dpdy(l.y));
    let det = du.x * dv.y - du.y * dv.x;
    let grad = vec2<f32>(dh.x * dv.y - dh.y * dv.x, du.x * dh.y - du.y * dh.x) / select(det, 1e-12, abs(det) < 1e-12);
    let n = bump_normal(n_geo, in.world, in.uv, clamp(grad * 0.003 / motifs, vec2<f32>(-2.0), vec2<f32>(2.0)));
    let view = normalize(scene.eye_time.xyz - in.world);
    let light_dir = scene.dir_direction.xyz;
    let thread_col = vec3<f32>(0.86, 0.84, 0.79);

    // Fold troughs (away from the eye) sit in the shade of the neighbouring crests.
    let depth = in.data.x * sign(dot(n_geo, in.normal));
    let trough = mix(0.62, 1.0, smoothstep(-0.12, 0.08, depth));
    let front = scene_light(in.world, n) * (0.75 + 0.25 * l.y) * trough;
    // Light from behind scatters through the threads, warm; dense cloth glows most.
    let back = pow(max(dot(-view, light_dir), 0.0), 3.0) * 1.1 + max(dot(-n_geo, light_dir), 0.0) * 0.45;
    let through = back * (0.45 + 0.55 * l.x) * mix(0.8, 1.0, trough) * vec3<f32>(1.0, 0.86, 0.68) * scene.dir_color.rgb;
    let sheen = pow(1.0 - abs(dot(n, view)), 4.0) * 0.2 * trough;
    let col = thread_col * (front + through) + vec3<f32>(sheen);

    // Grazing angles look denser: more threads overlap along the line of sight.
    let density = 1.0 + 1.2 * pow(1.0 - abs(dot(n_geo, view)), 2.0);
    let alpha = clamp(l.x * in.params.w * density, 0.0, 1.0);
    return vec4<f32>(col, alpha);
}
