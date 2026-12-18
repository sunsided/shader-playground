// Lens: barrel distortion, chromatic aberration (red and blue bent by different
// amounts) and a soft vignette, like a cheap wide-angle camera.

struct Params {
    distortion: f32,
    aberration: f32,
    vignette: f32,
    zoom: f32,
};
@group(1) @binding(0) var<uniform> params: Params;

fn barrel(uv: vec2<f32>, k: f32) -> vec2<f32> {
    let c = uv - 0.5;
    let r2 = dot(c, c);
    return 0.5 + c * (1.0 + k * r2) / params.zoom;
}

fn sample_inside(uv: vec2<f32>) -> vec3<f32> {
    let inside = all(uv >= vec2<f32>(0.0)) && all(uv <= vec2<f32>(1.0));
    return select(vec3<f32>(0.0), textureSampleLevel(input_tex, linear_sampler, uv, 0.0).rgb, inside);
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let k = params.distortion;
    let ca = params.aberration * 0.1;
    let r = sample_inside(barrel(in.uv, k + ca)).r;
    let g = sample_inside(barrel(in.uv, k)).g;
    let b = sample_inside(barrel(in.uv, k - ca)).b;

    let c = in.uv - 0.5;
    let vig = 1.0 - params.vignette * smoothstep(0.2, 0.8, length(c * vec2<f32>(1.0, post.size.y / post.size.x) * 1.4));
    return vec4<f32>(vec3<f32>(r, g, b) * vig, 1.0);
}
