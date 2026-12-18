// Neon wireframe: glossy dark panels with glowing quad edges and energy pulses running
// along them. The edges come from barycentric coordinates the mesh carries in `data.xyz`
// (`data.y` is 0 on each quad's diagonal, which is left out), so lines stay crisp at any
// distance.
// params: x = pulse speed, y = line width in pixels, z = glow, w = hue.

fn neon(hue: f32) -> vec3<f32> {
    let c = 0.5 + 0.5 * cos(6.28318 * (hue + vec3<f32>(0.0, 0.33, 0.67)));
    return c * c * 1.5;
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let t = scene.eye_time.w * in.params.x;
    let bary = vec2<f32>(in.data.x, in.data.z);
    // Distance to the nearest drawn edge in pixels.
    let px = bary / max(fwidth(bary), vec2<f32>(1e-6));
    let d = min(px.x, px.y);
    let core = 1.0 - smoothstep(in.params.y * 0.5, in.params.y * 0.5 + 1.0, d);
    let halo = exp(-d / (in.params.y * 1.5)) * in.params.z * 0.35;

    let pulse = pow(0.5 + 0.5 * sin(in.world.y * 6.0 - t * 4.0 + in.world.x * 2.0), 8.0);
    let line_col = neon(in.params.w + in.world.y * 0.1);

    let view = normalize(scene.eye_time.xyz - in.world);
    let n0 = normalize(in.normal);
    let n = select(-n0, n0, dot(n0, view) > 0.0);
    let panel = vec3<f32>(0.01, 0.012, 0.02) * scene_light(in.world, n)
        + vec3<f32>(0.15) * pow(max(dot(reflect(-view, n), scene.dir_direction.xyz), 0.0), 40.0);
    let col = panel + line_col * (core * (1.0 + pulse * 3.0) + halo * (0.3 + pulse));
    return vec4<f32>(col, 1.0);
}
