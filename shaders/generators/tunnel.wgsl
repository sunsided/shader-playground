// Tunnel: polar coordinates turned into an endless tube with a hexagon-tiled,
// glowing wall and depth fog.

struct Params {
    speed: f32,
    twist: f32,
    tiles: f32,
    fog: f32,
};
@group(1) @binding(0) var<uniform> params: Params;

// Backgrounds sit behind the game: whatever the game drew (alpha > 0) stays on top. Clear
// with alpha 0 (`painter.clear([0.0; 4])`) and draw the foreground as usual.
fn over_scene(col: vec3<f32>, uv: vec2<f32>) -> vec4<f32> {
    let scene = textureSampleLevel(input_tex, linear_sampler, uv, 0.0);
    return vec4<f32>(mix(col, scene.rgb, scene.a), 1.0);
}

fn hex_dist(p0: vec2<f32>) -> f32 {
    let p = abs(p0);
    return max(dot(p, normalize(vec2<f32>(1.0, 1.732))), p.x);
}

// Distance to the nearest hexagon border, and the cell id.
fn hex_tile(uv: vec2<f32>) -> vec3<f32> {
    let r = vec2<f32>(1.0, 1.732);
    let h = r * 0.5;
    let a = (uv - r * floor(uv / r)) - h;
    let b = (uv - h - r * floor((uv - h) / r)) - h;
    var g = b;
    if dot(a, a) < dot(b, b) {
        g = a;
    }
    return vec3<f32>(0.5 - hex_dist(g), uv - g);
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let aspect = post.size.x / post.size.y;
    var p = (in.uv - 0.5) * vec2<f32>(aspect, 1.0);
    let t = post.time * params.speed;

    // Sway the vanishing point a little.
    p += 0.08 * vec2<f32>(sin(t * 0.7), cos(t * 0.5));
    let r = length(p);
    let a = atan2(p.y, p.x);
    let depth = 0.3 / max(r, 0.001);
    // Whole tiles around the tube, or the atan2 wrap at +-pi leaves a seam.
    let tiles = max(round(params.tiles), 1.0);
    let uv = vec2<f32>(a / 6.28318 * tiles + depth * params.twist * 0.2, depth + t);

    let hex = hex_tile(uv * vec2<f32>(1.0, 1.0));
    let edge = smoothstep(0.06, 0.0, hex.x);
    let id = hex.yz;
    // Periodic in the angle (id.x wraps by `tiles`), so no seam where atan2 wraps.
    let pulse = 0.5 + 0.5 * sin(id.y * 0.7 - t * 3.0 + sin(id.x * 6.28318 / tiles) * 2.0);
    let base = 0.5 + 0.5 * cos(6.28318 * (vec3<f32>(0.0, 0.1, 0.2) + id.y * 0.05 + 0.6));
    var col = base * base * (0.1 + 0.3 * pulse) + vec3<f32>(0.3, 0.8, 1.0) * edge * (0.5 + pulse);
    // Depth goes to infinity at the centre; fog it out regardless of `fog` so the tiles
    // never shrink into sub-pixel noise there.
    col *= exp(-depth * (params.fog + 0.3) * 0.15) * smoothstep(0.03, 0.2, r);
    col += vec3<f32>(0.6, 0.3, 1.0) * 0.02 / (r + 0.02) * exp(-r * 4.0);
    return over_scene(col, in.uv);
}
