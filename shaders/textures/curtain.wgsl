// Lace curtain: sheer bobbin-style lace hanging in folds that sway in a breeze. The vertex
// stage folds the mesh and rebuilds its normals. The fragment draws the lace as threads,
// each a distance field with its own width: a fine tulle net; rosettes of petals filled
// with cloth stitch (close concentric threads) and outlined by a heavier cord; a ring of
// picots (tiny loops); leaves in the corners; a heading tape at the top and a scalloped,
// corded border at the bottom, below which nothing is drawn. Threads are anti-aliased
// and, once thinner than a pixel, fade by coverage instead of shimmering. Their round
// profile bumps the normal; light from behind shines through warm.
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
    let inv = inverseSqrt(max(max(dot(t, t), dot(b, b)), 1e-20));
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
    return mesh_vertex(moved);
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

// The lace at `p` (motif cells), with `px` cell units per pixel: (coverage, height).
fn lace(p: vec2<f32>, px: f32) -> vec2<f32> {
    // Half-drop repeat: every other row shifts half a cell.
    let row = floor(p.y);
    let q = vec2<f32>(p.x + 0.5 * (row - 2.0 * floor(row * 0.5)), p.y);
    let c = fract(q) - 0.5;
    let r = length(c);
    let a = atan2(c.y, c.x);

    // Tulle: three families of threads at 60 degrees make a kagome net.
    let density = 14.0;
    var net = 1e3;
    for (var k = 0; k < 3; k++) {
        let ang = f32(k) * 1.0472;
        let t = dot(p, vec2<f32>(cos(ang), sin(ang))) * density;
        net = min(net, abs(fract(t) - 0.5) / density);
    }
    var lace = thread(net, 0.0035, px) * vec2<f32>(0.8, 0.5);

    // Petals: six lobes; filled with concentric cloth-stitch threads, outlined by a cord.
    let lobes = 0.12 + 0.14 * pow(abs(cos(a * 3.0)), 0.7);
    let in_petal = step(0.055, r) * step(r, lobes);
    let stitch = abs(fract(r * 90.0) - 0.5) / 90.0;
    lace = add(lace, thread(stitch, 0.0035, px) * in_petal);
    let outline = abs(r - lobes) * 0.8;
    lace = add(lace, thread(outline, 0.009, px));
    // Veins down the middle of each petal.
    let vein_a = abs(fract(a / 1.0472 + 0.5) - 0.5) * 1.0472 * r;
    lace = add(lace, thread(vein_a, 0.004, px) * step(0.06, r) * step(r, lobes - 0.02));

    // Heart: a corded ring around a small filled disc.
    lace = add(lace, thread(abs(r - 0.045), 0.007, px));
    lace = add(lace, thread(abs(fract(r * 160.0) - 0.5) / 160.0, 0.003, px) * step(r, 0.04));

    // Outer ring with picots.
    lace = add(lace, thread(abs(r - 0.33), 0.006, px));
    let seg = 6.28318 / 28.0;
    let pa = (floor(a / seg) + 0.5) * seg;
    let picot = abs(length(c - 0.355 * vec2<f32>(cos(pa), sin(pa))) - 0.012);
    lace = add(lace, thread(picot, 0.0035, px));

    // Leaves in the corners: ellipses with a midrib and slanted stitches.
    let corner = abs(c) - vec2<f32>(0.5);
    let lc = vec2<f32>(corner.x + corner.y, corner.x - corner.y) * 0.7071;
    let leaf = length(lc * vec2<f32>(1.0, 2.6)) - 0.13;
    let in_leaf = step(leaf, 0.0);
    lace = add(lace, thread(abs(leaf) * 0.6, 0.006, px));
    lace = add(lace, thread(abs(lc.y), 0.003, px) * in_leaf);
    lace = add(lace, thread(abs(fract((lc.x + abs(lc.y)) * 60.0) - 0.5) / 60.0, 0.003, px) * in_leaf);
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
    let thread_col = vec3<f32>(0.93, 0.91, 0.86);
    let front = scene_light(in.world, n) * (0.7 + 0.3 * l.y);
    // Light from behind scatters through the threads, warm.
    let through = (pow(max(dot(-view, light_dir), 0.0), 4.0) * 1.2 + max(dot(-n_geo, light_dir), 0.0) * 0.5) * vec3<f32>(1.0, 0.88, 0.7);
    let sheen = pow(1.0 - abs(dot(n, view)), 4.0) * 0.3;
    let col = thread_col * (front + through) + vec3<f32>(sheen);

    // Grazing angles look denser: more threads overlap along the line of sight.
    let density = 1.0 + 1.2 * pow(1.0 - abs(dot(n_geo, view)), 2.0);
    let alpha = clamp(l.x * in.params.w * density, 0.0, 1.0);
    return vec4<f32>(col, alpha);
}
