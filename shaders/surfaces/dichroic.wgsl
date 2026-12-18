// Dichroic glass: every face carries its own interference coating, so each side shows a
// different colour, and that colour slides along the spectrum as the viewing angle
// changes. Light passing through is the complement of what reflects, so where faces
// overlap the colours mix. On curved shapes the coating follows the normal's axis.
// Use `MaterialBlend::Transparent`.
// params: x = coating thickness, y = angle shift, z = reflectivity, w = opacity.

// Coating per face: a thickness offset chosen by the axis and sign of the normal.
fn coating(n: vec3<f32>) -> f32 {
    let a = abs(n);
    var axis = 0.0;
    if a.y > a.x && a.y > a.z {
        axis = 2.0;
    } else if a.z > a.x {
        axis = 4.0;
    }
    let side = select(0.0, 1.0, (axis == 0.0 && n.x < 0.0) || (axis == 2.0 && n.y < 0.0) || (axis == 4.0 && n.z < 0.0));
    return (axis + side) * 0.17;
}

// Reflected colour of a thin film of `thickness` (micrometres) at incidence cosine `c`.
fn film(thickness: f32, c: f32) -> vec3<f32> {
    let n_film = 1.9;
    let cos_t = sqrt(1.0 - (1.0 - c * c) / (n_film * n_film));
    let path = 2.0 * n_film * thickness * cos_t;
    let k = 0.5 + 0.5 * cos(6.28318 * path / vec3<f32>(0.65, 0.53, 0.45));
    return k * k * k;
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let view = normalize(scene.eye_time.xyz - in.world);
    let n0 = normalize(in.normal);
    let front = dot(n0, view) > 0.0;
    let n = select(-n0, n0, front);
    let c = max(dot(n, view), 0.0);

    // Grazing views see a thinner-looking coating: the angle shift.
    let thickness = in.params.x + coating(n0) + (1.0 - c) * in.params.y * 0.3;
    let reflected = film(thickness, mix(1.0, c, in.params.y));
    let transmitted = vec3<f32>(1.0) - reflected;

    let fresnel = 0.1 + 0.9 * pow(1.0 - c, 4.0);
    let half_vec = normalize(view + scene.dir_direction.xyz);
    let spec = pow(max(dot(n, half_vec), 0.0), 200.0) * 4.0;
    // Front faces show the reflection; back faces, seen through the front, the transmission.
    let tint = select(transmitted * 0.8, reflected * 1.6, front);
    let col = tint * (0.4 + in.params.z * (0.6 + fresnel)) + vec3<f32>(spec);
    let edge = 1.0 - smoothstep(0.0, 0.03, min(min(in.data.x, in.data.y), in.data.z)) * in.data.w;
    let alpha = clamp(in.params.w + fresnel * 0.4 + spec + edge * 0.2, 0.0, 1.0);
    return vec4<f32>(col, alpha);
}
