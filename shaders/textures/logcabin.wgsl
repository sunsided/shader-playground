// Log cabin wall: round logs stacked horizontally (laid out in uv, for the pane and the
// cube's faces). Each log is a cylinder bulge in the height field with its own diameter,
// taper and slight bow, so courses never run perfectly parallel. Light mortar chinking
// fills the gaps between logs (or, without it, a deep dark joint). The logs are sun-
// bleached silver grey on their upper, exposed halves and stay brown underneath; the soft
// earlywood has eroded so latewood stands out as raised ridges over stringy fibre relief,
// and the silvering runs in streaks along the grain. Long drying checks split the logs
// along the grain, knots show as dark resinous discs and dark rough bark clings in patches
// near the joints. Height drives the normal (slope soft-clamped at the logs' limbs),
// cavity and joint shadowing, which never goes fully black; the surface is matte with a
// faint sky sheen. Fine detail fades with distance.
// params: x = logs (courses on the wall), y = weathering, z = chinking, w = tone.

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

/// What the wall is at one point, in log-row units (one course = 1).
struct Wall {
    /// Height out of the wall.
    h: f32,
    /// Across the log: -1 at its top edge, +1 at its bottom edge.
    across: f32,
    /// Per-log random number.
    id: f32,
    /// 1 on chinking, 0 on a log.
    chink: f32,
    /// Bark cover, knot cover, check (crack) depth.
    bark: f32,
    knot: f32,
    check: f32,
    /// Raised latewood ridges, and fine fibre relief.
    ridge: f32,
    fibre: f32,
    /// The concave fillet where chinking meets a log, 0..1.
    crease: f32,
};

fn wall(p: vec2<f32>, chinking: f32, weathering: f32, fade: f32, fp: f32) -> Wall {
    // The nearest log surface: the course itself and both neighbours.
    let k0 = floor(p.y);
    var best = -0.06;
    var across = 0.0;
    var id = 0.0;
    var rad = 0.45;
    for (var j = -1; j <= 1; j++) {
        let k = k0 + f32(j);
        let hk = hash3(vec3<f32>(k, 3.0, 9.0));
        let bow = (noise3(vec3<f32>(p.x * 0.12, k * 7.1, 2.0)) - 0.5) * 0.16;
        // Radius per log, a taper from butt to top end, and a gentle bulge.
        let taper = 1.0 + (hk.z - 0.5) * 0.016 * p.x;
        let r = clamp((0.38 + 0.1 * hk.x) * taper * (1.0 + 0.1 * (noise3(vec3<f32>(p.x * 0.25, k * 3.3, 5.0)) - 0.5)), 0.3, 0.5);
        let dy = (p.y - (k + 0.5 + bow)) / r;
        // Continuous into the gap, so no crease or step for the normal to blow up on.
        let h = r * sqrt(max(1.0 - dy * dy, 0.0)) - 0.06 * smoothstep(1.0, 1.1, abs(dy));
        if h > best {
            best = h;
            across = clamp(dy, -1.0, 1.0);
            id = hk.y;
            rad = r;
        }
    }
    // Arc length around the log, for detail that wraps it.
    let a = asin(across) * rad;
    let s = vec3<f32>(p.x, a, id * 61.0);
    // Near the limb the arc squeezes on screen (da/dy = 1/sqrt(1 - across^2)): fade the
    // fine detail there too, or it aliases into dotted lines.
    let fade_a = fade * (1.0 - smoothstep(0.006, 0.02, fp * inverseSqrt(max(1.0 - across * across, 1e-4))));

    // Raised latewood: thin ridges running along the log.
    let rn = noise3(s * vec3<f32>(0.9, 26.0, 1.0) + vec3<f32>(0.0, noise3(s * vec3<f32>(0.3, 3.0, 1.0)) * 2.0, 0.0));
    let ridge = pow(1.0 - abs(rn * 2.0 - 1.0), 5.0) * fade_a;
    // Fibres: fine stringy relief along the log, two octaves stretched about 50:1.
    let fib = noise3(s * vec3<f32>(1.6, 70.0, 1.0)) * 0.65 + noise3(s * vec3<f32>(3.1, 160.0, 1.7)) * 0.35;
    // Drying checks along the grain, mostly over the top and middle of the log.
    let along_top = 1.0 - smoothstep(0.3, 0.8, abs(across + 0.15));
    let check = checks(vec2<f32>(p.x + id * 31.0, a), vec2<f32>(5.0, 0.3), 0.016, fp, 0.35, floor(p.y) + id) * along_top;
    // Knots: some cells along the log hold one.
    let kc = floor(p.x / 1.7 + id * 7.0);
    let kh = hash3(vec3<f32>(kc, id * 40.0, 4.0));
    let kpos = vec2<f32>((kc + 0.2 + 0.6 * kh.x - id * 7.0) * 1.7, (kh.y - 0.5) * 1.1 * rad);
    let kd = length((vec2<f32>(p.x, a) - kpos) * vec2<f32>(0.8, 1.0)) / (0.025 + 0.07 * kh.z * kh.z);
    let knot = step(0.6, kh.z) * (1.0 - smoothstep(0.8, 1.0, kd));
    // Bark: dark rough remnants, mostly near the joints, stripped away by weather.
    let bn = fbm3(vec3<f32>(p.x * 0.7, a * 3.0, id * 13.0));
    let bark = smoothstep(0.6, 0.66, bn + smoothstep(0.5, 1.0, abs(across)) * 0.25 - 0.08 + (0.5 - weathering) * 0.12);
    let furrow = 1.0 - abs(noise3(s * vec3<f32>(2.5, 30.0, 1.0)) * 2.0 - 1.0);

    let kring = (1.0 - smoothstep(1.0, 2.2, kd)) * step(0.6, kh.z);
    var h = best + ridge * 0.016 * (0.3 + weathering) - check * 0.03 + knot * 0.006 + kring * 0.006;
    h += (fib - 0.5) * 0.006 * (0.4 + weathering) * fade_a;
    h += bark * (0.012 + 0.008 * furrow * fade);

    // Chinking: a trowelled fill standing between the logs, slightly dished.
    // A fixed nominal radius: the nearest log's own would jump midway across the joint.
    let level = 0.43 * mix(-0.1, 0.75, chinking) - 0.01 + (noise3(vec3<f32>(p * 6.0, 1.0)) - 0.5) * 0.02 * fade;
    let chink = smoothstep(-0.006, 0.006, level - h) * step(0.01, chinking);
    // Smooth maximum: the fill meets the log in a rounded fillet, not a crease (a crease
    // turns into a bright dashed line under the finite-difference normal).
    let lv = select(-1.0, level, chinking >= 0.01);
    let kf = 0.02;
    let hm = clamp(0.5 + 0.5 * (lv - h) / kf, 0.0, 1.0);
    h = mix(h, lv, hm) + kf * hm * (1.0 - hm);
    let crease = 4.0 * hm * (1.0 - hm);
    return Wall(h, across, id, chink, bark * (1.0 - chink), knot * (1.0 - chink), check * (1.0 - chink), ridge, mix(0.5, fib, fade_a), crease);
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let logs = in.params.x;
    let weathering = in.params.y;
    let chinking = in.params.z;
    let tone = in.params.w;
    let p = in.uv * logs;
    let fp = max(length(dpdx(p)), length(dpdy(p)));
    let fade = 1.0 - smoothstep(0.004, 0.015, fp);

    let w = wall(p, chinking, weathering, fade, fp);
    let e = clamp(fp * 0.75, 0.002, 0.03);
    let hx = wall(p + vec2<f32>(e, 0.0), chinking, weathering, fade, fp).h;
    let hy = wall(p + vec2<f32>(0.0, e), chinking, weathering, fade, fp).h;
    // Soft-clamped: a log's limb is near vertical, and an unbounded slope tips the normal
    // past the horizon, where it catches the sun in bright dashes.
    let slope0 = vec2<f32>(hx - w.h, hy - w.h) / e;
    let slope = slope0 / sqrt(1.0 + dot(slope0, slope0) / 9.0);
    let n_geo = facing(in.normal, in.world);
    let n = bump_normal(n_geo, in.world, in.uv, slope);

    // Wood: per-log tint, brown where sheltered, silver grey where the sun and rain reach.
    let lh = hash3(vec3<f32>(w.id * 91.0, 1.0, 2.0));
    var wood = mix(vec3<f32>(0.46, 0.30, 0.16), vec3<f32>(0.2, 0.11, 0.055), tone);
    wood *= (0.85 + 0.3 * lh.x) * vec3<f32>(1.0 + 0.08 * (lh.y - 0.5), 1.0, 1.0 - 0.1 * (lh.y - 0.5));
    let grey = mix(vec3<f32>(0.34, 0.33, 0.31), vec3<f32>(0.17, 0.165, 0.155), lh.z * 0.6 + 0.2 * tone);
    let exposed = smoothstep(0.75, -0.55, w.across);
    // Bleaching follows the grain: long streaks, not blotches.
    let arc = asin(w.across);
    let patchy = fbm3(vec3<f32>(p.x * 0.5, arc * 6.0, w.id * 5.0)) * 0.7 + w.fibre * 0.5 - 0.1;
    let bleach = clamp(weathering * 1.6 * (0.35 + 0.65 * exposed) * (0.6 + 0.8 * patchy) - 0.15, 0.0, 1.0);
    var albedo = mix(wood, grey, bleach);
    // Ridges: pale silvery fibres on weathered wood, dark latewood on fresh.
    albedo *= mix(0.72, 1.0, w.ridge * (0.4 + 0.6 * bleach)) * (1.0 + mix(-0.2, 0.15, bleach) * w.ridge);
    // Fine fibre streaks and dark mould speckle low on each log.
    albedo *= 1.0 + mix(0.3, 0.45, bleach) * (w.fibre - 0.5) * fade;
    let mould = smoothstep(0.3, 1.0, w.across) * weathering * smoothstep(0.4, 0.7, noise3(vec3<f32>(p.x * 4.0, p.y * 12.0, 3.0)));
    albedo = mix(albedo, vec3<f32>(0.05, 0.05, 0.04), mould * 0.45);
    // Knots: dark resinous discs, still wood-coloured.
    albedo = mix(albedo, wood * vec3<f32>(0.42, 0.34, 0.28), w.knot * 0.85);
    // Bark: dark grey-brown with paler ridges.
    let bark_col = mix(vec3<f32>(0.07, 0.05, 0.035), vec3<f32>(0.16, 0.12, 0.09), noise3(vec3<f32>(p.x * 2.0, p.y * 25.0, 8.0)));
    albedo = mix(albedo, bark_col, w.bark);
    // Checks: the inner walls are fresher brown wood, darkened by occlusion below.
    albedo = mix(albedo, wood * 0.7, smoothstep(0.2, 0.8, w.check));
    // Chinking: pale lime mortar, dirtier near the logs and streaked by rain.
    let cn = noise3(vec3<f32>(p * vec2<f32>(3.0, 9.0), 6.0));
    let chink_col = vec3<f32>(0.46, 0.41, 0.34) * (0.8 + 0.3 * cn) * (0.85 + 0.15 * smoothstep(0.0, 0.2, w.h - 0.0));
    albedo = mix(albedo, chink_col, w.chink);

    // Joint shadow: deep between the logs, open on their crowns.
    // Kept above ~0.35 so light still reaches into the joint.
    let sky_vis = mix(0.7, 1.0, smoothstep(0.95, -0.3, w.across) * (1.0 - w.chink) + w.chink * 0.7);
    let ao = max(sky_vis * mix(0.45, 1.0, smoothstep(-0.04, 0.3, w.h)) * (1.0 - 0.45 * smoothstep(0.0, 0.8, w.check)) * (1.0 - 0.35 * w.crease), 0.35);
    let view = normalize(scene.eye_time.xyz - in.world);
    let l = scene.dir_direction.xyz;
    let sun = scene.dir_color.rgb * scene_dir_lit(in.world, n_geo);
    var col = albedo * scene_light(in.world, n) * ao;
    let rough = mix(0.75, 0.95, bleach) - 0.15 * w.knot;
    col += sun * ggx(n, view, l, rough) * ao;
    let sky = scene.ambient.rgb * (1.2 + 0.8 * smoothstep(-0.2, 0.6, reflect(-view, n).y));
    col += sky * env_fresnel(dot(n, view), rough) * ao * ao;
    return vec4<f32>(scene_fog(in.world, col), 1.0);
}
