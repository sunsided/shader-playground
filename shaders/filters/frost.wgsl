// Frosted window: ice ferns grow in from the edges of the pane. Each fern is drawn as a
// distance field: a stem from a seed point, side branches at a fixed crystal angle every
// few steps (shorter toward the tip), and twigs on the branches. Under the ferns lies a
// matte film of fine needles. Thick ice scatters light: the scene behind is blurred more
// the thicker it is and bent along the ice's slopes. Just past the growth front a band of
// condensation mists the glass, and inside, facets catch the light and twinkle.

struct Params {
    coverage: f32,
    blur: f32,
    scale: f32,
    sparkle: f32,
};
@group(1) @binding(0) var<uniform> params: Params;

// Integer PCG hash on the float bits: no stripes, unlike `fract(sin(x))` hashes.
fn pcg2d(v0: vec2<u32>) -> vec2<u32> {
    var v = v0 * 1664525u + 1013904223u;
    v.x += v.y * 1664525u;
    v.y += v.x * 1664525u;
    v = v ^ (v >> vec2<u32>(16u));
    v.x += v.y * 1664525u;
    v.y += v.x * 1664525u;
    v = v ^ (v >> vec2<u32>(16u));
    return v;
}

fn hash21(p: vec2<f32>) -> f32 {
    return f32(pcg2d(bitcast<vec2<u32>>(p)).x) / 4294967295.0;
}

fn frost_noise(p: vec2<f32>) -> f32 {
    let i = floor(p);
    let f = fract(p);
    let u = f * f * (3.0 - 2.0 * f);
    let a = hash21(i);
    let b = hash21(i + vec2<f32>(1.0, 0.0));
    let c = hash21(i + vec2<f32>(0.0, 1.0));
    let d = hash21(i + vec2<f32>(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

fn frost_fbm(p0: vec2<f32>) -> f32 {
    var p = p0;
    var amp = 0.5;
    var sum = 0.0;
    for (var i = 0; i < 5; i++) {
        sum += amp * frost_noise(p);
        p = mat2x2<f32>(0.8, 0.6, -0.6, 0.8) * p * 2.03 + 1.7;
        amp *= 0.5;
    }
    return sum;
}

/// The crystal branching angle: 60 degrees, as in hexagonal ice.
const SIN_A: f32 = 0.8660254;
const COT_A: f32 = 0.5773503;

/// Side branches off a stem along +s of length `len`: distance to the nearest branch,
/// with its coordinates (along it, across it signed) and its length.
fn branches(s: f32, t: f32, len: f32, spacing: f32, ratio: f32) -> vec4<f32> {
    let tt = abs(t);
    // Where a 60-degree line through this point meets the stem, snapped to a branch root.
    let meet = s - tt * COT_A;
    let root = clamp(round(meet / spacing) * spacing, spacing, max(len - spacing, spacing));
    let blen = max(len - root, 0.0) * ratio;
    let along = tt / SIN_A + (meet - root) * 0.5;
    let across = (meet - root) * SIN_A;
    let past = max(along - blen, 0.0) + max(-along, 0.0);
    return vec4<f32>(length(vec2<f32>(across, past)), along, across, blen);
}

// Distance to one fern seen at local coordinates (s along the stem, t across).
fn fern(s: f32, t: f32, len: f32) -> vec2<f32> {
    let stem = length(vec2<f32>(t, max(s - len, 0.0) + max(-s, 0.0)));
    let b = branches(s, t, len, 0.09, 0.42);
    let twig = branches(b.y, b.z, b.w, 0.035, 0.45);
    // Thinner toward the tips: width falls with distance along the fern.
    let w_stem = 0.012 * (1.0 - 0.7 * clamp(s / len, 0.0, 1.0)) + 0.002;
    let w_branch = 0.006 * (1.0 - 0.6 * clamp(b.y / max(b.w, 1e-3), 0.0, 1.0)) + 0.0015;
    let d = min(min(stem - w_stem, b.x - w_branch), twig.x - 0.0015);
    return vec2<f32>(d, w_stem);
}

// Distance to the nearest fern of one layer at `p` (cells of size 1 / `scale`): seeds in
// this cell and its neighbours, each growing only where the frost has reached it, with a
// random heading and a gentle curve.
fn fern_layer(p: vec2<f32>, aspect: f32, scale: f32, salt: f32) -> f32 {
    var d = 1e3;
    let base = floor(p);
    for (var y = -1; y <= 1; y++) {
        for (var x = -1; x <= 1; x++) {
            let cell = base + vec2<f32>(f32(x), f32(y));
            let h = vec4<f32>(hash21(cell + salt), hash21(cell + 11.3 + salt), hash21(cell + 23.9 + salt), hash21(cell + 31.1 + salt));
            let seed = cell + 0.5 + (h.xy - 0.5) * 0.8;
            let grown = growth(seed / (vec2<f32>(aspect, 1.0) * scale), aspect);
            if grown < -0.1 {
                continue;
            }
            let ang = h.z * 6.28318;
            let dir = vec2<f32>(cos(ang), sin(ang));
            let rel = p - seed;
            let len = 0.5 + 0.9 * clamp(grown + 0.1, 0.0, 1.0);
            let s = dot(rel, dir);
            let curve = (h.w - 0.5) * 0.5;
            let t = dot(rel, vec2<f32>(-dir.y, dir.x)) - curve * s * s;
            d = min(d, fern(s, t, len).x);
        }
    }
    return d;
}

// How far the ice has grown here: positive inside the frost, negative toward the clear
// middle. Grows in from the edges with a ragged front.
fn growth(uv: vec2<f32>, aspect: f32) -> f32 {
    let c = (uv - 0.5) * vec2<f32>(aspect, 1.0);
    let edge = length(c * vec2<f32>(0.75 / aspect * 1.78, 1.0) * 1.6);
    return edge + frost_fbm(uv * 4.0) * 0.45 - 1.35 + params.coverage;
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let aspect = post.size.x / post.size.y;
    let g = growth(in.uv, aspect);
    let p = in.uv * vec2<f32>(aspect, 1.0) * params.scale;
    let px = params.scale / post.size.y;

    // Two layers of ferns: large ones, and a denser layer of small ones between them.
    let d = min(fern_layer(p, aspect, params.scale, 0.0), fern_layer(p * 2.3, aspect, params.scale * 2.3, 57.0) / 2.3);
    let ferns = 1.0 - smoothstep(-px * 0.5, px, d);
    // Relief of the ferns: high on their spines, for refraction.
    let ridge = exp(-max(d, 0.0) / max(px * 2.0, 0.003)) * 0.6 + ferns * 0.4;

    // Film of fine needles under the ferns, and mist just past the front.
    let film = smoothstep(0.0, 0.25, g) * (0.55 + 0.45 * frost_fbm(in.uv * vec2<f32>(aspect, 1.0) * 60.0));
    let mist = smoothstep(-0.45, -0.02, g) * (1.0 - smoothstep(-0.02, 0.1, g));
    let ice = clamp(max(film * 0.75, ferns), 0.0, 1.0);

    // Scattering: blur grows with the ice's thickness, bent along its slopes.
    let slope = vec2<f32>(dpdx(ridge), dpdy(ridge));
    let texel = 1.0 / post.size;
    let radius = params.blur * (ice * 0.9 + mist * 0.6 + film * 0.5);
    let jitter = hash21(in.pos.xy) * 6.28318;
    var behind = vec3<f32>(0.0);
    for (var i = 0; i < 20; i++) {
        let a = f32(i) * 2.39996 + jitter;
        let r = sqrt((f32(i) + 0.5) / 20.0) * radius;
        behind += textureSampleLevel(input_tex, linear_sampler, in.uv + (vec2<f32>(cos(a), sin(a)) * r - slope * 40.0) * texel, 0.0).rgb;
    }
    behind /= 20.0;

    // Ice colour: milky blue-white, the fern spines brightest; mist lifts toward grey.
    let lum = dot(behind, vec3<f32>(0.2126, 0.7152, 0.0722));
    let frost_col = vec3<f32>(0.75, 0.85, 0.98) * (0.22 + 0.3 * lum);
    var col = behind * (1.0 - 0.45 * ice);
    col += frost_col * (film * 0.6 + ferns * 0.6);
    col += vec3<f32>(0.85, 0.92, 1.0) * ferns * ridge * 0.15;
    col = mix(col, col * 0.75 + vec3<f32>(0.12, 0.13, 0.15), mist * 0.6);

    // Facets: a few pixels of ice catch the light and twinkle, slightly prismatic.
    let facet = floor(in.pos.xy / 2.0);
    let hf = hash21(facet);
    let twinkle = 0.5 + 0.5 * sin(post.time * (1.5 + 3.0 * hash21(facet + 3.3)) + hf * 40.0);
    let glint = step(0.993, hf) * ice * twinkle;
    let prism = 0.6 + 0.4 * cos(6.28318 * (hash21(facet + 8.1) + vec3<f32>(0.0, 0.33, 0.67)));
    col += prism * glint * params.sparkle * 1.5;
    return vec4<f32>(col, 1.0);
}
