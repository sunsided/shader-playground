// Ocean: a height-field sea of sharpened wave octaves, ray-marched and refined by
// bisection, with sky reflection, Fresnel, sub-surface green in the crests, sun glitter
// and foam on the steepest peaks.

struct Params {
    speed: f32,
    height: f32,
    choppy: f32,
    sun_height: f32,
    yaw: f32,
    pitch: f32,
    // WebGL2 needs uniform blocks in whole 16-byte rows.
    _pad0: f32,
    _pad1: f32,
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
fn pcg3d(v0: vec3<u32>) -> vec3<u32> {
    var v = v0 * 1664525u + 1013904223u;
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    v = v ^ (v >> vec3<u32>(16u));
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    return v;
}

fn hash3(p: vec3<f32>) -> vec3<f32> {
    return vec3<f32>(pcg3d(bitcast<vec3<u32>>(p))) / 4294967295.0;
}

fn noise3(p: vec3<f32>) -> f32 {
    let i = floor(p);
    let f = fract(p);
    let u = f * f * (3.0 - 2.0 * f);
    let a = mix(hash3(i).x, hash3(i + vec3<f32>(1.0, 0.0, 0.0)).x, u.x);
    let b = mix(hash3(i + vec3<f32>(0.0, 1.0, 0.0)).x, hash3(i + vec3<f32>(1.0, 1.0, 0.0)).x, u.x);
    let c = mix(hash3(i + vec3<f32>(0.0, 0.0, 1.0)).x, hash3(i + vec3<f32>(1.0, 0.0, 1.0)).x, u.x);
    let d = mix(hash3(i + vec3<f32>(0.0, 1.0, 1.0)).x, hash3(i + vec3<f32>(1.0, 1.0, 1.0)).x, u.x);
    return mix(mix(a, b, u.y), mix(c, d, u.y), u.z);
}

// One octave: a sharp-crested wave train along a noise-wobbled direction.
fn wave_octave(p: vec2<f32>, choppy: f32) -> f32 {
    let n = noise3(vec3<f32>(p, 0.0)) * 2.0 - 1.0;
    let q = p + vec2<f32>(n);
    let wave = 1.0 - abs(sin(q.x));
    let swell = abs(cos(q.y));
    let shaped = mix(wave, swell, wave);
    return pow(1.0 - pow(shaped, 0.65), choppy);
}

// Sea surface height at `p` (xz) and time `t`.
fn sea_height(p: vec2<f32>, t: f32, octaves: i32) -> f32 {
    var uv = p * 0.16;
    uv.x *= 0.75;
    var freq = 1.0;
    var amp = params.height;
    var choppy = params.choppy;
    var h = 0.0;
    let rot = mat2x2<f32>(1.6, 1.2, -1.2, 1.6);
    for (var i = 0; i < octaves; i++) {
        var d = wave_octave((uv + t) * freq, choppy);
        d += wave_octave((uv - t) * freq, choppy);
        h += d * amp;
        uv = rot * uv;
        freq *= 1.9;
        amp *= 0.22;
        choppy = mix(choppy, 1.0, 0.2);
    }
    return h;
}

// Filmic tone map: keeps bright light from clipping to flat white.
fn tone_map(c: vec3<f32>) -> vec3<f32> {
    let x = max(c, vec3<f32>(0.0));
    return (x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14);
}

fn sky_color(d: vec3<f32>, sun: vec3<f32>) -> vec3<f32> {
    let y = max(d.y, 0.0);
    var col = mix(vec3<f32>(0.55, 0.65, 0.78), vec3<f32>(0.08, 0.22, 0.55), pow(y, 0.5));
    let s = max(dot(d, sun), 0.0);
    col += vec3<f32>(1.0, 0.8, 0.55) * (pow(s, 3000.0) * 12.0 + pow(s, 40.0) * 0.35);
    return col;
}

// View direction for heading `yaw` and downward tilt `pitch`, in radians: what a game
// passes in from its own camera.
fn view_dir(yaw: f32, pitch: f32) -> vec3<f32> {
    return vec3<f32>(cos(pitch) * sin(yaw), -sin(pitch), cos(pitch) * cos(yaw));
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let aspect = post.size.x / post.size.y;
    let uv = (in.uv - 0.5) * vec2<f32>(aspect, -1.0);
    let t = post.time * params.speed * 0.8;
    let ro = vec3<f32>(0.0, 3.5, t * 5.0);
    let forward = view_dir(params.yaw, params.pitch);
    let right = normalize(cross(vec3<f32>(0.0, 1.0, 0.0), forward));
    let cam_up = cross(forward, right);
    let rd = normalize(forward * 1.6 + right * uv.x + cam_up * uv.y);
    let sun = normalize(vec3<f32>(0.0, params.sun_height, 1.0));

    if rd.y >= 0.0 {
        return over_scene(tone_map(sky_color(rd, sun)), in.uv);
    }

    // Find the surface: bracket, then bisect.
    var t_near = 0.0;
    var t_far = 1000.0;
    var h_far = ro.y + rd.y * t_far - sea_height((ro + rd * t_far).xz, t, 3);
    var h_near = ro.y - sea_height(ro.xz, t, 3);
    var t_mid = 0.0;
    for (var i = 0; i < 10; i++) {
        t_mid = mix(t_near, t_far, h_near / (h_near - h_far));
        let p = ro + rd * t_mid;
        let h_mid = p.y - sea_height(p.xz, t, 3);
        if h_mid < 0.0 {
            t_far = t_mid;
            h_far = h_mid;
        } else {
            t_near = t_mid;
            h_near = h_mid;
        }
    }

    let p = ro + rd * t_mid;
    let e = max(0.002 * t_mid, 0.01);
    let h0 = sea_height(p.xz, t, 5);
    let n = normalize(vec3<f32>(
        h0 - sea_height(p.xz + vec2<f32>(e, 0.0), t, 5),
        e,
        h0 - sea_height(p.xz + vec2<f32>(0.0, e), t, 5),
    ));

    let fresnel = pow(1.0 - clamp(dot(n, -rd), 0.0, 1.0), 3.0) * 0.65;
    let reflected = sky_color(reflect(rd, n), sun);
    let deep = vec3<f32>(0.0, 0.07, 0.12);
    let crest = vec3<f32>(0.05, 0.35, 0.3) * max(h0 - 0.4, 0.0) * 0.6;
    let diffuse = pow(dot(n, sun) * 0.4 + 0.6, 80.0);
    var col = mix(deep * (0.4 + diffuse * 0.6) + crest, reflected, fresnel);
    col += vec3<f32>(1.0, 0.85, 0.6) * pow(max(dot(reflect(rd, n), sun), 0.0), 120.0) * 3.0;
    col += vec3<f32>(0.9) * smoothstep(1.1, 1.6, h0) * 0.5;

    // Fog into the horizon.
    let fog = 1.0 - exp(-t_mid * 0.004);
    col = mix(col, sky_color(vec3<f32>(rd.x, 0.0, rd.z), sun), fog);
    return over_scene(tone_map(col), in.uv);
}
