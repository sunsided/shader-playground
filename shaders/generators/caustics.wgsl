// Caustics: light patterns on a pool floor, from two Voronoi edge fields drifting
// against each other. The `min` of both keeps only bright crossing ridges.

struct Params {
    speed: f32,
    scale: f32,
    brightness: f32,
    depth: f32,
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

fn hash22(p: vec2<f32>) -> vec2<f32> {
    return vec2<f32>(pcg2d(bitcast<vec2<u32>>(p))) / 4294967295.0;
}

// Difference between the nearest and second nearest feature distance: 0 on cell borders.
fn cell_edges(p: vec2<f32>, t: f32) -> f32 {
    let i = floor(p);
    let f = fract(p);
    var d1 = 8.0;
    var d2 = 8.0;
    // 5x5: the second-nearest point can lie two cells away; 3x3 leaves seams at cell borders.
    for (var y = -2; y <= 2; y++) {
        for (var x = -2; x <= 2; x++) {
            let g = vec2<f32>(f32(x), f32(y));
            let o = 0.5 + 0.45 * sin(t + 6.28318 * hash22(i + g));
            let d = length(g + o - f);
            if d < d1 {
                d2 = d1;
                d1 = d;
            } else if d < d2 {
                d2 = d;
            }
        }
    }
    return d2 - d1;
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let aspect = post.size.x / post.size.y;
    let p = (in.uv - 0.5) * vec2<f32>(aspect, 1.0) * params.scale;
    let t = post.time * params.speed;

    let wobble = 0.15 * vec2<f32>(sin(p.y * 1.3 + t), cos(p.x * 1.1 + t * 0.8));
    let a = cell_edges(p + wobble, t);
    let b = cell_edges(p * 1.35 - wobble + 3.7, t * 1.3);
    let light = pow(smoothstep(0.3, 0.0, a) * smoothstep(0.35, 0.0, b), 1.2)
              + 0.35 * pow(smoothstep(0.15, 0.0, min(a, b)), 3.0);

    let water = mix(vec3<f32>(0.0, 0.18, 0.25), vec3<f32>(0.0, 0.04, 0.12), params.depth);
    let col = water + vec3<f32>(0.6, 0.95, 1.0) * light * params.brightness;
    return over_scene(col, in.uv);
}
