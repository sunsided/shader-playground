// Glitch: blocks of the image jump sideways, channels split, lines tear, all in short
// random bursts. Good for hit reactions, teleports and "signal lost" moments.

struct Params {
    intensity: f32,
    blocks: f32,
    rate: f32,
    split: f32,
};
@group(1) @binding(0) var<uniform> params: Params;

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

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let tick = floor(post.time * params.rate);
    // Only some ticks glitch; the rest show the clean image.
    let burst = step(1.0 - 0.5 * params.intensity, hash21(vec2<f32>(tick, 0.7)));

    let grid = vec2<f32>(params.blocks, params.blocks * 2.5);
    let block = floor(in.uv * grid);
    let h = hash21(block + tick);
    let shift = select(0.0, (hash21(block.yy + tick) - 0.5) * 0.2, h > 0.85) * burst * params.intensity;

    let line = floor(in.uv.y * post.size.y / 2.0);
    let tear = (hash21(vec2<f32>(line, tick)) - 0.5) * 0.02 * step(0.97, hash21(vec2<f32>(line * 0.1, tick))) * burst;

    let uv = vec2<f32>(fract(in.uv.x + shift + tear), in.uv.y);
    let s = params.split * 0.01 * (0.3 + burst) * params.intensity;
    let r = textureSampleLevel(input_tex, nearest_sampler, uv + vec2<f32>(s, 0.0), 0.0).r;
    let g = textureSampleLevel(input_tex, nearest_sampler, uv, 0.0).g;
    let b = textureSampleLevel(input_tex, nearest_sampler, uv - vec2<f32>(s, 0.0), 0.0).b;

    var col = vec3<f32>(r, g, b);
    // Inverted blocks, rarely.
    let invert = step(0.97, h) * burst;
    col = mix(col, vec3<f32>(1.0) - col, invert);
    return vec4<f32>(col, 1.0);
}
