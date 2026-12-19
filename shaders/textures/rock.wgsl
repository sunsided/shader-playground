// Rock: a solid block of weathered stone, carved in world space so sphere and cube show no
// seams. A 3D cellular field splits the mass into large blocks, each tilting its own plane;
// a smooth voronoi adds 5-20 cm fracture facets with narrow creases between them. Some
// block borders open into cracks: grooves whose width swells and pinches along the crack,
// with walls shaded by an analytic slope (the up-facing lip catches the light) and a floor
// darkened by grime and occlusion, never black. Sediment strata run through the stone at a
// dip, bent by domain warp; harder layers stand proud and the softer ones erode into
// grooves, each with its own buff/grey tone. A height field (warped strata, ridged chunks,
// grain) gives the normal by finite differences along the axes (its noise is evaluated
// once with its gradient and stepped to the taps) and drives cavity occlusion.
// Quartz and mica flecks speckle the grain; lichen rosettes (grey-green and orange, many
// small and a few big, raised a little at the margin) settle mostly on up-facing stone,
// moss in hollows; the underside is damper and darker. Detail fades with the pixel
// footprint so it never shimmers.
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
    // A whole-number z (a planar slice) leaves the upper corners unweighted: skip them.
    if f.z == 0.0 {
        return mix(a, b, u.y);
    }
    let c = mix(hash3(i + vec3<f32>(0.0, 0.0, 1.0)).x, hash3(i + vec3<f32>(1.0, 0.0, 1.0)).x, u.x);
    let d = mix(hash3(i + vec3<f32>(0.0, 1.0, 1.0)).x, hash3(i + vec3<f32>(1.0, 1.0, 1.0)).x, u.x);
    return mix(mix(a, b, u.y), mix(c, d, u.y), u.z);
}

// noise3 and its gradient (x = value, yzw = d/dp), from the same eight hashes.
fn noise3d(p: vec3<f32>) -> vec4<f32> {
    let i = floor(p);
    let f = fract(p);
    let u = f * f * (3.0 - 2.0 * f);
    let du = 6.0 * f * (1.0 - f);
    let a = hash3(i).x;
    let b = hash3(i + vec3<f32>(1.0, 0.0, 0.0)).x;
    let c = hash3(i + vec3<f32>(0.0, 1.0, 0.0)).x;
    let d = hash3(i + vec3<f32>(1.0, 1.0, 0.0)).x;
    if f.z == 0.0 {
        let k = a - b - c + d;
        let v0 = a + (b - a) * u.x + (c - a) * u.y + k * u.x * u.y;
        return vec4<f32>(v0, du.xy * vec2<f32>(b - a + k * u.y, c - a + k * u.x), 0.0);
    }
    let e = hash3(i + vec3<f32>(0.0, 0.0, 1.0)).x;
    let f1 = hash3(i + vec3<f32>(1.0, 0.0, 1.0)).x;
    let g = hash3(i + vec3<f32>(0.0, 1.0, 1.0)).x;
    let h = hash3(i + vec3<f32>(1.0, 1.0, 1.0)).x;
    let k1 = b - a;
    let k2 = c - a;
    let k3 = e - a;
    let k4 = a - b - c + d;
    let k5 = a - c - e + g;
    let k6 = a - b - e + f1;
    let k7 = -a + b + c - d + e - f1 - g + h;
    let v = a + k1 * u.x + k2 * u.y + k3 * u.z + k4 * u.x * u.y + k5 * u.y * u.z + k6 * u.z * u.x + k7 * u.x * u.y * u.z;
    let gr = du * vec3<f32>(
        k1 + k4 * u.y + k6 * u.z + k7 * u.y * u.z,
        k2 + k5 * u.z + k4 * u.x + k7 * u.z * u.x,
        k3 + k6 * u.x + k5 * u.y + k7 * u.x * u.y,
    );
    return vec4<f32>(v, gr);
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
        if f * fw >= 0.5 {
            break;
        }
        sum += amp * (noise3(p) - 0.5) * (1.0 - smoothstep(0.25, 0.5, f * fw));
        p = ROT * p * 1.03 + vec3<f32>(1.7, 9.2, 4.1);
        f *= 2.06;
        amp *= 0.5;
    }
    return sum;
}

// fbm_aa and its gradient (x = value, yzw = d/dp0).
fn fbm_aa_d(p0: vec3<f32>, fw: f32, octaves: i32) -> vec4<f32> {
    var p = p0;
    var m = mat3x3<f32>(1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0);
    var f = 1.0;
    var amp = 0.5;
    var sum = vec4<f32>(0.0);
    for (var i = 0; i < octaves; i++) {
        if f * fw >= 0.5 {
            break;
        }
        let n = noise3d(p);
        sum += amp * (1.0 - smoothstep(0.25, 0.5, f * fw)) * vec4<f32>(n.x - 0.5, transpose(m) * n.yzw);
        p = ROT * p * 1.03 + vec3<f32>(1.7, 9.2, 4.1);
        m = ROT * m * 1.03;
        f *= 2.06;
        amp *= 0.5;
    }
    return sum;
}

// A layer taken with its gradient (x = value, yzw = gradient), a step `d` away (first order).
fn at(l: vec4<f32>, d: vec3<f32>) -> f32 {
    return l.x + dot(l.yzw, d);
}

/// The strata axis: bedding planes dip about 20 degrees.
const BED: vec3<f32> = vec3<f32>(0.33, 0.94, 0.08);

// The noise layers of the stone's height around one point, each with its gradient in p:
// the strata coordinate (layer index grows across the bedding), the four ridged octaves,
// the smooth relief and the pits.
struct RockNoise {
    s: vec4<f32>,
    r0: vec4<f32>,
    r1: vec4<f32>,
    r2: vec4<f32>,
    r3: vec4<f32>,
    relief: vec4<f32>,
    pit: vec4<f32>,
};

fn rock_noise(p: vec3<f32>, fw: f32, rough: f32) -> RockNoise {
    var o: RockNoise;
    // The strata coordinate: the rock is folded by a vector warp and the beds vary in
    // thickness.
    let q = p * 0.9;
    let wa = noise3d(q);
    let wb = noise3d(q + vec3<f32>(17.1, 3.3, 8.2));
    let wc = noise3d(q + vec3<f32>(5.7, 29.4, 13.6));
    let w = vec3<f32>(wa.x, wb.x, wc.x) - 0.5;
    let s0 = dot(p + w * 0.9, BED) * 3.0;
    let gs0 = 3.0 * (BED + 0.9 * 0.9 * (wa.yzw * BED.x + wb.yzw * BED.y + wc.yzw * BED.z));
    // Monotonic thickness variation: some beds thin, some thick.
    let th = noise3d(p * 0.6 + 40.0);
    let arg = s0 * 1.7 + 2.0 * th.x;
    o.s = vec4<f32>(s0 + 0.3 * sin(arg), gs0 + 0.3 * cos(arg) * (1.7 * gs0 + 2.0 * 0.6 * th.yzw));

    // Ridged octaves: sharp creases where the noise crosses its mean, rounded hollows
    // between; only the noise is kept here, the crease is shaped per tap.
    var rp = p * 1.2;
    var m = mat3x3<f32>(1.2, 0.0, 0.0, 0.0, 1.2, 0.0, 0.0, 0.0, 1.2);
    var f = 1.0;
    for (var i = 0; i < 4; i++) {
        if f * fw * 1.2 >= 0.5 {
            break;
        }
        let n = noise3d(rp);
        let l = vec4<f32>(n.x, transpose(m) * n.yzw);
        if i == 0 {
            o.r0 = l;
        } else if i == 1 {
            o.r1 = l;
        } else if i == 2 {
            o.r2 = l;
        } else {
            o.r3 = l;
        }
        rp = ROT * rp * 1.06 + vec3<f32>(5.3, 1.1, 7.7);
        m = ROT * m * 1.06;
        f *= 2.12;
    }

    let fa = fbm_aa_d(p * 4.0, fw * 4.0, 3);
    let fb = fbm_aa_d(p * 21.0, fw * 21.0, 3);
    o.relief = 0.08 * (0.3 + rough) * vec4<f32>(fa.x, fa.yzw * 4.0) + 0.014 * (0.3 + rough) * vec4<f32>(fb.x, fb.yzw * 21.0);
    // Pits where softer grains weathered out.
    if fw * 21.0 < 0.5 {
        let pa = noise3d(p * 13.0);
        let pb = noise3d(ROT * p * 21.0);
        o.pit = vec4<f32>(pa.x * 0.6 + pb.x * 0.4, pa.yzw * (13.0 * 0.6) + transpose(ROT) * pb.yzw * (21.0 * 0.4));
    }
    return o;
}

// One ridged octave's share at weight `amp`, fading past half a cycle per pixel.
fn ridge(n: f32, amp: f32, f: f32, fw: f32) -> f32 {
    let r = 1.0 - abs(n * 2.0 - 1.0);
    return amp * (r * r * r - 0.3) * (1.0 - smoothstep(0.25, 0.5, f * fw));
}

// Height of the stone surface in stone units (strata erosion, chunky relief, grain) at
// p + d, from the layers taken at p.
fn height_at(d: vec3<f32>, nz: RockNoise, fw: f32, strata: f32, rough: f32) -> f32 {
    let s = at(nz.s, d);
    let layer = fract(s);
    let hard = hash3(vec3<f32>(floor(s), 3.0, 1.0)).x;
    // Harder layers protrude; the boundary between layers weathers into a groove.
    var h = strata * 0.06 * hard;
    h -= strata * 0.07 * pow(abs(cos(layer * 3.14159)), 10.0);
    let rfw = fw * 1.2;
    let rsum = ridge(at(nz.r0, d), 0.5, 1.0, rfw) + ridge(at(nz.r1, d), 0.25, 2.12, rfw)
        + ridge(at(nz.r2, d), 0.125, 2.12 * 2.12, rfw) + ridge(at(nz.r3, d), 0.0625, 2.12 * 2.12 * 2.12, rfw);
    h += 0.12 * (0.4 + rough) * rsum;
    h += at(nz.relief, d);
    h -= 0.008 * smoothstep(0.66, 0.76, at(nz.pit, d)) * (1.0 - smoothstep(0.25, 0.5, fw * 21.0));
    return h;
}

// Fracture cells: distance to the nearest cell border, whether that border is an open
// crack (0..1), and the cell id.
struct Cells {
    border: f32,
    crack: f32,
    id: vec3<f32>,
    // Unit direction across the nearest border, towards the neighbour; -dir is the
    // gradient of `border`.
    dir: vec3<f32>,
};

// Offset -1, 0 or 1 for loop index 0..2, the middle first so the search tightens early.
fn ord3(i: i32) -> f32 {
    return select(select(-1.0, 1.0, i == 2), 0.0, i == 0);
}

// Squared distance from the origin to the box `lo..lo + 0.7`, where a cell's jittered
// point can lie: no point there can be nearer.
fn box_dist2(lo: vec3<f32>) -> f32 {
    let d = max(max(lo, -(lo + 0.7)), vec3<f32>(0.0));
    return dot(d, d);
}

fn cells(p: vec3<f32>) -> Cells {
    let ip = floor(p);
    let fp = fract(p);
    var best = 1e9;
    var mr = vec3<f32>(0.0);
    var mc = vec3<f32>(0.0);
    for (var z = 0; z < 3; z++) {
        for (var y = 0; y < 3; y++) {
            for (var x = 0; x < 3; x++) {
                let c = vec3<f32>(ord3(x), ord3(y), ord3(z));
                // Cells that cannot hold a nearer point are not hashed.
                if box_dist2(c + 0.15 - fp) < best {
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
    }
    // Second pass: true distance to the border with each neighbour (iq's voronoi lines).
    // A neighbour at distance D lies at least (D - |mr|) / 2 from the border, so far ones
    // are skipped.
    let mlen = sqrt(best);
    var border = 1e9;
    var other = vec3<f32>(0.0);
    var dir = vec3<f32>(0.0, 1.0, 0.0);
    for (var z = 0; z < 3; z++) {
        for (var y = 0; y < 3; y++) {
            for (var x = 0; x < 3; x++) {
                let c = mc + vec3<f32>(ord3(x), ord3(y), ord3(z));
                if x + y + z > 0 && sqrt(box_dist2(c + 0.15 - fp)) - mlen < 2.0 * border {
                    let r = c + 0.15 + 0.7 * hash3(ip + c) - fp;
                    let dr = r - mr;
                    if dot(dr, dr) > 1e-5 {
                        let d = dot(0.5 * (mr + r), normalize(dr));
                        if d < border {
                            border = d;
                            other = ip + c;
                            dir = normalize(dr);
                        }
                    }
                }
            }
        }
    }
    let id = ip + mc;
    // Only some borders open: the pair's hash decides, symmetric in the two cells.
    let pair = hash3(min(id, other) * 1.31 + max(id, other) * 0.77 + vec3<f32>(9.0)).x;
    return Cells(border, smoothstep(0.62, 0.7, pair), id, dir);
}

// Mid-scale fracture facets: each cell of a smooth voronoi carries its own plane tilt;
// exponential weights keep a narrow, slightly rounded crease where planes meet (iq's
// smooth voronoi applied to a tilt vector instead of the distance).
fn facet_tilt(p: vec3<f32>) -> vec3<f32> {
    let ip = floor(p);
    let fp = fract(p);
    var sum = vec3<f32>(0.0);
    var wsum = 0.0;
    for (var z = -1; z <= 1; z++) {
        for (var y = -1; y <= 1; y++) {
            for (var x = -1; x <= 1; x++) {
                let c = vec3<f32>(f32(x), f32(y), f32(z));
                let hc = hash3(ip + c + vec3<f32>(23.0));
                let w = exp(-14.0 * length(c + hc - fp));
                sum += w * (fract(hc * 7.31) - 0.5);
                wsum += w;
            }
        }
    }
    return sum / wsum;
}

// Scattered spores: the nearest rosette by its edge. rel = offset from its centre,
// r = radius, kind = species (0..1).
struct Rosette {
    rel: vec3<f32>,
    r: f32,
    kind: f32,
};

// Only cells within `reach` of p are searched: see `rosette_reach`.
fn rosettes(p: vec3<f32>, reach: f32) -> Rosette {
    let ip = floor(p);
    let fp = fract(p);
    var best_d = 1e9;
    var best_c = vec3<f32>(0.0);
    for (var z = 0; z < 3; z++) {
        for (var y = 0; y < 3; y++) {
            for (var x = 0; x < 3; x++) {
                let c = vec3<f32>(ord3(x), ord3(y), ord3(z));
                // The centre lies in c..c+1 and no radius exceeds 0.49: skip cells that
                // cannot beat the best edge so far.
                let bx = max(max(c - fp, fp - c - 1.0), vec3<f32>(0.0));
                if length(bx) - 0.49 < best_d && length(bx) < reach {
                    let hc = hash3(ip + c + vec3<f32>(41.0));
                    // Power-law sizes: many small rosettes, a few big ones.
                    let r = 0.04 + 0.45 * hc.x * hc.x * hc.x * hc.x;
                    // The nearest edge wins, not the nearest centre, so rosettes overlap well.
                    let d = length(fp - c - hc) - r;
                    if d < best_d {
                        best_d = d;
                        best_c = c;
                    }
                }
            }
        }
    }
    let hc = hash3(ip + best_c + vec3<f32>(41.0));
    return Rosette(fp - best_c - hc, 0.04 + 0.45 * hc.x * hc.x * hc.x * hc.x, hc.z);
}

// How far a rosette's cell may lie and still matter, for rosettes grown by `g` and a
// footprint `fw`. A lobed margin reaches 1.3 g r (r <= 0.49), so farther rosettes never
// cover p; and one that far is never nearer by edge than a rosette that does cover p (its
// edge distance is at least reach - 0.49), so leaving it out changes nothing drawn.
fn rosette_reach(g: f32, fw: f32) -> f32 {
    return select(0.45 + 0.052 * g, 0.637 * g, 1.3 * g >= 1.0) + fw;
}

// Lichen cover from one rosette field: cover, growing rim (0..1), species, and the slope of
// the crust (a thin raised disc, in rosette units). `grow` (0..1) scales the rosettes;
// lobes bend the margin.
struct Lichen {
    cover: f32,
    rim: f32,
    kind: f32,
    slope: vec3<f32>,
};

fn lichen_layer(ros: Rosette, grow: f32, fw: f32, seed: f32) -> Lichen {
    let r = ros.r * grow;
    // Lobes stretch the margin by at most 30 %: beyond that nothing shows.
    if length(ros.rel) - 1.3 * r >= fw {
        return Lichen(0.0, 0.0, ros.kind, vec3<f32>(0.0));
    }
    let dir = ros.rel / max(length(ros.rel), 1e-4);
    let lobes = noise3(dir * 2.2 + vec3<f32>(ros.kind * 97.0 + seed)) - 0.5;
    let d = length(ros.rel) - r * (1.0 + 0.6 * lobes);
    let alive = step(0.03, r);
    let cover = (1.0 - smoothstep(-fw, fw, d)) * alive;
    let rim = 1.0 - smoothstep(0.0, 0.1 + 0.2 * r, -d);
    // Thickness rises over a short band inside the margin: its slope points outward.
    let band = 0.04 + fw;
    let t = clamp(-d / band, 0.0, 1.0);
    let slope = dir * (-6.0 * t * (1.0 - t) / band) * 0.006 * alive;
    return Lichen(cover, rim, ros.kind, slope);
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

    // Cracks: grooves cut along some cell borders. The width swells and pinches along the
    // crack and it tapers out at the ends instead of closing into a honeycomb. Profile: a
    // rounded V, depth growing with width; its slope comes analytically from the border
    // direction, so the walls shade and the up-facing lip catches the light.
    let crack_len = smoothstep(0.35, 0.55, noise3(p * 1.4 + 50.0));
    let crack_on = cell.crack * crack_len;
    let crack_w = (0.006 + 0.04 * noise3(p * 3.0 + 9.0)) * crack_len + 1e-4;
    let ct = clamp(border / crack_w, 0.0, 1.0);
    // Darkening is drawn at least a pixel wide and fades in strength instead (AA).
    let cfw = fwidth(border) + 1e-4;
    let ca = clamp(border / max(crack_w, cfw), 0.0, 1.0);
    let crack = crack_on * (1.0 - ca) * (1.0 - ca) * min(crack_w / cfw, 1.0);
    let crack_depth = crack_w * 0.9;
    // Sub-pixel cracks keep their darkening but lose their slope (it would alias).
    let crack_sharp = clamp(crack_w / (fw * 1.5), 0.0, 1.0);
    let crack_g = -cell.dir * (2.0 * crack_depth * (1.0 - ct) / crack_w) * crack_on * step(ct, 0.999) * crack_sharp;
    // Wider shade around the crack: a little occlusion spilling onto the stone.
    let groove = crack_on * (1.0 - smoothstep(0.0, crack_w * 3.0 + 0.01, border));

    // Mid-scale fracture facets (5-20 cm), gone once they shrink under a few pixels.
    var facet = vec3<f32>(0.0);
    if fw * 6.0 < 0.3 {
        facet = facet_tilt(p * 6.0 + warp * 0.5) * (0.8 + 0.6 * rough) * (1.0 - smoothstep(0.1, 0.3, fw * 6.0));
    }

    // Height field normal (surface gradient bump), plus facet tilts, crack walls and the
    // lichen crust.
    // The noise is evaluated once with its gradient and stepped to three taps along the
    // axes; only the shaping (strata steps, creases, pits) is redone per tap.
    let e = clamp(fw * 0.7, 0.004, 0.05);
    let nz = rock_noise(p, fw, rough);
    let h = height_at(vec3<f32>(0.0), nz, fw, strata, rough);
    let g = vec3<f32>(
        height_at(vec3<f32>(e, 0.0, 0.0), nz, fw, strata, rough),
        height_at(vec3<f32>(0.0, e, 0.0), nz, fw, strata, rough),
        height_at(vec3<f32>(0.0, 0.0, e), nz, fw, strata, rough),
    ) / e - h / e;
    let colony = fbm3(p * 1.1 + 70.0) + 0.5 * n_geo.y - 0.1 + lichen_amt * 0.7 - 0.72;
    let grow = smoothstep(0.0, 0.2, colony);
    let lich_on = step(0.001, lichen_amt);
    // Rosettes only where a colony grows (elsewhere they have no radius).
    var big = Lichen(0.0, 0.0, 0.0, vec3<f32>(0.0));
    var small = big;
    if grow > 0.0 && lich_on > 0.0 {
        big = lichen_layer(rosettes(p * 4.0 + warp * 0.6, rosette_reach(grow, fw * 4.0 + 1e-4)), grow, fw * 4.0 + 1e-4, 0.0);
        small = lichen_layer(rosettes(p * 11.0 + 7.0, rosette_reach(grow * 1.3, fw * 11.0 + 1e-4)), grow * 1.3, fw * 11.0 + 1e-4, 50.0);
    }
    let lich_g = (big.slope * 4.0 + small.slope * 11.0) * lich_on;
    let gt = g + crack_g + lich_g;
    let n_tilted = normalize(n_geo + tilt + facet - dot(tilt + facet, n_geo) * n_geo);
    let n = normalize(n_tilted - (gt - dot(gt, n_tilted) * n_tilted));

    // Specular anti-aliasing: bumpy normals within a pixel widen the lobe.
    let kappa = length(fwidth(n));

    // Colour. Strata pick a tone per layer: buff sandstone, grey limestone, dark shale.
    let s = nz.s.x;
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
    if grain_fade > 0.0 {
        let fl = noise3(p * 55.0);
        let fl2 = noise3(ROT * p * 40.0 + 13.0);
        albedo = mix(albedo, vec3<f32>(0.48, 0.46, 0.43), smoothstep(0.8, 0.88, fl) * grain_fade * 0.35);
        albedo = mix(albedo, vec3<f32>(0.08, 0.075, 0.07), smoothstep(0.83, 0.9, fl2) * grain_fade * 0.25);
    }
    // Fine laminations inside each layer.
    albedo *= 1.0 - 0.08 * strata * sin(s * 31.4) * (1.0 - smoothstep(0.03, 0.08, s_fw));
    // Mid-scale mottling.
    albedo *= 1.0 + 0.18 * fbm_aa(p * 6.0, fw * 6.0, 3);

    // Cavity occlusion from the height field and the crack grooves.
    let cav = clamp(-h * 7.0, 0.0, 1.0);
    let crest = clamp(h * 8.0, 0.0, 1.0);
    albedo *= 0.85 + 0.25 * crest;
    var ao = (1.0 - 0.45 * cav) * (1.0 - 0.3 * groove);

    // Exposure: tops bleached, undersides damp and dark.
    let up = n_geo.y;
    albedo *= 1.0 + 0.1 * smoothstep(0.3, 1.0, up);
    if up < 0.0 {
        let damp = smoothstep(0.0, -0.8, up) * (0.6 + 0.4 * fbm3(p * 1.5));
        albedo *= 1.0 - 0.35 * damp;
    }

    // Rain stains: dark streaks running down from the facet edges, stretched by gravity.
    if abs(up) < 0.8 {
        let streak = smoothstep(0.55, 0.8, fbm3(vec3<f32>(p.x * 5.0, p.y * 0.4, p.z * 5.0)));
        albedo *= 1.0 - 0.25 * streak * (1.0 - smoothstep(0.0, 0.8, abs(up)));
    }

    // Moss: in hollows, cracks and on the tops, soft and fuzzy. The tuft adds at most 0.075,
    // so it is skipped where moss cannot reach.
    let moss_n = fbm3(p * 2.2 + 5.0);
    let moss_base = moss_n + 0.35 * cav + 0.05 * groove + 0.1 * up + 0.12 * lichen_amt;
    var moss = 0.0;
    var moss_col = vec3<f32>(0.0);
    if moss_base + 0.075 > 0.7 && lichen_amt > 0.0 {
        let moss_tuft = fbm_aa(p * 40.0, fw * 40.0, 2);
        moss = smoothstep(0.7, 0.8, moss_base + moss_tuft * 0.2) * smoothstep(0.0, 0.3, lichen_amt);
        moss_col = vec3<f32>(0.06, 0.085, 0.03) * (1.0 + 1.6 * moss_tuft) * (0.85 + 0.3 * moss_n);
    }

    // Lichen: rosettes of crust (grey-green and orange) in colonies that favour up-facing
    // stone and thin out on steep faces; each has a pale growing rim and an older, darker
    // centre, and its raised margin shades through the normal.
    let lich = max(big.cover, small.cover) * (1.0 - moss) * lich_on;
    let ring = select(small.rim, big.rim, big.cover > small.cover);
    let orange = step(0.9, select(small.kind, big.kind, big.cover > small.cover));
    var lich_col = mix(vec3<f32>(0.3, 0.32, 0.25), vec3<f32>(0.4, 0.2, 0.06), orange);
    // The older centre greys and darkens; the growing rim stays bright.
    lich_col = mix(lich_col * vec3<f32>(0.7, 0.72, 0.68), lich_col, 0.5 + 0.5 * ring);
    // Crust texture: tiny lobes, faded with the footprint.
    if lich > 0.0 {
        lich_col *= 0.85 + 0.35 * fbm_aa(p * 70.0, fw * 70.0, 2);
    }
    // A thin crust: the older centre lets some of the stone show through.
    albedo = mix(albedo, lich_col, lich * (0.65 + 0.35 * ring));
    albedo = mix(albedo, moss_col, moss);

    // Crack floors: grime darkens the albedo to half at most, occlusion does the rest.
    albedo *= 1.0 - 0.5 * crack;
    ao *= 1.0 - 0.35 * crack;

    // Roughness: weather-polished facets, crusty lichen, velvet moss, dry dust in cracks.
    var r = mix(0.55, 0.92, rough) + 0.08 * (seed.z - 0.5) + 0.1 * cav;
    r = mix(r, 0.97, lich);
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
