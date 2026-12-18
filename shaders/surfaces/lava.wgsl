// Lava rock: cooled basalt plates split by glowing cracks. The cracks are the borders of
// 3D Voronoi cells in object space, so they wrap any shape without seams; each plate's
// cracks pulse on its own beat.
// params: x = speed, y = plate scale, z = crack width, w = heat.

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

// Distance to the nearest cell border (F2 - F1) and the nearest cell's id.
fn plates(p: vec3<f32>) -> vec4<f32> {
    let i = floor(p);
    let f = fract(p);
    var d1 = 8.0;
    var d2 = 8.0;
    var id = vec3<f32>(0.0);
    for (var z = -1; z <= 1; z++) {
        for (var y = -1; y <= 1; y++) {
            for (var x = -1; x <= 1; x++) {
                let g = vec3<f32>(f32(x), f32(y), f32(z));
                let o = hash3(i + g) * 0.8 + 0.1;
                let d = length(g + o - f);
                if d < d1 {
                    d2 = d1;
                    d1 = d;
                    id = i + g;
                } else if d < d2 {
                    d2 = d;
                }
            }
        }
    }
    return vec4<f32>(d2 - d1, id);
}

// Black body ramp: dark red, orange, yellow, white.
fn heat_color(t: f32) -> vec3<f32> {
    let x = clamp(t, 0.0, 1.5);
    return vec3<f32>(1.0, 0.25 + 0.5 * x, 0.05 + 0.3 * x * x) * x * x * 4.0;
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let t = scene.eye_time.w * in.params.x;
    let p = in.world * in.params.y;
    let cell = plates(p + 0.15 * vec3<f32>(fbm3(p * 2.0), fbm3(p * 2.0 + 7.0), 0.0));
    let n = normalize(in.normal);

    // Crust: rough dark rock, lit by the scene.
    let grain = fbm3(p * 6.0);
    let crust = vec3<f32>(0.05, 0.045, 0.05) * (0.6 + grain);
    var col = crust * scene_light(in.world, n);

    // Cracks: brightest in the middle, pulsing per plate.
    let pulse = 0.65 + 0.35 * sin(t * 2.0 + hash3(cell.yzw).x * 6.28);
    let crack = 1.0 - smoothstep(0.0, in.params.z, cell.x);
    let glow = 1.0 - smoothstep(0.0, in.params.z * 4.0, cell.x);
    col += heat_color(crack * pulse * in.params.w) + vec3<f32>(0.6, 0.08, 0.01) * glow * glow * pulse * in.params.w * 0.4;
    return vec4<f32>(col, 1.0);
}
