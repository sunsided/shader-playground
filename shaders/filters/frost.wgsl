// Frosted window: ice ferns grow in from the edges of the pane over a granular frost film.
// - Growth: a ragged front (rounded-rect edge distance plus fbm) decides where ice has
//   reached; coverage pushes it toward the centre. Ice is thickest at the frame.
// - Ferns: distance fields in three layers of scale. Each seed grows a gently curved stem
//   pointing roughly inward; side branches leave at the 60-degree angle of hexagonal ice
//   (alternating sides, lengths varied per branch), and twigs leave the branches the same
//   way: three levels. Lines thin toward their tips and carry a soft scattering halo, so
//   ferns read feathery rather than inked. Small ferns crowd the edges.
// - Film: fine needles (noise stretched at +-30 degrees around the local growth direction)
//   under a grainy haze, with a feathered growth front and a band of fogged condensation
//   just past it.
// - Optics: the scene is blurred by a disc proportional to the ice thickness, bent by the
//   needle field and fern relief, dimmed and lifted toward milky blue-white by scattered
//   light. Lines thinner than a pixel are drawn a pixel wide but fainter (no aliasing).
// - Glints: sparse facets on ridges catch the light and twinkle, slightly prismatic.
// params: coverage = how far the ice has grown, blur = scattering blur radius (pixels),
//         scale = fern size (cells per screen height), sparkle = glint strength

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

fn hash22(p: vec2<f32>) -> vec2<f32> {
    return vec2<f32>(pcg2d(bitcast<vec2<u32>>(p))) / 4294967295.0;
}

fn vnoise(p: vec2<f32>) -> f32 {
    let i = floor(p);
    let f = fract(p);
    let u = f * f * (3.0 - 2.0 * f);
    let a = hash21(i);
    let b = hash21(i + vec2<f32>(1.0, 0.0));
    let c = hash21(i + vec2<f32>(0.0, 1.0));
    let d = hash21(i + vec2<f32>(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

fn fbm(p0: vec2<f32>, octaves: i32) -> f32 {
    var p = p0;
    var amp = 0.5;
    var sum = 0.0;
    for (var i = 0; i < octaves; i++) {
        sum += amp * vnoise(p);
        p = mat2x2<f32>(0.8, 0.6, -0.6, 0.8) * p * 2.03 + 1.7;
        amp *= 0.5;
    }
    return sum;
}

/// The crystal branching angle: 60 degrees, as in hexagonal ice.
const SIN_A: f32 = 0.8660254;
const COT_A: f32 = 0.5773503;

/// Side branches off a stem along +s of length `len`, alternating sides: distance to the
/// nearest branch, with its coordinates (along it, across it signed) and its length.
fn branches(s: f32, t: f32, len: f32, spacing: f32, ratio: f32, salt: f32) -> vec4<f32> {
    let tt = abs(t);
    let side = select(0.0, 0.5, t < 0.0);
    // Where a 60-degree line through this point meets the stem, snapped to a branch root.
    let meet = s - tt * COT_A - side * spacing;
    let k = clamp(round(meet / spacing), 1.0, max(floor(len / spacing) - 1.0, 1.0));
    let root = k * spacing;
    // Ragged lengths, not a tapering "tree": a slow taper, wide per-branch variation and the
    // odd branch that runs long and becomes a frond of its own.
    let hv = hash21(vec2<f32>(k + side * 7.0, salt));
    let vary = select(0.3 + 1.0 * hv, 1.6, hv > 0.93);
    let blen = len * ratio * (0.4 + 0.6 * max(1.0 - root / len, 0.0)) * vary;
    let along = tt / SIN_A + (meet - root) * 0.5;
    let across = (meet - root) * SIN_A;
    let past = max(along - blen, 0.0) + max(-along, 0.0);
    return vec4<f32>(length(vec2<f32>(across, past)), along, across, blen);
}

// Line coverage of a feature at distance `d` from its centre line with half width `w`:
// lines thinner than a pixel (`pxc`, in cells) are drawn a pixel wide but fainter, so fine
// twigs read as a soft sheen instead of aliasing.
fn line(d: f32, w: f32, pxc: f32) -> f32 {
    let we = max(w, pxc * 0.6);
    return (1.0 - smoothstep(we - pxc * 0.5, we + pxc * 0.5, d)) * (w / we);
}

// One fern at local coordinates (s along the stem, t across): line coverage and the
// distance to its nearest line (cells). `twigs` fades the third level in.
fn fern(s: f32, t: f32, len: f32, salt: f32, twigs: f32, pxc: f32) -> vec2<f32> {
    let along = clamp(s / len, 0.0, 1.0);
    let stem = length(vec2<f32>(t, max(s - len, 0.0) + max(-s, 0.0)));
    let b = branches(s, t, len, 0.065, 0.55, salt);
    let bfrac = clamp(b.y / max(b.w, 1e-3), 0.0, 1.0);
    let w_stem = 0.0065 * (1.0 - 0.7 * along) + 0.0015;
    let w_branch = 0.004 * (1.0 - 0.7 * bfrac) * (1.0 - 0.5 * along) + 0.001;
    // Crystals thin out toward the tips, so fronds fade into the glass.
    var cov = max(line(stem, w_stem, pxc), line(b.x, w_branch, pxc) * 0.9 * (1.0 - 0.5 * bfrac)) * (1.0 - 0.45 * along);
    var d = min(stem - w_stem, b.x - w_branch);
    if twigs > 0.0 {
        let tw = branches(b.y, b.z, b.w, 0.03, 0.5, salt + 3.1);
        cov = max(cov, line(tw.x, 0.0011, pxc) * 0.75 * twigs);
        d = min(d, tw.x - 0.0011);
    }
    return vec2<f32>(cov, d);
}

// Pane position in screen-height units, centred, and the half extents.
fn centred(uv: vec2<f32>, aspect: f32) -> vec2<f32> {
    return (uv - 0.5) * vec2<f32>(aspect, 1.0);
}

// How far the ice has grown here: positive inside the frost, negative toward the clear
// middle. Rounded-rect distance from the frame, made ragged.
fn growth(c: vec2<f32>, aspect: f32, octaves: i32) -> f32 {
    let half = vec2<f32>(aspect * 0.5, 0.5);
    let q = abs(c) - half + 0.45;
    let inner = length(max(q, vec2<f32>(0.0))) + min(max(q.x, q.y), 0.0);
    // inner: about 0.45 at the frame, falling toward the middle.
    return inner + (fbm(c * 3.0 + 7.0, octaves) - 0.5) * 0.5 - 0.62 + params.coverage * 0.75;
}

// Distance to the nearest fern of one layer at `p` (cells of size 1 / `scale` in screen
// heights; `p` is centred). Seeds grow only where the ice has reached them, point inward
// within a spread, and curve gently. Returns line coverage and distance (cells).
fn fern_layer(p: vec2<f32>, aspect: f32, scale: f32, salt: f32, twigs: f32, pxc: f32) -> vec2<f32> {
    var best = vec2<f32>(0.0, 1e3);
    let base = floor(p);
    let half = vec2<f32>(aspect * 0.5, 0.5);
    for (var y = -1; y <= 1; y++) {
        for (var x = -1; x <= 1; x++) {
            let cell = base + vec2<f32>(f32(x), f32(y));
            let h = vec4<f32>(hash22(cell + salt), hash22(cell + salt + 23.9));
            let seed = cell + 0.5 + (h.xy - 0.5) * 0.7;
            let sc = seed / scale;
            let grown = growth(sc, aspect, 2) + (h.w - 0.5) * 0.15;
            if grown < 0.0 {
                continue;
            }
            // Inward: away from the nearest frame edge, spread by up to +-50 degrees.
            let v = sc / half;
            let v3 = v * v * v;
            let inward = -v3 / max(length(v3), 1e-4);
            let spread = (h.z - 0.5) * 1.75;
            let dir = vec2<f32>(inward.x * cos(spread) - inward.y * sin(spread), inward.x * sin(spread) + inward.y * cos(spread));
            let rel = p - seed;
            let len = (0.45 + 0.55 * h.w) * clamp(grown * 6.0, 0.15, 1.0);
            let s = dot(rel, dir);
            let curve = (h.w - 0.5) * 0.7;
            let t = dot(rel, vec2<f32>(-dir.y, dir.x)) - curve * s * s;
            let f = fern(s, t, len, h.x * 91.0, twigs, pxc);
            best = vec2<f32>(max(best.x, f.x * (0.5 + 0.5 * fract(h.x * 7.31))), min(best.y, f.y));
        }
    }
    return best;
}

fn scene(uv: vec2<f32>) -> vec3<f32> {
    return textureSampleLevel(input_tex, linear_sampler, uv, 0.0).rgb;
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let aspect = post.size.x / post.size.y;
    let c = centred(in.uv, aspect);
    let px = 1.0 / post.size.y;
    let g = growth(c, aspect, 5);
    let ice_zone = smoothstep(-0.02, 0.12, g);

    // Ferns in three layers of scale, each line with a soft halo of scattering.
    let s1 = params.scale;
    let s2 = s1 * 2.1;
    let s3 = s1 * 4.4;
    // Twigs only where they stay wider than a couple of pixels.
    let tw1 = smoothstep(2.0, 4.0, 0.03 / s1 / px);
    let tw2 = smoothstep(2.0, 4.0, 0.03 / s2 / px);
    // A gentle warp so stems and branches waver instead of running ruler-straight.
    let cw = c + (vec2<f32>(vnoise(c * 7.0), vnoise(c * 7.0 + 13.0)) - 0.5) * 0.025;
    // Ferns are masked out past the front anyway: skip them in the clear middle.
    var f1 = vec2<f32>(0.0, 1e3);
    var f2 = vec2<f32>(0.0, 1e3);
    if g > -0.1 {
        f1 = fern_layer(cw * s1, aspect, s1, 0.0, tw1, px * s1);
        f2 = fern_layer(cw * s2, aspect, s2, 57.0, tw2, px * s2);
    }
    var f3 = vec2<f32>(0.0, 1e3);
    if g > 0.04 {
        f3 = fern_layer(cw * s3, aspect, s3, 131.0, 0.0, px * s3);
    }
    let line1 = f1.x;
    let line2 = f2.x;
    let line3 = f3.x * smoothstep(0.04, 0.16, g);
    let halo = smoothstep(-0.1, 0.0, g) * (exp(-max(f1.y / s1, 0.0) / (5.0 * px)) * 0.5 + exp(-max(f2.y / s2, 0.0) / (3.5 * px)) * 0.4 + exp(-max(f3.y / s3, 0.0) / (2.5 * px)) * 0.3);
    let ferns = clamp(line1 + line2 * 0.85 + line3 * 0.7, 0.0, 1.0) * smoothstep(-0.1, 0.0, g);

    // Film: fine needles growing inward (two stretched noises at +-30 degrees around the
    // local growth direction), under a grainy haze, with a feathered front.
    let v = c / vec2<f32>(aspect * 0.5, 0.5);
    let v3 = v * v * v;
    let inward = -v3 / max(length(v3), 1e-4);
    let pf = c * 160.0;
    let ca = vec2<f32>(dot(inward, vec2<f32>(0.866, 0.5)), dot(inward, vec2<f32>(-0.5, 0.866)));
    let cb = vec2<f32>(dot(inward, vec2<f32>(0.866, -0.5)), dot(inward, vec2<f32>(0.5, 0.866)));
    let n0 = vnoise(vec2<f32>(dot(pf, ca) * 0.3, dot(pf, vec2<f32>(-ca.y, ca.x)) * 2.5));
    let n1 = vnoise(vec2<f32>(dot(pf, cb) * 0.3, dot(pf, vec2<f32>(-cb.y, cb.x)) * 2.5) + 5.0);
    let n2 = vnoise(pf * 0.7 + 9.0);
    let needles = pow(max(n0, n1), 3.0) * (0.6 + 0.8 * n2);
    let grain = vnoise(c * 420.0) * 0.6 + vnoise(c * 900.0) * 0.4;
    let front = g + (fbm(c * 22.0, 3) - 0.5) * 0.12;
    let film = smoothstep(-0.02, 0.18, front) * (0.35 + 0.4 * needles + 0.25 * grain);
    let mist = smoothstep(-0.22, -0.01, front) * (1.0 - smoothstep(-0.01, 0.06, front)) * (0.6 + 0.4 * grain);

    // Thickness drives scattering; edges of the frame are thickest.
    let thick = clamp(film * (0.5 + 0.8 * clamp(g * 2.0, 0.0, 1.0)) + ferns * 0.8 + halo * 0.35 * ice_zone + mist * 0.3, 0.0, 1.0);
    // Refraction: the needle field's own variation, standing in for the ice slopes (screen
    // derivatives would come out in 2x2 blocks).
    let slope = (vec2<f32>(n0 - n1, n2 - 0.5 * (n0 + n1)) * film + vec2<f32>(halo - ferns) * 0.3) * thick;

    let texel = 1.0 / post.size;
    let radius = params.blur * (0.25 + 1.1 * thick) * step(0.02, thick);
    let rot = hash21(in.pos.xy) * 6.28318;
    var behind = vec3<f32>(0.0);
    // Clear glass needs one tap, not twenty.
    let taps = select(1, 20, radius > 0.0);
    for (var i = 0; i < taps; i++) {
        let a = f32(i) * 2.39996 + rot;
        let r = sqrt((f32(i) + 0.5) / 20.0) * radius;
        behind += scene(in.uv + (vec2<f32>(cos(a), sin(a)) * r + slope * 6.0) * texel);
    }
    behind /= f32(taps);

    // Ice: dims what's behind, lifted toward milky blue-white by light scattered from the
    // scene (wide average) and the room.
    let lum = dot(behind, vec3<f32>(0.2126, 0.7152, 0.0722));
    let ice_white = vec3<f32>(0.78, 0.86, 0.96);
    var col = behind * (1.0 - 0.6 * thick);
    let dense = 0.6 + 0.9 * clamp(g * 2.5, 0.0, 1.0);
    col += ice_white * (0.08 + 0.55 * lum) * (film * dense + mist * 0.35);
    col += ice_white * (0.12 + 0.6 * lum) * halo * 0.4 * ice_zone;
    col += vec3<f32>(0.88, 0.94, 1.0) * (0.5 + 0.7 * lum) * ferns;

    // Glints: single-pixel facets on the ice catch the light and twinkle.
    let hf = hash21(floor(in.pos.xy));
    let rate = 0.7 + 2.5 * hash21(floor(in.pos.xy) + 3.3);
    let twinkle = pow(max(sin(post.time * rate + hf * 400.0), 0.0), 6.0);
    let where_ice = clamp(ferns * 1.5 + film * needles * dense, 0.0, 1.0);
    let glint = step(0.996, hf) * where_ice * twinkle;
    let prism = 0.75 + 0.25 * cos(6.28318 * (fract(hf * 37.0) + vec3<f32>(0.0, 0.33, 0.67)));
    col += prism * glint * params.sparkle * 3.0;
    return vec4<f32>(col, 1.0);
}
