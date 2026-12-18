// Painterly: a Kuwahara filter. Each pixel takes the mean of whichever of its four
// neighbouring quadrants is the most uniform, flattening texture into brush strokes
// while keeping edges sharp.

struct Params {
    radius: f32,
    sharpness: f32,
    saturation: f32,
    _pad: f32,
};
@group(1) @binding(0) var<uniform> params: Params;

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let r = i32(clamp(params.radius, 1.0, 7.0));
    let texel = 1.0 / post.size;
    var means = array<vec3<f32>, 4>();
    var vars = array<f32, 4>();
    let corners = array<vec2<i32>, 4>(vec2<i32>(-1, -1), vec2<i32>(1, -1), vec2<i32>(-1, 1), vec2<i32>(1, 1));

    for (var q = 0; q < 4; q++) {
        var sum = vec3<f32>(0.0);
        var sum2 = vec3<f32>(0.0);
        for (var y = 0; y <= r; y++) {
            for (var x = 0; x <= r; x++) {
                let off = vec2<f32>(vec2<i32>(x, y) * corners[q]) * texel;
                let c = textureSampleLevel(input_tex, nearest_sampler, in.uv + off, 0.0).rgb;
                sum += c;
                sum2 += c * c;
            }
        }
        let n = f32((r + 1) * (r + 1));
        let mean = sum / n;
        let v = sum2 / n - mean * mean;
        means[q] = mean;
        // Rounding can push the variance slightly below zero; pow() of that is NaN.
        vars[q] = max(v.r + v.g + v.b, 0.0);
    }

    // Soft minimum: weight quadrants by inverse variance, `sharpness` sets how hard.
    var acc = vec3<f32>(0.0);
    var wsum = 0.0;
    for (var q = 0; q < 4; q++) {
        let w = 1.0 / (1.0 + pow(vars[q] * 255.0, params.sharpness));
        acc += means[q] * w;
        wsum += w;
    }
    let col = acc / wsum;
    let l = dot(col, vec3<f32>(0.2126, 0.7152, 0.0722));
    return vec4<f32>(mix(vec3<f32>(l), col, params.saturation), 1.0);
}
