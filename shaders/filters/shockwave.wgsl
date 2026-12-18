// Shockwave: an expanding ring that refracts the image, with a coloured fringe on
// its edge. In a game, set `center` to the explosion and drive `progress` per hit;
// here it repeats every `period` seconds.

struct Params {
    center_x: f32,
    center_y: f32,
    period: f32,
    strength: f32,
};
@group(1) @binding(0) var<uniform> params: Params;

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let aspect = post.size.x / post.size.y;
    let progress = fract(post.time / max(params.period, 0.1));
    let radius = progress * 1.2;
    let width = 0.12;

    let d = (in.uv - vec2<f32>(params.center_x, params.center_y)) * vec2<f32>(aspect, 1.0);
    let dist = length(d);
    let x = (dist - radius) / width;
    // A dent with smooth flanks: positive just outside the front, negative behind it.
    let profile = select(0.0, -x * exp(-x * x * 4.0), abs(x) < 1.5);
    let fade = 1.0 - progress;
    let dir = d / max(dist, 1e-4) / vec2<f32>(aspect, 1.0);
    let off = dir * profile * params.strength * 0.05 * fade;

    let r = textureSampleLevel(input_tex, linear_sampler, in.uv - off * 1.15, 0.0).r;
    let g = textureSampleLevel(input_tex, linear_sampler, in.uv - off, 0.0).g;
    let b = textureSampleLevel(input_tex, linear_sampler, in.uv - off * 0.85, 0.0).b;
    let flash = exp(-x * x * 8.0) * fade * 0.25 * params.strength;
    return vec4<f32>(vec3<f32>(r, g, b) + flash * vec3<f32>(0.8, 0.9, 1.0), 1.0);
}
