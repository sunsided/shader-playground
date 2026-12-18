// Soap bubble: thin-film colours swirling as the film drains downward, nearly invisible
// where you look straight through and bright at grazing angles. Use
// `MaterialBlend::Transparent`.
// params: x = swirl speed, y = film thickness, z = opacity, w = drain.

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

fn film_color(thickness: f32, c: f32) -> vec3<f32> {
    let n_film = 1.33;
    let cos_t = sqrt(1.0 - (1.0 - c * c) / (n_film * n_film));
    let path = 2.0 * n_film * thickness * cos_t;
    return 0.5 + 0.5 * cos(6.28318 * path / vec3<f32>(0.65, 0.53, 0.45));
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let t = scene.eye_time.w * in.params.x;
    let view = normalize(scene.eye_time.xyz - in.world);
    let n0 = normalize(in.normal);
    let n = select(-n0, n0, dot(n0, view) > 0.0);
    let c = max(dot(n, view), 0.0);

    // Swirling thickness: domain-warped noise flowing down, thinner at the top.
    let p = in.world * 1.8;
    let warp = vec3<f32>(fbm3(p + vec3<f32>(0.0, t * 0.3, 0.0)), fbm3(p + vec3<f32>(5.0, t * 0.2, 1.0)), 0.0);
    let swirl = fbm3(p * 1.5 + warp * 2.5 + vec3<f32>(0.0, t * 0.5, 0.0));
    // Drained film: thin at the top (y = 1), thick at the bottom.
    let drain = mix(1.0, 0.3 + 0.9 * (1.0 - in.world.y) * 0.5, in.params.w);
    let thickness = in.params.y * (0.4 + 0.9 * swirl) * drain;

    let fresnel = 0.04 + 0.96 * pow(1.0 - c, 5.0);
    let highlight = pow(max(dot(reflect(-view, n), normalize(vec3<f32>(0.5, 0.8, 0.4))), 0.0), 300.0);
    let col = film_color(thickness, c) * (0.25 + fresnel) + vec3<f32>(highlight * 4.0);
    let alpha = clamp(in.params.z * (0.15 + fresnel * 1.5) + highlight, 0.0, 1.0);
    return vec4<f32>(col, alpha);
}
