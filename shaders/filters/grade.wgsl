// Grade: exposure, contrast, saturation, white balance and a filmic curve. The
// "make it look finished" pass; put it last in the chain.

struct Params {
    exposure: f32,
    contrast: f32,
    saturation: f32,
    temperature: f32,
    tint: f32,
    filmic: f32,
    _pad0: f32,
    _pad1: f32,
};
@group(1) @binding(0) var<uniform> params: Params;

// Narkowicz's fit of the ACES filmic curve.
fn aces(x: vec3<f32>) -> vec3<f32> {
    return clamp((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14), vec3<f32>(0.0), vec3<f32>(1.0));
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    var c = textureSampleLevel(input_tex, linear_sampler, in.uv, 0.0).rgb;
    c *= exp2(params.exposure);
    c *= vec3<f32>(1.0 + params.temperature * 0.2, 1.0 + params.tint * 0.1, 1.0 - params.temperature * 0.2);

    let l = dot(c, vec3<f32>(0.2126, 0.7152, 0.0722));
    c = max(mix(vec3<f32>(l), c, params.saturation), vec3<f32>(0.0));

    // Contrast around mid grey (0.18 in linear light), in log space.
    c = 0.18 * pow(c / 0.18 + 1e-5, vec3<f32>(params.contrast));
    c = mix(c, aces(c), params.filmic);
    return vec4<f32>(c, 1.0);
}
