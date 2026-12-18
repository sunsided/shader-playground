// Wine glass caustics on a linen tablecloth: a glass of red wine stands in low sunlight.
// Behind it lies its shadow; inside the shadow the wine focuses light into a glowing red
// pool with a bright cusp, and the glass's rim throws a thin white crescent. The wine
// sways, so the pool shimmers. Built for the pane (uv); the glass is off the mesh.
// params: x = sway speed, y = wine colour amount, z = caustic brightness, w = sun angle.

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

// Linen: fine irregular threads, nearly white.
fn linen(uv: vec2<f32>) -> vec3<f32> {
    let warp = noise3(vec3<f32>(uv.x * 900.0, uv.y * 30.0, 0.0));
    let weft = noise3(vec3<f32>(uv.x * 30.0, uv.y * 900.0, 4.0));
    let slub = noise3(vec3<f32>(uv * 60.0, 9.0));
    return vec3<f32>(0.86, 0.84, 0.79) * (0.85 + 0.1 * warp + 0.1 * weft - 0.05 * slub);
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let t = scene.eye_time.w * in.params.x;
    let p = (in.uv - vec2<f32>(0.3, 0.5)) * 2.0;

    // Light direction across the table; the shadow and caustic fall along it.
    let a = in.params.w;
    let dir = vec2<f32>(cos(a), sin(a));
    let side = vec2<f32>(-dir.y, dir.x);
    let along = dot(p, dir);
    let across = dot(p, side);

    // The glass's foot: a dark disc with a bright rim refracted around it.
    let foot = length(p);
    let foot_shadow = smoothstep(0.17, 0.15, foot);
    let foot_rim = exp(-pow((foot - 0.17) * 60.0, 2.0)) * 0.8;

    // Shadow of the bowl: a soft ellipse a little way along the light.
    let s = vec2<f32>((along - 0.75) / 0.5, across / 0.26);
    let shadow = smoothstep(1.1, 0.8, length(s)) + smoothstep(0.035, 0.02, abs(across)) * step(0.0, along) * step(along, 0.3);

    // Wine pool: refracted light inside the shadow, shimmering as the wine sways.
    let sway = vec2<f32>(sin(t * 1.3), cos(t * 0.9)) * 0.03;
    let w = vec2<f32>((along - 0.8) / 0.32, across / 0.18) + sway * 10.0;
    let pool = smoothstep(1.0, 0.3, length(w));
    let ripples = noise3(vec3<f32>(w * 4.0, t * 0.8)) * 0.6 + noise3(vec3<f32>(w * 9.0, t * 1.4)) * 0.4;
    // Cusp: light piles up on a curved line (the envelope of the refracted rays).
    let cusp_x = 0.45 - 0.55 * w.y * w.y;
    let cusp = exp(-pow((w.x - cusp_x) * 9.0, 2.0)) * smoothstep(1.0, 0.4, abs(w.y));
    let hot = exp(-dot(w - vec2<f32>(0.5, 0.0), w - vec2<f32>(0.5, 0.0)) * 18.0);

    // Rim crescent from the empty part of the glass, just past the pool.
    let c = vec2<f32>((along - 0.95) / 0.42, across / 0.3);
    let crescent = exp(-pow((length(c) - 1.0) * 14.0, 2.0)) * smoothstep(0.0, 0.6, c.x);

    let wine = mix(vec3<f32>(1.0, 0.75, 0.6), vec3<f32>(0.9, 0.08, 0.15), in.params.y);
    let sun = vec3<f32>(1.0, 0.93, 0.82) * 1.3;
    let base = linen(in.uv);
    let lit = sun * (1.0 - shadow * 0.7) * (1.0 - foot_shadow * 0.7) + vec3<f32>(0.08, 0.08, 0.1);
    var col = base * lit;
    let caustic = pool * (0.35 + 0.65 * ripples) + cusp * 1.6 + hot * 1.2;
    col += base * wine * caustic * in.params.z * 2.6;
    col += base * sun * (crescent * 0.6 + foot_rim) * in.params.z;
    return vec4<f32>(col, 1.0);
}
