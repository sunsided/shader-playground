// Digital rain: columns of procedural 5x7 glyphs falling at their own speed, each
// with a bright head and a fading tail. Glyphs flicker as the rain passes.

struct Params {
    speed: f32,
    cell: f32,
    tail: f32,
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

// Pixel `px` (0..5, 0..7) of a random glyph: a mirrored bit pattern, reads as alien script.
fn glyph(seed: f32, px: vec2<f32>) -> f32 {
    let x = min(px.x, 4.0 - px.x);
    let bit = hash21(vec2<f32>(x, px.y) + seed * 13.1);
    return step(0.5, bit);
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let pix = in.uv * post.size;
    let cell = vec2<f32>(params.cell, params.cell * 1.4);
    let id = floor(pix / cell);
    let local = fract(pix / cell);

    let col_speed = 4.0 + 10.0 * hash11(id.x);
    let offset = hash11(id.x + 17.0) * 200.0;
    let rows = post.size.y / cell.y;
    let head = fract((post.time * params.speed * col_speed + offset) / (rows + params.tail * 2.0)) * (rows + params.tail * 2.0);
    let behind = head - id.y;
    let lit = select(0.0, exp(-behind / params.tail), behind >= 0.0);

    let flicker = floor(post.time * (2.0 + 6.0 * hash11(id.x + id.y)));
    let px = floor(local * vec2<f32>(6.0, 8.0)) - vec2<f32>(0.5, 0.5);
    let inside = step(0.0, px.x) * step(px.x, 4.0) * step(0.0, px.y) * step(px.y, 6.0);
    let g = glyph(hash21(id) + flicker * 0.01, px) * inside;

    let tint = 0.5 + 0.5 * cos(6.28318 * (params.hue + vec3<f32>(0.33, 0.0, 0.67)));
    let green = tint * tint;
    let is_head = smoothstep(1.0, 0.0, behind) * step(0.0, behind);
    let col = g * (green * lit + vec3<f32>(0.8, 1.0, 0.9) * is_head);
    return over_scene(col, in.uv);
}
