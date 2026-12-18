// Glow: a single-pass bloom. Samples a golden-angle spiral around each pixel,
// keeps what is above `threshold` and adds it back. One pass, no extra targets, so it
// drops into any game; for big radii a downsampled multi-pass bloom is cheaper.

struct Params {
    threshold: f32,
    radius: f32,
    intensity: f32,
    warmth: f32,
};
@group(1) @binding(0) var<uniform> params: Params;

fn bright(c: vec3<f32>) -> vec3<f32> {
    let l = max(max(c.r, c.g), c.b);
    return c * smoothstep(params.threshold, params.threshold + 0.25, l);
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let base = textureSampleLevel(input_tex, linear_sampler, in.uv, 0.0).rgb;
    let texel = 1.0 / post.size;
    // Rotate the spiral per pixel (interleaved gradient noise): a fixed pattern would show
    // as ring-shaped copies of bright shapes; the jitter turns them into fine noise.
    let jitter = fract(52.9829189 * fract(dot(in.pos.xy, vec2<f32>(0.06711056, 0.00583715)))) * 6.28318;
    let samples = 48;
    var acc = vec3<f32>(0.0);
    var wsum = 0.0;
    for (var i = 0; i < samples; i++) {
        let fi = f32(i) + 0.5;
        let r = sqrt(fi / f32(samples)) * params.radius;
        let a = fi * 2.39996 + jitter;
        let off = vec2<f32>(cos(a), sin(a)) * r * texel;
        let w = exp(-2.0 * fi / f32(samples));
        acc += bright(textureSampleLevel(input_tex, linear_sampler, in.uv + off, 0.0).rgb) * w;
        wsum += w;
    }
    let bloom = acc / wsum * mix(vec3<f32>(1.0), vec3<f32>(1.2, 0.95, 0.7), params.warmth);
    return vec4<f32>(base + bloom * params.intensity, 1.0);
}
