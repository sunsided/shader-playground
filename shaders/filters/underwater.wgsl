// Underwater: layered sine waves bend the image, a blue-green depth tint and
// god-ray shimmer sit on top. Also usable as heat haze with `tint` at 0.

struct Params {
    strength: f32,
    speed: f32,
    tint: f32,
    rays: f32,
};
@group(1) @binding(0) var<uniform> params: Params;

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let t = post.time * params.speed;
    let p = in.uv * post.size / post.size.y;
    let wave = vec2<f32>(
        sin(p.y * 18.0 + t * 2.1) + 0.5 * sin(p.y * 37.0 - t * 3.3 + p.x * 9.0),
        cos(p.x * 15.0 + t * 1.7) + 0.5 * cos(p.x * 31.0 + t * 2.9 - p.y * 7.0),
    );
    let uv = in.uv + wave * params.strength * 0.002;
    var col = textureSampleLevel(input_tex, linear_sampler, uv, 0.0).rgb;

    let depth_tint = vec3<f32>(0.15, 0.55, 0.65);
    col = mix(col, col * depth_tint + vec3<f32>(0.0, 0.02, 0.04), params.tint);

    // Slanted light shafts that sway with the surface.
    let x = p.x + 0.3 * p.y;
    let shafts = pow(0.5 + 0.5 * sin(x * 9.0 + sin(t * 0.7) * 2.0), 8.0) * pow(0.5 + 0.5 * sin(x * 23.0 - t), 4.0);
    col += vec3<f32>(0.4, 0.8, 0.9) * shafts * (1.0 - in.uv.y) * params.rays * 0.3;
    return vec4<f32>(col, 1.0);
}
