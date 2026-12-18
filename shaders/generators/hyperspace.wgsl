// Hyperspace: star layers rushing toward the camera, smeared into streaks by
// sampling each layer several times along the direction of flight.

struct Params {
    speed: f32,
    density: f32,
    streak: f32,
    tint: f32,
};
@group(1) @binding(0) var<uniform> params: Params;

// Backgrounds sit behind the game: whatever the game drew (alpha > 0) stays on top. Clear
// with alpha 0 (`painter.clear([0.0; 4])`) and draw the foreground as usual.
fn over_scene(col: vec3<f32>, uv: vec2<f32>) -> vec4<f32> {
    let scene = textureSampleLevel(input_tex, linear_sampler, uv, 0.0);
    return vec4<f32>(mix(col, scene.rgb, scene.a), 1.0);
}

// Integer PCG hash on the float's bits: no stripes or precision loss at large
// coordinates, unlike the classic `fract(sin(x) * 43758.5)` and `fract(p * k)` hashes.
fn pcg2d(v0: vec2<u32>) -> vec2<u32> {
    var v = v0 * 1664525u + 1013904223u;
    v.x += v.y * 1664525u;
    v.y += v.x * 1664525u;
    v = v ^ (v >> vec2<u32>(16u));
    v.x += v.y * 1664525u;
    v.y += v.x * 1664525u;
    v = v ^ (v >> vec2<u32>(16u));
    return v;
}

fn hash21(p: vec2<f32>) -> f32 {
    return f32(pcg2d(bitcast<vec2<u32>>(p)).x) / 4294967295.0;
}

// One layer of stars at depth `z` (0 = far, 1 = at the camera).
fn stars(uv: vec2<f32>, z: f32, seed: f32) -> vec3<f32> {
    let scale = mix(30.0, 0.6, z);
    let p = uv * scale + seed * 17.0;
    let cell = floor(p);
    let h = hash21(cell + seed);
    if h > params.density * 0.3 {
        return vec3<f32>(0.0);
    }
    // Star and halo stay inside their cell (centre within 0.25..0.75, halo below 0.25),
    // so nothing is clipped at cell borders.
    let pos = vec2<f32>(hash21(cell + 1.3), hash21(cell + 4.7)) * 0.5 + 0.25;
    let d = length(fract(p) - pos);
    let size = 0.02 + 0.04 * z;
    let glow = smoothstep(size, 0.0, d) + 0.15 * smoothstep(min(size * 4.0, 0.24), 0.0, d);
    let fade = smoothstep(0.0, 0.3, z) * smoothstep(1.0, 0.85, z);
    let col = mix(vec3<f32>(0.6, 0.8, 1.0), vec3<f32>(1.0, 0.6, 0.9), fract(h * 13.0) * params.tint);
    return col * glow * fade;
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let aspect = post.size.x / post.size.y;
    let uv = (in.uv - 0.5) * vec2<f32>(aspect, 1.0);
    let t = post.time * params.speed * 0.25;

    var col = vec3<f32>(0.0);
    let layers = 8;
    for (var i = 0; i < layers; i++) {
        let fi = f32(i) / f32(layers);
        for (var s = 0; s < 6; s++) {
            let lag = f32(s) * 0.004 * params.streak;
            let z = fract(fi + t - lag);
            col += stars(uv, z, fi) * (1.0 - f32(s) / 6.0);
        }
    }

    let glow = vec3<f32>(0.05, 0.08, 0.2) * smoothstep(0.6, 0.0, length(uv));
    return over_scene(col * 0.6 + glow, in.uv);
}
