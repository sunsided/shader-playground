// Glass: partial reflection and refraction, like a window or a lens. The refracted ray
// is traced per colour channel with slightly different indices (dispersion), so edges
// split into rainbows; Fresnel blends in the reflection. Both look into a procedural
// studio, and the surface stays part see-through to show the real scene behind.
// Use `MaterialBlend::Transparent`.
// params: x = index of refraction, y = dispersion, z = tint strength, w = opacity.

// The studio seen along direction `r`: floor, walls, light strips and a warm key light.
fn studio(r: vec3<f32>) -> vec3<f32> {
    var col = mix(vec3<f32>(0.03, 0.03, 0.035), vec3<f32>(0.18, 0.2, 0.25), smoothstep(-0.1, 0.6, r.y));
    let floor_grid = step(r.y, -0.05) * step(0.96, max(fract(r.x / r.y * 2.0), fract(r.z / r.y * 2.0)));
    col += vec3<f32>(0.25) * floor_grid;
    let a = atan2(r.z, r.x);
    col += vec3<f32>(3.0) * smoothstep(0.92, 0.97, cos(a * 3.0)) * smoothstep(0.0, 0.25, r.y) * smoothstep(0.85, 0.5, r.y);
    col += vec3<f32>(6.0, 5.0, 4.0) * pow(max(dot(r, normalize(vec3<f32>(0.6, 0.7, 0.4))), 0.0), 200.0);
    return col;
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let view = normalize(scene.eye_time.xyz - in.world);
    let n0 = normalize(in.normal);
    let front = dot(n0, view) > 0.0;
    let n = select(-n0, n0, front);
    let c = max(dot(n, view), 0.0);
    let ior = in.params.x;

    // Schlick Fresnel from the index of refraction.
    let f0 = pow((ior - 1.0) / (ior + 1.0), 2.0);
    let fresnel = f0 + (1.0 - f0) * pow(1.0 - c, 5.0);

    let spread = in.params.y * 0.04;
    let refracted = vec3<f32>(
        studio(refract(-view, n, 1.0 / (ior - spread))).r,
        studio(refract(-view, n, 1.0 / ior)).g,
        studio(refract(-view, n, 1.0 / (ior + spread))).b,
    );
    let reflected = studio(reflect(-view, n));
    let tint = mix(vec3<f32>(1.0), vec3<f32>(0.6, 0.9, 0.85), in.params.z);
    let col = mix(refracted * tint, reflected, fresnel);

    // See-through where light passes straight; solid at grazing angles and highlights.
    let highlight = max(max(reflected.r, reflected.g), reflected.b) * fresnel;
    let alpha = clamp(in.params.w + fresnel + highlight * 0.5, 0.0, 1.0);
    return vec4<f32>(col, alpha);
}
