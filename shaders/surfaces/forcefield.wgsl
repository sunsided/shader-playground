// Force field: a see-through energy shell. Fresnel rim, a cell lattice that breathes,
// and impact ripples spreading from random points over the surface. In a game, feed the
// real hit point and time instead of the random ones. Use `MaterialBlend::Transparent`.
// params: x = speed, y = cell scale, z = impact strength, w = rim.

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

// Distance to the nearest border of 3D Voronoi cells.
fn cell_border(p: vec3<f32>) -> f32 {
    let i = floor(p);
    let f = fract(p);
    var d1 = 8.0;
    var d2 = 8.0;
    for (var z = -1; z <= 1; z++) {
        for (var y = -1; y <= 1; y++) {
            for (var x = -1; x <= 1; x++) {
                let g = vec3<f32>(f32(x), f32(y), f32(z));
                let d = length(g + hash3(i + g) * 0.7 + 0.15 - f);
                if d < d1 {
                    d2 = d1;
                    d1 = d;
                } else if d < d2 {
                    d2 = d;
                }
            }
        }
    }
    return d2 - d1;
}

// Ripple from impact `k`: a ring travelling over the surface from a random direction.
fn impact(dir: vec3<f32>, t: f32, k: f32) -> f32 {
    let period = 2.4;
    let phase = t / period + k * 0.37;
    let round = floor(phase);
    let age = fract(phase);
    let h = hash3(vec3<f32>(round, k, 3.0)) * 2.0 - 1.0;
    let center = normalize(h + vec3<f32>(0.0, 0.0, 1e-3));
    let angle = acos(clamp(dot(dir, center), -1.0, 1.0));
    let radius = age * 2.2;
    let ring = exp(-(angle - radius) * (angle - radius) * 60.0);
    let flash = exp(-angle * angle * 30.0) * (1.0 - smoothstep(0.0, 0.15, age));
    return (ring + flash * 2.0) * (1.0 - age);
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let t = scene.eye_time.w * in.params.x;
    let n = normalize(in.normal);
    let view = normalize(scene.eye_time.xyz - in.world);
    let rim = pow(1.0 - abs(dot(n, view)), in.params.w);

    let border = cell_border(in.world * in.params.y + vec3<f32>(0.0, t * 0.1, 0.0));
    let breathe = 0.5 + 0.5 * sin(t * 1.7 + fbm3(in.world * 3.0) * 6.0);
    let lattice = (1.0 - smoothstep(0.0, 0.06, border)) * (0.35 + 0.65 * breathe);

    let dir = normalize(in.world + vec3<f32>(1e-4));
    var hits = 0.0;
    for (var k = 0; k < 3; k++) {
        hits += impact(dir, t, f32(k));
    }
    hits *= in.params.z;

    let cyan = in.color.rgb * vec3<f32>(0.2, 0.75, 1.0);
    let col = cyan * (rim * 2.0 + lattice * 0.8) + vec3<f32>(0.7, 0.95, 1.0) * hits * 1.5;
    let alpha = clamp(0.04 + rim * 0.9 + lattice * 0.35 + hits * 0.8, 0.0, 1.0);
    return vec4<f32>(col, alpha);
}
