// Synthwave: a striped sun over a scrolling perspective grid. Drop-in title screen.

struct Params {
    speed: f32,
    sun_size: f32,
    grid_glow: f32,
    horizon: f32,
};
@group(1) @binding(0) var<uniform> params: Params;

// Backgrounds sit behind the game: whatever the game drew (alpha > 0) stays on top. Clear
// with alpha 0 (`painter.clear([0.0; 4])`) and draw the foreground as usual.
fn over_scene(col: vec3<f32>, uv: vec2<f32>) -> vec4<f32> {
    let scene = textureSampleLevel(input_tex, linear_sampler, uv, 0.0);
    return vec4<f32>(mix(col, scene.rgb, scene.a), 1.0);
}

fn grid_line(v: f32, width: f32) -> f32 {
    let d = abs(fract(v - 0.5) - 0.5) / fwidth(v);
    return 1.0 - min(d / width, 1.0);
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let aspect = post.size.x / post.size.y;
    let p = vec2<f32>((in.uv.x - 0.5) * aspect, 1.0 - in.uv.y);
    let t = post.time * params.speed;
    let horizon = params.horizon;

    // Sky gradient.
    var col = mix(vec3<f32>(0.4, 0.04, 0.25), vec3<f32>(0.01, 0.0, 0.05), clamp((p.y - horizon) * 1.8, 0.0, 1.0));

    // Sun with horizontal cut-outs that thicken toward the bottom.
    let sun_center = vec2<f32>(0.0, horizon + params.sun_size * 0.6);
    let d = length(p - sun_center);
    let sun_y = (p.y - sun_center.y) / params.sun_size;
    let stripes = step(0.0, sin(sun_y * 40.0 - t * 2.0) + 1.6 + sun_y * 3.0);
    let sun_col = mix(vec3<f32>(1.0, 0.1, 0.4), vec3<f32>(1.0, 0.85, 0.1), clamp(sun_y + 0.6, 0.0, 1.0));
    let sun = smoothstep(params.sun_size, params.sun_size - 0.005, d) * select(1.0, stripes, sun_y < 0.1);
    col = mix(col, sun_col, sun);
    col += sun_col * 0.25 * exp(-max(d - params.sun_size, 0.0) * 8.0);

    // Floor: project onto a plane and draw grid lines that fade with distance. The grid
    // is computed for every pixel because `fwidth` needs uniform control flow.
    let below = max(horizon - p.y, 0.001);
    let depth = 0.25 / below;
    let gp = vec2<f32>(p.x * depth * 4.0, depth + t);
    let line = max(grid_line(gp.x, 1.2), grid_line(gp.y, 1.2));
    let fade = exp(-depth * 0.15);
    let floor_col = vec3<f32>(0.02, 0.0, 0.04)
        + vec3<f32>(1.0, 0.1, 0.8) * line * fade * params.grid_glow
        + vec3<f32>(0.5, 0.05, 0.4) * exp(-below * 25.0);
    col = select(col, floor_col, p.y < horizon);

    return over_scene(col, in.uv);
}
