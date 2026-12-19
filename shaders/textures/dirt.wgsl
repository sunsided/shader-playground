// Dirt floor: packed earth in world space (sharp triplanar, one plane per cube face). Broad
// swells, trodden clods, crumbs and grit make the height; where the floor has dried out,
// mud cracks split it into polygons (two-pass voronoi border distance, some cells split
// again): rounded grooves that swell and pinch out, between plates whose rims curl up and
// pale. Pebbles and finer gravel are domes sunk part-way into the soil, which is pushed up
// and shaded around them; each has its own stone colour (grey, brown, ochre, the odd quartz
// or basalt). A few straw bits and twigs lie on top. Damp
// patches gather in the hollows, darker and with a soft sheen. Height drives the normal
// (finite differences, surface gradient; the noise is evaluated once with its gradient and
// stepped to the taps), AO and roughness; fine detail fades with the pixel footprint.
// params: x = scale, y = pebbles, z = cracks, w = moisture.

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

// fbm3 and its gradient (x = value, yzw = d/dp0).
fn fbm3d(p0: vec3<f32>) -> vec4<f32> {
    var p = p0;
    var amp = 0.5;
    var sc = 1.0;
    var sum = vec4<f32>(0.0);
    for (var i = 0; i < 5; i++) {
        let n = noise3d(p);
        sum += amp * vec4<f32>(n.x, n.yzw * sc);
        p = p * 2.03 + vec3<f32>(1.7, 9.2, 4.1);
        amp *= 0.5;
        sc *= 2.03;
    }
    return sum;
}

// A layer taken with its gradient (x = value, yz = gradient), a step `d` away (first order).
fn at(l: vec3<f32>, d: vec2<f32>) -> f32 {
    return l.x + dot(l.yz, d);
}

// The normal facing the eye: both sides of a sheet are drawn.
fn facing(n: vec3<f32>, world: vec3<f32>) -> vec3<f32> {
    let n0 = normalize(n);
    return select(-n0, n0, dot(n0, scene.eye_time.xyz - world) > 0.0);
}

// Diffuse scene light plus a GGX sun highlight and a dim sky reflection, for a rough
// dielectric (F0 0.04). `ao` darkens the ambient-lit share and the reflections.
fn shade(albedo: vec3<f32>, n: vec3<f32>, rough: f32, ao: f32, world: vec3<f32>) -> vec3<f32> {
    let v = normalize(scene.eye_time.xyz - world);
    let l = scene.dir_direction.xyz;
    let h = normalize(v + l);
    let nl = max(dot(n, l), 0.0);
    let nv = max(dot(n, v), 1e-3);
    let a = max(rough * rough, 0.002);
    let a2 = a * a;
    let nh = max(dot(n, h), 0.0);
    let dd = nh * nh * (a2 - 1.0) + 1.0;
    let ggx = a2 / (3.14159 * dd * dd);
    let vis = 0.5 / (nl * sqrt(nv * nv * (1.0 - a2) + a2) + nv * sqrt(nl * nl * (1.0 - a2) + a2) + 1e-4);
    let f = 0.04 + 0.96 * pow(1.0 - max(dot(h, v), 0.0), 5.0);
    // scene_light(world, n), sharing its one shadow lookup with the highlight.
    var sun = vec3<f32>(0.0);
    var light = scene.ambient.rgb + scene_points_light(world, n);
    if nl > 0.0 {
        let lit = scene_dir_lit(world, n);
        sun = scene.dir_color.rgb * (ggx * vis * f * nl) * lit;
        light += scene.dir_color.rgb * nl * lit;
    }
    let diffuse = albedo * (light - scene.ambient.rgb * (1.0 - ao));
    let fenv = 0.04 + 0.96 * pow(1.0 - nv, 5.0) * (1.0 - rough) * (1.0 - rough);
    let sky = mix(scene.ambient.rgb * 0.6, scene.ambient.rgb * 2.0 + scene.dir_color.rgb * 0.05, saturate(reflect(-v, n).y * 0.5 + 0.5));
    return diffuse + (sun + sky * fenv) * ao * ao;
}

struct Ground {
    // Height in units of 10 cm.
    h: f32,
    // Pebble cover (0..1), its colour seed, and the shadow ring around pebbles.
    pebble: f32,
    pebble_seed: f32,
    ring: f32,
    // Inside a crack (0..1), and the lifted, sun-dried rim along it.
    crack: f32,
    rim: f32,
    // Straw and twig bits.
    bits: f32,
    // Height one step `e` along each axis, for the slope.
    hx: f32,
    hy: f32,
}

// Distance to the nearest cell border of a jittered grid (iq's two-pass voronoi), the
// cell's id, and the unit direction across that border (the distance falls along it).
struct Vor {
    bd: f32,
    id: vec2<f32>,
    dir: vec2<f32>,
};

fn voronoi_border(x: vec2<f32>, jitter: f32, seed: f32) -> Vor {
    let ip = floor(x);
    let fp = fract(x);
    var mr = vec2<f32>(0.0);
    var mg = vec2<f32>(0.0);
    var md = 8.0;
    for (var j = -1; j <= 1; j++) {
        for (var i = -1; i <= 1; i++) {
            let g = vec2<f32>(f32(i), f32(j));
            let o = 0.5 + (hash3(vec3<f32>(ip + g, seed)).xy - 0.5) * jitter;
            let r = g + o - fp;
            let d = dot(r, r);
            if d < md {
                md = d;
                mr = r;
                mg = g;
            }
        }
    }
    var bd = 8.0;
    var dir = vec2<f32>(1.0, 0.0);
    for (var j = -1; j <= 1; j++) {
        for (var i = -1; i <= 1; i++) {
            let g = mg + vec2<f32>(f32(i), f32(j));
            let o = 0.5 + (hash3(vec3<f32>(ip + g, seed)).xy - 0.5) * jitter;
            let r = g + o - fp;
            let dr = r - mr;
            if dot(dr, dr) > 1e-5 {
                let nd = normalize(dr);
                let d = dot(0.5 * (mr + r), nd);
                if d < bd {
                    bd = d;
                    dir = nd;
                }
            }
        }
    }
    return Vor(bd, ip + mg, dir);
}

// Rounded, partly buried stones scattered in a jittered grid of `cell`-sized cells; keeps
// a share `density` of the cells. Each is a dome sunk part-way into the soil, which is
// pushed up a little around it. Returns cover, height above the soil (10 cm units), seed,
// and the contact zone around the stone (for AO); `taps` gets the height at u + (e, 0)
// and u + (0, e).
struct Stones {
    v: vec4<f32>,
    taps: vec2<f32>,
};

fn stones(u: vec2<f32>, e: f32, cell: f32, density: f32, rmin: f32, rmax: f32, seed: f32, fw: f32) -> Stones {
    let x = u / cell;
    let ip = floor(x);
    var best = vec4<f32>(0.0);
    var taps = vec2<f32>(0.0);
    for (var j = -1; j <= 1; j++) {
        for (var i = -1; i <= 1; i++) {
            let id = ip + vec2<f32>(f32(i), f32(j));
            let r = hash3(vec3<f32>(id, seed));
            let r2 = hash3(vec3<f32>(id, seed + 1.0));
            let centre = (id + 0.5 + (r.xy - 0.5) * 0.6) * cell;
            let rad = mix(rmin, rmax, r2.x * r2.x);
            // Nothing of it reaches past t = 1.7 + fw / rad (contact zone, cover's AA band;
            // lump at most 1.11, stretch at least 1): skip stones farther than that.
            if r.z < density && length(u - centre) < 1.9 * rad + 1.2 * fw + 1.5 * e {
                // Elongated and turned, with a lumpy outline.
                let a = r2.y * 6.2831853;
                let ca = cos(a);
                let sa = sin(a);
                let stretch = vec2<f32>(1.0, 1.2 + 0.6 * r2.z);
                // Sunk by `bury` of its height; it breaks the soil at radius `te`.
                let bury = 0.2 + 0.5 * r2.z;
                let te = sqrt(1.0 - bury * bury);
                // Centre and the two taps.
                var hs = vec3<f32>(0.0);
                var cover = 0.0;
                var contact0 = 0.0;
                for (var k = 0; k < 3; k++) {
                    var d = u - centre;
                    if k == 1 {
                        d.x += e;
                    } else if k == 2 {
                        d.y += e;
                    }
                    d = vec2<f32>(ca * d.x + sa * d.y, -sa * d.x + ca * d.y) * stretch;
                    let ang = atan2(d.y, d.x);
                    let lump = 1.0 + 0.07 * sin(ang * 3.0 + r.x * 40.0) + 0.04 * sin(ang * 5.0 + r.y * 30.0);
                    let t = length(d) / (rad * lump);
                    let dome = sqrt(max(1.0 - t * t, 0.0)) - bury;
                    let contact = 1.0 - smoothstep(te, te + 0.7, t);
                    hs[k] = max(dome, 0.0) * rad * 0.8 + contact * rad * 0.06;
                    if k == 0 {
                        let aa_t = fw / rad;
                        cover = 1.0 - smoothstep(te - aa_t, te + aa_t, t);
                        contact0 = contact;
                    }
                }
                best = vec4<f32>(max(cover, best.x), max(hs.x, best.y), select(best.z, fract(r.x * 7.31 + r2.z), cover > best.x), max(contact0 * (1.0 - cover), best.w));
                taps = max(taps, hs.yz);
            }
        }
    }
    return Stones(best, taps);
}

// Height of the cracked floor at u + d, from the layers taken at u (first order) and the
// crack polygons; `dc1`, `dc2` are the steps in the two polygon fields.
// x = height, y = crack, z = rim.
fn crust_at(d: vec2<f32>, dc1: vec2<f32>, dc2: vec2<f32>, g: GroundNoise, cracks: f32, fw: f32) -> vec3<f32> {
    var h = at(g.base, d);
    if !g.cracked {
        return vec3<f32>(h, 0.0, 0.0);
    }
    let region = smoothstep(0.62 - 0.35 * cracks, 0.7 - 0.35 * cracks, at(g.region, d));
    let bd = g.vb.bd * 2.4 - dot(g.vb.dir, dc1);
    // Width swells and pinches along a crack, so some stretches close up entirely.
    let pinch = smoothstep(0.25, 0.55, at(g.pinch, d));
    let width = (0.02 + 0.07 * cracks * at(g.width, d)) * region * pinch;
    let aa = fw * 0.75;
    // A rounded groove: deepest mid-crack, its walls catching some light.
    var crack = (1.0 - smoothstep(0.0, width + aa, bd)) * smoothstep(0.0, 0.015, width);
    let w2 = width * 0.45 * g.sub * region;
    crack = max(crack, (1.0 - smoothstep(0.0, w2 + aa, g.vb2.bd * 1.1 - dot(g.vb2.dir, dc2))) * step(0.01, w2));
    crack *= crack * (3.0 - 2.0 * crack);
    // Plates dish: their rims curl up, most of all right at the crack.
    let rim = smoothstep(0.35, 0.0, bd) * region;
    let lip = smoothstep(width + 0.12, width, bd) * region * pinch;
    h += rim * 0.04 + lip * 0.03;
    h -= crack * (0.1 + 0.08 * cracks);
    return vec3<f32>(h, crack, rim);
}

// The noise layers of the floor around one point, each with its gradient, and the crack
// polygons there.
struct GroundNoise {
    // Swells, clods, crumbs and grit, summed.
    base: vec3<f32>,
    region: vec3<f32>,
    pinch: vec3<f32>,
    width: vec3<f32>,
    cracked: bool,
    vb: Vor,
    vb2: Vor,
    sub: f32,
};

// The floor at `u` (units of 10 cm, planar) and its height one step `e` along each axis.
// `fw` is the pixel footprint in the same units. The noise is evaluated once with its
// gradient and stepped to the taps; only the shaping is redone per tap.
fn ground(u: vec2<f32>, e: f32, pebbles: f32, cracks: f32, fw: f32) -> Ground {
    var o: Ground;
    var g: GroundNoise;
    let fine = 1.0 - smoothstep(0.03, 0.09, fw);
    // Packed earth: broad swells, trodden clumps, grit.
    let f0 = fbm3d(vec3<f32>(u * 0.12, 1.0));
    let n1 = noise3d(vec3<f32>(u * 0.9, 2.0));
    let n2 = noise3d(vec3<f32>(u * 3.1, 3.0));
    var base = vec3<f32>(f0.x - 0.5, f0.yz * 0.12) * 0.5 + vec3<f32>(n1.x - 0.5, n1.yz * 0.9) * 0.08 + vec3<f32>(n2.x - 0.5, n2.yz * 3.1) * 0.03;
    // Crumbs and clods a centimetre or two across, then grit.
    let clod_fade = 1.0 - smoothstep(0.08, 0.2, fw);
    if clod_fade > 0.0 {
        let clod = noise3d(vec3<f32>(u * 5.5, 12.0));
        base += vec3<f32>(clod.x * clod.x, 2.0 * clod.x * clod.yz * 5.5) * 0.045 * clod_fade;
    }
    if fine > 0.0 {
        let gr = noise3d(vec3<f32>(u * 11.0, 4.0));
        base += vec3<f32>(gr.x - 0.5, gr.yz * 11.0) * 0.016 * fine;
    }
    g.base = base;

    // Mud cracks: polygons a couple of decimetres across, only where the floor dried out;
    // their edges curl up, and some cells are split again by finer cracks.
    let rg = noise3d(vec3<f32>(u * 0.2, 5.0));
    g.region = vec3<f32>(rg.x, rg.yz * 0.2);
    g.cracked = rg.x > 0.61 - 0.35 * cracks;
    var dc1x = vec2<f32>(0.0);
    var dc1y = vec2<f32>(0.0);
    var dc2x = vec2<f32>(0.0);
    var dc2y = vec2<f32>(0.0);
    if g.cracked {
        let wa = noise3d(vec3<f32>(u * 0.6, 6.0));
        let wb = noise3d(vec3<f32>(u * 0.6, 7.0));
        let warp = vec2<f32>(wa.x, wb.x) - 0.5;
        g.vb = voronoi_border(u / 2.4 + warp * 0.35, 0.85, 8.0);
        g.vb2 = voronoi_border(u / 1.1 + warp * 0.5 + 3.7, 0.9, 10.0);
        g.sub = step(0.55, hash3(vec3<f32>(g.vb.id, 11.0)).x);
        let pn = noise3d(vec3<f32>(u * 0.9, 14.0));
        g.pinch = vec3<f32>(pn.x, pn.yz * 0.9);
        let wd = noise3d(vec3<f32>(u * 0.5, 9.0));
        g.width = vec3<f32>(wd.x, wd.yz * 0.5);
        // Steps of the taps in each polygon field, scaled to the border distance's units.
        let wx = vec2<f32>(wa.y, wb.y) * 0.6 * e;
        let wy = vec2<f32>(wa.z, wb.z) * 0.6 * e;
        dc1x = vec2<f32>(e, 0.0) + 2.4 * 0.35 * wx;
        dc1y = vec2<f32>(0.0, e) + 2.4 * 0.35 * wy;
        dc2x = vec2<f32>(e, 0.0) + 1.1 * 0.5 * wx;
        dc2y = vec2<f32>(0.0, e) + 1.1 * 0.5 * wy;
    }
    let c0 = crust_at(vec2<f32>(0.0), vec2<f32>(0.0), vec2<f32>(0.0), g, cracks, fw);
    let cx = crust_at(vec2<f32>(e, 0.0), dc1x, dc2x, g, cracks, fw);
    let cy = crust_at(vec2<f32>(0.0, e), dc1y, dc2y, g, cracks, fw);
    var h = vec3<f32>(c0.x, cx.x, cy.x);
    o.crack = c0.y;
    o.rim = c0.z;

    // Pebbles: a few stones and finer gravel, sitting in the earth.
    let big = stones(u, e, 1.3, 0.12 + 0.4 * pebbles, 0.12, 0.42, 20.0, fw);
    let sm_fade = 1.0 - smoothstep(0.02, 0.05, fw);
    var small = Stones(vec4<f32>(0.0), vec2<f32>(0.0));
    if sm_fade > 0.0 {
        small = stones(u, e, 0.45, 0.1 + 0.45 * pebbles, 0.04, 0.12, 30.0, fw);
    }
    o.pebble = max(big.v.x, small.v.x * sm_fade);
    o.pebble_seed = select(small.v.z, big.v.z, big.v.x > 0.5 || sm_fade <= 0.0);
    o.ring = max(big.v.w, small.v.w * sm_fade);
    // Stones sit on the soil, partly into the crack floors too.
    h += max(vec3<f32>(big.v.y, big.taps), vec3<f32>(small.v.y, small.taps) * sm_fade);

    // Straw and twigs: thin short segments in sparse cells.
    let bc = floor(u / 2.0);
    let aa = fw * 0.75;
    var bits = vec3<f32>(0.0);
    for (var j = -1; j <= 1; j++) {
        for (var i = -1; i <= 1; i++) {
            let id = bc + vec2<f32>(f32(i), f32(j));
            let r = hash3(vec3<f32>(id, 40.0));
            if r.z < 0.15 {
                let c = (id + 0.25 + 0.5 * r.xy) * 2.0;
                let len = 0.4 + 0.8 * fract(r.y * 5.7);
                let wdt = 0.03 + 0.02 * fract(r.z * 3.3);
                // A bit lies within len + 0.04 + wdt of its centre.
                if length(u - c) > len + 0.1 + aa + 1.5 * e {
                    continue;
                }
                let a = fract(r.x * 9.1) * 6.2831853;
                let dir = vec2<f32>(cos(a), sin(a));
                var dist = vec3<f32>(0.0);
                for (var k = 0; k < 3; k++) {
                    var d = u - c;
                    if k == 1 {
                        d.x += e;
                    } else if k == 2 {
                        d.y += e;
                    }
                    let t = clamp(dot(d, dir), -len, len);
                    dist[k] = length(d - dir * t + vec2<f32>(-dir.y, dir.x) * 0.04 * sin(t * 5.0));
                }
                bits = max(bits, 1.0 - smoothstep(vec3<f32>(wdt - aa), vec3<f32>(wdt + aa), dist));
            }
        }
    }
    o.bits = bits.x;
    h += bits * 0.03;
    o.h = h.x;
    o.hx = h.y;
    o.hy = h.z;
    return o;
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let scale = in.params.x * 5.0;
    let pebbles = in.params.y;
    let cracks = in.params.z;
    let moisture = in.params.w;
    let n_geo = facing(in.normal, in.world);
    let p = in.world * scale;
    let fw = max(length(dpdx(p)), length(dpdy(p)));
    let e = max(fw * 0.6, 0.01);

    // Sharp triplanar in world space: one plane per cube face, narrow blends on curves.
    var wts = pow(abs(n_geo), vec3<f32>(8.0));
    wts /= wts.x + wts.y + wts.z;
    var g = vec3<f32>(0.0);
    var gr: Ground;
    var best = 0.0;
    var h = 0.0;
    for (var k = 0; k < 3; k++) {
        let wk = wts[k];
        if wk > 0.01 {
            var c = p.xy;
            if k == 0 {
                c = p.zy;
            } else if k == 1 {
                c = p.xz;
            }
            let s0 = ground(c, e, pebbles, cracks, fw);
            let ga = (s0.hx - s0.h) / e;
            let gb = (s0.hy - s0.h) / e;
            var g3 = vec3<f32>(ga, gb, 0.0);
            if k == 0 {
                g3 = vec3<f32>(0.0, gb, ga);
            } else if k == 1 {
                g3 = vec3<f32>(ga, 0.0, gb);
            }
            g += g3 * wk;
            h += s0.h * wk;
            if wk > best {
                best = wk;
                gr = s0;
            }
        }
    }
    let n = normalize(n_geo - (g - dot(g, n_geo) * n_geo));

    // Earth: dark packed loam and paler dry dust, in patches and on the high spots.
    let wp = p * 0.08;
    let patch_n = fbm3(wp + 2.0);
    var albedo = mix(vec3<f32>(0.19, 0.125, 0.075), vec3<f32>(0.33, 0.25, 0.16), smoothstep(0.3, 0.7, patch_n + h * 0.6));
    albedo = mix(albedo, vec3<f32>(0.22, 0.13, 0.08), smoothstep(0.55, 0.75, noise3(wp * 3.0 + 7.0)) * 0.6);
    albedo *= 0.88 + 0.24 * noise3(p * 1.7);
    let fine = 1.0 - smoothstep(0.03, 0.09, fw);
    if fine > 0.0 {
        albedo *= mix(1.0, 0.85 + 0.3 * noise3(p * 9.0 + 3.0), fine);
    }
    // Dry rims of the crack polygons are paler; crack floors dark.
    albedo = mix(albedo, albedo * 1.25 + vec3<f32>(0.02, 0.018, 0.012), gr.rim * 0.6);
    albedo = mix(albedo, albedo * vec3<f32>(0.62, 0.6, 0.6), gr.crack);

    // Pebbles: grey, brown and ochre, an odd pale quartz or dark basalt, each its own.
    let ps = gr.pebble_seed;
    var stone = mix(vec3<f32>(0.23, 0.22, 0.2), vec3<f32>(0.25, 0.17, 0.11), smoothstep(0.25, 0.45, ps));
    stone = mix(stone, vec3<f32>(0.36, 0.26, 0.13), smoothstep(0.6, 0.75, ps));
    stone = mix(stone, vec3<f32>(0.46, 0.44, 0.4), step(0.94, ps));
    stone = mix(stone, vec3<f32>(0.075, 0.075, 0.08), step(ps, 0.07));
    stone *= 0.8 + 0.4 * fract(ps * 13.7);
    if gr.pebble > 0.0 {
        stone *= 0.9 + 0.2 * noise3(p * 6.0 + ps * 30.0);
        // Dust clings to the stones' lower flanks.
        stone = mix(stone, albedo, 0.35 * (1.0 - saturate(dot(n, n_geo) * 2.0 - 1.0)));
        albedo = mix(albedo, stone, gr.pebble);
    }
    albedo = mix(albedo, mix(vec3<f32>(0.34, 0.26, 0.12), vec3<f32>(0.1, 0.06, 0.035), step(0.5, fract(ps * 3.0))), gr.bits);

    // Damp: dark patches that collect in the hollows, with a faint sheen.
    var wet = 0.0;
    if moisture >= 0.001 {
        let wet_n = fbm3(wp * 1.3 + 11.0);
        wet = smoothstep(0.62 - 0.45 * moisture, 0.72 - 0.45 * moisture, wet_n - h * 0.5);
        albedo = mix(albedo, pow(albedo, vec3<f32>(1.3)) * 0.6, wet * (1.0 - gr.pebble * 0.4));
    }

    let ao = (1.0 - 0.35 * gr.ring * gr.ring) * (1.0 - 0.5 * gr.crack) * (1.0 - 0.25 * smoothstep(0.0, -0.3, h));
    // Dry crusts are dull, moist earth less so, the stones smoother still.
    var rough = mix(0.9, 0.97, gr.rim);
    rough = mix(rough, 0.68 + 0.15 * fract(ps * 5.1), gr.pebble);
    rough = mix(rough, 0.42, wet);
    let kappa = length(fwidth(n));
    rough = sqrt(rough * rough + min(2.0 * kappa * kappa, 0.18));
    let col = shade(albedo, n, rough, ao, in.world);
    return vec4<f32>(scene_fog(in.world, col), 1.0);
}
