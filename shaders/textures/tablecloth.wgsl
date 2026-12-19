// Tablecloth: woven gingham, modelled thread by thread. In a plain weave each warp
// thread (running along v) passes over one weft thread and under the next; every visible
// thread is a rounded yarn arching over its crossing, with slubs and per-thread shade,
// sunk into shaded (never black) gaps. About 32 threads make one check. Gingham comes
// from the dye: warp threads are dyed in every other band across, weft threads in every
// other band down, so crossings of a dyed and an undyed band show a woven half tone. The
// yarn relief is a micro normal that fades, with the per-thread colour, into the
// box-filtered average of the check pattern once a thread nears a pixel, so the checks
// read first and nothing shimmers. Broad soft drapes fold the cloth and shade their
// troughs; a Charlie-style fibre sheen and grazing fuzz give the cotton its softness.
// params: x = checks per side, y = dye hue, z = weave relief, w = folds.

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

/// Threads per gingham band.
const THREADS: f32 = 32.0;
const PI: f32 = 3.14159265;

fn dye(hue: f32) -> vec3<f32> {
    let c = 0.5 + 0.5 * cos(6.28318 * (hue + vec3<f32>(0.0, 0.33, 0.67)));
    return c * c * 0.72;
}

/// Integral of the "dyed" square wave (dyed on even bands), for box filtering.
fn stripe_integral(x: f32) -> f32 {
    return floor(x * 0.5) + min(fract(x * 0.5) * 2.0, 1.0);
}

/// Fraction of a `w` wide box around `x` that falls on dyed bands.
fn stripe(x: f32, w: f32) -> f32 {
    let h = max(w, 1e-4) * 0.5;
    return (stripe_integral(x + h) - stripe_integral(x - h)) / (2.0 * h);
}

// Broad drapes: a few long, gently curved swells plus a soft lumpy fbm, as a height over uv.
fn drapes(uv: vec2<f32>) -> f32 {
    let bend = fbm3(vec3<f32>(uv * 1.1, 7.0)) * 2.5;
    let swell = sin(uv.x * 7.0 + uv.y * 2.5 + bend) * 0.5 + sin(uv.x * 3.1 - uv.y * 5.3 + bend * 0.7) * 0.35;
    return swell * 0.6 + fbm3(vec3<f32>(uv * 2.0, 1.0)) * 0.8;
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let q = in.uv * in.params.x;
    let thread = q * THREADS;
    // How many threads one pixel covers: fade the weave out before it aliases.
    let footprint = max(length(dpdx(thread)), length(dpdy(thread)));
    let detail = 1.0 - smoothstep(0.15, 0.45, footprint);
    let qw = vec2<f32>(length(vec2<f32>(dpdx(q.x), dpdy(q.x))), length(vec2<f32>(dpdx(q.y), dpdy(q.y))));

    let cell = floor(thread);
    let f = fract(thread);
    let warp_on_top = ((i32(cell.x) + i32(cell.y)) & 1) == 0;
    // Across and along the visible thread; warp threads run along v, so across is u.
    let across = select(f.y, f.x, warp_on_top);
    let along = select(f.x, f.y, warp_on_top);
    let x = across * 2.0 - 1.0;
    let profile = sqrt(max(1.0 - x * x, 0.0));
    let arch = 0.6 + 0.4 * sin(along * PI);

    let thread_index = select(cell.y, cell.x, warp_on_top);
    let shade = hash3(vec3<f32>(thread_index, select(1.0, 2.0, warp_on_top), 5.0));
    let length_pos = select(thread.x, thread.y, warp_on_top);
    let slub = noise3(vec3<f32>(thread_index * 7.13, length_pos * 0.08, select(3.0, 9.0, warp_on_top)));

    // Slope of the yarn surface (per thread unit): across its round profile, along its arch.
    let s_across = -x / max(profile, 0.25) * arch * 0.4;
    let s_along = profile * 0.4 * PI * cos(along * PI) * 0.4;
    let weave_slope = select(vec2<f32>(s_along, s_across), vec2<f32>(s_across, s_along), warp_on_top);

    let band = vec2<i32>(floor(q));
    let warp_dyed = (band.x & 1) == 0;
    let weft_dyed = (band.y & 1) == 0;
    let white = vec3<f32>(0.86, 0.85, 0.82);
    let colour = dye(in.params.y);
    let dyed = select(weft_dyed, warp_dyed, warp_on_top);
    let yarn = select(white, colour, dyed) * (0.92 + 0.1 * shade.x) * (0.9 + 0.16 * slub);
    // Gaps between threads: shaded, light still reaches in.
    let occlusion = mix(0.5, 1.0, profile * arch);
    let woven = yarn * occlusion;
    // From afar: box-filtered gingham, mean thread shade included.
    let mix_dyed = (stripe(q.x, qw.x) + stripe(q.y, qw.y)) * 0.5;
    let far = mix(white, colour, mix_dyed) * 0.9;
    // Fibres bleed into their neighbours, so the crossings never read as a hard chequer.
    let albedo = mix(far, mix(far, woven, 0.6), detail);

    // Drapes: slope from the height's differences; troughs a little darker.
    let e = 0.01;
    let w0 = drapes(in.uv);
    let fold_slope = vec2<f32>(drapes(in.uv + vec2<f32>(e, 0.0)) - w0, drapes(in.uv + vec2<f32>(0.0, e)) - w0) / e;
    let slope = weave_slope * in.params.z * detail + fold_slope * in.params.w * 0.6;

    let n_geo = facing(in.normal, in.world);
    let n = bump_normal(n_geo, in.world, in.uv, slope);
    let view = normalize(scene.eye_time.xyz - in.world);
    let light = scene_light(in.world, n);

    // Charlie-style sheen (fibres lit near grazing), and a fuzz rim from the ambient.
    let l = scene.dir_direction.xyz;
    let h = normalize(view + l);
    let nv = max(dot(n, view), 1e-3);
    let nl = max(dot(n, l), 0.0);
    let nh = dot(n, h);
    let inv_r = 1.0 / 0.45;
    let d_sheen = (2.0 + inv_r) * pow(max(1.0 - nh * nh, 0.0), 0.5 * inv_r) / (2.0 * PI);
    let v_sheen = 1.0 / (4.0 * (nl + nv - nl * nv) + 1e-3);
    let sheen_col = mix(vec3<f32>(0.6), albedo * 1.4, 0.5);
    let sheen = sheen_col * d_sheen * v_sheen * nl * scene.dir_color.rgb * 0.5;
    let fuzz = sheen_col * pow(1.0 - nv, 3.0) * 0.25 * light;
    let trough = mix(1.0, 0.55 + 0.45 * smoothstep(-0.4, 0.8, w0), in.params.w);
    let col = albedo * light * trough + sheen + fuzz;
    return vec4<f32>(col, 1.0);
}
