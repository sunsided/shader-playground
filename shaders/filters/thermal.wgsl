// Thermal: luminance mapped to an infrared camera palette (black, blue, magenta,
// orange, white), with sensor noise and a slightly blurry, low-resolution read-out.

struct Params {
    gain: f32,
    noise: f32,
    resolution: f32,
    night_vision: f32,
};
@group(1) @binding(0) var<uniform> params: Params;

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

fn ironbow(t: f32) -> vec3<f32> {
    let x = clamp(t, 0.0, 1.0);
    let stops = array<vec3<f32>, 5>(
        vec3<f32>(0.0, 0.0, 0.02),
        vec3<f32>(0.1, 0.0, 0.5),
        vec3<f32>(0.8, 0.05, 0.45),
        vec3<f32>(1.0, 0.55, 0.0),
        vec3<f32>(1.0, 1.0, 0.85),
    );
    let f = x * 4.0;
    let i = u32(min(floor(f), 3.0));
    return mix(stops[i], stops[i + 1u], f - f32(i));
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let cells = post.size / max(params.resolution, 1.0);
    let uv = (floor(in.uv * cells) + 0.5) / cells;
    let c = textureSampleLevel(input_tex, linear_sampler, uv, 0.0).rgb;
    let heat = sqrt(dot(c, vec3<f32>(0.3, 0.5, 0.2))) * params.gain;
    let n = (hash21(in.uv * post.size + fract(post.time) * 100.0) - 0.5) * params.noise * 0.2;

    let thermal = ironbow(heat + n);
    let scan = 0.85 + 0.15 * sin(in.uv.y * post.size.y * 1.5);
    let nv = vec3<f32>(0.1, 1.0, 0.2) * (heat + n) * scan;
    let col = mix(thermal, nv, params.night_vision);
    let c2 = in.uv - 0.5;
    return vec4<f32>(col * col * (1.0 - 1.5 * dot(c2, c2)), 1.0);
}
