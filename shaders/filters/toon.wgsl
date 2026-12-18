// Toon: posterized colour bands plus dark ink outlines from a Sobel filter on
// luminance. The classic cel-shading pass for any 2D or 3D scene.

struct Params {
    bands: f32,
    edge: f32,
    thickness: f32,
    saturation: f32,
};
@group(1) @binding(0) var<uniform> params: Params;

fn luma(uv: vec2<f32>) -> f32 {
    let c = textureSampleLevel(input_tex, linear_sampler, uv, 0.0).rgb;
    return dot(sqrt(max(c, vec3<f32>(0.0))), vec3<f32>(0.299, 0.587, 0.114));
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let o = params.thickness / post.size;
    let tl = luma(in.uv + vec2<f32>(-o.x, -o.y));
    let tc = luma(in.uv + vec2<f32>(0.0, -o.y));
    let tr = luma(in.uv + vec2<f32>(o.x, -o.y));
    let ml = luma(in.uv + vec2<f32>(-o.x, 0.0));
    let mr = luma(in.uv + vec2<f32>(o.x, 0.0));
    let bl = luma(in.uv + vec2<f32>(-o.x, o.y));
    let bc = luma(in.uv + vec2<f32>(0.0, o.y));
    let br = luma(in.uv + vec2<f32>(o.x, o.y));
    let gx = -tl - 2.0 * ml - bl + tr + 2.0 * mr + br;
    let gy = -tl - 2.0 * tc - tr + bl + 2.0 * bc + br;
    let ink = smoothstep(params.edge, params.edge * 1.5, length(vec2<f32>(gx, gy)));

    let c = sqrt(max(textureSampleLevel(input_tex, linear_sampler, in.uv, 0.0).rgb, vec3<f32>(0.0)));
    let l = dot(c, vec3<f32>(0.299, 0.587, 0.114));
    let sat = mix(vec3<f32>(l), c, params.saturation);
    let banded = floor(sat * params.bands + 0.5) / params.bands;
    let out = mix(banded, vec3<f32>(0.02, 0.01, 0.03), ink);
    return vec4<f32>(out * out, 1.0);
}
