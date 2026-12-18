// Nebula: fractal noise warped by itself twice (domain warping), over a star field.

struct Params {
    speed: f32,
    warp: f32,
    zoom: f32,
    stars: f32,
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
    let a = hash21(i);
    let b = hash21(i + vec2<f32>(1.0, 0.0));
    let c = hash21(i + vec2<f32>(0.0, 1.0));
    let d = hash21(i + vec2<f32>(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

fn fbm(p0: vec2<f32>) -> f32 {
    let rot = mat2x2<f32>(0.8, 0.6, -0.6, 0.8);
    var p = p0;
    var amp = 0.5;
    var sum = 0.0;
    for (var i = 0; i < 6; i++) {
        sum += amp * noise(p);
        p = rot * p * 2.02 + vec2<f32>(1.7, 9.2);
        amp *= 0.5;
    }
    return sum;
}

fn star_layer(p: vec2<f32>, density: f32) -> f32 {
    let cell = floor(p);
    let h = hash21(cell);
    let offset = vec2<f32>(hash21(cell + 7.1), hash21(cell + 3.3)) - 0.5;
    let d = length(fract(p) - 0.5 - offset * 0.7);
    let twinkle = 0.6 + 0.4 * sin(post.time * (2.0 + h * 4.0) + h * 40.0);
    return step(1.0 - density, h) * smoothstep(0.08, 0.0, d) * twinkle;
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let aspect = post.size.x / post.size.y;
    let p = (in.uv - 0.5) * vec2<f32>(aspect, 1.0) * params.zoom;
    let t = post.time * params.speed * 0.1;

    let q = vec2<f32>(fbm(p + vec2<f32>(0.0, t)), fbm(p + vec2<f32>(5.2, 1.3)));
    let r = vec2<f32>(
        fbm(p + params.warp * q + vec2<f32>(1.7, 9.2) + 1.5 * t),
        fbm(p + params.warp * q + vec2<f32>(8.3, 2.8) + 1.2 * t),
    );
    let f = fbm(p + params.warp * r);

    var col = mix(vec3<f32>(0.01, 0.01, 0.04), vec3<f32>(0.25, 0.02, 0.35), clamp(f * f * 3.0, 0.0, 1.0));
    col = mix(col, vec3<f32>(0.02, 0.25, 0.45), clamp(length(q) * 0.8 - 0.3, 0.0, 1.0));
    col = mix(col, vec3<f32>(1.0, 0.45, 0.15), clamp(r.x * r.x * 1.6 - 0.35, 0.0, 1.0) * f);
    col *= f * 2.2;

    let s = star_layer(in.uv * post.size / 3.0, 0.08 * params.stars)
          + star_layer(in.uv * post.size / 7.0 + 31.0, 0.05 * params.stars) * 1.5;
    col += vec3<f32>(s) * (1.0 - clamp(f * 1.3, 0.0, 1.0));
    return over_scene(col, in.uv);
}
