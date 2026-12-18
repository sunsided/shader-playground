// Plasma: four sine fields summed and pushed through a cosine palette.
// Cheap enough for any background; `scale` sets the blob size.

struct Params {
    speed: f32,
    scale: f32,
    hue: f32,
    contrast: f32,
};
@group(1) @binding(0) var<uniform> params: Params;

// Backgrounds sit behind the game: whatever the game drew (alpha > 0) stays on top. Clear
// with alpha 0 (`painter.clear([0.0; 4])`) and draw the foreground as usual.
fn over_scene(col: vec3<f32>, uv: vec2<f32>) -> vec4<f32> {
    let scene = textureSampleLevel(input_tex, linear_sampler, uv, 0.0);
    return vec4<f32>(mix(col, scene.rgb, scene.a), 1.0);
}

fn palette(t: f32, hue: f32) -> vec3<f32> {
    return 0.5 + 0.5 * cos(6.28318 * (t + vec3<f32>(0.0, 0.33, 0.67) + hue));
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let aspect = post.size.x / post.size.y;
    let p = (in.uv - 0.5) * vec2<f32>(aspect, 1.0) * params.scale;
    let t = post.time * params.speed;

    var v = sin(p.x + t);
    v += sin((p.y + t) * 0.5);
    v += sin((p.x + p.y + t) * 0.5);
    let c = p + 0.5 * params.scale * vec2<f32>(sin(t / 3.0), cos(t / 2.0));
    v += sin(sqrt(dot(c, c) + 1.0) + t);

    let col = palette(v * 0.25 * params.contrast, params.hue);
    // Palette is authored in display space; square it to approximate linear light.
    return over_scene(col * col, in.uv);
}
