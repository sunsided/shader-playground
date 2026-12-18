// Black hole: every pixel's light ray is bent around a Schwarzschild black hole, step by
// step, so the accretion disk appears above and below the shadow (the far side lensed
// over the top). The disk is Doppler-beamed: the side spinning toward you is brighter.
// Rays that escape show a star field, also lensed.

struct Params {
    speed: f32,
    disk: f32,
    distance: f32,
    yaw: f32,
    pitch: f32,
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

// Star field and a faint milky band in direction `d`.
fn sky(d: vec3<f32>) -> vec3<f32> {
    let cell = floor(d * 180.0);
    let h = hash3(cell);
    let star = pow(h.x, 80.0) * 6.0 * mix(vec3<f32>(0.7, 0.8, 1.0), vec3<f32>(1.0, 0.8, 0.6), h.y);
    let band = exp(-d.y * d.y * 12.0) * noise3(d * 6.0) * 0.06;
    return star + vec3<f32>(0.5, 0.45, 0.6) * band;
}

// Streak pattern of the disk at radius `r` and angle `swirl`; `seed` picks a variant.
fn disk_streaks(r: f32, swirl: f32, seed: f32) -> f32 {
    let c = vec2<f32>(cos(swirl), sin(swirl));
    return noise3(vec3<f32>(r * 3.0, c * 2.0 + seed * 7.0)) * 0.7
        + noise3(vec3<f32>(r * 9.0, c * 6.0 - seed * 3.0)) * 0.3;
}

// Disk emission where a ray crosses the plane at `p` heading `dir`.
fn disk_light(p: vec3<f32>, dir: vec3<f32>, t: f32) -> vec4<f32> {
    let r = length(p.xz);
    if r < 2.6 || r > 10.0 {
        return vec4<f32>(0.0);
    }
    let angle = atan2(p.z, p.x);
    // Inner rings orbit faster (Kepler). Shear that grows forever would wind the streaks
    // into rings, so two copies each run for one cycle and cross-fade (a flow map).
    let omega = 2.5 / pow(r, 1.5);
    let cycle = 6.0;
    let phase = t / cycle;
    let fa = fract(phase);
    let fb = fract(phase + 0.5);
    let wa = 1.0 - abs(2.0 * fa - 1.0);
    let streaks = disk_streaks(r, angle + fa * cycle * omega, floor(phase)) * wa
        + disk_streaks(r, angle + fb * cycle * omega, floor(phase + 0.5) + 50.0) * (1.0 - wa);
    let heat = pow(2.6 / r, 1.4);
    let orbit = normalize(vec3<f32>(-p.z, 0.0, p.x));
    let doppler = pow(1.0 + 0.55 * dot(orbit, -dir), 3.0);
    let edge = smoothstep(2.6, 3.0, r) * smoothstep(10.0, 6.0, r);
    let col = mix(vec3<f32>(1.0, 0.3, 0.06), vec3<f32>(1.0, 0.85, 0.65), heat) * heat * 1.6;
    let a = clamp(edge * (0.4 + streaks) * 0.9, 0.0, 1.0);
    return vec4<f32>(col * doppler * (0.5 + streaks) * params.disk, a);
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
    let t = post.time * params.speed;

    let forward = view_dir(params.yaw, params.pitch);
    var pos = -forward * params.distance;
    let right = normalize(cross(vec3<f32>(0.0, 1.0, 0.0), forward));
    let up = cross(forward, right);
    var vel = normalize(forward * 1.5 + right * uv.x + up * uv.y);

    // Bending: a = -1.5 h^2 r / |r|^5 (light around a mass with Schwarzschild radius 1).
    let hv = cross(pos, vel);
    let h2 = dot(hv, hv);
    var col = vec3<f32>(0.0);
    var trans = 1.0;
    var captured = false;
    for (var i = 0; i < 300; i++) {
        let r = length(pos);
        if r < 1.0 {
            captured = true;
            break;
        }
        if r > 60.0 || trans < 0.02 {
            break;
        }
        let dt = clamp(0.06 * r, 0.02, 1.5);
        let acc = -1.5 * h2 * pos / pow(r, 5.0);
        let next_vel = vel + acc * dt;
        let next_pos = pos + next_vel * dt;
        if pos.y * next_pos.y < 0.0 {
            let f = pos.y / (pos.y - next_pos.y);
            let d = disk_light(mix(pos, next_pos, f), normalize(next_vel), t);
            col += trans * d.rgb * d.a;
            trans *= 1.0 - d.a;
        }
        pos = next_pos;
        vel = next_vel;
    }

    if !captured {
        col += trans * sky(normalize(vel));
    }
    return over_scene(tone_map(col), in.uv);
}
