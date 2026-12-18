// Dither: pixelate, then quantize each channel with an 8x8 Bayer matrix. `handheld`
// maps the result onto a four-shade green screen palette.

struct Params {
    pixel: f32,
    levels: f32,
    handheld: f32,
    spread: f32,
};
@group(1) @binding(0) var<uniform> params: Params;

fn handheld_palette(v: f32) -> vec3<f32> {
    let shades = array<vec3<f32>, 4>(
        vec3<f32>(0.06, 0.22, 0.06),
        vec3<f32>(0.19, 0.38, 0.19),
        vec3<f32>(0.55, 0.67, 0.06),
        vec3<f32>(0.61, 0.74, 0.06),
    );
    let i = u32(clamp(v * 3.0 + 0.5, 0.0, 3.0));
    return shades[i];
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let px = max(params.pixel, 1.0);
    let cell = floor(in.uv * post.size / px);
    let uv = (cell + 0.5) * px / post.size;
    let col = textureSampleLevel(input_tex, nearest_sampler, uv, 0.0).rgb;

    // Dither in display space, where the eye sees steps evenly.
    let disp = sqrt(max(col, vec3<f32>(0.0)));
    // `bayer8` comes from the toolkit prelude (0..1); centre it on zero.
    let d = (bayer8(vec2<i32>(cell)) - 0.5) * params.spread;
    let levels = max(params.levels - 1.0, 1.0);
    let q = floor(disp * levels + 0.5 + d) / levels;

    let lum = dot(disp, vec3<f32>(0.299, 0.587, 0.114));
    let hand = handheld_palette(floor(lum * 3.0 + 0.5 + d) / 3.0);
    let out = mix(q * q, hand * hand, params.handheld);
    return vec4<f32>(out, 1.0);
}
