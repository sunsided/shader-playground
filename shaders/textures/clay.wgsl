// Clay wall: adobe / mud plaster, all 3D fields in world space so it runs seamlessly over
// corners and curves. Hand-applied undulation; trowel and hand smears as streaks squashed
// along a wandering stroke direction in two overlapping layers, with a lip where a patch
// ends; straw fibres as short 3D stems lying in the wall, showing where it is worn; thin
// meandering shrinkage cracks from ridged warped noise, in clusters. In places the coat
// has spalled off: a sharp, crumbly step down that shades the bare wall beneath, where
// darker, redder mud bricks lie in paler sunk joints in a 3D running bond. Limewash
// remnants in patches at several scales, flaked and thin in places, and rain streaks;
// rising damp at the foot. Colour
// by tone, from pale ochre to red-brown. Height drives normal, AO and roughness; powdery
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
    var sun = vec3<f32>(0.0);
    if nl > 0.0 {
        sun = scene.dir_color.rgb * (ggx * vis * f * nl) * scene_dir_lit(world, n);
    }
    let light = scene_light(world, n);
    let diffuse = albedo * (light - scene.ambient.rgb * (1.0 - ao));
    let fenv = 0.04 + 0.96 * pow(1.0 - nv, 5.0) * (1.0 - rough) * (1.0 - rough);
    let sky = mix(scene.ambient.rgb * 0.6, scene.ambient.rgb * 2.0 + scene.dir_color.rgb * 0.05, saturate(reflect(-v, n).y * 0.5 + 0.5));
    return diffuse + (sun + sky * fenv) * ao * ao;
}

// Distance to the nearest cell border of a jittered grid (iq's two-pass voronoi), and the
// cell's id.
fn voronoi_border(x: vec2<f32>, jitter: f32, seed: f32) -> vec3<f32> {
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
    for (var j = -1; j <= 1; j++) {
        for (var i = -1; i <= 1; i++) {
            let g = mg + vec2<f32>(f32(i), f32(j));
            let o = 0.5 + (hash3(vec3<f32>(ip + g, seed)).xy - 0.5) * jitter;
            let r = g + o - fp;
            let dr = r - mr;
            if dot(dr, dr) > 1e-5 {
                bd = min(bd, dot(0.5 * (mr + r), normalize(dr)));
            }
        }
    }
    return vec3<f32>(bd, ip + mg);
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
// Checks the 8 cells nearest to `u`.
fn straw_fibres(u: vec3<f32>, n: vec3<f32>, density: f32, aa: f32) -> f32 {
    let cell = 0.7;
    let x = u / cell;
    let base = floor(x - 0.5);
    var best = 0.0;
    for (var k = 0; k < 8; k++) {
        let id = base + vec3<f32>(f32(k & 1), f32((k >> 1) & 1), f32((k >> 2) & 1));
        let r = hash3(id + 0.37);
        if r.x < density {
            let r2 = hash3(id + 5.1);
            let c = (id + 0.3 + 0.4 * r2) * cell;
            var dir = normalize(hash3(id + 9.7) - 0.5);
            dir = normalize(dir - n * dot(dir, n) * 0.85 + vec3<f32>(1e-4));
            let len = 0.15 + 0.25 * r.y;
            let d = u - c;
            let t = clamp(dot(d, dir), -len, len);
            let dist = length(d - dir * t);
            let w = 0.03 + 0.02 * r.z;
            best = max(best, (1.0 - smoothstep(w - aa, w + aa, dist)) * (0.6 + 0.4 * r2.x));
        }
    }
    return best;
}

fn plaster(u: vec3<f32>, n: vec3<f32>, t: vec3<f32>, b: vec3<f32>, cracks: f32, straw: f32, fw: f32) -> Plaster {
    var o: Plaster;
    let fine = 1.0 - smoothstep(0.03, 0.1, fw);
    let aa = fw * 0.7;

    // Hand-applied undulation.
    var h = (noise3(u * 0.07) - 0.5) * 0.35 + (noise3(u * 0.19 + 3.0) - 0.5) * 0.15;

    // Trowel and hand smears: streaks squashed along a stroke direction that wanders over
    // the wall, in two overlapping layers; where one layer's patch ends it leaves a lip.
    for (var k = 0; k < 2; k++) {
        let kf = f32(k);
        let a = noise3(u * 0.06 + kf * 13.0) * 9.0 + kf * 1.3;
        let dir = t * cos(a) + b * sin(a);
        let along = dot(u, dir);
        let q = u - dir * along * 0.88;
        let streak = noise3(q * vec3<f32>(2.2) + kf * 7.0) - 0.5;
        let patch_n = smoothstep(0.42, 0.58, noise3(u * 0.32 + kf * 21.0));
        h += streak * 0.07 * patch_n;
        o.trowel += streak * patch_n;
        h += patch_n * 0.04 - smoothstep(0.42, 0.5, noise3(u * 0.32 + kf * 21.0)) * 0.02;
    }
    h += (noise3(u * 9.0) - 0.5) * 0.012 * fine;

    // Shrinkage cracks: a network of polygon borders (voronoi border distance) in the
    // wall's plane, meandering by a warp (planar along the normal's dominant axis); only some stretches are open, in clusters, and
    // larger cells are split again by finer cracks.
    let warp = vec2<f32>(noise3(u * 0.7), noise3(u * 0.7 + 5.0)) - 0.5;
    // Planar along the dominant axis, so curved shapes don't bend the polygons.
    let an = abs(n);
    let flat2 = select(select(u.xy, u.xz, an.y > an.z), u.zy, an.x > max(an.y, an.z));
    let c2 = flat2 + warp * 0.9;
    let vb = voronoi_border(c2 / 3.0, 0.9, 41.0);
    let vb2 = voronoi_border(c2 / 1.3 + 7.3, 0.9, 42.0);
    let cluster = smoothstep(0.6 - 0.4 * cracks, 0.72 - 0.4 * cracks, noise3(u * 0.11 + 17.0));
    let cw = (0.01 + 0.03 * cracks) * (0.5 + noise3(u * 0.6 + 3.0));
    var crack = 1.0 - smoothstep(cw - aa, cw + aa, vb.x * 3.0);
    let split = step(0.5, hash3(vec3<f32>(vb.yz, 43.0)).x);
    crack = max(crack, (1.0 - smoothstep(cw * 0.5 - aa, cw * 0.5 + aa, vb2.x * 1.3)) * split * fine);
    crack *= cluster * smoothstep(0.3, 0.45, noise3(u * 0.35 + 23.0));
    h -= crack * 0.08;

    // Spalling: the coat has fallen away in patches, showing mud bricks 1.5 cm below.
    // The edge is a sharp step down, crumbly in outline and broken rough along its top.
    let crumb = noise3(u * 7.0 + 11.0) - 0.5;
    let sp = fbm3(u * 0.09 + 30.0) + (noise3(u * 0.8) - 0.5) * 0.1 + (noise3(u * 2.5) - 0.5) * 0.05 + crumb * 0.03 * fine;
    let coat = 1.0 - smoothstep(0.6, 0.6 + max(0.004, 0.4 * fw), sp);
    let mb = mud_bricks(u, n, aa);
    let under = -0.2 - mb.x * 0.1 + (noise3(u * 3.0) - 0.5) * 0.04;
    o.edge = smoothstep(0.575, 0.6, sp) * coat;
    h -= o.edge * (0.02 + 0.05 * max(crumb, 0.0));
    h = mix(under, h, coat);
    o.coat = coat;
    o.undercut = (1.0 - coat) * (1.0 - smoothstep(0.6, 0.66, sp));
    o.joint = mb.x;
    o.brick_seed = mb.y;

    // Straw: shows where the surface is worn, more in the bare bricks.
    let exposed = smoothstep(0.35, 0.65, noise3(u * 0.25 + 40.0)) * coat + (1.0 - coat) * 0.8;
    let s = straw_fibres(u, n, straw * 0.8 * (0.5 + 0.5 * exposed), aa) * step(0.01, straw);
    o.straw = s * fine + s * (1.0 - fine) * 0.3;
    h += s * 0.012;
    o.crack = crack * coat;
    o.h = h;
    return o;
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
    let s = plaster(u, n_geo, t, b, cracks, straw, fw);
    let ha = plaster(u + t * e, n_geo, t, b, cracks, straw, fw).h;
    let hb = plaster(u + b * e, n_geo, t, b, cracks, straw, fw).h;
    let g = t * (ha - s.h) / e + b * (hb - s.h) / e;
    let n = normalize(n_geo - g);

    // Mud by tone: pale ochre to deep red-brown, drifting over the wall.
    let pale = vec3<f32>(0.5, 0.38, 0.24);
    let mid = vec3<f32>(0.37, 0.24, 0.14);
    let dark = vec3<f32>(0.27, 0.14, 0.08);
    let tone_v = clamp(tone + (noise3(u * 0.05 + 50.0) - 0.5) * 0.3, 0.0, 1.0);
    var mud = mix(mix(pale, mid, saturate(tone_v * 2.0)), dark, saturate(tone_v * 2.0 - 1.0));
    mud *= 0.9 + 0.2 * fbm3(u * 0.3 + 60.0);
    let fine = 1.0 - smoothstep(0.03, 0.1, fw);
    mud *= mix(1.0, 0.9 + 0.2 * noise3(u * 7.0 + 2.0), fine);

    // Limewash remnants: a pale skin worn into patches and washed down in streaks.
    let wp = in.world;
    let streaks = noise3(vec3<f32>(u.x * 0.7 + u.z * 0.7, u.y * 0.06, 3.0));
    // Limewash: patchy at several scales, thin in places, flaked off in small crisp holes.
    let wash_n = fbm3(u * 0.12 + 70.0) + streaks * 0.25 + (noise3(u * 0.9 + 4.0) - 0.5) * 0.2;
    let flake = smoothstep(0.14, 0.17, noise3(u * 6.0 + 8.0) + (noise3(u * 17.0) - 0.5) * 0.12 * fine);
    let thick = 0.35 + 0.35 * noise3(u * 0.5 + 9.0);
    let wash = smoothstep(0.56, 0.66, wash_n) * flake * s.coat;
    mud *= 1.0 + s.trowel * 0.12;
    var albedo = mix(mud, vec3<f32>(0.68, 0.66, 0.6) * (0.9 + 0.1 * streaks), wash * thick);

    // Under the coat: sun-dried mud bricks, darker and redder than the plaster, gritty, each
    // its own shade, laid in paler sandy mortar.
    let grit = mix(1.0, 0.8 + 0.4 * noise3(u * 14.0 + 3.0), fine);
    var brick = vec3<f32>(0.38, 0.2, 0.11) * (0.75 + 0.5 * s.brick_seed) * grit;
    brick = mix(brick, vec3<f32>(0.42, 0.34, 0.24) * grit, s.joint);
    albedo = mix(brick, albedo, s.coat);
    albedo = mix(albedo, mud * 1.1, s.edge * 0.4);
    albedo = mix(albedo, vec3<f32>(0.5, 0.38, 0.16), s.straw * 0.85);
    albedo *= 1.0 - 0.55 * s.crack;
    // Rising damp darkens the foot of the wall; grime runs down from the top.
    albedo *= 1.0 - 0.3 * smoothstep(-0.3, -1.0, wp.y + (noise3(u * 0.2) - 0.5) * 0.4);
    albedo *= 1.0 - 0.15 * smoothstep(0.5, 0.8, streaks) * smoothstep(-0.2, 0.8, wp.y);

    let ao = (1.0 - 0.45 * s.crack) * (1.0 - 0.12 * (1.0 - s.coat)) * (1.0 - 0.4 * s.undercut) * (1.0 - 0.35 * s.joint * (1.0 - s.coat));
    var rough = mix(0.9, 0.97, wash);
    rough = mix(rough, 0.6, s.straw);
    let kappa = length(fwidth(n));
    rough = sqrt(rough * rough + min(2.0 * kappa * kappa, 0.18));
    var col = shade(albedo, n, rough, ao, in.world);
    // Powdery surface: wrap the sun a little past the terminator.
    let ndl = dot(n, scene.dir_direction.xyz);
    col += albedo * scene.dir_color.rgb * (saturate((ndl + 0.3) / 1.3) - max(ndl, 0.0)) * 0.35 * scene_dir_lit(in.world, n_geo);
    return vec4<f32>(scene_fog(in.world, col), 1.0);
}
