// Cloudscape: a volumetric cloud layer, ray-marched. Each sample looks toward the sun a
// few times for self-shadowing (Beer-Lambert with a powder term for the dark edges),
// over a sky that reddens as the sun sets.

struct Params {
    speed: f32,
    coverage: f32,
    density: f32,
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

// Filmic tone map: keeps bright light from clipping to flat white.
fn tone_map(c: vec3<f32>) -> vec3<f32> {
    let x = max(c, vec3<f32>(0.0));
    return (x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14);
}

const CLOUD_LOW: f32 = 1.5;
const CLOUD_HIGH: f32 = 4.0;

// Cloud density at `p` (world units, clouds between CLOUD_LOW and CLOUD_HIGH).
fn cloud_density(p: vec3<f32>, t: f32) -> f32 {
    let h = (p.y - CLOUD_LOW) / (CLOUD_HIGH - CLOUD_LOW);
    let profile = smoothstep(0.0, 0.2, h) * smoothstep(1.0, 0.5, h);
    let q = p * 0.35 + vec3<f32>(t * 0.08, 0.0, t * 0.03);
    // Billowy base shape, then high-frequency erosion of its edges. The first octave alone
    // tells clear air: even with the other two at their maximum it stays under coverage.
    let first = noise3(q) * 0.6;
    if (first + 0.4) * profile <= 1.0 - params.coverage {
        return 0.0;
    }

    let base = first + noise3(q * 2.1) * 0.3 + noise3(q * 4.3) * 0.1;
    let shape = smoothstep(1.0 - params.coverage, 1.0 - params.coverage + 0.25, base * profile);
    // Erosion only bites into the edges of cloud: skip its noise in clear air and in the
    // dense cores, where `1 - shape` would scale it away anyway.
    if shape <= 0.0 {
        return 0.0;
    }

    if shape >= 0.97 {
        return shape * params.density * 4.0;
    }

    let erode = noise3(q * 9.1) * 0.6 + noise3(q * 19.0) * 0.4;
    return max(shape - erode * 0.35 * (1.0 - shape), 0.0) * params.density * 4.0;
}

// A cheap, blurrier [`cloud_density`] for the shadow rays: two octaves, no erosion.
fn shadow_density(p: vec3<f32>, t: f32) -> f32 {
    let h = (p.y - CLOUD_LOW) / (CLOUD_HIGH - CLOUD_LOW);
    let profile = smoothstep(0.0, 0.2, h) * smoothstep(1.0, 0.5, h);
    let q = p * 0.35 + vec3<f32>(t * 0.08, 0.0, t * 0.03);
    let base = noise3(q) * 0.65 + noise3(q * 2.1) * 0.35;
    let shape = smoothstep(1.0 - params.coverage, 1.0 - params.coverage + 0.25, base * profile);
    return shape * params.density * 4.0;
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
    let right = normalize(cross(vec3<f32>(0.0, 1.0, 0.0), forward));
    let cam_up = cross(forward, right);
    let rd = normalize(forward + right * uv.x + cam_up * uv.y);
    let sun = normalize(vec3<f32>(0.3, params.sun_height, 1.0));
    let low_sun = 1.0 - smoothstep(0.0, 0.5, params.sun_height);

    // Sky: blue overhead, warm toward the horizon when the sun is low, plus the sun disc.
    let horizon = mix(vec3<f32>(0.6, 0.75, 0.95), vec3<f32>(1.0, 0.5, 0.25), low_sun);
    var sky = mix(horizon, vec3<f32>(0.15, 0.3, 0.7) * (1.0 - low_sun * 0.6), smoothstep(0.0, 0.6, rd.y));
    let sun_dot = max(dot(rd, sun), 0.0);
    sky += vec3<f32>(1.0, 0.8, 0.5) * (pow(sun_dot, 600.0) * 20.0 + pow(sun_dot, 8.0) * 0.4);

    if rd.y <= 0.02 {
        // Below the cloud deck's horizon: dim land fading into the haze.
        let land = vec3<f32>(0.08, 0.09, 0.07) * (0.3 + params.sun_height * 2.0);
        return over_scene(tone_map(mix(land, sky, exp(min(rd.y - 0.02, 0.0) * 25.0))), in.uv);
    }

    // March through the slab between the cloud base and top.
    let t0 = CLOUD_LOW / rd.y;
    let t1 = CLOUD_HIGH / rd.y;
    let steps = 28;
    let step_len = (t1 - t0) / f32(steps);
    let jitter = hash3(vec3<f32>(in.pos.xy, 1.0)).x;
    var trans = 1.0;
    var light = vec3<f32>(0.0);
    let sun_col = mix(vec3<f32>(1.0, 0.95, 0.9), vec3<f32>(1.0, 0.5, 0.25), low_sun) * 2.2;
    let ambient = mix(vec3<f32>(0.45, 0.55, 0.75), vec3<f32>(0.4, 0.3, 0.35), low_sun);
    // Through clear air the march takes double strides; on hitting cloud after one it steps
    // back and goes on in single steps, so cloud tops don't come out sliced.
    var along = t0 + jitter * step_len;
    var striding = false;
    for (var i = 0; i < steps; i++) {
        if along > t1 {
            break;
        }

        let p = rd * along;
        let d = cloud_density(p, t);
        if d > 0.001 && striding {
            along -= step_len;
            striding = false;
            continue;
        }

        striding = d <= 0.001;
        along += step_len * select(1.0, 2.0, striding);
        if d > 0.001 {
            var shadow = 0.0;
            // Three taps towards the sun, spaced wider further out: the same reach as four
            // evenly spaced ones.
            for (var j = 1; j <= 3; j++) {
                let reach = f32(j * j) * 0.16 + 0.19;
                shadow += shadow_density(p + sun * reach, t) * (0.9 + 0.3 * f32(j - 1));
            }
            let beer = exp(-shadow * 0.9);
            let powder = 1.0 - exp(-d * 2.0);
            let lit = sun_col * beer * powder * (0.5 + 1.5 * pow(sun_dot, 6.0)) + ambient * 0.25 * (0.4 + 0.6 * clamp((p.y - CLOUD_LOW) / (CLOUD_HIGH - CLOUD_LOW), 0.0, 1.0));
            let absorb = exp(-d * step_len);
            light += trans * (1.0 - absorb) * lit;
            trans *= absorb;
            if trans < 0.01 {
                break;
            }
        }
    }

    // Fade distant clouds into the haze.
    let haze = exp(-t0 * 0.02);
    let col = sky * trans + light * haze + sky * (1.0 - haze) * (1.0 - trans);
    return over_scene(tone_map(col), in.uv);
}
