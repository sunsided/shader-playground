// Wood floor: oiled planks under a worn clear coat. Each plank is a board sawn from its own
// log: the pith runs along the plank but off to one side and below the face, so the growth
// rings cut the surface as long arches and flames ("cathedrals"). Rings are uneven year to
// year; each fades from pale earlywood into a dark latewood band that ends sharply, and
// the latewood stands a touch proud. The grain parts and flows around knots, which are
// reddish brown with faint rings of their own and a sunken drying check; open pores dash
// the earlywood and fine fibres streak along the grain. Every plank has its own tint,
// ring spacing, age and slight cupping; a few are odd ones out (darker aged stock, a pale
// sapwood edge). Edges are micro-bevelled, butt ends show darker end grain and the seams
// hold dirt. Light runs along the fibres as an anisotropic sheen that shifts with
// the figure. The coat is a second, glossier layer reflecting a soft room, its gloss
// broken up by smudges and uneven buffing; a traffic path
// dulls and greys it, and fine scratches (mostly along the walk direction) catch the light.
// Fine detail fades with distance so it never shimmers.
// params: x = planks across, y = ring density, z = tone (light oak to walnut), w = coat.

// Integer PCG hash on the float's bits, and value noise and fbm on it.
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

fn fbm3(p0: vec3<f32>) -> f32 {
    var p = p0;
    var amp = 0.5;
    var sum = 0.0;
    for (var i = 0; i < 5; i++) {
        sum += amp * noise3(p);
        p = p * 2.03 + vec3<f32>(1.7, 9.2, 4.1);
        amp *= 0.5;
    }
    return sum;
}

// Tilts normal `n` by `slope` (height change per unit along u and v) using a tangent frame
// built from screen-space derivatives, so any mesh with uvs works without stored tangents.
// Call it from uniform control flow (before any discard or branch).
fn bump_normal(n: vec3<f32>, world: vec3<f32>, uv: vec2<f32>, slope: vec2<f32>) -> vec3<f32> {
    let dp1 = dpdx(world);
    let dp2 = dpdy(world);
    let duv1 = dpdx(uv);
    let duv2 = dpdy(uv);
    let dp2perp = cross(dp2, n);
    let dp1perp = cross(n, dp1);
    let t = dp2perp * duv1.x + dp1perp * duv2.x;
    let b = dp2perp * duv1.y + dp1perp * duv2.y;
    // The frame comes out scaled by dot(n, dp1 x dp2), which is negative on every surface
    // facing the camera (screen y points down): undo the sign, or bumps turn into dents.
    let flip = select(1.0, -1.0, dot(n, cross(dp1, dp2)) < 0.0);
    let inv = flip * inverseSqrt(max(max(dot(t, t), dot(b, b)), 1e-20));
    return normalize(n - (t * slope.x + b * slope.y) * inv);
}

// The normal facing the eye: both sides of a sheet are drawn.
fn facing(n: vec3<f32>, world: vec3<f32>) -> vec3<f32> {
    let n0 = normalize(n);
    return select(-n0, n0, dot(n0, scene.eye_time.xyz - world) > 0.0);
}

// GGX specular for light direction `l`, scaled by pi to match scene_light (whose diffuse
// carries no 1/pi), Schlick Fresnel with F0 0.04, clamped against fireflies.
fn ggx(n: vec3<f32>, v: vec3<f32>, l: vec3<f32>, rough: f32) -> f32 {
    let h = normalize(v + l);
    let nl = max(dot(n, l), 0.0);
    let nv = max(dot(n, v), 1e-3);
    let nh = max(dot(n, h), 0.0);
    let a = max(rough * rough, 0.002);
    let a2 = a * a;
    let dd = nh * nh * (a2 - 1.0) + 1.0;
    let k = a * 0.5;
    let vis = 0.25 / ((nl * (1.0 - k) + k) * (nv * (1.0 - k) + k));
    let f = 0.04 + 0.96 * pow(1.0 - max(dot(v, h), 0.0), 5.0);
    return min(a2 / (dd * dd) * vis * f * nl, 40.0);
}

// Fresnel for the environment reflection, dimmed for rough surfaces.
fn env_fresnel(nv: f32, rough: f32) -> f32 {
    return (0.04 + 0.96 * pow(1.0 - max(nv, 0.0), 5.0)) * (1.0 - 0.7 * rough);
}

// Drying checks: at most one tapered split per cell, running along the grain (`a.x`), its
// centre line wandering a little across. `cell` is (along, across) size, `fp` the pixel
// footprint in the same units, `odds` the share of cells holding a check. Returns 0..1.
fn checks(a: vec2<f32>, cell: vec2<f32>, width: f32, fp: f32, odds: f32, salt: f32) -> f32 {
    let row = floor(a.y / cell.y);
    let shift = hash3(vec3<f32>(row, salt, 3.0)).x * cell.x;
    let c = vec2<f32>(floor((a.x + shift) / cell.x), row);
    let h = hash3(vec3<f32>(c, salt));
    let f = vec2<f32>((a.x + shift) / cell.x - c.x, a.y / cell.y - row);
    let half_len = 0.3 + 0.18 * h.y;
    let t = (f.x - 0.5) / half_len;
    let centre = 0.25 + 0.5 * h.z + 0.08 * sin(f.x * 9.0 + h.x * 20.0);
    let w = width * (0.5 + h.x) * max(1.0 - t * t * t * t, 0.0) * (0.6 + 0.4 * sin(f.x * 23.0 + h.y * 9.0));
    let d = abs(f.y - centre) * cell.y;
    return (1.0 - smoothstep(w * 0.5, w * 0.5 + fp, d)) * step(1.0 - odds, h.x) * min(1.0, w / max(fp, 1e-5) + 0.3) * step(abs(t), 1.0);
}

/// Plank length in plank widths.
const PLANK_LENGTH: f32 = 5.0;

// What the board shows at (x across, y along), in plank widths: latewood amount, knot
// cover, distance to the knot, ring phase, and a drying check in the knot.
struct Board {
    late: f32,
    knot: f32,
    dk: f32,
    rings: f32,
    crack: f32,
};

fn board(p0: vec2<f32>, seed: vec3<f32>, density: f32) -> Board {
    // A knot (in about half the planks), slightly elongated along the grain. The grain
    // parts around it: points near it sample the fibre line through its centre, so the
    // rings flow around the knot instead of forming a bullseye.
    let has_knot = step(0.5, fract(seed.z * 7.3));
    let knot = vec2<f32>(0.2 + 0.6 * fract(seed.x * 13.1), PLANK_LENGTH * (0.15 + 0.7 * fract(seed.y * 9.7)));
    let kd = (p0 - knot) * vec2<f32>(1.0, 0.55);
    let dk = length(kd);
    let knot_size = 0.05 + 0.06 * fract(seed.z * 3.7);
    let pull = has_knot * exp(-dk * dk / (knot_size * knot_size * 9.0));
    let p = vec2<f32>(p0.x - (p0.x - knot.x) * pull * 0.85, p0.y);

    // The pith: off to one side and below the face, drifting in depth along the plank.
    let pith_x = (seed.x - 0.5) * 3.0 + 0.5;
    let depth = 0.4 + seed.y * 1.6 + (p.y - PLANK_LENGTH * 0.5) * (seed.z - 0.5) * 0.35;
    var r = length(vec2<f32>(p.x - pith_x, depth));
    r += (noise3(vec3<f32>(p.x * 1.2, p.y * 0.25, seed.x * 50.0)) - 0.5) * 0.25;
    r += (noise3(vec3<f32>(p.x * 6.0, p.y * 1.5, seed.y * 50.0)) - 0.5) * 0.03;
    // Rings bunch up just around the knot.
    r += has_knot * 0.06 * exp(-dk * dk / (knot_size * knot_size * 4.0));
    let knot_cover = has_knot * (1.0 - smoothstep(knot_size * 0.75, knot_size, dk));

    // Good and poor growth years: ring spacing wanders, and so does how dark each gets.
    var rings = r * density;
    rings += (noise3(vec3<f32>(rings * 0.35, seed.z * 40.0, 1.0)) - 0.5) * 1.2;
    let phase = fract(rings);
    let year = hash3(vec3<f32>(floor(rings), seed.x * 31.0, 5.0)).x;
    // Earlywood darkens slowly into the latewood band, which ends sharply.
    let ramp = smoothstep(0.5, 0.93, phase);
    let latewood = ramp * ramp * (1.0 - smoothstep(0.95, 1.0, phase)) * (0.55 + 0.6 * year);

    // A drying check across the knot: a short split from its heart, tapering out.
    let ang = fract(seed.y * 5.3) * 6.2831853;
    let dir = vec2<f32>(cos(ang), sin(ang));
    let along = dot(kd, dir) / knot_size;
    let across = abs(dot(kd, vec2<f32>(-dir.y, dir.x))) / knot_size;
    let crack = has_knot * (1.0 - smoothstep(0.03, 0.07, across + abs(along) * 0.05)) * (1.0 - smoothstep(0.6, 1.1, abs(along)));
    return Board(latewood, knot_cover, select(1e3, dk / knot_size, has_knot > 0.5), rings, crack);
}

// Surface height in plank widths: proud latewood, a cupped board, rounded bevels, a
// knot standing a touch proud with its check sunk in.
fn plank_height(p: vec2<f32>, seed: vec3<f32>, density: f32, ring_fade: f32) -> f32 {
    let w = board(p, seed, density);
    let cup = (p.x * 2.0 - 1.0) * (p.x * 2.0 - 1.0) * 0.004 * seed.z;
    let bevel = 0.025;
    let edge = min(min(p.x, 1.0 - p.x), min(p.y, PLANK_LENGTH - p.y));
    let b = 1.0 - smoothstep(0.0, bevel, edge);
    return w.late * 0.0025 * ring_fade + cup - b * b * bevel * 0.5 + w.knot * 0.0015 - w.crack * 0.003;
}

// A soft room seen in the coat: dark floor, pale walls, a bright window that blurs and
// dims as the coat roughens.
fn room(r: vec3<f32>, rough: f32) -> vec3<f32> {
    let col = mix(vec3<f32>(0.02, 0.018, 0.015), vec3<f32>(0.16, 0.15, 0.14), smoothstep(-0.2 - rough, 0.4 + rough, r.y));
    let w = r - normalize(vec3<f32>(-0.6, 0.45, -0.65));
    let soft = 0.01 + rough * 0.4;
    let window = smoothstep(0.3 + soft, 0.3 - soft, abs(w.x)) * smoothstep(0.28 + soft, 0.28 - soft, abs(w.y));
    let bars = mix(step(0.02, abs(w.x)) * step(0.02, abs(w.y)), 1.0, smoothstep(0.0, 0.1, rough));
    return col + vec3<f32>(1.5, 1.45, 1.35) * window * bars / (1.0 + rough * 12.0);
}

// Fine scratches in the coat: one short segment per cell, mostly along v (the walk
// direction). Returns coverage, already thinned out for lines narrower than a pixel.
fn scratches(uv: vec2<f32>, fp: f32, cells: f32, salt: f32) -> f32 {
    let g = uv * cells;
    let c = floor(g);
    let f = fract(g);
    let h = hash3(vec3<f32>(c, salt));
    let h2 = hash3(vec3<f32>(c, salt + 17.0));
    let a = select((h.x - 0.5) * 0.7, h.x * 6.283, h2.z > 0.75);
    let dir = vec2<f32>(sin(a), cos(a));
    let centre = 0.5 + (h.yz - 0.5) * 0.3;
    let len = 0.1 + 0.32 * h.y;
    let rel = f - centre;
    let t = clamp(dot(rel, dir), -len, len);
    let d = length(rel - dir * t);
    let fw = fp * cells;
    let width = 0.012;
    let line = 1.0 - smoothstep(0.0, width + fw, d);
    // A line thinner than a pixel covers only part of it; and the tips taper.
    let taper = 1.0 - smoothstep(len * 0.5, len, abs(dot(rel, dir)));
    return line * min(1.0, width / max(fw, 1e-5)) * taper * step(0.45, h2.x) * (0.4 + 0.6 * h2.y);
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let rows = in.params.x;
    let q = in.uv * vec2<f32>(rows, rows / PLANK_LENGTH);
    let row = floor(q.x);
    let qy = q.y + hash3(vec3<f32>(row, 0.0, 1.0)).x;
    let plank = vec2<f32>(row, floor(qy));
    let seed = hash3(vec3<f32>(plank, 7.0));
    let seed2 = hash3(vec3<f32>(plank, 13.0));
    let p = vec2<f32>(fract(q.x), fract(qy) * PLANK_LENGTH);

    // Pixel footprint in plank widths and in uv, for fading fine detail.
    let footprint = max(length(dpdx(p)), length(dpdy(p)));
    let fp_uv = max(length(dpdx(in.uv)), length(dpdy(in.uv)));
    // Each plank comes from its own log: its own ring spacing.
    let seed3 = hash3(vec3<f32>(plank, 29.0));
    let density = in.params.y * (0.65 + 0.7 * seed3.x);
    let w = board(p, seed, density);
    // Fade by how many rings one pixel actually spans: where the pith lies deep the rings
    // spread wide across the face (the arches), so only the tight ones fade.
    let ring_fade = 1.0 - smoothstep(0.3, 0.7, fwidth(w.rings));
    let latewood = mix(0.28, w.late, ring_fade);

    // Per plank: tone, value, a warmer or greyer cast, and a few odd ones out.
    let light_wood = vec3<f32>(0.56, 0.37, 0.19);
    let dark_wood = vec3<f32>(0.17, 0.085, 0.04);
    let tone = clamp(in.params.z + (seed.z - 0.5) * 0.4, 0.0, 1.0);
    var early = mix(light_wood, dark_wood, tone);
    early *= 0.78 + 0.44 * seed2.x;
    early *= vec3<f32>(1.0 + 0.16 * (seed2.y - 0.5), 1.0, 1.0 - 0.28 * (seed2.y - 0.5));
    // Odd ones out: a dark, greyed board (old stock, a repair) and pale sapwood boards.
    let odd_dark = step(seed3.y, 0.07);
    let aged = vec3<f32>(dot(early, vec3<f32>(0.3, 0.5, 0.2))) * vec3<f32>(0.8, 0.66, 0.52);
    early = mix(early, mix(early, aged, 0.6) * 0.72, odd_dark);
    let late = early * vec3<f32>(0.6, 0.5, 0.44);
    var albedo = mix(early, late, latewood);
    // Sapwood: a paler, less figured strip along one edge of some boards.
    let sap_side = select(p.x, 1.0 - p.x, seed3.z > 0.5);
    let sap = step(0.86, seed3.y) * (1.0 - smoothstep(0.18, 0.32 + 0.1 * noise3(vec3<f32>(p.y * 1.5, seed3.z * 9.0, 2.0)), sap_side));
    albedo = mix(albedo, mix(early, late, latewood * 0.4) * vec3<f32>(1.25, 1.2, 1.1), sap * 0.8);

    // Mineral streaks and soft colour drift within the plank (macro).
    let drift = fbm3(vec3<f32>(p.x * 1.5, p.y * 0.3, seed.x * 20.0));
    albedo *= 0.8 + 0.4 * drift;

    // Fibres: fine streaks along the grain, faded with distance.
    let pore_fade = 1.0 - smoothstep(0.004, 0.012, footprint);
    let fibre_fade = 1.0 - smoothstep(0.002, 0.006, footprint);
    let fibre = noise3(vec3<f32>(p.x * 260.0, p.y * 4.0, seed.y * 70.0));
    albedo *= 1.0 + 0.08 * (fibre - 0.5) * fibre_fade;
    // Open pores: short dark dashes along the grain, mostly in the early part of a ring.
    let pores = smoothstep(0.7, 0.84, noise3(vec3<f32>(p.x * 140.0, p.y * 3.0, seed.x * 90.0)));
    let early_band = 1.0 - smoothstep(0.1, 0.45, fract(w.rings));
    albedo *= 1.0 - 0.4 * pores * mix(0.3, 1.0, early_band * ring_fade) * pore_fade;
    // Rays: faint light flecks across the grain.
    let fleck = smoothstep(0.8, 0.9, noise3(vec3<f32>(p.x * 8.0, p.y * 90.0, seed.y * 90.0))) * pore_fade;
    albedo *= 1.0 + 0.07 * fleck;
    // Knots: reddish dark brown (still lit, never black), faint tight rings of their own,
    // a slightly darker skin where the branch met the trunk, and a sunken check.
    let knot_rings = 0.88 + 0.12 * sin(w.dk * 22.0) * pore_fade;
    let knot_col = early * vec3<f32>(0.5, 0.38, 0.3) * knot_rings;
    albedo = mix(albedo, knot_col, w.knot);
    albedo *= 1.0 - 0.18 * smoothstep(0.6, 1.0, w.dk) * (1.0 - smoothstep(1.0, 1.6, w.dk));
    albedo *= 1.0 - 0.55 * w.crack;

    // Bevels, seams and the end grain of butt joints, in plank widths.
    let bevel = 0.025;
    let edge_x = min(p.x, 1.0 - p.x);
    let edge_y = min(p.y, PLANK_LENGTH - p.y);
    let seam = smoothstep(0.0, 0.006 + footprint, min(edge_x, edge_y));
    let end_grain = (1.0 - smoothstep(bevel, bevel * 1.8, edge_y)) * seam;
    albedo *= 1.0 - 0.45 * end_grain;
    // Dirt packs into the seams and creeps a little onto the boards.
    let dirt_noise = noise3(vec3<f32>(in.uv * 60.0, 4.0));
    let near_seam = 1.0 - smoothstep(0.0, 0.025 + 0.025 * dirt_noise, min(edge_x, edge_y));
    albedo = mix(albedo, vec3<f32>(0.08, 0.065, 0.05), near_seam * 0.3);
    // The open seam: dark but not black (light still reaches the board's side).
    albedo *= 0.5 + 0.5 * seam;

    // Traffic: a worn path across the floor (macro) dulls and greys the coat.
    let traffic = smoothstep(0.42, 0.72, fbm3(vec3<f32>(in.uv * vec2<f32>(1.4, 0.7), 11.0)));
    let wear = traffic * (0.6 + 0.4 * noise3(vec3<f32>(in.uv * 20.0, 2.0)));
    albedo = mix(albedo, vec3<f32>(dot(albedo, vec3<f32>(0.3, 0.55, 0.15))) * 1.15 + 0.01, wear * 0.3);

    // Height slopes from finite differences, a step of about a pixel.
    let e = clamp(footprint, 0.002, 0.02);
    let h0 = plank_height(p, seed, density, ring_fade);
    let hx = plank_height(p + vec2<f32>(e, 0.0), seed, density, ring_fade);
    let hy = plank_height(p + vec2<f32>(0.0, e), seed, density, ring_fade);
    let slope = vec2<f32>(hx - h0, hy - h0) / e;
    let n_geo = facing(in.normal, in.world);
    let n = bump_normal(n_geo, in.world, in.uv, slope);
    // The coat fills the grain but follows bevels and cupping.
    let n_coat = bump_normal(n_geo, in.world, in.uv, slope * 0.35);

    // The fibre direction (+v on the mesh) in world space, for the sheen.
    let dp1 = dpdx(in.world);
    let dp2 = dpdy(in.world);
    let duv1 = dpdx(in.uv);
    let duv2 = dpdy(in.uv);
    let fibre_dir = normalize(cross(n_geo, dp1) * duv2.y + cross(dp2, n_geo) * duv1.y + n_geo * 1e-6);

    // Scratches: two scales, thicker where people walk.
    let scr = (scratches(in.uv, fp_uv, 14.0, 3.0) + scratches(in.uv + 0.37, fp_uv, 31.0, 8.0)) * (0.35 + 0.65 * wear);

    let view = normalize(scene.eye_time.xyz - in.world);
    let l = scene.dir_direction.xyz;
    let shadow = scene_dir_lit(in.world, n_geo);
    let sun = scene.dir_color.rgb * shadow;
    var col = albedo * scene_light(in.world, n);

    // Oiled wood underneath: a broad lobe, plus light running along the fibres. The fibre
    // direction wanders with the figure, so the sheen ripples across rings.
    let base_rough = mix(0.5, 0.7, latewood) + 0.1 * seed2.z;
    col += sun * ggx(n, view, l, base_rough) * 0.6;
    let wobble = (noise3(vec3<f32>(p.x * 5.0, p.y * 0.8, seed.z * 30.0)) - 0.5) * 0.8 + (seed.x - 0.5) * 0.4;
    let side = normalize(cross(n, fibre_dir));
    let t_fibre = normalize(fibre_dir * cos(wobble) + side * sin(wobble) + n * (latewood - 0.3) * 0.3);
    let hv = normalize(view + l);
    let th = dot(t_fibre, hv);
    let sheen = pow(max(1.0 - th * th, 0.0), 10.0) * max(dot(n, l), 0.0);
    col += sun * albedo * sheen * (0.7 + 0.6 * seed2.z);

    // Clear coat: roughened by traffic and scratches, thinner where worn.
    let coat = in.params.w * (1.0 - 0.65 * wear);
    // Smudges and uneven buffing break the coat's highlight up.
    let smudge = smoothstep(0.35, 0.75, fbm3(vec3<f32>(in.uv * 6.0, 23.0)));
    let coat_rough = clamp(0.06 + 0.28 * wear + 0.35 * scr + 0.08 * seed2.y + 0.14 * smudge, 0.05, 0.6);
    let nv = max(dot(n_coat, view), 0.0);
    col += room(reflect(-view, n_coat), coat_rough) * env_fresnel(nv, coat_rough) * coat;
    col += sun * ggx(n_coat, view, l, coat_rough) * coat;
    // Scratch walls catch the light from every direction: a faint pale line.
    col += scene.ambient.rgb * 0.25 * scr * coat + sun * scr * 0.04 * coat * max(dot(n_coat, l), 0.0);
    return vec4<f32>(scene_fog(in.world, col), 1.0);
}
