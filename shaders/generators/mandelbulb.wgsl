// Mandelbulb: the 3D power-n fractal, ray-marched with its distance estimate, coloured
// by an orbit trap and shaded with soft light, step-count occlusion and a rim glow.

struct Params {
    yaw: f32,
    pitch: f32,
    power: f32,
    glow: f32,
    hue: f32,
    // WebGL2 needs uniform blocks in whole 16-byte rows.
    _pad0: f32,
    _pad1: f32,
    _pad2: f32,
};
@group(1) @binding(0) var<uniform> params: Params;

// Backgrounds sit behind the game: whatever the game drew (alpha > 0) stays on top. Clear
// with alpha 0 (`painter.clear([0.0; 4])`) and draw the foreground as usual.
fn over_scene(col: vec3<f32>, uv: vec2<f32>) -> vec4<f32> {
    let scene = textureSampleLevel(input_tex, linear_sampler, uv, 0.0);
    return vec4<f32>(mix(col, scene.rgb, scene.a), 1.0);
}

// Integer PCG hash on the float's bits: no stripes or precision loss at large
// coordinates, unlike the classic `fract(sin(x) * 43758.5)` and `fract(p * k)` hashes.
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

// Distance estimate to the bulb and the orbit trap (closest approach to the origin).
fn bulb(p: vec3<f32>) -> vec2<f32> {
    var z = p;
    var dr = 1.0;
    var r = 0.0;
    var trap = 1e5;
    let n = params.power;
    for (var i = 0; i < 8; i++) {
        r = length(z);
        trap = min(trap, r);
        if r > 2.0 {
            break;
        }
        let theta = acos(clamp(z.z / r, -1.0, 1.0)) * n;
        let phi = atan2(z.y, z.x) * n;
        dr = pow(r, n - 1.0) * n * dr + 1.0;
        let zr = pow(r, n);
        z = zr * vec3<f32>(sin(theta) * cos(phi), sin(theta) * sin(phi), cos(theta)) + p;
    }
    return vec2<f32>(0.5 * log(max(r, 1e-6)) * r / dr, trap);
}

fn bulb_normal(p: vec3<f32>) -> vec3<f32> {
    let e = vec2<f32>(0.0008, 0.0);
    return normalize(vec3<f32>(
        bulb(p + e.xyy).x - bulb(p - e.xyy).x,
        bulb(p + e.yxy).x - bulb(p - e.yxy).x,
        bulb(p + e.yyx).x - bulb(p - e.yyx).x,
    ));
}

// View direction for heading `yaw` and downward tilt `pitch`, in radians: what a game
// passes in from its own camera.
fn view_dir(yaw: f32, pitch: f32) -> vec3<f32> {
    return vec3<f32>(cos(pitch) * sin(yaw), -sin(pitch), cos(pitch) * cos(yaw));
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let aspect = post.size.x / post.size.y;
    let uv = (in.uv - 0.5) * vec2<f32>(aspect, -1.0);
    let forward = view_dir(params.yaw, params.pitch);
    let ro = -forward * 3.1;
    let right = normalize(cross(vec3<f32>(0.0, 1.0, 0.0), forward));
    let up = cross(forward, right);
    let rd = normalize(forward * 1.8 + right * uv.x + up * uv.y);

    var dist = 0.0;
    var hit = false;
    var trap = 0.0;
    var steps = 0;
    for (var i = 0; i < 120; i++) {
        let d = bulb(ro + rd * dist);
        trap = d.y;
        steps = i;
        if d.x < 0.0006 * dist {
            hit = true;
            break;
        }
        dist += d.x;
        if dist > 6.0 {
            break;
        }
    }

    let bg = mix(vec3<f32>(0.01, 0.0, 0.03), vec3<f32>(0.05, 0.02, 0.1), in.uv.y);
    let glow = f32(steps) / 120.0;
    let tint = 0.5 + 0.5 * cos(6.28318 * (params.hue + vec3<f32>(0.0, 0.33, 0.67)));
    if !hit {
        return over_scene(bg + tint * tint * glow * glow * params.glow, in.uv);
    }

    let p = ro + rd * dist;
    let n = bulb_normal(p);
    let light = normalize(vec3<f32>(0.6, 0.7, -0.4));
    let base = 0.5 + 0.5 * cos(6.28318 * (params.hue + trap * 1.5 + vec3<f32>(0.0, 0.15, 0.3)));
    let diffuse = max(dot(n, light), 0.0);
    let spec = pow(max(dot(reflect(rd, n), light), 0.0), 32.0);
    let occlusion = 1.0 - glow;
    let rim = pow(1.0 - max(dot(n, -rd), 0.0), 3.0);
    let col = base * base * (0.08 + diffuse) * occlusion + vec3<f32>(spec * 0.6) + tint * rim * params.glow * 0.5;
    return over_scene(col, in.uv);
}
