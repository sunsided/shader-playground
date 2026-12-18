// Rock: a solid block of weathered stone, carved in world space so sphere and cube show no
// seams. A 3D cellular field splits the mass into fracture facets: each facet tilts its own
// plane, its edges are rounded by erosion and some of the borders open into dark cracks.
// Sediment strata run through the stone at a dip, bent by domain warp; harder layers stand
// proud and the softer ones erode into grooves, each with its own buff/grey tone. A height
// field (warped strata, ridged chunks, grain) gives the normal by a 4-tap tetrahedral
// gradient and drives cavity occlusion. Quartz and mica flecks glint in the grain; lichen
// rosettes (grey-green and orange) and moss settle on up-facing faces and in hollows; the
// underside is damper and darker. Detail fades with the pixel footprint so it never shimmers.
// params: x = scale, y = strata, z = lichen, w = roughness.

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

// The normal facing the eye: both sides of a sheet are drawn.
fn facing(n: vec3<f32>, world: vec3<f32>) -> vec3<f32> {
    let n0 = normalize(n);
    return select(-n0, n0, dot(n0, scene.eye_time.xyz - world) > 0.0);
}

/// Octave rotation: breaks up the value-noise lattice so no axis-aligned shapes show.
const ROT: mat3x3<f32> = mat3x3<f32>(
    vec3<f32>(0.00, 1.60, 1.20),
    vec3<f32>(-1.60, 0.72, -0.96),
    vec3<f32>(-1.20, -0.96, 1.28),
);

// Signed fbm (mean 0) whose octaves fade out once they pass half a cycle per pixel;
// `fw` is the pixel footprint in the units of `p`.
fn fbm_aa(p0: vec3<f32>, fw: f32, octaves: i32) -> f32 {
    var p = p0;
    var f = 1.0;
    var amp = 0.5;
    var sum = 0.0;
    for (var i = 0; i < octaves; i++) {
        sum += amp * (noise3(p) - 0.5) * (1.0 - smoothstep(0.25, 0.5, f * fw));
        p = ROT * p * 1.03 + vec3<f32>(1.7, 9.2, 4.1);
        f *= 2.06;
        amp *= 0.5;
    }
    return sum;
}

// Ridged fbm: sharp creases where the noise crosses its mean, rounded hollows between.
fn ridged(p0: vec3<f32>, fw: f32) -> f32 {
    var p = p0;
    var f = 1.0;
    var amp = 0.5;
    var sum = 0.0;
    for (var i = 0; i < 4; i++) {
        let r = 1.0 - abs(noise3(p) * 2.0 - 1.0);
        sum += amp * (r * r * r - 0.3) * (1.0 - smoothstep(0.25, 0.5, f * fw));
        p = ROT * p * 1.06 + vec3<f32>(5.3, 1.1, 7.7);
        f *= 2.12;
        amp *= 0.5;
    }
    return sum;
}

/// The strata axis: bedding planes dip about 20 degrees.
const BED: vec3<f32> = vec3<f32>(0.33, 0.94, 0.08);

// The strata coordinate: layer index grows across the bedding. The rock is folded by a
// vector warp and the beds vary in thickness.
fn strata_coord(p: vec3<f32>) -> f32 {
    let q = p * 0.9;
    let w = vec3<f32>(noise3(q), noise3(q + vec3<f32>(17.1, 3.3, 8.2)), noise3(q + vec3<f32>(5.7, 29.4, 13.6))) - 0.5;
    let s = dot(p + w * 0.9, BED) * 3.0;
    // Monotonic thickness variation: some beds thin, some thick.
    return s + 0.3 * sin(s * 1.7 + 2.0 * noise3(p * 0.6 + 40.0));
}

// Height of the stone surface in stone units (strata erosion, chunky relief, grain).
fn height(p: vec3<f32>, fw: f32, strata: f32, rough: f32) -> f32 {
    let s = strata_coord(p);
    let layer = fract(s);
    let hard = hash3(vec3<f32>(floor(s), 3.0, 1.0)).x;
    // Harder layers protrude; the boundary between layers weathers into a groove.
    var h = strata * 0.06 * hard;
    h -= strata * 0.07 * pow(abs(cos(layer * 3.14159)), 10.0);
    h += 0.12 * (0.4 + rough) * ridged(p * 1.2, fw * 1.2);
    h += 0.08 * (0.3 + rough) * fbm_aa(p * 4.0, fw * 4.0, 3);
    h += 0.014 * (0.3 + rough) * fbm_aa(p * 21.0, fw * 21.0, 3);
    // Pits where softer grains weathered out.
    let pit = noise3(p * 13.0) * 0.6 + noise3(ROT * p * 21.0) * 0.4;
    h -= 0.008 * smoothstep(0.66, 0.76, pit) * (1.0 - smoothstep(0.25, 0.5, fw * 21.0));
    return h;
}

// Gradient of `height` by four taps on a tetrahedron (iq).
fn height_grad(p: vec3<f32>, e: f32, fw: f32, strata: f32, rough: f32) -> vec3<f32> {
    let k = vec2<f32>(1.0, -1.0);
    let g = k.xyy * height(p + k.xyy * e, fw, strata, rough)
        + k.yyx * height(p + k.yyx * e, fw, strata, rough)
        + k.yxy * height(p + k.yxy * e, fw, strata, rough)
        + k.xxx * height(p + k.xxx * e, fw, strata, rough);
    return g / (4.0 * e);
}

// Fracture cells: distance to the nearest cell border, whether that border is an open
// crack (0..1), and the cell id.
struct Cells {
    border: f32,
    crack: f32,
    id: vec3<f32>,
};

fn cells(p: vec3<f32>) -> Cells {
    let ip = floor(p);
    let fp = fract(p);
    var best = 1e9;
    var mr = vec3<f32>(0.0);
    var mc = vec3<f32>(0.0);
    for (var z = -1; z <= 1; z++) {
        for (var y = -1; y <= 1; y++) {
            for (var x = -1; x <= 1; x++) {
                let c = vec3<f32>(f32(x), f32(y), f32(z));
                let r = c + 0.15 + 0.7 * hash3(ip + c) - fp;
                let d = dot(r, r);
                if d < best {
                    best = d;
                    mr = r;
                    mc = c;
                }
            }
        }
    }
    // Second pass: true distance to the border with each neighbour (iq's voronoi lines).
    var border = 1e9;
    var other = vec3<f32>(0.0);
    for (var z = -1; z <= 1; z++) {
        for (var y = -1; y <= 1; y++) {
            for (var x = -1; x <= 1; x++) {
                let c = mc + vec3<f32>(f32(x), f32(y), f32(z));
                let r = c + 0.15 + 0.7 * hash3(ip + c) - fp;
                let dr = r - mr;
                if dot(dr, dr) > 1e-5 {
                    let d = dot(0.5 * (mr + r), normalize(dr));
                    if d < border {
                        border = d;
                        other = ip + c;
                    }
                }
            }
        }
    }
    let id = ip + mc;
    // Only some borders open: the pair's hash decides, symmetric in the two cells.
    let pair = hash3(min(id, other) * 1.31 + max(id, other) * 0.77 + vec3<f32>(9.0)).x;
    return Cells(border, smoothstep(0.62, 0.7, pair), id);
}

// Scattered spores: the nearest rosette by its edge. rel = offset from its centre,
// r = radius, kind = species (0..1).
struct Rosette {
    rel: vec3<f32>,
    r: f32,
    kind: f32,
};

fn rosettes(p: vec3<f32>) -> Rosette {
    let ip = floor(p);
    let fp = fract(p);
    var best = Rosette(vec3<f32>(1e3), 0.0, 0.0);
    var best_d = 1e9;
    for (var z = -1; z <= 1; z++) {
        for (var y = -1; y <= 1; y++) {
            for (var x = -1; x <= 1; x++) {
                let c = vec3<f32>(f32(x), f32(y), f32(z));
                let hc = hash3(ip + c + vec3<f32>(41.0));
                let rel = fp - c - hc;
                let r = 0.15 + 0.4 * hc.x * hc.y;
                // The nearest edge wins, not the nearest centre, so rosettes overlap well.
                let d = length(rel) - r;
                if d < best_d {
                    best_d = d;
                    best = Rosette(rel, r, hc.z);
                }
            }
        }
    }
    return best;
}

// Lichen cover from one rosette field: x = cover, y = growing rim (0..1), z = species,
// w = edge line. `grow` (0..1) scales the rosettes; lobes bend the margin.
fn lichen_layer(ros: Rosette, grow: f32, fw: f32, seed: f32) -> vec4<f32> {
    let r = ros.r * grow;
    let dir = ros.rel / max(length(ros.rel), 1e-4);
    let lobes = noise3(dir * 2.2 + vec3<f32>(ros.kind * 97.0 + seed)) - 0.5;
    let d = length(ros.rel) - r * (1.0 + 0.6 * lobes);
    let cover = (1.0 - smoothstep(-fw, fw, d)) * step(0.03, r);
    let rim = 1.0 - smoothstep(0.0, 0.1 + 0.2 * r, -d);
    let edge = (1.0 - smoothstep(0.0, fw * 2.0 + 0.02, abs(d))) * step(0.03, r);
    return vec4<f32>(cover, rim, ros.kind, edge);
}

// Tilts `n` by the world-space gradient of the height `h` (world units), found from its
// screen-space derivatives (Mikkelsen's surface gradient). Uniform control flow only.
fn deriv_bump(n: vec3<f32>, world: vec3<f32>, h: f32) -> vec3<f32> {
    let dx = dpdx(world);
    let dy = dpdy(world);
    let r1 = cross(dy, n);
    let r2 = cross(n, dx);
    let det = dot(dx, r1);
    let grad = (dpdx(h) * r1 + dpdy(h) * r2) / select(det, 1e-8, abs(det) < 1e-12);
    return normalize(n - grad);
}

// A pale overcast sky with the sun, for reflections.
fn sky(r: vec3<f32>) -> vec3<f32> {
    let up = clamp(r.y, -1.0, 1.0);
    var col = mix(vec3<f32>(0.42, 0.45, 0.48), vec3<f32>(0.18, 0.26, 0.4), smoothstep(0.0, 0.8, up));
    col = mix(col, vec3<f32>(0.06, 0.055, 0.05), smoothstep(0.0, -0.25, up));
    let sun = max(dot(r, scene.dir_direction.xyz), 0.0);
    return col + scene.dir_color.rgb * (pow(sun, 64.0) * 0.6 + pow(sun, 8.0) * 0.08);
}

// GGX highlight of the sun (with Schlick Fresnel for F0 = 0.04) times N.L.
fn sun_spec(n: vec3<f32>, v: vec3<f32>, a: f32) -> f32 {
    let l = scene.dir_direction.xyz;
    let h = normalize(v + l);
    let nl = max(dot(n, l), 0.0);
    let nh = max(dot(n, h), 0.0);
    let lh = max(dot(l, h), 0.0);
    let a2 = a * a;
    let dd = nh * nh * (a2 - 1.0) + 1.0;
    let d = a2 / (3.14159 * dd * dd);
    let f = 0.04 + 0.96 * pow(1.0 - lh, 5.0);
    return d * f * nl / (4.0 * max(lh * lh, 0.1) * (1.0 + a));
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let scale = in.params.x;
    let strata = in.params.y;
    let lichen_amt = in.params.z;
    let rough = in.params.w;

    let p = in.world * scale * 1.6 + vec3<f32>(11.0, 3.0, 7.0);
    let fw = max(length(fwidth(p)), 1e-4);
    let n_geo = facing(in.normal, in.world);
    let view = normalize(scene.eye_time.xyz - in.world);

    // Fracture facets, crack lines warped so they wander.
    let warp = vec3<f32>(noise3(p * 1.3), noise3(p * 1.3 + 17.0), noise3(p * 1.3 + 31.0)) - 0.5;
    let cell = cells(p * 2.2 + warp * 0.8);
    let border = cell.border / 2.2;
    let seed = hash3(cell.id + vec3<f32>(0.5, 2.5, 4.5));

    // Each facet tilts its own plane; erosion rounds only a narrow arris at the edges.
    let round_edge = smoothstep(0.0, max(0.012, 2.0 * fw), border);
    let tilt = (seed - 0.5) * (0.35 + 0.4 * rough) * round_edge;

    // Cracks: thin dark gaps, sharper when close, fading where under a pixel.
    // Cracks taper out along their length instead of closing into a honeycomb.
    let crack_len = smoothstep(0.35, 0.55, noise3(p * 1.4 + 50.0));
    let crack_w = (0.002 + 0.005 * noise3(p * 4.0)) * crack_len;
    let crack_fw = fwidth(border) + 1e-4;
    let crack = cell.crack * crack_len * (1.0 - smoothstep(crack_w - crack_fw, crack_w + crack_fw, border));
    // The crack's walls: a narrow V-groove around it.
    let groove = cell.crack * crack_len * (1.0 - smoothstep(0.0, 0.03, border));

    // Height field normal (surface gradient bump), plus facet tilt and crack walls.
    let e = clamp(fw * 0.7, 0.004, 0.05);
    let g = height_grad(p, e, fw, strata, rough);
    let n_tilted = normalize(n_geo + tilt - dot(tilt, n_geo) * n_geo);
    let n_meso = normalize(n_tilted - (g - dot(g, n_tilted) * n_tilted));
    // Grain: one noise lookup, its slope from screen derivatives, gone before it aliases.
    let grain_amp = 0.0035 * (0.3 + rough) * (1.0 - smoothstep(0.25, 0.5, fw * 85.0));
    let n = deriv_bump(n_meso, in.world, (noise3(p * 85.0) - 0.5) * grain_amp / (scale * 1.6));
    let h = height(p, fw, strata, rough);

    // Specular anti-aliasing: bumpy normals within a pixel widen the lobe.
    let kappa = length(fwidth(n));

    // Colour. Strata pick a tone per layer: buff sandstone, grey limestone, dark shale.
    let s = strata_coord(p);
    let lseed = hash3(vec3<f32>(floor(s), 7.0, 2.0));
    // One hue family, about 15 % value and a little warmth per bed; rare thin shale beds.
    let buff = vec3<f32>(0.30, 0.245, 0.185);
    var layer_col = buff * (0.85 + 0.3 * lseed.x) * mix(vec3<f32>(0.94, 0.98, 1.06), vec3<f32>(1.06, 1.0, 0.92), lseed.z);
    let shale_bed = step(0.9, lseed.y) * smoothstep(0.55, 0.75, fract(s)) * (1.0 - smoothstep(0.15, 0.5, fwidth(s)));
    layer_col = mix(layer_col, vec3<f32>(0.12, 0.115, 0.115), shale_bed);
    // Thin dark seams along layer boundaries, filtered by how many layers a pixel spans.
    let layer = fract(s);
    let s_fw = fwidth(s);
    let seam = pow(abs(cos(layer * 3.14159)), 20.0) * (1.0 - smoothstep(0.15, 0.5, s_fw));
    let granite = vec3<f32>(0.22, 0.215, 0.205);
    var albedo = mix(granite, layer_col, strata);
    albedo *= 1.0 - 0.3 * strata * seam;
    // Macro tint drift and per-facet tone.
    let macro_n = fbm3(p * 0.35 + 40.0);
    albedo *= 0.6 + 0.8 * macro_n;
    // Iron staining drifts across the stone in broad warm patches.
    albedo = mix(albedo, albedo * vec3<f32>(1.15, 0.95, 0.78), smoothstep(0.5, 0.7, fbm3(p * 0.6 + 21.0)) * 0.7);
    // Mineral flecks: pale quartz and dark mica, only where a grain is bigger than a pixel.
    let grain_fade = 1.0 - smoothstep(0.25, 0.5, fw * 55.0);
    let fl = noise3(p * 55.0);
    let fl2 = noise3(ROT * p * 40.0 + 13.0);
    albedo = mix(albedo, vec3<f32>(0.48, 0.46, 0.43), smoothstep(0.8, 0.88, fl) * grain_fade * 0.35);
    albedo = mix(albedo, vec3<f32>(0.05, 0.05, 0.055), smoothstep(0.83, 0.9, fl2) * grain_fade * 0.35);
    // Fine laminations inside each layer.
    albedo *= 1.0 - 0.08 * strata * sin(s * 31.4) * (1.0 - smoothstep(0.03, 0.08, s_fw));
    // Mid-scale mottling.
    albedo *= 1.0 + 0.18 * fbm_aa(p * 6.0, fw * 6.0, 3);

    // Cavity occlusion from the height field and the crack grooves.
    let cav = clamp(-h * 7.0, 0.0, 1.0);
    let crest = clamp(h * 8.0, 0.0, 1.0);
    albedo *= 0.85 + 0.25 * crest;
    var ao = (1.0 - 0.45 * cav) * (1.0 - 0.55 * groove);

    // Exposure: tops bleached, undersides damp and dark.
    let up = n_geo.y;
    albedo *= 1.0 + 0.1 * smoothstep(0.3, 1.0, up);
    let damp = smoothstep(0.0, -0.8, up) * (0.6 + 0.4 * fbm3(p * 1.5));
    albedo *= 1.0 - 0.35 * damp;

    // Rain stains: dark streaks running down from the facet edges, stretched by gravity.
    let streak = smoothstep(0.55, 0.8, fbm3(vec3<f32>(p.x * 5.0, p.y * 0.4, p.z * 5.0)));
    albedo *= 1.0 - 0.25 * streak * (1.0 - smoothstep(0.0, 0.8, abs(up)));

    // Moss: in hollows, cracks and on the tops, soft and fuzzy.
    let moss_n = fbm3(p * 2.2 + 5.0);
    let moss_tuft = fbm_aa(p * 40.0, fw * 40.0, 2);
    let moss = smoothstep(0.7, 0.8, moss_n + 0.35 * cav + 0.15 * groove + 0.1 * up + 0.12 * lichen_amt + moss_tuft * 0.2) * smoothstep(0.0, 0.3, lichen_amt);
    let moss_col = vec3<f32>(0.06, 0.085, 0.03) * (1.0 + 1.6 * moss_tuft) * (0.85 + 0.3 * moss_n);

    // Lichen: rosettes of crust on up- and side-facing stone, grey-green and orange.
    // Colonies favour up- and side-facing stone; inside them, round rosettes grow from
    // scattered spores, each with a pale growing rim and an older, darker centre.
    let colony = fbm3(p * 1.1 + 70.0) + 0.25 * up + lichen_amt * 0.7 - 0.72;
    let grow = smoothstep(0.0, 0.2, colony);
    let big = lichen_layer(rosettes(p * 4.0 + warp * 0.6), grow, fw * 4.0 + 1e-4, 0.0);
    let small = lichen_layer(rosettes(p * 11.0 + 7.0), grow * 1.3, fw * 11.0 + 1e-4, 50.0);
    let lich = max(big.x, small.x) * (1.0 - moss) * step(0.001, lichen_amt);
    let ring = select(small.y, big.y, big.x > small.x);
    let orange = step(0.9, select(small.z, big.z, big.x > small.x));
    var lich_col = mix(vec3<f32>(0.36, 0.38, 0.29), vec3<f32>(0.42, 0.2, 0.05), orange);
    // The older centre greys and darkens; the growing rim stays bright.
    lich_col = mix(lich_col * vec3<f32>(0.7, 0.72, 0.68), lich_col, 0.5 + 0.5 * ring);
    // Crust texture: tiny lobes, faded with the footprint.
    lich_col *= 0.85 + 0.35 * fbm_aa(p * 70.0, fw * 70.0, 2);
    // The crust's edge lifts a little and casts a thin dark line.
    let lich_rim = max(big.w, small.w);
    albedo = mix(albedo, lich_col, lich);
    albedo *= 1.0 - 0.2 * lich_rim * step(0.001, lichen_amt) * (1.0 - lich);
    albedo = mix(albedo, moss_col, moss);

    // Cracks are dark but not black: the occlusion does the rest.
    albedo = mix(albedo, albedo * 0.25, crack);
    ao *= 1.0 - 0.6 * crack;

    // Roughness: weather-polished facets, crusty lichen, velvet moss, dry dust in cracks.
    var r = mix(0.55, 0.92, rough) + 0.08 * (seed.z - 0.5) + 0.1 * cav;
    r = mix(r, 0.95, lich);
    r = mix(r, 1.0, max(moss, crack));
    r = clamp(r, 0.05, 1.0);
    let a = sqrt(r * r * r * r + min(2.0 * kappa * kappa, 0.18));

    // Moss scatters light round the terminator.
    let n_diff = normalize(mix(n, n_geo, 0.5 * moss));
    var col = albedo * scene_light(in.world, n_diff) * ao;
    let spec_occ = ao * ao;
    col += scene.dir_color.rgb * sun_spec(n, view, a) * spec_occ * (1.0 - moss);
    let nv = max(dot(n, view), 0.0);
    let fres = 0.04 + 0.96 * pow(1.0 - nv, 5.0) * (1.0 - r);
    col += sky(reflect(-view, n)) * fres * (1.0 - r) * (1.0 - r) * spec_occ * 0.8;
    return vec4<f32>(scene_fog(in.world, col), 1.0);
}
