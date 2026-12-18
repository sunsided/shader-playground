// Neon cells: animated Voronoi with glowing borders (distance to the nearest edge,
// not to the nearest point, so lines keep an even width).

struct Params {
    speed: f32,
    scale: f32,
    glow: f32,
    fill: f32,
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

fn point(cell: vec2<f32>, t: f32) -> vec2<f32> {
    return 0.5 + 0.4 * sin(t + 6.28318 * hash22(cell));
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let aspect = post.size.x / post.size.y;
    let p = (in.uv - 0.5) * vec2<f32>(aspect, 1.0) * params.scale;
    let t = post.time * params.speed;
    let i = floor(p);
    let f = fract(p);

    // Pass 1: nearest feature point.
    var best = 8.0;
    var best_cell = vec2<f32>(0.0);
    var best_vec = vec2<f32>(0.0);
    for (var y = -1; y <= 1; y++) {
        for (var x = -1; x <= 1; x++) {
            let g = vec2<f32>(f32(x), f32(y));
            let r = g + point(i + g, t) - f;
            let d = dot(r, r);
            if d < best {
                best = d;
                best_vec = r;
                best_cell = i + g;
            }
        }
    }

    // Pass 2: distance to the closest border between that point and its neighbours.
    var edge = 8.0;
    for (var y = -2; y <= 2; y++) {
        for (var x = -2; x <= 2; x++) {
            let g = vec2<f32>(f32(x), f32(y));
            let r = g + point(i + g, t) - f;
            let diff = r - best_vec;
            if dot(diff, diff) > 0.00001 {
                edge = min(edge, dot(0.5 * (best_vec + r), normalize(diff)));
            }
        }
    }

    let h = hash22(best_cell);
    let hue = 0.5 + 0.5 * cos(6.28318 * (h.x * 0.3 + vec3<f32>(0.55, 0.75, 0.95) + t * 0.05));
    let cell_col = hue * hue * params.fill * (0.15 + 0.35 * (1.0 - sqrt(best)));
    let line = smoothstep(0.04, 0.0, edge) + params.glow * 0.06 / (edge + 0.02);
    let neon = vec3<f32>(0.2, 0.9, 1.0) * line;
    return over_scene(cell_col + neon * 0.5, in.uv);
}
