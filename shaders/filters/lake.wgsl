// Lake: everything below the horizon becomes water mirroring what's above it, with
// rippling, darkening toward the viewer and glints. It reads the image it is given, so it
// composes with any background (sky, aurora, synthwave) or the game itself.

struct Params {
    horizon: f32,
    ripples: f32,
    speed: f32,
    darkness: f32,
};
@group(1) @binding(0) var<uniform> params: Params;

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let above = textureSampleLevel(input_tex, linear_sampler, in.uv, 0.0);
    let depth = in.uv.y - params.horizon;
    if depth <= 0.0 {
        return above;
    }

    // Waves shrink toward the horizon (perspective): scale ripple frequency by 1/depth.
    let t = post.time * params.speed;
    let z = 1.0 / max(depth, 0.002);
    let wave = sin(z * 2.0 + t * 2.0 + sin(in.uv.x * 30.0 + t) * 0.5) * 0.6
        + sin(z * 3.7 - t * 1.3 + in.uv.x * 50.0) * 0.4;
    let offset = vec2<f32>(wave * 0.004, wave * 0.012 * depth) * params.ripples;
    let mirror = vec2<f32>(in.uv.x, params.horizon - depth) + offset;
    let reflected = textureSampleLevel(input_tex, linear_sampler, clamp(mirror, vec2<f32>(0.0), vec2<f32>(1.0)), 0.0).rgb;

    // Fresnel-ish: more reflective near the horizon, darker water close by.
    let fresnel = mix(1.0, 0.35, smoothstep(0.0, 0.5, depth));
    let water = vec3<f32>(0.01, 0.03, 0.04);
    var col = mix(water, reflected, fresnel * (1.0 - params.darkness * smoothstep(0.0, 0.6, depth)));
    // Glints where waves catch bright light.
    let lum = dot(reflected, vec3<f32>(0.2126, 0.7152, 0.0722));
    col += vec3<f32>(smoothstep(0.7, 1.0, wave) * lum * 0.6 * params.ripples);
    // A thin bright line where water meets land.
    col += reflected * exp(-depth * 400.0) * 0.3;
    return vec4<f32>(col, 1.0);
}
