// Tilt-shift: sharp in a horizontal band, increasingly blurred above and below, with a
// saturation boost, so any scene looks like a miniature model. The blur is a jittered
// disc of 32 taps, radius growing with distance from the band.

struct Params {
    focus: f32,
    band: f32,
    blur: f32,
    saturation: f32,
};
@group(1) @binding(0) var<uniform> params: Params;

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let dist = max(abs(in.uv.y - params.focus) - params.band * 0.5, 0.0);
    let radius = smoothstep(0.0, 0.35, dist) * params.blur;
    let texel = 1.0 / post.size;
    let jitter = fract(52.9829189 * fract(dot(in.pos.xy, vec2<f32>(0.06711056, 0.00583715)))) * 6.28318;

    var acc = vec3<f32>(0.0);
    let taps = 32;
    for (var i = 0; i < taps; i++) {
        let fi = f32(i) + 0.5;
        let r = sqrt(fi / f32(taps)) * radius;
        let a = fi * 2.39996 + jitter;
        acc += textureSampleLevel(input_tex, linear_sampler, in.uv + vec2<f32>(cos(a), sin(a)) * r * texel, 0.0).rgb;
    }
    var col = acc / f32(taps);
    let l = dot(col, vec3<f32>(0.2126, 0.7152, 0.0722));
    col = max(mix(vec3<f32>(l), col, params.saturation), vec3<f32>(0.0));
    return vec4<f32>(col, 1.0);
}
