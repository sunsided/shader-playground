// Tablecloth: woven gingham, modelled thread by thread. In a plain weave each warp
// thread (running along v) passes over one weft thread and under the next; every visible
// thread is a rounded yarn arching over its crossing, with a twisted-fibre texture, slubs
// and per-thread shade, sunk into dark gaps between threads. Gingham comes from the dye:
// warp threads are dyed in every other band across, weft threads in every other band
// down, so crossings of a dyed and an undyed band show a woven half tone. The thread
// relief bends the normal; up close the cloth has a soft fibre sheen, and from afar the
// weave fades into its average colour instead of shimmering. Wrinkles fold the whole.
// params: x = checks per side, y = dye hue, z = weave relief, w = wrinkles.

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

/// Threads per gingham band.
const THREADS: f32 = 12.0;
const PI: f32 = 3.14159265;

fn dye(hue: f32) -> vec3<f32> {
    let c = 0.5 + 0.5 * cos(6.28318 * (hue + vec3<f32>(0.0, 0.33, 0.67)));
    return c * c * 0.72;
}

// Soft drapes plus a few sharper creases, as a height over uv.
fn wrinkles(uv: vec2<f32>) -> f32 {
    let soft = fbm3(vec3<f32>(uv * 2.2, 1.0));
    let bend = fbm3(vec3<f32>(uv * 1.3, 7.0)) * 4.0;
    let crease = pow(1.0 - abs(sin(uv.x * 5.0 + uv.y * 2.0 + bend)), 6.0);
    return soft * 0.8 + crease * 0.25;
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let q = in.uv * in.params.x;
    let thread = q * THREADS;
    // How many threads one pixel covers: fade the weave out before it aliases.
    let footprint = max(length(dpdx(thread)), length(dpdy(thread)));
    let detail = 1.0 - smoothstep(0.3, 0.75, footprint);

    let cell = floor(thread);
    let f = fract(thread);
    let warp_on_top = ((i32(cell.x) + i32(cell.y)) & 1) == 0;
    // Across and along the visible thread; warp threads run along v, so across is u.
    let across = select(f.y, f.x, warp_on_top);
    let along = select(f.x, f.y, warp_on_top);
    let x = across * 2.0 - 1.0;
    let profile = sqrt(max(1.0 - x * x, 0.0));
    let arch = 0.65 + 0.35 * sin(along * PI);

    let thread_index = select(cell.y, cell.x, warp_on_top);
    let shade = hash3(vec3<f32>(thread_index, select(1.0, 2.0, warp_on_top), 5.0));
    let length_pos = select(thread.x, thread.y, warp_on_top);
    let slub = noise3(vec3<f32>(thread_index * 7.13, length_pos * 0.12, select(3.0, 9.0, warp_on_top)));
    let twist = 0.86 + 0.14 * sin((along * 2.0 + across) * 6.28318 * 1.5);

    // Slope of the yarn surface: across its round profile and along its arch.
    let s_across = -x / max(profile, 0.2) * arch * 0.35;
    let s_along = profile * 0.35 * PI * cos(along * PI) * 0.35;
    let weave_slope = select(vec2<f32>(s_along, s_across), vec2<f32>(s_across, s_along), warp_on_top);

    let band = vec2<i32>(floor(q));
    let warp_dyed = (band.x & 1) == 0;
    let weft_dyed = (band.y & 1) == 0;
    let white = vec3<f32>(0.88, 0.86, 0.82);
    let colour = dye(in.params.y);
    let dyed = select(weft_dyed, warp_dyed, warp_on_top);
    let yarn = select(white, colour, dyed) * (0.9 + 0.12 * shade.x) * (0.9 + 0.2 * slub);
    let occlusion = mix(0.35, 1.0, profile * arch);
    let woven = yarn * twist * occlusion;
    let far = mix(white, colour, (f32(warp_dyed) + f32(weft_dyed)) * 0.5) * 0.8;
    let albedo = mix(far, woven, detail);

    // Wrinkles: slope from the height's differences, valleys a little darker.
    let e = 0.004;
    let w0 = wrinkles(in.uv);
    let fold_slope = vec2<f32>(wrinkles(in.uv + vec2<f32>(e, 0.0)) - w0, wrinkles(in.uv + vec2<f32>(0.0, e)) - w0) / e;
    let slope = weave_slope * in.params.z * detail + fold_slope * in.params.w * 0.15;

    let n_geo = facing(in.normal, in.world);
    let n = bump_normal(n_geo, in.world, in.uv, slope);
    let view = normalize(scene.eye_time.xyz - in.world);
    let light = scene_light(in.world, n);

    // Fibres catch light at grazing angles (sheen), and the yarn crowns glint faintly.
    let nv = max(dot(n, view), 0.0);
    let sheen = pow(1.0 - nv, 4.0) * 0.45 * (0.5 + 0.5 * albedo);
    let half_vec = normalize(view + scene.dir_direction.xyz);
    let glint = pow(max(dot(n, half_vec), 0.0), 40.0) * 0.08 * detail * profile;
    let valley = 0.85 + 0.15 * smoothstep(0.2, 0.7, w0);
    let col = (albedo * valley + sheen) * light + vec3<f32>(glint);
    return vec4<f32>(col, 1.0);
}
