// Halftone: comic-print look. The image is split into cyan, magenta, yellow and black
// inks, each printed as dots on its own rotated screen on off-white paper.

struct Params {
    dot_size: f32,
    sharpness: f32,
    ink: f32,
    _pad: f32,
};
@group(1) @binding(0) var<uniform> params: Params;

fn rot(a: f32) -> mat2x2<f32> {
    let c = cos(a);
    let s = sin(a);
    return mat2x2<f32>(c, -s, s, c);
}

// Coverage of one ink screen at pixel `px`: the dot radius grows with `amount`.
fn screen(px: vec2<f32>, angle: f32, channel: i32) -> f32 {
    let size = max(params.dot_size, 2.0);
    let r = rot(angle);
    let p = r * px;
    let cell_center = (floor(p / size) + 0.5) * size;
    let src_px = transpose(r) * cell_center;
    let c = sqrt(max(textureSampleLevel(input_tex, linear_sampler, src_px / post.size, 0.0).rgb, vec3<f32>(0.0)));
    let k = 1.0 - max(max(c.r, c.g), c.b);
    let cmy = (1.0 - c - k) / max(1.0 - k, 1e-3);
    var amount = k;
    if channel == 0 {
        amount = cmy.x;
    } else if channel == 1 {
        amount = cmy.y;
    } else if channel == 2 {
        amount = cmy.z;
    }
    let radius = sqrt(clamp(amount, 0.0, 1.0)) * size * 0.7;
    let d = length(p - cell_center);
    return smoothstep(radius + params.sharpness, radius - params.sharpness, d);
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let px = in.uv * post.size;
    let cyan = screen(px, 0.261, 0);
    let magenta = screen(px, 1.309, 1);
    let yellow = screen(px, 0.0, 2);
    let black = screen(px, 0.785, 3);

    let paper = vec3<f32>(0.97, 0.95, 0.88);
    var col = paper;
    col *= 1.0 - params.ink * cyan * vec3<f32>(1.0, 0.0, 0.0);
    col *= 1.0 - params.ink * magenta * vec3<f32>(0.0, 1.0, 0.0);
    col *= 1.0 - params.ink * yellow * vec3<f32>(0.0, 0.0, 1.0);
    col *= 1.0 - params.ink * black * 0.9;
    return vec4<f32>(col * col, 1.0);
}
