// Film: animated grain, sepia toning, gate weave, brightness flicker and the odd
// vertical scratch. Grain is added in display space so it stays visible in shadows.

struct Params {
    grain: f32,
    sepia: f32,
    flicker: f32,
    scratches: f32,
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

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let frame = floor(post.time * 24.0);
    let weave = vec2<f32>(hash21(vec2<f32>(frame, 1.0)) - 0.5, hash21(vec2<f32>(frame, 2.0)) - 0.5) * 0.002;
    var col = textureSampleLevel(input_tex, linear_sampler, in.uv + weave, 0.0).rgb;

    let lum = dot(col, vec3<f32>(0.2126, 0.7152, 0.0722));
    let toned = lum * vec3<f32>(1.2, 1.0, 0.75);
    col = mix(col, toned, params.sepia);
    col *= 1.0 + params.flicker * 0.15 * (hash21(vec2<f32>(frame, 3.0)) - 0.5);

    // Grain in display space.
    var disp = sqrt(max(col, vec3<f32>(0.0)));
    disp += (hash21(in.uv * post.size + frame) - 0.5) * params.grain * 0.25;

    // A scratch appears on some frames at a random column.
    let sx = hash21(vec2<f32>(frame, 4.0));
    let show = step(1.0 - params.scratches * 0.5, hash21(vec2<f32>(frame, 5.0)));
    let scratch = show * smoothstep(1.5, 0.0, abs(in.uv.x - sx) * post.size.x);
    disp = mix(disp, vec3<f32>(0.9, 0.85, 0.7), scratch * 0.6);

    let c = in.uv - 0.5;
    disp *= 1.0 - 0.5 * dot(c, c) * 2.0;
    return vec4<f32>(disp * disp, 1.0);
}
