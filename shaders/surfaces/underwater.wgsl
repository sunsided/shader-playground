// Underwater caustics: rippling light from a water surface above, focused into bright
// threads on whatever it falls on. The pattern is projected straight down in world space,
// so it lies on any shape, weaker on faces turned away from the light. Two warped
// Voronoi layers make the threads; a slight per-channel offset adds colour fringes.
// params: x = speed, y = scale, z = brightness, w = water depth tint.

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

// Bright threads: distance to the nearest cell border of a moving 2D Voronoi pattern.
fn threads(p: vec2<f32>, t: f32) -> f32 {
    let i = floor(p);
    let f = fract(p);
    var d1 = 8.0;
    var d2 = 8.0;
    for (var y = -1; y <= 1; y++) {
        for (var x = -1; x <= 1; x++) {
            let g = vec2<f32>(f32(x), f32(y));
            let h = hash3(vec3<f32>(i + g, 0.0)).xy;
            let o = 0.5 + 0.4 * sin(t + h * 6.28318);
            let d = length(g + o - f);
            if d < d1 {
                d2 = d1;
                d1 = d;
            } else if d < d2 {
                d2 = d;
            }
        }
    }
    return pow(1.0 - smoothstep(0.0, 0.35, d2 - d1), 3.0);
}

fn caustic(p: vec2<f32>, t: f32) -> f32 {
    let warp = vec2<f32>(noise3(vec3<f32>(p * 0.7, t * 0.3)), noise3(vec3<f32>(p * 0.7 + 5.0, t * 0.3))) - 0.5;
    let q = p + warp * 0.8;
    return threads(q, t) * 0.65 + threads(q * 1.7 + 3.0, t * 1.3) * 0.45;
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let t = scene.eye_time.w * in.params.x;
    let n = normalize(in.normal);
    let p = in.world.xz * in.params.y;
    let fringe = 0.04;
    let light = vec3<f32>(
        caustic(p + vec2<f32>(fringe, 0.0), t),
        caustic(p, t),
        caustic(p - vec2<f32>(fringe, 0.0), t),
    );
    // Faces turned up catch most of it; deeper (lower) points get bluer and dimmer.
    let facing = 0.35 + 0.65 * max(n.y, 0.0);
    let depth = clamp(0.5 - in.world.y * 0.5, 0.0, 1.0) * in.params.w;
    let water = mix(vec3<f32>(0.75, 0.95, 1.0), vec3<f32>(0.1, 0.45, 0.6), depth);

    let sand = vec3<f32>(0.75, 0.68, 0.52) * (0.85 + 0.3 * noise3(in.world * 25.0));
    let base = sand * water * (0.12 + 0.35 * scene_light(in.world, n));
    let col = base + light * water * facing * in.params.z;
    return vec4<f32>(col, 1.0);
}
