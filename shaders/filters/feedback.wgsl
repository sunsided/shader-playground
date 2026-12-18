// Feedback: blends each frame with the previous output, zoomed and rotated a little,
// for motion trails and dreamy tunnels. Needs `ShaderEffect::with_history()`; history
// is the previous output of the whole stage, so effects after this one feed back too.

struct Params {
    decay: f32,
    zoom: f32,
    rotate: f32,
    hue_drift: f32,
};
@group(1) @binding(0) var<uniform> params: Params;

fn hue_rotate(c: vec3<f32>, a: f32) -> vec3<f32> {
    let k = vec3<f32>(0.57735);
    let ca = cos(a);
    return c * ca + cross(k, c) * sin(a) + k * dot(k, c) * (1.0 - ca);
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let aspect = post.size.x / post.size.y;
    var p = (in.uv - 0.5) * vec2<f32>(aspect, 1.0);
    let a = params.rotate * 0.01;
    p = mat2x2<f32>(cos(a), -sin(a), sin(a), cos(a)) * p;
    p /= 1.0 + params.zoom * 0.01;
    let huv = p / vec2<f32>(aspect, 1.0) + 0.5;

    let cur = textureSampleLevel(input_tex, linear_sampler, in.uv, 0.0).rgb;
    let prev = hue_rotate(textureSampleLevel(history_tex, linear_sampler, huv, 0.0).rgb, params.hue_drift * 0.05);
    return vec4<f32>(max(cur, prev * params.decay), 1.0);
}
