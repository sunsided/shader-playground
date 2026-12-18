// Fire: fractal noise scrolling upward, thinned with height and mapped through a
// black-body ramp (black, red, orange, yellow, white).

struct Params {
    speed: f32,
    height: f32,
    turbulence: f32,
    heat: f32,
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
fn pcg2d(v0: vec2<u32>) -> vec2<u32> {
    var v = v0 * 1664525u + 1013904223u;
    v.x += v.y * 1664525u;
    v.y += v.x * 1664525u;
    v = v ^ (v >> vec2<u32>(16u));
    v.x += v.y * 1664525u;
    v.y += v.x * 1664525u;
    v = v ^ (v >> vec2<u32>(16u));
    return v;
}

fn hash21(p: vec2<f32>) -> f32 {
    return f32(pcg2d(bitcast<vec2<u32>>(p)).x) / 4294967295.0;
}

fn noise(p: vec2<f32>) -> f32 {
    let i = floor(p);
    let f = fract(p);
    let u = f * f * (3.0 - 2.0 * f);
    return mix(
        mix(hash21(i), hash21(i + vec2<f32>(1.0, 0.0)), u.x),
        mix(hash21(i + vec2<f32>(0.0, 1.0)), hash21(i + vec2<f32>(1.0, 1.0)), u.x),
        u.y,
    );
}

fn fbm(p0: vec2<f32>) -> f32 {
    var p = p0;
    var amp = 0.5;
    var sum = 0.0;
    for (var i = 0; i < 5; i++) {
        sum += amp * noise(p);
        p = p * 2.03 + vec2<f32>(3.1, 1.7);
        amp *= 0.5;
    }
    return sum;
}

fn black_body(t: f32) -> vec3<f32> {
    let x = clamp(t, 0.0, 1.0);
    return vec3<f32>(
        smoothstep(0.1, 0.45, x),
        smoothstep(0.35, 0.8, x) * 0.85,
        smoothstep(0.7, 1.0, x) * 0.7,
    ) * (x * 2.5);
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let aspect = post.size.x / post.size.y;
    let p = vec2<f32>((in.uv.x - 0.5) * aspect, 1.0 - in.uv.y);
    let t = post.time * params.speed;

    let q = vec2<f32>(p.x * 3.0, p.y * 2.0 - t * 1.6);
    let warp = vec2<f32>(fbm(q + vec2<f32>(0.0, t * 0.4)), fbm(q + vec2<f32>(5.2, t * 0.3)));
    let n = fbm(q + params.turbulence * warp);

    // Flames rise from a wide base and thin out toward `height`.
    let shape = 1.0 - p.y / max(params.height, 0.05) - abs(p.x) * 0.35;
    let heat = n * 1.4 * shape * params.heat;
    let col = black_body(heat);
    return over_scene(col, in.uv);
}
