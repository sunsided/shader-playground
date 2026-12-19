// Clay wall: adobe / mud plaster, all 3D fields in world space so it runs seamlessly over
// corners and curves. Hand-applied undulation; trowel and hand smears as streaks squashed
// along a wandering stroke direction in two overlapping layers, with a lip where a patch
// ends; straw fibres as short 3D stems lying in the wall, showing where it is worn; thin
// meandering shrinkage cracks from ridged warped noise, in clusters. In places the coat
// has spalled off: a sharp, crumbly step down that shades the bare wall beneath, where
// darker, redder mud bricks lie in paler sunk joints in a 3D running bond. Limewash
// remnants in patches at several scales, flaked and thin in places, and rain streaks;
// rising damp at the foot. Colour
// by tone, from pale ochre to red-brown. Height drives normal (finite differences, with the
// noise evaluated once with its gradient and stepped to the taps), AO and roughness; powdery
// wrapped diffuse; fine detail fades with the pixel footprint.
// params: x = scale, y = cracks, z = straw, w = tone.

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

// A layer taken with its gradient (x = value, yzw = gradient), a step `d` away (first order).
fn at(l: vec4<f32>, d: vec3<f32>) -> f32 {
    return l.x + dot(l.yzw, d);
}

// The normal facing the eye: both sides of a sheet are drawn.
fn facing(n: vec3<f32>, world: vec3<f32>) -> vec3<f32> {
    let n0 = normalize(n);
    return select(-n0, n0, dot(n0, scene.eye_time.xyz - world) > 0.0);
}

// Diffuse scene light plus a GGX sun highlight and a dim sky reflection, for a rough
// dielectric (F0 0.04). `ao` darkens the ambient-lit share and the reflections; `lit` is the
// sun's shadow term (scene_dir_lit).
fn shade(albedo: vec3<f32>, n: vec3<f32>, rough: f32, ao: f32, world: vec3<f32>, lit: f32) -> vec3<f32> {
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
    // scene_light(world, n), sharing one shadow lookup with the highlight.
    var sun = vec3<f32>(0.0);
    var light = scene.ambient.rgb + scene_points_light(world, n);
    if nl > 0.0 {
        sun = scene.dir_color.rgb * (ggx * vis * f * nl) * lit;
        light += scene.dir_color.rgb * nl * lit;
    }
    let diffuse = albedo * (light - scene.ambient.rgb * (1.0 - ao));
    let fenv = 0.04 + 0.96 * pow(1.0 - nv, 5.0) * (1.0 - rough) * (1.0 - rough);
    let sky = mix(scene.ambient.rgb * 0.6, scene.ambient.rgb * 2.0 + scene.dir_color.rgb * 0.05, saturate(reflect(-v, n).y * 0.5 + 0.5));
    return diffuse + (sun + sky * fenv) * ao * ao;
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

struct Plaster {
    // Height in units of 10 cm.
    h: f32,
    // 1 where the plaster coat is intact, 0 where it spalled off and the bricks show.
    coat: f32,
    // Lighter broken edge of the coat.
    edge: f32,
    crack: f32,
    straw: f32,
    // Mud bricks under the coat: joint (0..1) and the brick's seed.
    joint: f32,
    brick_seed: f32,
    // Trowel streaks (signed), for a faint tone along the strokes.
    trowel: f32,
    // Bare substrate in the shadow of the coat's broken edge.
    undercut: f32,
    // Height one step along t and along b, for the slope.
    ha: f32,
    hb: f32,
}

// Mud bricks laid in 3D (courses along y, running bond along both x and z), so walls on any
// face of a shape slice into a consistent bond, turning corners.
fn mud_bricks(u: vec3<f32>, n: vec3<f32>, aa: f32) -> vec2<f32> {
    let size = vec3<f32>(3.6, 1.2, 3.6);
    let row = floor(u.y / size.y);
    let off = select(0.0, 0.5, fract(row * 0.5) > 0.25);
    let q = u / size + vec3<f32>(off, 0.0, off);
    let id = floor(q);
    let f = fract(q) - 0.5;
    // Distance to the nearest joint in units of 10 cm, over the axes the face shows.
    // The axis along the normal runs into the wall, so it shows no joint.
    let dist = (0.5 - abs(f)) * size + step(vec3<f32>(0.7), abs(n)) * 1e3;
    let d = min(min(dist.x, dist.z), dist.y);
    let joint = 1.0 - smoothstep(0.1 - aa, 0.16 + aa, d + (noise3(u * 2.0) - 0.5) * 0.06);
    return vec2<f32>(joint, hash3(id).x);
}

// Straw fibres: in each 3D cell a short straight stem lying roughly in the wall's plane.
// Checks the 8 cells nearest to `u`; gives the cover at u, u + d1 and u + d2.
fn straw_fibres(u: vec3<f32>, d1: vec3<f32>, d2: vec3<f32>, n: vec3<f32>, density: f32, aa: f32) -> vec3<f32> {
    let cell = 0.7;
    let x = u / cell;
    let base = floor(x - 0.5);
    var best = vec3<f32>(0.0);
    for (var k = 0; k < 8; k++) {
        let id = base + vec3<f32>(f32(k & 1), f32((k >> 1) & 1), f32((k >> 2) & 1));
        let r = hash3(id + 0.37);
        if r.x < density {
            let r2 = hash3(id + 5.1);
            let c = (id + 0.3 + 0.4 * r2) * cell;
            var dir = normalize(hash3(id + 9.7) - 0.5);
            dir = normalize(dir - n * dot(dir, n) * 0.85 + vec3<f32>(1e-4));
            let len = 0.15 + 0.25 * r.y;
            let w = 0.03 + 0.02 * r.z;
            let shade = 0.6 + 0.4 * r2.x;
            let d0 = u - c;
            let da = d0 + d1;
            let db = d0 + d2;
            let dist = vec3<f32>(
                length(d0 - dir * clamp(dot(d0, dir), -len, len)),
                length(da - dir * clamp(dot(da, dir), -len, len)),
                length(db - dir * clamp(dot(db, dir), -len, len)),
            );
            best = max(best, (1.0 - smoothstep(vec3<f32>(w - aa), vec3<f32>(w + aa), dist)) * shade);
        }
    }
    return best;
}

// The noise layers of the plaster around one point, each with its gradient in u, and the
// crack polygons there.
struct ClayNoise {
    und: vec4<f32>,
    streak0: vec4<f32>,
    streak1: vec4<f32>,
    patch0: vec4<f32>,
    patch1: vec4<f32>,
    grit: vec4<f32>,
    cluster: vec4<f32>,
    width: vec4<f32>,
    open: vec4<f32>,
    sp: vec4<f32>,
    crumb: vec4<f32>,
    // Whether any crack can show here, and the two polygon fields.
    cracked: bool,
    vb: Vor,
    vb2: Vor,
    split: f32,
};

// One trowel layer: height and signed streak tone from its streak and patch noise.
fn trowel_layer(streak: f32, pn: f32) -> vec2<f32> {
    let patch_n = smoothstep(0.42, 0.58, pn);
    let h = streak * 0.07 * patch_n + patch_n * 0.04 - smoothstep(0.42, 0.5, pn) * 0.02;
    return vec2<f32>(h, streak * patch_n);
}

// The plaster at u + d: the noise layers taken at u and stepped to first order, `dc` the
// step in the crack plane and `straw_s` the straw cover there.
fn plaster_at(u: vec3<f32>, d: vec3<f32>, dc: vec2<f32>, n: vec3<f32>, nz: ClayNoise, straw_s: f32, cracks: f32, fw: f32) -> Plaster {
    var o: Plaster;
    let fine = 1.0 - smoothstep(0.03, 0.1, fw);
    let aa = fw * 0.7;

    // Hand-applied undulation.
    var h = at(nz.und, d);

    // Trowel and hand smears: streaks squashed along a stroke direction that wanders over
    // the wall, in two overlapping layers; where one layer's patch ends it leaves a lip.
    let t0 = trowel_layer(at(nz.streak0, d) - 0.5, at(nz.patch0, d));
    let t1 = trowel_layer(at(nz.streak1, d) - 0.5, at(nz.patch1, d));
    h += t0.x + t1.x;
    o.trowel = t0.y + t1.y;
    h += (at(nz.grit, d) - 0.5) * 0.012 * fine;

    // Shrinkage cracks: a network of polygon borders (voronoi border distance) in the
    // wall's plane, meandering by a warp; only some stretches are open, in clusters, and
    // larger cells are split again by finer cracks.
    var crack = 0.0;
    if nz.cracked {
        let cluster = smoothstep(0.6 - 0.4 * cracks, 0.72 - 0.4 * cracks, at(nz.cluster, d));
        let cw = (0.01 + 0.03 * cracks) * (0.5 + at(nz.width, d));
        crack = 1.0 - smoothstep(cw - aa, cw + aa, nz.vb.bd * 3.0 - dot(nz.vb.dir, dc));
        crack = max(crack, (1.0 - smoothstep(cw * 0.5 - aa, cw * 0.5 + aa, nz.vb2.bd * 1.3 - dot(nz.vb2.dir, dc))) * nz.split * fine);
        crack *= cluster * smoothstep(0.3, 0.45, at(nz.open, d));
    }
    h -= crack * 0.08;

    // Spalling: the coat has fallen away in patches, showing mud bricks 1.5 cm below.
    // The edge is a sharp step down, crumbly in outline and broken rough along its top.
    let crumb = at(nz.crumb, d) - 0.5;
    let sp = at(nz.sp, d) + crumb * 0.03 * fine;
    let coat = 1.0 - smoothstep(0.6, 0.6 + max(0.004, 0.4 * fw), sp);
    var under = 0.0;
    if coat < 1.0 {
        let mb = mud_bricks(u + d, n, aa);
        under = -0.2 - mb.x * 0.1 + (noise3((u + d) * 3.0) - 0.5) * 0.04;
        o.joint = mb.x;
        o.brick_seed = mb.y;
    }
    o.edge = smoothstep(0.575, 0.6, sp) * coat;
    h -= o.edge * (0.02 + 0.05 * max(crumb, 0.0));
    h = mix(under, h, coat);
    o.coat = coat;
    o.undercut = (1.0 - coat) * (1.0 - smoothstep(0.6, 0.66, sp));

    // Straw: shows where the surface is worn, more in the bare bricks.
    o.straw = straw_s * fine + straw_s * (1.0 - fine) * 0.3;
    h += straw_s * 0.012;
    o.crack = crack * coat;
    o.h = h;
    return o;
}

// The plaster at u and its height one step `e` along t and along b. The noise is evaluated
// once with its gradient and stepped to the taps; only the shaping is redone per tap.
fn plaster(u: vec3<f32>, n: vec3<f32>, t: vec3<f32>, b: vec3<f32>, e: f32, cracks: f32, straw: f32, fw: f32) -> Plaster {
    var nz: ClayNoise;
    let fine = 1.0 - smoothstep(0.03, 0.1, fw);
    let aa = fw * 0.7;

    let ua = noise3d(u * 0.07);
    let ub = noise3d(u * 0.19 + 3.0);
    nz.und = vec4<f32>((ua.x - 0.5) * 0.35 + (ub.x - 0.5) * 0.15, ua.yzw * (0.35 * 0.07) + ub.yzw * (0.15 * 0.19));

    // Trowel strokes: the streak noise runs in coordinates squashed along a direction that
    // itself turns with u; its gradient in u follows by the chain rule.
    for (var k = 0; k < 2; k++) {
        let kf = f32(k);
        let an = noise3d(u * 0.06 + kf * 13.0);
        let a = an.x * 9.0 + kf * 1.3;
        let ga = an.yzw * (9.0 * 0.06);
        let dir = t * cos(a) + b * sin(a);
        let perp = -t * sin(a) + b * cos(a);
        let along = dot(u, dir);
        let q = u - dir * along * 0.88;
        let sn = noise3d(q * vec3<f32>(2.2) + kf * 7.0);
        let gq = sn.yzw * 2.2;
        let w = perp * along + dir * dot(u, perp);
        let gu = gq - 0.88 * (dot(gq, w) * ga + dot(gq, dir) * dir);
        let streak = vec4<f32>(sn.x, gu);
        let pn = noise3d(u * 0.32 + kf * 21.0);
        let patch_l = vec4<f32>(pn.x, pn.yzw * 0.32);
        if k == 0 {
            nz.streak0 = streak;
            nz.patch0 = patch_l;
        } else {
            nz.streak1 = streak;
            nz.patch1 = patch_l;
        }
    }
    if fine > 0.0 {
        let g = noise3d(u * 9.0);
        nz.grit = vec4<f32>(g.x, g.yzw * 9.0);
    }

    // Cracks, planar along the normal's dominant axis so curved shapes don't bend the
    // polygons; only computed where a cluster can open them.
    let cl = noise3d(u * 0.11 + 17.0);
    nz.cluster = vec4<f32>(cl.x, cl.yzw * 0.11);
    let op = noise3d(u * 0.35 + 23.0);
    nz.open = vec4<f32>(op.x, op.yzw * 0.35);
    nz.cracked = cl.x > 0.6 - 0.4 * cracks - 0.02 && op.x > 0.28;
    let an = abs(n);
    let use_x = an.x > max(an.y, an.z);
    let use_z = an.y > an.z;
    var dc_t = vec2<f32>(0.0);
    var dc_b = vec2<f32>(0.0);
    if nz.cracked {
        let w1 = noise3d(u * 0.7);
        let w2 = noise3d(u * 0.7 + 5.0);
        let warp = vec2<f32>(w1.x, w2.x) - 0.5;
        let flat2 = select(select(u.xy, u.xz, use_z), u.zy, use_x);
        let c2 = flat2 + warp * 0.9;
        nz.vb = voronoi_border(c2 / 3.0, 0.9, 41.0);
        nz.vb2 = voronoi_border(c2 / 1.3 + 7.3, 0.9, 42.0);
        nz.split = step(0.5, hash3(vec3<f32>(nz.vb.id, 43.0)).x);
        let wd = noise3d(u * 0.6 + 3.0);
        nz.width = vec4<f32>(wd.x, wd.yzw * 0.6);
        // The step in the crack plane for each tap: projection plus the warp's change.
        let dt = t * e;
        let db = b * e;
        dc_t = select(select(dt.xy, dt.xz, use_z), dt.zy, use_x) + 0.9 * 0.7 * vec2<f32>(dot(w1.yzw, dt), dot(w2.yzw, dt));
        dc_b = select(select(db.xy, db.xz, use_z), db.zy, use_x) + 0.9 * 0.7 * vec2<f32>(dot(w1.yzw, db), dot(w2.yzw, db));
    }

    // Spalling field and the crumbly edge.
    let f0 = fbm3d(u * 0.09 + 30.0);
    let s1 = noise3d(u * 0.8);
    let s2 = noise3d(u * 2.5);
    nz.sp = vec4<f32>(f0.x + (s1.x - 0.5) * 0.1 + (s2.x - 0.5) * 0.05, f0.yzw * 0.09 + s1.yzw * (0.1 * 0.8) + s2.yzw * (0.05 * 2.5));
    let cr = noise3d(u * 7.0 + 11.0);
    nz.crumb = vec4<f32>(cr.x, cr.yzw * 7.0);

    // Straw: shows where the surface is worn, more in the bare bricks.
    var straw_s = vec3<f32>(0.0);
    if straw >= 0.01 {
        let coat0 = 1.0 - smoothstep(0.6, 0.6 + max(0.004, 0.4 * fw), nz.sp.x + (cr.x - 0.5) * 0.03 * fine);
        let exposed = smoothstep(0.35, 0.65, noise3(u * 0.25 + 40.0)) * coat0 + (1.0 - coat0) * 0.8;
        straw_s = straw_fibres(u, t * e, b * e, n, straw * 0.8 * (0.5 + 0.5 * exposed), aa);
    }

    let o = plaster_at(u, vec3<f32>(0.0), vec2<f32>(0.0), n, nz, straw_s.x, cracks, fw);
    let ha = plaster_at(u, t * e, dc_t, n, nz, straw_s.y, cracks, fw).h;
    let hb = plaster_at(u, b * e, dc_b, n, nz, straw_s.z, cracks, fw).h;
    var r = o;
    r.ha = ha;
    r.hb = hb;
    return r;
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let scale = in.params.x * 5.0;
    let cracks = in.params.y;
    let straw = in.params.z;
    let tone = in.params.w;
    let n_geo = facing(in.normal, in.world);
    let u = in.world * scale;
    let fw = max(length(dpdx(u)), length(dpdy(u)));
    let e = max(fw * 0.6, 0.008);

    // Any tangent frame will do: everything is a 3D field.
    let up = select(vec3<f32>(0.0, 1.0, 0.0), vec3<f32>(1.0, 0.0, 0.0), abs(n_geo.y) > 0.9);
    let t = normalize(cross(up, n_geo));
    let b = cross(n_geo, t);
    let s = plaster(u, n_geo, t, b, e, cracks, straw, fw);
    let g = t * (s.ha - s.h) / e + b * (s.hb - s.h) / e;
    let n = normalize(n_geo - g);

    // Mud by tone: pale ochre to deep red-brown, drifting over the wall.
    let pale = vec3<f32>(0.5, 0.38, 0.24);
    let mid = vec3<f32>(0.37, 0.24, 0.14);
    let dark = vec3<f32>(0.27, 0.14, 0.08);
    let tone_v = clamp(tone + (noise3(u * 0.05 + 50.0) - 0.5) * 0.3, 0.0, 1.0);
    var mud = mix(mix(pale, mid, saturate(tone_v * 2.0)), dark, saturate(tone_v * 2.0 - 1.0));
    mud *= 0.9 + 0.2 * fbm3(u * 0.3 + 60.0);
    let fine = 1.0 - smoothstep(0.03, 0.1, fw);
    if fine > 0.0 {
        mud *= mix(1.0, 0.9 + 0.2 * noise3(u * 7.0 + 2.0), fine);
    }

    // Limewash remnants: a pale skin worn into patches and washed down in streaks.
    let wp = in.world;
    let streaks = noise3(vec3<f32>(u.x * 0.7 + u.z * 0.7, u.y * 0.06, 3.0));
    // Limewash: patchy at several scales, thin in places, flaked off in small crisp holes.
    let wash_n = fbm3(u * 0.12 + 70.0) + streaks * 0.25 + (noise3(u * 0.9 + 4.0) - 0.5) * 0.2;
    var wash = smoothstep(0.56, 0.66, wash_n) * s.coat;
    var thick = 0.0;
    if wash > 0.0 {
        let flake = smoothstep(0.14, 0.17, noise3(u * 6.0 + 8.0) + (noise3(u * 17.0) - 0.5) * 0.12 * fine);
        thick = 0.35 + 0.35 * noise3(u * 0.5 + 9.0);
        wash *= flake;
    }
    mud *= 1.0 + s.trowel * 0.12;
    var albedo = mix(mud, vec3<f32>(0.68, 0.66, 0.6) * (0.9 + 0.1 * streaks), wash * thick);

    // Under the coat: sun-dried mud bricks, darker and redder than the plaster, gritty, each
    // its own shade, laid in paler sandy mortar.
    if s.coat < 1.0 {
        let grit = mix(1.0, 0.8 + 0.4 * noise3(u * 14.0 + 3.0), fine);
        var brick = vec3<f32>(0.38, 0.2, 0.11) * (0.75 + 0.5 * s.brick_seed) * grit;
        brick = mix(brick, vec3<f32>(0.42, 0.34, 0.24) * grit, s.joint);
        albedo = mix(brick, albedo, s.coat);
    }
    albedo = mix(albedo, mud * 1.1, s.edge * 0.4);
    albedo = mix(albedo, vec3<f32>(0.5, 0.38, 0.16), s.straw * 0.85);
    albedo *= 1.0 - 0.55 * s.crack;
    // Rising damp darkens the foot of the wall; grime runs down from the top.
    if wp.y < -0.1 {
        albedo *= 1.0 - 0.3 * smoothstep(-0.3, -1.0, wp.y + (noise3(u * 0.2) - 0.5) * 0.4);
    }
    albedo *= 1.0 - 0.15 * smoothstep(0.5, 0.8, streaks) * smoothstep(-0.2, 0.8, wp.y);

    let ao = (1.0 - 0.45 * s.crack) * (1.0 - 0.12 * (1.0 - s.coat)) * (1.0 - 0.4 * s.undercut) * (1.0 - 0.35 * s.joint * (1.0 - s.coat));
    var rough = mix(0.9, 0.97, wash);
    rough = mix(rough, 0.6, s.straw);
    let kappa = length(fwidth(n));
    rough = sqrt(rough * rough + min(2.0 * kappa * kappa, 0.18));
    // One shadow lookup (off the geometric normal) serves the shading and the wrap below.
    let lit = scene_dir_lit(in.world, n_geo);
    var col = shade(albedo, n, rough, ao, in.world, lit);
    // Powdery surface: wrap the sun a little past the terminator.
    let ndl = dot(n, scene.dir_direction.xyz);
    col += albedo * scene.dir_color.rgb * (saturate((ndl + 0.3) / 1.3) - max(ndl, 0.0)) * 0.35 * lit;
    return vec4<f32>(scene_fog(in.world, col), 1.0);
}
