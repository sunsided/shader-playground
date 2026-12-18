// Kaleidoscope: folds the image into mirrored wedges around the centre, slowly turning,
// with a zoom pulse. Set `mix` below 1 to keep part of the original under it.

struct Params {
    segments: f32,
    speed: f32,
    zoom: f32,
    blend: f32,
};
@group(1) @binding(0) var<uniform> params: Params;

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let aspect = post.size.x / post.size.y;
    let p = (in.uv - 0.5) * vec2<f32>(aspect, 1.0);
    let t = post.time * params.speed;

    let wedge = 6.28318 / max(round(params.segments), 2.0);
    var a = atan2(p.y, p.x) + t * 0.2;
    // Fold into one wedge and mirror every other one, so neighbours meet seamlessly.
    a = a - wedge * floor(a / wedge);
    a = abs(a - wedge * 0.5);
    let r = length(p) / (params.zoom * (1.0 + 0.08 * sin(t)));
    let q = vec2<f32>(cos(a), sin(a)) * r;
    let src = q / vec2<f32>(aspect, 1.0) + 0.5;
    // Mirror-repeat so the fold never reads outside the image.
    let m = abs(fract(src * 0.5) * 2.0 - 1.0);
    let folded = textureSampleLevel(input_tex, linear_sampler, 1.0 - m, 0.0).rgb;
    let original = textureSampleLevel(input_tex, linear_sampler, in.uv, 0.0).rgb;
    return vec4<f32>(mix(original, folded, params.blend), 1.0);
}
