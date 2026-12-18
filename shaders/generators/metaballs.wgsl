// Metaballs: ray-marched spheres melted together with a smooth minimum, lit with
// diffuse, specular, rim light and soft ambient occlusion.

struct Params {
    speed: f32,
    blend: f32,
    count: f32,
    hue: f32,
};
@group(1) @binding(0) var<uniform> params: Params;

// Backgrounds sit behind the game: whatever the game drew (alpha > 0) stays on top. Clear
// with alpha 0 (`painter.clear([0.0; 4])`) and draw the foreground as usual.
fn over_scene(col: vec3<f32>, uv: vec2<f32>) -> vec4<f32> {
    let scene = textureSampleLevel(input_tex, linear_sampler, uv, 0.0);
    return vec4<f32>(mix(col, scene.rgb, scene.a), 1.0);
}

fn smin(a: f32, b: f32, k: f32) -> f32 {
    let h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

fn ball_center(i: f32, t: f32) -> vec3<f32> {
    return vec3<f32>(
        1.1 * sin(t * (0.7 + 0.13 * i) + i * 1.7),
        0.8 * cos(t * (0.5 + 0.11 * i) + i * 2.3),
        0.7 * sin(t * (0.9 + 0.07 * i) + i * 0.9),
    );
}

fn scene(p: vec3<f32>) -> f32 {
    let t = post.time * params.speed;
    var d = 1e5;
    let n = i32(params.count);
    for (var i = 0; i < n; i++) {
        let fi = f32(i);
        let r = 0.35 + 0.12 * sin(fi * 3.1);
        d = smin(d, length(p - ball_center(fi, t)) - r, params.blend);
    }
    return d;
}

fn normal(p: vec3<f32>) -> vec3<f32> {
    let e = vec2<f32>(0.001, 0.0);
    return normalize(vec3<f32>(
        scene(p + e.xyy) - scene(p - e.xyy),
        scene(p + e.yxy) - scene(p - e.yxy),
        scene(p + e.yyx) - scene(p - e.yyx),
    ));
}

fn ambient_occlusion(p: vec3<f32>, n: vec3<f32>) -> f32 {
    var occ = 0.0;
    var w = 1.0;
    for (var i = 1; i <= 4; i++) {
        let h = 0.06 * f32(i);
        occ += w * (h - scene(p + n * h));
        w *= 0.6;
    }
    return clamp(1.0 - 3.0 * occ, 0.0, 1.0);
}

fn palette(t: f32) -> vec3<f32> {
    let c = 0.5 + 0.5 * cos(6.28318 * (t + vec3<f32>(0.0, 0.33, 0.67)));
    return c * c;
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let aspect = post.size.x / post.size.y;
    let uv = (in.uv - 0.5) * vec2<f32>(aspect, -1.0);
    let ro = vec3<f32>(0.0, 0.0, 3.5);
    let rd = normalize(vec3<f32>(uv, -1.4));

    var bg = mix(vec3<f32>(0.02, 0.01, 0.05), vec3<f32>(0.08, 0.02, 0.1), in.uv.y);
    var t = 0.0;
    var hit = false;
    for (var i = 0; i < 96; i++) {
        let d = scene(ro + rd * t);
        if d < 0.001 {
            hit = true;
            break;
        }
        t += d;
        if t > 8.0 {
            break;
        }
    }

    if !hit {
        return over_scene(bg, in.uv);
    }

    let p = ro + rd * t;
    let n = normal(p);
    let light = normalize(vec3<f32>(0.6, 0.8, 0.5));
    let base = palette(params.hue + 0.15 * p.y + 0.1 * p.x);
    let diffuse = max(dot(n, light), 0.0);
    let spec = pow(max(dot(reflect(rd, n), light), 0.0), 48.0);
    let rim = pow(1.0 - max(dot(n, -rd), 0.0), 3.0);
    let ao = ambient_occlusion(p, n);
    let col = base * (0.08 + diffuse) * ao + vec3<f32>(spec) + rim * palette(params.hue + 0.5) * 0.8;
    return over_scene(col, in.uv);
}
