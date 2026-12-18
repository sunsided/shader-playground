// Hologram: a see-through projection with a fresnel rim, scanlines crawling up in world
// space, a bright sweep band and random flicker. Use `MaterialBlend::Transparent`.
// params: x = speed, y = scanlines per world unit, z = rim sharpness, w = flicker.

fn holo_hash(x: f32) -> f32 {
    var v = bitcast<u32>(x) * 747796405u + 2891336453u;
    v = ((v >> ((v >> 28u) + 4u)) ^ v) * 277803737u;
    return f32((v >> 22u) ^ v) / 4294967295.0;
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let t = scene.eye_time.w * in.params.x;
    let n = normalize(in.normal);
    let view = normalize(scene.eye_time.xyz - in.world);
    // Both sides are drawn, so take the angle to whichever side faces the eye.
    let rim = pow(1.0 - abs(dot(n, view)), in.params.z);

    let band = abs(fract(in.world.y * in.params.y * 0.5 - t * 0.5) * 2.0 - 1.0);
    let lines = 0.45 + 0.55 * smoothstep(0.35, 0.65, band);
    let sweep_y = fract(t * 0.25) * 3.0 - 1.5;
    let sweep = exp(-(in.world.y - sweep_y) * (in.world.y - sweep_y) * 40.0);
    let flicker = 1.0 - in.params.w * 0.7 * step(0.85, holo_hash(floor(t * 12.0)));

    let tint = in.color.rgb * vec3<f32>(0.1, 0.75, 1.0);
    let col = tint * (0.3 + rim * 1.8) * lines + vec3<f32>(0.6, 0.9, 1.0) * sweep;
    let alpha = clamp((0.12 + rim * 0.9) * lines + sweep * 0.5, 0.0, 1.0) * flicker;
    return vec4<f32>(col * flicker, alpha);
}
