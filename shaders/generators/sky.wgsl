// Sky: a full day and night cycle. Suns and moons ride the celestial sphere, which turns
// around a tilted pole, so they rise, culminate and set; the stars and the Milky Way turn
// with it. Each moon is lit as a sphere by the first sun, so its phase follows from where
// it stands relative to that sun: next to the sun it is new, opposite it is full. The sky
// colour is summed per sun: blue overhead, a pale horizon, warm sunsets and a halo.
// Not every planet is Earth: `sky_hue` turns the scattered light's colour, `sun_hue` the
// suns', and `atmosphere` thins the air to nothing (black sky, stars by day) or thickens it.

struct Params {
    time_of_day: f32,
    speed: f32,
    suns: f32,
    sun_size: f32,
    moons: f32,
    moon_age: f32,
    moon_size: f32,
    stars: f32,
    milky_way: f32,
    haze: f32,
    twinkle: f32,
    yaw: f32,
    pitch: f32,
    star_size: f32,
    sky_hue: f32,
    sun_hue: f32,
    atmosphere: f32,
    // WebGL2 needs uniform blocks in whole 16-byte rows.
    _pad0: f32,
    _pad1: f32,
    _pad2: f32,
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

// Filmic tone map: keeps bright light from clipping to flat white.
fn tone_map(c: vec3<f32>) -> vec3<f32> {
    let x = max(c, vec3<f32>(0.0));
    return (x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14);
}

// The celestial pole, tilted toward the north (-z) at about 37 degrees latitude.
const POLE: vec3<f32> = vec3<f32>(0.0, 0.6, -0.8);
// Celestial equator: E1 points to where things culminate (south, +z), E2 = POLE x E1.
const E1: vec3<f32> = vec3<f32>(0.0, 0.8, 0.6);
const E2: vec3<f32> = vec3<f32>(-1.0, 0.0, 0.0);

// Rotates `v` by `angle` around the unit axis `k` (Rodrigues).
fn rotate(v: vec3<f32>, k: vec3<f32>, angle: f32) -> vec3<f32> {
    let c = cos(angle);
    let s = sin(angle);
    return v * c + cross(k, v) * s + k * dot(k, v) * (1.0 - c);
}

// Direction of a body at hour angle `phi` (0 = culminating) and declination offset `dec`.
fn body(phi: f32, dec: f32) -> vec3<f32> {
    return normalize(cos(phi) * E1 + sin(phi) * E2 + POLE * dec);
}

fn sun_tint(i: i32) -> vec3<f32> {
    var tint = vec3<f32>(0.6, 0.75, 1.0);
    if i == 0 {
        tint = vec3<f32>(1.0, 0.95, 0.88);
    } else if i == 1 {
        tint = vec3<f32>(1.0, 0.55, 0.3);
    }
    return max(hue_rotate(tint, params.sun_hue), vec3<f32>(0.0));
}

// Turns the hue of `c` by `turns` of the colour wheel, keeping its brightness.
fn hue_rotate(c: vec3<f32>, turns: f32) -> vec3<f32> {
    let k = vec3<f32>(0.57735);
    let a = turns * 6.28318;
    return c * cos(a) + cross(k, c) * sin(a) + k * dot(k, c) * (1.0 - cos(a));
}

// Sky light from one sun at `s` seen along `d`.
fn sky_from_sun(d: vec3<f32>, s: vec3<f32>, tint: vec3<f32>) -> vec3<f32> {
    let h = s.y;
    let day = smoothstep(-0.2, 0.25, h);
    let up = max(d.y, 0.0);
    let air = params.atmosphere;
    // Thin air scatters little and stays dark overhead; thick air whitens toward haze.
    let zenith = mix(vec3<f32>(0.12, 0.32, 0.8), vec3<f32>(0.55, 0.6, 0.7), clamp(air - 1.0, 0.0, 1.0) * 0.6);
    let base = hue_rotate(mix(vec3<f32>(0.6, 0.75, 0.92), zenith, pow(up, 0.5)), params.sky_hue) * day * min(air, 1.0);
    let cos_a = max(dot(d, s), 0.0);
    // Sunset: strong near the horizon when the sun is low, mostly on the sun's side.
    let low = exp(-abs(h) * 7.0);
    let sunset = vec3<f32>(1.0, 0.38, 0.1) * exp(-up * 5.0) * low * (0.25 + 0.75 * pow(cos_a, 3.0)) * smoothstep(-0.3, 0.0, h);
    let halo = vec3<f32>(1.0, 0.85, 0.6) * pow(cos_a, 16.0) * 0.5 * smoothstep(-0.1, 0.1, h) * (1.0 + params.haze * 2.0);
    return base * tint + hue_rotate(sunset * 1.5, params.sky_hue) * tint * air + halo * tint * (0.3 + air);
}

// One layer of stars on the celestial sphere: each cell holds one star, kept inside it.
fn star_layer(dc: vec3<f32>, scale: f32, pixel: f32, t: f32) -> vec3<f32> {
    let p = dc * scale;
    let cell = floor(p);
    let h = hash3(cell);
    if h.x > params.stars {
        return vec3<f32>(0.0);
    }
    let star = cell + 0.25 + 0.5 * hash3(cell + 31.0);
    let dist = length(p - star) / scale;
    // Most stars are points; a few bright ones are a little larger.
    let size = pixel * params.star_size * (0.35 + 0.65 * h.y * h.y);
    let twinkle = 1.0 - params.twinkle * 0.6 * (0.5 + 0.5 * sin(t * (3.0 + 7.0 * h.z) + h.y * 40.0));
    let brightness = pow(h.y, 8.0) * 8.0 + 0.04;
    let colour = mix(vec3<f32>(0.65, 0.78, 1.0), vec3<f32>(1.0, 0.8, 0.6), h.z);
    return colour * brightness * twinkle * exp(-dist * dist / (size * size));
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
    let t = post.time;

    // Camera: heading 0 looks south, where suns and moons culminate.
    let forward = view_dir(params.yaw, params.pitch);
    let right = normalize(cross(vec3<f32>(0.0, 1.0, 0.0), forward));
    let up = cross(forward, right);
    let d = normalize(forward + right * uv.x + up * uv.y);
    let pixel = 1.0 / post.size.y;

    // Hour angle of the sky: noon at time_of_day = 0.5.
    let theta = (params.time_of_day - 0.5) * 6.28318 + t * params.speed * 0.05;
    let sky_dir = vec3<f32>(d.x, max(d.y, 0.0), d.z);

    var col = vec3<f32>(0.004, 0.007, 0.018);
    var daylight = 0.0;
    let sun_count = i32(clamp(round(params.suns), 1.0, 3.0));
    let sun_offsets = array<vec2<f32>, 3>(vec2<f32>(0.0, 0.0), vec2<f32>(0.5, 0.12), vec2<f32>(-0.7, -0.15));
    var first_sun = vec3<f32>(0.0, 1.0, 0.0);
    for (var i = 0; i < sun_count; i++) {
        let s = body(theta + sun_offsets[i].x, sun_offsets[i].y);
        if i == 0 {
            first_sun = s;
        }
        let tint = sun_tint(i);
        col += sky_from_sun(sky_dir, s, tint) * select(0.5, 1.0, i == 0);
        daylight = max(daylight, smoothstep(-0.15, 0.2, s.y));
        // Disc with a soft limb.
        let size = params.sun_size * select(0.6, 1.0, i == 0);
        let disc = smoothstep(cos(size), cos(size * 0.85), dot(d, s));
        col += tint * disc * 30.0 * smoothstep(-0.02, 0.02, s.y);
    }

    // Stars and the Milky Way, in celestial coordinates so they turn with the sky.
    let dc = rotate(d, POLE, -theta);
    // Without air the day sky stays black, so the stars stay out.
    let night = 1.0 - daylight * min(params.atmosphere, 1.0);
    var stars = star_layer(dc, 60.0, pixel, t) + star_layer(dc, 140.0, pixel, t) * 0.3;
    let band_normal = normalize(vec3<f32>(0.4, 0.3, 0.86));
    let band = exp(-pow(dot(dc, band_normal), 2.0) * 25.0);
    let dust = smoothstep(0.35, 0.7, noise3(dc * 9.0) * 0.6 + noise3(dc * 23.0) * 0.4);
    let glow = band * (0.35 + 0.65 * noise3(dc * 5.0)) * (1.0 - dust * 0.8);
    stars += vec3<f32>(0.55, 0.55, 0.7) * glow * params.milky_way * 0.25;
    stars += star_layer(dc, 300.0, pixel, t) * band * params.milky_way * 0.4;
    col += stars * night * night * smoothstep(-0.02, 0.1, d.y);

    // Moons: spheres lit by the first sun, giving each its phase.
    let moon_count = i32(clamp(round(params.moons), 0.0, 3.0));
    for (var j = 0; j < moon_count; j++) {
        let m = body(theta + (params.moon_age + f32(j) * 0.29) * 6.28318, 0.1 * f32(j) - 0.05);
        let radius = params.moon_size * (1.0 - 0.3 * f32(j));
        let mr = normalize(cross(vec3<f32>(0.0, 1.0, 0.0), m));
        let mu = cross(m, mr);
        let o = vec2<f32>(dot(d - m, mr), dot(d - m, mu)) / radius;
        let r2 = dot(o, o);
        if r2 < 1.0 && dot(d, m) > 0.0 {
            let n = mr * o.x + mu * o.y - m * sqrt(1.0 - r2);
            let lit = smoothstep(-0.05, 0.1, dot(n, first_sun));
            let maria = 0.75 + 0.25 * noise3(n * 4.0 + f32(j) * 10.0) - 0.15 * smoothstep(0.55, 0.7, noise3(n * 2.0 + 3.0));
            let earthshine = 0.03;
            let surface = vec3<f32>(0.95, 0.92, 0.85) * maria * (lit + earthshine) * 2.5;
            let edge = smoothstep(1.0, 0.92, r2);
            // A moon hides the stars behind it but lets the day sky through.
            col = mix(col, col * daylight + surface, edge * smoothstep(-0.02, 0.02, m.y));
        }
    }

    // Haze toward the horizon, ground below it.
    let horizon_col = mix(vec3<f32>(0.01, 0.012, 0.02), vec3<f32>(0.7, 0.72, 0.75), daylight);
    col = mix(col, horizon_col, exp(-max(d.y, 0.0) * 20.0) * params.haze * 0.6 * min(params.atmosphere, 1.0));
    if d.y < 0.0 {
        let ground = vec3<f32>(0.05, 0.06, 0.05) * (0.05 + daylight);
        col = mix(ground, horizon_col * 0.5, exp(d.y * 30.0));
    }

    return over_scene(tone_map(col), in.uv);
}
