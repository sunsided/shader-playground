// Rainy window: a pane fogged with condensation, beaded with drops and cut by runners.
// - Fog: the scene blurred (a jittered 24-tap disc plus a 6-tap wide ring for light
//   glowing through) and lifted by scattered room light,
//   thicker in broad breath-like clouds and textured by two layers of resolved micro
//   droplets, each a tiny lens with a glint on top and a darker lower lip.
// - Drops: every drop is a smooth kernel; a polynomial smooth max of the kernels bridges
//   drops that touch into one body of water without raising bumps where they nest. The
//   field gives a height (about a spherical cap for a lone drop) and its analytic gradient
//   the lens normal. Drops sag (fuller at the bottom), grow slowly and evaporate, and each
//   has a dry halo where it soaked up the fog around it.
// - Lens: a drop shows the scene flipped and shrunk (the view is pulled from the far side
//   of the drop), soft and slightly dispersed (five taps along and across the bend). It
//   gathers the light the fog scatters, so it stays clear water over dark scenes; its rim
//   darkens a little by internal reflection, a sharp highlight, soft sheen and fresnel rim
//   of room light sit on it, and focused light glows in its lower half.
// - Runners: big drops in jittered columns slide down in stick-slip steps (a smooth
//   staircase in time), dragging a teardrop tail. Their trail clears the fog and the static
//   drops, leaves a string of shrinking beads and fogs back over the following seconds.
// params: amount = drop density, speed = time scale, fog = condensation density,
//         refraction = lens strength

struct Params {
    amount: f32,
    speed: f32,
    fog: f32,
    refraction: f32,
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

/// Field threshold and the visible radius of a lone drop in kernel units.
const T: f32 = 0.3;
const S0: f32 = 0.6741;

/// The merged drop field: value, gradient (per screen-height unit), the blended drop radius
/// (for the lens size of merged drops) and the dry-halo field.
struct Field {
    f: f32,
    g: vec2<f32>,
    rw: f32,
    halo: f32,
};

// Add one drop of visible radius `r` centred at `c` (kernel (1 - s^2)^2). Drops sag: the
// half below the centre (+y is down) is stretched, the top squashed.
fn blob(fld: ptr<function, Field>, p: vec2<f32>, c: vec2<f32>, r: f32) {
    if r <= 0.0 {
        return;
    }
    let big_r = r / S0;
    let d = p - c;
    let sy = select(1.14, 0.86, d.y > 0.0);
    let q = vec2<f32>(d.x, d.y * sy) / big_r;
    let s2 = dot(q, q);
    if s2 < 1.0 {
        let u = 1.0 - s2;
        let f = u * u;
        let g = -4.0 * u * vec2<f32>(q.x, q.y * sy) / big_r;
        // Polynomial smooth max, not a sum: touching drops bridge into one, but a drop
        // inside a bigger one does not raise a bump on it.
        let k = 0.3;
        let w = clamp(0.5 + 0.5 * (f - (*fld).f) / k, 0.0, 1.0);
        (*fld).f = mix((*fld).f, f, w) + k * w * (1.0 - w);
        (*fld).g = mix((*fld).g, g, w);
        (*fld).rw = mix((*fld).rw, r, w);
    }
    let sh = s2 * 0.3;
    if sh < 1.0 {
        let uh = 1.0 - sh;
        (*fld).halo += uh * uh * uh;
    }
}

/// Runner column width, in screen heights.
const COL: f32 = 0.075;

// The fixed path runners of column `c` take: x at height `y` (screen-height units).
fn runner_x(c: f32, y: f32) -> f32 {
    let h = hash22(vec2<f32>(c, 5.0));
    let wob = 0.22 * sin(y * 9.0 + h.x * 6.28) + 0.12 * sin(y * 23.0 + h.y * 17.0) + 0.05 * sin(y * 61.0 + h.x * 40.0);
    return (c + 0.5 + (h.y - 0.5) * 0.3 + wob) * COL;
}

// Runners: per column at most one big drop sliding down in stick-slip steps with a
// teardrop tail; adds them to the field and returns how fresh the trail is here (1 just
// behind a runner, fading as the glass fogs over again).
fn runners(fld: ptr<function, Field>, p: vec2<f32>, t: f32) -> f32 {
    var wipe = 0.0;
    let column = floor(p.x / COL);
    for (var k = -1; k <= 1; k++) {
        let c = column + f32(k);
        let h = vec4<f32>(hash21(vec2<f32>(c, 3.0)), hash21(vec2<f32>(c, 9.0)), hash21(vec2<f32>(c, 27.0)), hash21(vec2<f32>(c, 41.0)));
        if h.z > params.amount * 0.75 {
            continue;
        }
        // Stick-slip: a smooth staircase in time, each step a quick slide of `stride`.
        let rate = 0.35 + 0.6 * h.x;
        let stride = 0.05 + 0.08 * h.w;
        let tau = t * rate + h.y * 40.0;
        let ft = fract(tau);
        let slide = ft * ft * ft * (ft * (ft * 6.0 - 15.0) + 10.0);
        let travel = (floor(tau) + pow(slide, 2.5)) * stride;
        let span = 1.6;
        let lap = floor(travel / span);
        let yh = travel - lap * span - 0.3;
        let r = 0.016 + 0.012 * h.w;
        let lap_seed = c * 13.0 + lap;
        if abs(p.y - yh) < 0.08 {
            blob(fld, p, vec2<f32>(runner_x(c, yh), yh), r);
            for (var j = 1; j <= 3; j++) {
                let yt = yh - r * 0.45 * f32(j);
                blob(fld, p, vec2<f32>(runner_x(c, yt), yt), r * (1.0 - 0.2 * f32(j)));
            }
        }

        // Trail above the drop: a cleared strip, ragged at its edges, fogging over with age.
        // Fades out while the runner is off screen, so the next lap doesn't pop it away.
        let gone = 1.0 - smoothstep(1.0, 1.3, yh);
        let behind = yh - p.y;
        if behind > 0.0 {
            let age = behind / (stride * rate);
            let px = runner_x(c, p.y);
            let rag = 0.75 + 0.5 * vnoise(vec2<f32>(p.y * 90.0, c));
            let width = r * 0.7 * rag * (1.0 - 0.4 * smoothstep(0.0, 25.0, age));
            let in_trail = 1.0 - smoothstep(width * 0.3, width * 1.1, abs(p.x - px));
            wipe = max(wipe, in_trail * exp(-age * 0.12) * gone);
            // Beads left behind in slots along the trail, shrinking as they evaporate.
            let slot_h = 0.011;
            let slot = floor(p.y / slot_h);
            for (var j = -1; j <= 1; j++) {
                let s = slot + f32(j);
                let hb = hash22(vec2<f32>(lap_seed, s));
                let yb = (s + 0.5) * slot_h;
                let keep = step(0.42, hb.x) * step(r * 2.0, yh - yb);
                let rb = (0.0022 + 0.0042 * hb.y * hb.y) * keep * gone * (1.0 - smoothstep(10.0, 45.0, (yh - yb) / (stride * rate)));
                let xb = runner_x(c, yb) + (hb.x - 0.7) * r * 1.1;
                blob(fld, p, vec2<f32>(xb, yb), rb);
            }
        }
    }
    return wipe;
}

// Static drops of one layer: one per jittered cell (with probability `amount`), searched
// over the neighbours so big drops can reach across cells. Each grows, sits and fades.
fn statics(fld: ptr<function, Field>, p: vec2<f32>, t: f32, cell: f32, rmin: f32, rmax: f32, salt: f32, wipe: f32) {
    let base = floor(p / cell);
    for (var y = -1; y <= 1; y++) {
        for (var x = -1; x <= 1; x++) {
            let id = base + vec2<f32>(f32(x), f32(y));
            let h = vec4<f32>(hash22(id + salt), hash22(id + salt + 31.7));
            if h.w > params.amount {
                continue;
            }
            let centre = (id + 0.5 + (h.xy - 0.5) * 0.8) * cell;
            let life = fract(t * (0.015 + 0.02 * h.x) + h.z);
            let grow = sqrt(smoothstep(0.0, 0.6, life)) * (1.0 - smoothstep(0.88, 1.0, life));
            let size = h.z * h.y;
            blob(fld, p, centre, mix(rmin, rmax, size) * grow * (1.0 - wipe));
        }
    }
}

// One layer of micro droplets: a tiny spherical cap per cell (most cells), returning its
// normal xy and height.
fn micro(p: vec2<f32>, salt: f32) -> vec3<f32> {
    let id = floor(p);
    let h = vec4<f32>(hash22(id + salt), hash22(id + salt + 7.3));
    // Many small, few big, and a third of the cells empty: no bubble-wrap regularity.
    let r = (0.1 + 0.34 * h.z * h.z) * step(0.33, h.w);
    let q = (p - id - 0.5 - (h.xy - 0.5) * (0.9 - 2.0 * r)) / max(r, 1e-3);
    let s2 = dot(q, q);
    return select(vec3<f32>(0.0), vec3<f32>(q, sqrt(max(1.0 - s2, 0.0))), s2 < 1.0);
}

fn scene(uv: vec2<f32>) -> vec3<f32> {
    return textureSampleLevel(input_tex, linear_sampler, uv, 0.0).rgb;
}

fn luma(c: vec3<f32>) -> f32 {
    return dot(c, vec3<f32>(0.2126, 0.7152, 0.0722));
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let t = post.time * params.speed;
    let aspect = post.size.x / post.size.y;
    // Screen-height units, y down.
    let p = in.uv * vec2<f32>(aspect, 1.0);
    let px = 1.0 / post.size.y;
    let to_uv = vec2<f32>(1.0 / aspect, 1.0);
    let light = normalize(vec3<f32>(-0.45, -0.65, 0.6));

    var fld = Field(0.0, vec2<f32>(0.0), 0.0, 0.0);
    let wipe = runners(&fld, p, t);
    statics(&fld, p, t, 0.055, 0.005, 0.026, 0.0, wipe);
    statics(&fld, p + 0.37, t * 1.3, 0.024, 0.0022, 0.0085, 19.0, wipe);

    let excess = fld.f - T;
    let gl = length(fld.g);
    // Coverage with an anti-aliased rim: the field's distance to threshold in pixels.
    let cover = clamp(excess / max(gl * px, 1e-5) + 0.5, 0.0, 1.0);
    let r_avg = fld.rw;
    // Height of the cap (in screen heights) and its slope, from the field.
    let hs = r_avg * S0;
    let grad_h = hs * fld.g / (2.0 * sqrt(max(excess, 1e-4) * (1.0 - T)));
    let n = normalize(vec3<f32>(-grad_h, 1.0));

    // Fog: thicker in patches, thinned around drops (they soaked it up), cleared by trails.
    // Broad breath-like clouds first, then smaller patches, so the fog has real variation.
    let breath = smoothstep(0.25, 0.75, vnoise(p * 1.4 + 2.0) * 0.7 + vnoise(p * 3.5) * 0.3);
    let patches = vnoise(p * 9.0 + 4.0);
    let density = clamp(params.fog * (0.45 + 0.75 * breath + 0.2 * patches), 0.0, 1.0) * (1.0 - wipe) * (1.0 - 0.55 * clamp(fld.halo, 0.0, 1.0));

    // Micro droplets: two dense layers of tiny lenses (fade where they get sub-pixel).
    let m1 = micro(p / (11.0 * px), 3.0);
    // The second layer's grid is rotated, so the two lattices never line up (its normal
    // is rotated back).
    let rot2 = mat2x2<f32>(0.8, 0.6, -0.6, 0.8);
    let m2r = micro(rot2 * p / (6.5 * px) + 0.5, 11.0);
    let m2 = vec3<f32>(transpose(rot2) * m2r.xy, m2r.z);
    let m = select(m2, m1, m1.z > 0.0);

    let rot = hash21(in.pos.xy) * 6.28318;
    let radius = (8.0 + 26.0 * density) * px;
    var blurred = vec3<f32>(0.0);
    for (var i = 0; i < 24; i++) {
        let a = f32(i) * 2.39996 + rot;
        let rr = sqrt((f32(i) + 0.5) / 24.0) * radius;
        blurred += scene(in.uv + (vec2<f32>(cos(a), sin(a)) * rr + m.xy * 4.0 * px) * to_uv);
    }
    blurred /= 24.0;
    // Wide scatter: light from further away glows through the condensation.
    var wide = vec3<f32>(0.0);
    for (var i = 0; i < 6; i++) {
        let a = f32(i) * 1.0472 + rot;
        wide += scene(in.uv + vec2<f32>(cos(a), sin(a)) * 80.0 * px * to_uv);
    }
    wide /= 6.0;
    let lum = luma(blurred);
    let glow = mix(blurred, wide, 0.4);
    var fog_col = blurred * 0.55 + vec3<f32>(0.64, 0.67, 0.72) * (0.06 + 0.3 * luma(glow)) + glow * 0.15;
    // Each micro droplet: lit cap toward the light, dark lip opposite, a pin glint.
    let mn = normalize(vec3<f32>(m.xy * 0.8, m.z + 0.2));
    let mlit = dot(mn.xy, light.xy);
    let has = step(0.001, m.z);
    fog_col *= 1.0 + has * (0.25 * mlit - 0.1 * smoothstep(0.6, 1.0, length(m.xy)) + 0.03);
    fog_col += vec3<f32>(pow(max(dot(mn, light), 0.0), 60.0)) * has * 0.35 * (0.2 + lum);

    let clear = scene(in.uv);
    var col = mix(clear, fog_col, density);
    // A faint wet sheen left on cleared glass.
    col += vec3<f32>(0.02) * wipe * params.fog;

    // Drops: lenses pulling a flipped, shrunk view from across the drop.
    if cover > 0.0 {
        let reach = r_avg * (1.6 + 1.4 * params.refraction);
        // Taps along the bend and across it: a soft image (no hard horizon split inside
        // the drop) with a touch of dispersion, red bent least.
        let ruv = in.uv - n.xy * reach * to_uv;
        let spread = n.xy * (reach * 0.3 + 2.0 * px) * to_uv;
        let side = vec2<f32>(-n.y, n.x) * (r_avg * 0.5 + 2.0 * px) * to_uv;
        let ta = scene(ruv + spread);
        let tb = scene(ruv);
        let tc = scene(ruv - spread);
        let soft = (ta + tb + tc + scene(ruv + side) + scene(ruv - side)) / 5.0;
        var inside = mix(soft, vec3<f32>(ta.r, tb.g, tc.b), 0.5);
        let tilt = length(n.xy);
        // The drop is clear water in the fog: it also gathers the light the fog around it
        // scatters, so it never drops below its surroundings into an opaque bead.
        inside = inside * 1.05 + fog_col * 0.4;
        // Total internal reflection at the steep rim: a darker ring, capped so it stays water.
        inside *= 1.0 - 0.3 * smoothstep(0.6, 0.95, tilt);
        // Light focused into the lower half (away from the light), even over dark scenes.
        let caustic = smoothstep(0.1, 0.8, dot(n.xy, -normalize(light.xy))) * (1.0 - smoothstep(0.6, 0.9, tilt));
        inside += (vec3<f32>(0.05, 0.055, 0.06) + 0.45 * soft + 0.25 * glow) * caustic * 0.6;
        // Reflection of the room: sharp highlight, soft sheen, fresnel rim of room light.
        let hv = normalize(light + vec3<f32>(0.0, 0.0, 1.0));
        let nh = max(dot(n, hv), 0.0);
        inside += vec3<f32>(pow(nh, 600.0) * 1.8 + pow(nh, 30.0) * 0.05);
        inside += vec3<f32>(0.6, 0.64, 0.7) * pow(tilt, 4.0) * 0.22 * (0.35 + lum);
        col = mix(col, inside, cover);
    }

    return vec4<f32>(col, 1.0);
}
