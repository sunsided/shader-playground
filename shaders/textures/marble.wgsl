// Polished marble: a solid 3D texture, so it carves cleanly through any shape. Veins are
// thin bands of a domain-warped sine, thinner ones branching off them, optionally filled
// with gold; the polish reflects a soft studio light.
// params: x = vein scale, y = turbulence, z = gold, w = polish.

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

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let p = in.world * in.params.x;
    let warp = vec3<f32>(fbm3(p), fbm3(p + 5.2), fbm3(p + 9.7)) * in.params.y;
    let band = sin((p.x + p.y * 0.6 + warp.x * 4.0) * 3.0);
    let vein = pow(1.0 - abs(band), 18.0);
    let fine = pow(1.0 - abs(sin((p.y - p.z + warp.y * 6.0) * 7.0)), 40.0) * 0.6;
    let cloud = fbm3(p * 2.0 + warp);

    let stone = mix(vec3<f32>(0.93, 0.92, 0.9), vec3<f32>(0.78, 0.78, 0.8), cloud);
    let vein_col = mix(vec3<f32>(0.25, 0.26, 0.3), vec3<f32>(1.0, 0.72, 0.25), in.params.z);
    var col = mix(stone, vein_col, clamp(vein + fine, 0.0, 1.0));

    let view = normalize(scene.eye_time.xyz - in.world);
    let n0 = normalize(in.normal);
    let n = select(-n0, n0, dot(n0, view) > 0.0);
    let r = reflect(-view, n);
    let env = mix(vec3<f32>(0.05), vec3<f32>(0.6, 0.62, 0.65), smoothstep(-0.2, 0.7, r.y))
        + vec3<f32>(3.0) * pow(max(dot(r, normalize(vec3<f32>(0.5, 0.8, 0.3))), 0.0), 300.0);
    let fresnel = 0.04 + 0.5 * pow(1.0 - max(dot(n, view), 0.0), 5.0);
    let gold_spec = vein * in.params.z * pow(max(dot(n, normalize(view + scene.dir_direction.xyz)), 0.0), 60.0);
    col = col * scene_light(in.world, n) + env * fresnel * in.params.w + vec3<f32>(1.0, 0.8, 0.4) * gold_spec;
    return vec4<f32>(col, 1.0);
}
