// Blob: the vertex stage pushes every vertex along its normal by a flowing noise field
// and rebuilds the normal from the field's gradient, so lighting follows the new shape.
// The fragment colours by displacement with a glossy, rim-lit finish. Vertices move along
// the direction from the centre wherever that points outward enough (the whole cube, the
// sphere), so copies of an edge vertex on different faces move together and the cube stays
// closed; flat sheets like the pane move along their normal.
// params: x = speed, y = frequency, z = amplitude, w = hue.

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

fn field(p: vec3<f32>, t: f32, freq: f32) -> f32 {
    let q = p * freq + vec3<f32>(0.0, t * 0.5, t * 0.3);
    return fbm3(q + vec3<f32>(fbm3(q * 0.7 + t * 0.2)) * 1.5) - 0.5;
}

@vertex
fn vs_main(in: MeshVertexIn) -> VsOut {
    let t = scene.eye_time.w * in.params.x;
    let amp = in.params.z;
    let freq = in.params.y;
    let p = in.pos;
    let disp = field(p, t, freq) * amp;

    // Gradient of the displacement, then tilt the normal against its tangential part.
    let e = 0.01;
    let grad = vec3<f32>(
        field(p + vec3<f32>(e, 0.0, 0.0), t, freq) - field(p - vec3<f32>(e, 0.0, 0.0), t, freq),
        field(p + vec3<f32>(0.0, e, 0.0), t, freq) - field(p - vec3<f32>(0.0, e, 0.0), t, freq),
        field(p + vec3<f32>(0.0, 0.0, e), t, freq) - field(p - vec3<f32>(0.0, 0.0, e), t, freq),
    ) * amp / (2.0 * e);
    let tangential = grad - dot(grad, in.normal) * in.normal;

    // Radial on closed shapes (same for every face sharing a vertex), normal on sheets.
    let radial = normalize(p + vec3<f32>(1e-5));
    let w = smoothstep(0.35, 0.5, dot(radial, in.normal));
    let dir = normalize(mix(in.normal, radial, w));

    var moved = in;
    moved.pos = p + dir * disp;
    moved.normal = normalize(in.normal - tangential);
    var out = mesh_vertex(moved);
    out.data.w = disp / max(amp, 1e-4);
    return out;
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let view = normalize(scene.eye_time.xyz - in.world);
    let n0 = normalize(in.normal);
    let n = select(-n0, n0, dot(n0, view) > 0.0);
    let k = in.data.w;
    let hue = 0.5 + 0.5 * cos(6.28318 * (in.params.w + k * 0.6 + vec3<f32>(0.0, 0.33, 0.67)));
    let base = hue * hue;

    let half_vec = normalize(view + scene.dir_direction.xyz);
    let spec = pow(max(dot(n, half_vec), 0.0), 90.0) * 1.5;
    let rim = pow(1.0 - max(dot(n, view), 0.0), 3.0);
    let col = base * scene_light(in.world, n) + vec3<f32>(spec) + base * rim * 1.2;
    return vec4<f32>(col, 1.0);
}
