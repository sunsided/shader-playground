// Tilt-shift: a miniature look from a shallow, tilted plane of focus, with a saturation
// boost. Over a 3D scene it reads the scene's depth (`source_tex` holds every pixel's
// view-space position, x right, y up, z forward; `a` = 0 where nothing was drawn): the
// plane of focus passes through what sits at the focus row in the middle of the screen,
// and `tilt` turns it about the horizontal axis the way a tilted lens does (Scheimpflug),
// so the sharp zone follows real geometry and changes as the camera turns. Blur grows with
// the distance to the plane over the distance to the camera, like a lens's circle of
// confusion. Without depth (a 2D scene, or WebGL2) it falls back to a horizontal screen
// band. The blur gathers a jittered 32-tap disc; a tap only counts if its own blur reaches
// the centre, so sharp objects do not smear into the blurred background behind them.
// params: focus = screen height of the focus row (0 top, 1 bottom), band = depth of field,
// blur = largest blur radius in pixels, saturation, tilt = lens tilt in radians.

struct Params {
    focus: f32,
    band: f32,
    blur: f32,
    saturation: f32,
    tilt: f32,
    _pad0: f32,
    _pad1: f32,
    _pad2: f32,
};
@group(1) @binding(0) var<uniform> params: Params;

// The captured view-space position at pixel `p`, clamped to the texture.
fn position_at(p: vec2<f32>) -> vec4<f32> {
    let size = vec2<i32>(textureDimensions(source_tex));
    return textureLoad(source_tex, clamp(vec2<i32>(p), vec2<i32>(0), size - 1), 0);
}

// The point the plane of focus passes through: the mean of what the focus row shows near
// the middle of the screen, or a point four units ahead if it only shows background.
fn focus_point() -> vec3<f32> {
    var sum = vec3<f32>(0.0);
    var n = 0.0;
    for (var i = 0; i < 7; i++) {
        let x = 0.35 + 0.05 * f32(i);
        let p = position_at(vec2<f32>(x, params.focus) * post.size);
        sum += p.xyz * p.a;
        n += p.a;
    }
    return select(vec3<f32>(0.0, 0.0, 4.0), sum / max(n, 1.0), n > 0.0);
}

// Blur radius in pixels for relative defocus `rel` (0 in focus).
fn radius_for(rel: f32) -> f32 {
    return smoothstep(0.0, 0.35, max(rel - params.band * 0.5, 0.0)) * params.blur;
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let depth = post.source == 1u;
    let focus = focus_point();
    let normal = vec3<f32>(0.0, sin(params.tilt), cos(params.tilt));

    // Defocus of the centre: plane distance over camera distance with depth, else the
    // distance from the screen band.
    let centre = position_at(in.pos.xy);
    let rel_depth = abs(dot(centre.xyz - focus, normal)) / max(centre.z, 0.1);
    let rel_screen = abs(in.uv.y - params.focus);
    let radius = radius_for(select(rel_screen, rel_depth, depth));

    let texel = 1.0 / post.size;
    let jitter = fract(52.9829189 * fract(dot(in.pos.xy, vec2<f32>(0.06711056, 0.00583715)))) * 6.28318;
    var acc = textureSampleLevel(input_tex, linear_sampler, in.uv, 0.0).rgb;
    var weight = 1.0;
    let taps = 32;
    for (var i = 0; i < taps; i++) {
        let fi = f32(i) + 0.5;
        let r = sqrt(fi / f32(taps)) * radius;
        let a = fi * 2.39996 + jitter;
        let offset = vec2<f32>(cos(a), sin(a)) * r;
        // With depth, a tap counts only as far as its own blur reaches back to the centre.
        var w = 1.0;
        if depth {
            let p = position_at(in.pos.xy + offset);
            let tap_radius = radius_for(abs(dot(p.xyz - focus, normal)) / max(p.z, 0.1));
            w = clamp(tap_radius - r + 1.0, 0.0, 1.0);
        }
        acc += textureSampleLevel(input_tex, linear_sampler, in.uv + offset * texel, 0.0).rgb * w;
        weight += w;
    }
    var col = acc / weight;
    let l = dot(col, vec3<f32>(0.2126, 0.7152, 0.0722));
    col = max(mix(vec3<f32>(l), col, params.saturation), vec3<f32>(0.0));
    return vec4<f32>(col, 1.0);
}
