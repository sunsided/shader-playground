// Iridescent chrome: a mirror reflecting a procedural studio (soft boxes, a warm key
// light, a horizon), tinted by thin-film interference: the colour shifts with viewing
// angle like oil on water or anodised titanium.
// params: x = film thickness, y = film strength, z = light speed, w = roughness.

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

// The studio seen along direction `r`: dark floor, gradient walls, light strips, key light.
fn studio(r: vec3<f32>, t: f32) -> vec3<f32> {
    let up = r.y;
    var col = mix(vec3<f32>(0.02, 0.02, 0.025), vec3<f32>(0.12, 0.13, 0.16), smoothstep(-0.1, 0.6, up));
    col += vec3<f32>(0.5, 0.45, 0.4) * smoothstep(0.02, 0.0, abs(up + 0.02)) * 0.4;
    let a = atan2(r.z, r.x) + t;
    let strips = smoothstep(0.92, 0.97, cos(a * 3.0)) * smoothstep(0.0, 0.25, up) * smoothstep(0.85, 0.5, up);
    col += vec3<f32>(3.0) * strips;
    let key = normalize(vec3<f32>(0.6, 0.7, 0.4));
    col += vec3<f32>(6.0, 5.0, 4.0) * pow(max(dot(r, key), 0.0), 200.0);
    return col;
}

// Reflectance of a thin film of `thickness` (in micrometres) at incidence cosine `c`.
fn thin_film(thickness: f32, c: f32) -> vec3<f32> {
    let n_film = 1.45;
    let cos_t = sqrt(1.0 - (1.0 - c * c) / (n_film * n_film));
    let path = 2.0 * n_film * thickness * cos_t;
    let wavelengths = vec3<f32>(0.65, 0.53, 0.45);
    return 0.5 + 0.5 * cos(6.28318 * path / wavelengths);
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let t = scene.eye_time.w * in.params.z * 0.2;
    let view = normalize(scene.eye_time.xyz - in.world);
    let n0 = normalize(in.normal);
    var n = select(-n0, n0, dot(n0, view) > 0.0);

    // Roughness as a wobble of the normal: cheap brushed metal.
    let bump = vec3<f32>(fbm3(in.world * 30.0), fbm3(in.world * 30.0 + 5.0), fbm3(in.world * 30.0 + 9.0)) - 0.5;
    n = normalize(n + bump * in.params.w);

    let c = max(dot(n, view), 0.0);
    let r = reflect(-view, n);
    let env = studio(r, t);
    let thickness = in.params.x * (0.8 + 0.4 * fbm3(in.world * 2.0));
    let film = mix(vec3<f32>(1.0), thin_film(thickness, c) * 1.6, in.params.y);
    let fresnel = 0.6 + 0.4 * pow(1.0 - c, 5.0);
    return vec4<f32>(env * film * fresnel * in.color.rgb, 1.0);
}
