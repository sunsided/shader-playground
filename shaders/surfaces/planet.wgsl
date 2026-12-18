// Planet: continents, oceans, ice caps, drifting clouds with shadows, city lights on the
// night side and an atmosphere glowing on the day side. Everything comes from 3D noise on
// the direction from the centre, so it works on any shape (a cube becomes a cube world).
// params: x = cloud speed, y = sea level, z = cloud cover, w = atmosphere.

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

fn ridged(p: vec3<f32>) -> f32 {
    return 1.0 - abs(fbm3(p) * 2.0 - 1.0);
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let t = scene.eye_time.w * in.params.x;
    let d = normalize(in.world);
    let n = normalize(in.normal);
    let light = scene.dir_direction.xyz;
    let view = normalize(scene.eye_time.xyz - in.world);
    let day = smoothstep(-0.15, 0.25, dot(n, light));

    // Terrain height: broad continents plus ridged mountains.
    let height = fbm3(d * 2.2 + 11.0) * 0.75 + ridged(d * 5.0) * 0.25;
    let sea = in.params.y;
    let land = smoothstep(sea, sea + 0.01, height);
    let elevation = clamp((height - sea) / (1.0 - sea), 0.0, 1.0);

    // Surface colours: deep and shallow sea, beaches, green, desert, rock, snow.
    let depth = clamp((sea - height) * 6.0, 0.0, 1.0);
    let ocean = mix(vec3<f32>(0.02, 0.12, 0.2), vec3<f32>(0.004, 0.02, 0.07), depth);
    let dry = fbm3(d * 3.0 + 40.0);
    var ground = mix(vec3<f32>(0.06, 0.16, 0.04), vec3<f32>(0.35, 0.25, 0.12), smoothstep(0.45, 0.65, dry));
    ground = mix(ground, vec3<f32>(0.18, 0.15, 0.13), smoothstep(0.35, 0.6, elevation));
    let ice = smoothstep(0.72, 0.8, abs(d.y) + fbm3(d * 8.0) * 0.15) + smoothstep(0.6, 0.75, elevation);
    ground = mix(ground, vec3<f32>(0.85, 0.9, 0.95), clamp(ice, 0.0, 1.0));
    var surface = mix(ocean, ground, land);

    // Sun glint on water.
    let half_vec = normalize(view + light);
    let glint = pow(max(dot(n, half_vec), 0.0), 80.0) * (1.0 - land) * 1.5;

    // Clouds drift around the axis; their shadow is the same field offset toward the sun.
    let spin = mat3x3<f32>(cos(t * 0.05), 0.0, sin(t * 0.05), 0.0, 1.0, 0.0, -sin(t * 0.05), 0.0, cos(t * 0.05));
    let cd = spin * d;
    let cover = 1.0 - in.params.z;
    let cloud = smoothstep(cover, cover + 0.25, fbm3(cd * 4.0 + vec3<f32>(0.0, t * 0.02, 0.0)));
    let shadow = smoothstep(cover, cover + 0.25, fbm3((spin * normalize(d - light * 0.02)) * 4.0 + vec3<f32>(0.0, t * 0.02, 0.0)));

    var col = surface * (1.0 - shadow * 0.6) * (0.03 + day * 1.2) + vec3<f32>(glint) * day;
    col = mix(col, vec3<f32>(1.0) * (0.02 + day * 1.1), cloud);

    // City lights on land at night, where the noise clusters.
    let cities = smoothstep(0.62, 0.7, fbm3(d * 18.0)) * land * (1.0 - ice) * (1.0 - cloud);
    col += vec3<f32>(1.0, 0.65, 0.3) * cities * (1.0 - day) * 1.5;

    // Atmosphere: blue rim on the lit side, sunset orange along the terminator.
    let rim = pow(1.0 - max(dot(n, view), 0.0), 3.0);
    let terminator = exp(-abs(dot(n, light)) * 6.0);
    let air = mix(vec3<f32>(0.25, 0.5, 1.0), vec3<f32>(1.0, 0.45, 0.2), terminator * 0.6);
    col += air * rim * in.params.w * (0.1 + day);
    return vec4<f32>(col, 1.0);
}
