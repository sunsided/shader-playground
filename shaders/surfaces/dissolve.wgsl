// Dissolve: the surface burns away along a noise threshold, with a glowing edge that
// fades from white-hot to embers. In a game, drive the threshold from the effect's
// progress; here it sweeps back and forth. Discards pixels, so it stays opaque.
// params: x = speed, y = noise scale, z = edge width, w = metalness of the base.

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
    let t = scene.eye_time.w * in.params.x;
    let n_world = normalize(in.normal);
    let noise = fbm3(in.world * in.params.y) + 0.15 * in.world.y;
    let threshold = 0.25 + 0.55 * (0.5 + 0.5 * sin(t * 0.8));
    let over = noise - threshold;
    if over < 0.0 {
        discard;
    }

    // Base: brushed metal with a scene-lit diffuse and a sharp highlight.
    let view = normalize(scene.eye_time.xyz - in.world);
    let n = select(-n_world, n_world, dot(n_world, view) > 0.0);
    let half_vec = normalize(view + scene.dir_direction.xyz);
    let spec = pow(max(dot(n, half_vec), 0.0), 64.0) * in.params.w;
    let base = mix(vec3<f32>(0.25, 0.27, 0.3), vec3<f32>(0.55, 0.58, 0.62), fbm3(in.world * vec3<f32>(40.0, 2.0, 40.0)));
    var col = base * scene_light(in.world, n) + vec3<f32>(spec);

    // Burning edge: white at the front, orange, then a dark char line.
    let e = over / in.params.z;
    let hot = 1.0 - smoothstep(0.0, 1.0, e);
    let ember = vec3<f32>(1.0, 0.35, 0.05) * 6.0;
    // Charred band just behind the edge.
    col = mix(col, col * 0.15, (1.0 - smoothstep(1.0, 2.5, e)) * 0.8);
    col += mix(ember, vec3<f32>(6.0, 5.0, 3.0), smoothstep(0.7, 1.0, hot)) * hot * hot;
    return vec4<f32>(col, 1.0);
}
