// Aurora: glowing curtains over a starry sky and a mountain silhouette.
// Each curtain is a noise-bent line, brightened by vertical streaks.

struct Params {
    speed: f32,
    intensity: f32,
    curtains: f32,
    hue: f32,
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

fn hash11(x: f32) -> f32 {
    return f32(pcg2d(vec2<u32>(bitcast<u32>(x), 0x9e3779b9u)).x) / 4294967295.0;
}

fn hash21(p: vec2<f32>) -> f32 {
    return f32(pcg2d(bitcast<vec2<u32>>(p)).x) / 4294967295.0;
}

fn noise1(x: f32) -> f32 {
    let i = floor(x);
    let f = fract(x);
    return mix(hash11(i), hash11(i + 1.0), f * f * (3.0 - 2.0 * f));
}

fn ridge(x: f32) -> f32 {
    var h = 0.0;
    var amp = 0.5;
    var freq = 1.0;
    for (var i = 0; i < 5; i++) {
        h += amp * noise1(x * freq);
        freq *= 2.1;
        amp *= 0.5;
    }
    return h;
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let aspect = post.size.x / post.size.y;
    let p = vec2<f32>(in.uv.x * aspect, 1.0 - in.uv.y);
    let t = post.time * params.speed;

    // Sky: deep blue at the top fading to teal haze at the horizon.
    var col = mix(vec3<f32>(0.004, 0.02, 0.05), vec3<f32>(0.0005, 0.001, 0.008), p.y);

    // Stars.
    let cell = floor(in.uv * post.size / 2.5);
    let star = step(0.997, hash21(cell)) * (0.5 + 0.5 * sin(t * 3.0 + hash21(cell + 1.0) * 50.0));
    col += vec3<f32>(star * smoothstep(0.25, 0.6, p.y));

    // Curtains.
    let n = i32(params.curtains);
    for (var i = 0; i < n; i++) {
        let fi = f32(i);
        let base = 0.55 + 0.08 * fi;
        let bend = 0.12 * sin(p.x * 1.3 + t * 0.3 + fi * 2.0) + 0.06 * noise1(p.x * 3.0 + t * 0.5 + fi * 10.0);
        let y = p.y - base - bend;
        let band = exp(-max(y, 0.0) * 6.0) * smoothstep(-0.02, 0.0, y) * exp(min(y, 0.0) * 60.0);
        let streak = 0.4 + 0.6 * noise1(p.x * 40.0 + fi * 5.0 + t * 1.5);
        let green = vec3<f32>(0.1, 1.0, 0.45);
        let violet = vec3<f32>(0.6, 0.2, 1.0);
        let tint = mix(green, violet, clamp(y * 4.0 + params.hue, 0.0, 1.0));
        col += tint * band * streak * params.intensity * 0.35;
    }

    // Mountains, with the aurora's glow on their edge.
    let mountain = 0.12 + 0.18 * ridge(p.x * 1.5 + 3.0);
    let edge = smoothstep(0.004, 0.0, p.y - mountain);
    col = mix(col, vec3<f32>(0.002, 0.004, 0.008), edge);
    col += vec3<f32>(0.02, 0.12, 0.08) * exp(-abs(p.y - mountain) * 120.0) * params.intensity;
    return over_scene(col, in.uv);
}
