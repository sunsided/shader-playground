// Mine beam: a rough-hewn timber post, grain running up (world y); best on the cube. The
// pattern is solid in object space: one log's ring field (pith slightly off centre) runs
// through the whole beam, so side faces show long ring lines and faces whose normal runs
// along the grain (cube top and bottom) show end grain: concentric rings, radial drying
// checks and saw marks. Side faces are hewn: overlapping adze scallops leave shallow
// dishes with ridges between them, deep seasoning checks split the faces along the grain,
// and the corners keep wane with scraps of bark. Grime: overall soot darkening, pale dust
// on top, mud splash and damp at the foot, dark wet seep streaks and ochre iron stains,
// and an iron staple bleeding rust. Height drives normals, cavity and grime.
// params: x = scale (feature density), y = grime, z = cracks, w = tone.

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
    let inv = inverseSqrt(max(max(dot(t, t), dot(b, b)), 1e-20));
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

/// Half-size of the gallery cube, for the wane at its vertical edges.
const HALF: f32 = 0.8;

/// One point on the beam: height (beam units), ring phase, check, cut id, bark cover.
struct Beam {
    h: f32,
    ring: f32,
    check: f32,
    cut: f32,
    bark: f32,
    /// How deep in its adze dish the point lies, 0 on a ridge to 1 at the bottom.
    dish: f32,
};

// The log's ring phase at object point `p` (rings counted from the pith).
fn ring_phase(p: vec3<f32>, scale: f32) -> f32 {
    let q = p * scale;
    let pith = vec2<f32>(0.14, -0.1) * scale;
    var r = length(q.xz - pith);
    r += (noise3(q * vec3<f32>(1.5, 0.12, 1.5)) - 0.5) * 0.12;
    r += (noise3(q * vec3<f32>(6.0, 0.4, 6.0)) - 0.5) * 0.02;
    return r * 22.0;
}

// A hewn side face at (s across, y up), object units.
fn side(a: vec2<f32>, p: vec3<f32>, scale: f32, cracks: f32, edge: f32, fade: f32, fp: f32) -> Beam {
    let q = a * scale;
    // Adze scallops: one shallow dish per cell, rows offset; the surface is the deepest cut.
    let cell = vec2<f32>(1.0, 0.62);
    let g = q / cell;
    let c0 = floor(g);
    var h = 0.0;
    var cut = 0.0;
    var dish_k = 0.0;
    for (var j = -1; j <= 1; j++) {
        for (var i = -1; i <= 1; i++) {
            let c = c0 + vec2<f32>(f32(i), f32(j));
            let rh = hash3(vec3<f32>(c, 21.0));
            let centre = (c + 0.5 + (rh.xy - 0.5) * 0.6) * cell;
            let ang = 0.3 + (rh.z - 0.5) * 0.6;
            let d = q - centre;
            let dr = vec2<f32>(cos(ang) * d.x + sin(ang) * d.y, -sin(ang) * d.x + cos(ang) * d.y) / (cell * vec2<f32>(0.9, 1.05));
            let depth = 0.03 + 0.03 * rh.x;
            // Deeper where the blade bit in, shallower where the chip broke away.
            let dish = -depth * max(1.0 - dot(dr, dr), 0.0) * (1.0 + 0.5 * dr.y);
            if dish < h {
                h = dish;
                cut = rh.y;
                dish_k = max(1.0 - dot(dr, dr), 0.0);
            }
        }
    }
    // Torn fibres inside the cuts.
    h += (noise3(vec3<f32>(q.x * 30.0, q.y * 1.2, 4.0)) - 0.5) * 0.006 * fade;
    // Uneven hewing at large scale.
    h += (fbm3(vec3<f32>(q * vec2<f32>(0.8, 0.25), 3.0)) - 0.5) * 0.05;
    // Raised latewood: the ring lines run up the face.
    let ring = ring_phase(p, scale);
    let late = smoothstep(0.55, 0.92, fract(ring)) * (1.0 - smoothstep(0.94, 1.0, fract(ring)));
    h += late * 0.003 * fade;
    // Seasoning checks: long splits along the grain.
    let check = checks(vec2<f32>(q.y, q.x), vec2<f32>(3.6, 0.6), 0.015 + 0.04 * cracks, fp, 0.25 + 0.6 * cracks, 5.0) * step(0.01, cracks);
    h -= check * 0.06;
    // Wane: the corner keeps the log's round, with bark scraps on it.
    let w = 0.12 + 0.08 * noise3(vec3<f32>(q.y * 0.6, 1.0, 5.0));
    let wane = 1.0 - smoothstep(0.0, w, edge);
    h -= wane * wane * 0.12;
    let bark = smoothstep(0.35, 0.6, wane + (noise3(vec3<f32>(q.y * 1.2, edge * 8.0, 2.0)) - 0.5) * 0.6);
    let furrow = 1.0 - abs(noise3(vec3<f32>(q.x * 3.0, q.y * 2.0, 9.0)) * 2.0 - 1.0);
    h += bark * (0.01 + 0.008 * furrow);
    return Beam(h, late, check, cut, bark, dish_k);
}

// The end grain at (x, z), object units: rings, radial checks from the pith, saw marks.
fn end_grain(a: vec2<f32>, p: vec3<f32>, scale: f32, cracks: f32, fade: f32) -> Beam {
    let ring = ring_phase(p, scale);
    let late = smoothstep(0.55, 0.92, fract(ring)) * (1.0 - smoothstep(0.94, 1.0, fract(ring)));
    let pith = vec2<f32>(0.14, -0.1);
    let d = a - pith;
    let ang = atan2(d.y, d.x) / 6.2831853;
    let r = length(d) * scale;
    // Radial checks: a few wedges that open toward the bark.
    let spokes = 5.0;
    let k = ang * spokes + noise3(vec3<f32>(r * 3.0, 1.0, 3.0)) * 0.4;
    let kh = hash3(vec3<f32>(floor(k + 0.5), 4.0, 2.0));
    let wedge = abs(fract(k + 0.5) - 0.5) / spokes * 6.2831853 * r;
    let width = (0.003 + 0.025 * cracks * kh.x) * smoothstep(0.1, 1.2, r);
    let check = (1.0 - smoothstep(width * 0.4, width + 0.002, wedge)) * step(0.35 - cracks * 0.3, kh.y) * step(0.01, cracks);
    // Saw kerf marks across the cut.
    let saw = sin((a.x * 0.8 + a.y * 0.6) * scale * 60.0 + noise3(vec3<f32>(a * scale * 3.0, 1.0)) * 3.0) * fade;
    let h = late * 0.002 * fade - check * 0.06 + saw * 0.0012 + (fbm3(vec3<f32>(a * scale, 6.0)) - 0.5) * 0.02;
    return Beam(h, late, check, 0.0, 0.0, 0.0);
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let scale = in.params.x;
    let grime = in.params.y;
    let cracks = in.params.z;
    let tone = in.params.w;
    let p = in.world;
    let ng = normalize(in.normal);
    let an = abs(ng);
    let fp = max(length(dpdx(p)), length(dpdy(p))) * scale;
    let fade = 1.0 - smoothstep(0.004, 0.015, fp);

    // Which way the face looks: along the grain (end) or across it, and its tangents.
    let is_end = an.y > max(an.x, an.z);
    let x_face = an.x > an.z;
    let s_axis = select(vec3<f32>(1.0, 0.0, 0.0), vec3<f32>(0.0, 0.0, 1.0), x_face);
    let t_axis = select(vec3<f32>(0.0, 1.0, 0.0), vec3<f32>(0.0, 0.0, 1.0), is_end);
    let s_axis2 = select(s_axis, vec3<f32>(1.0, 0.0, 0.0), is_end);
    let a = vec2<f32>(dot(p, s_axis2), dot(p, t_axis));
    // Wane only on the cube's flat faces, at its vertical edges.
    let edge = select(1.0, HALF - abs(a.x), in.data.w > 0.5);

    let e = clamp(fp * 0.75, 0.002, 0.03) / scale;
    let pe_s = s_axis2 * e;
    let pe_t = t_axis * e;
    var b: Beam;
    var hs = 0.0;
    var ht = 0.0;
    if is_end {
        b = end_grain(a, p, scale, cracks, fade);
        hs = end_grain(a + vec2<f32>(e, 0.0), p + pe_s, scale, cracks, fade).h;
        ht = end_grain(a + vec2<f32>(0.0, e), p + pe_t, scale, cracks, fade).h;
    } else {
        b = side(a, p, scale, cracks, edge, fade, fp);
        hs = side(a + vec2<f32>(e, 0.0), p + pe_s, scale, cracks, edge - sign(a.x) * e, fade, fp).h;
        ht = side(a + vec2<f32>(0.0, e), p + pe_t, scale, cracks, edge, fade, fp).h;
    }
    // Heights are in beam units; slopes per object unit.
    let gs = (hs - b.h) / (e * scale);
    let gt = (ht - b.h) / (e * scale);
    let n_geo = facing(in.normal, in.world);
    let n = normalize(n_geo - (s_axis2 * gs + t_axis * gt) * 1.4);

    // Wood: tone, per-cut tint, darker latewood; end grain soaks up dirt and reads darker.
    var wood = mix(vec3<f32>(0.4, 0.27, 0.15), vec3<f32>(0.19, 0.115, 0.06), tone);
    wood *= (0.94 + 0.12 * b.cut) * mix(1.15, 0.72, b.dish * b.dish);
    wood *= 1.0 - mix(0.12, 0.32, f32(is_end)) * b.ring * mix(0.5, 1.0, fade);
    let fibre = noise3(vec3<f32>(a.x * scale * 40.0, a.y * scale * select(1.5, 40.0, is_end), 2.0));
    wood *= 1.0 + 0.16 * (fibre - 0.5) * fade;
    wood *= select(1.0, 0.75, is_end);
    var albedo = mix(wood, vec3<f32>(0.07, 0.05, 0.035) + 0.05 * b.bark * noise3(vec3<f32>(a * scale * 9.0, 4.0)), b.bark);

    // Grime: soot over all, heaviest in hollows; damp and mud at the foot.
    let q = p * scale;
    let macro_grime = fbm3(q * vec3<f32>(0.5, 0.25, 0.5) + 2.0);
    let cavity = clamp(-b.h * 12.0, 0.0, 1.0);
    let soot = grime * (0.5 + 0.45 * macro_grime + 0.35 * cavity);
    albedo = mix(albedo, vec3<f32>(0.05, 0.042, 0.035), clamp(soot, 0.0, 0.85));
    let foot = smoothstep(-0.2, -0.75, p.y + (noise3(q * vec3<f32>(2.0, 1.0, 2.0)) - 0.5) * 0.3);
    let damp = clamp(foot * (0.4 + grime) + grime * 0.2, 0.0, 1.0);
    let mud = foot * grime * smoothstep(0.4, 0.6, noise3(q * vec3<f32>(5.0, 3.0, 5.0)));
    albedo = mix(albedo * mix(1.0, 0.6, damp), vec3<f32>(0.13, 0.1, 0.07), mud * 0.8);
    // Seeps: dark wet streaks and ochre iron stains running down the sides.
    let streak_n = noise3(vec3<f32>(a.x * scale * 5.0, a.y * scale * 0.35, 13.0));
    let seep = smoothstep(0.62, 0.75, streak_n) * grime * f32(!is_end);
    let ochre_n = noise3(vec3<f32>(a.x * scale * 4.0, a.y * scale * 0.3, 29.0));
    let ochre = smoothstep(0.66, 0.8, ochre_n) * grime * f32(!is_end);
    albedo = mix(albedo, vec3<f32>(0.32, 0.17, 0.05), ochre * 0.6);
    albedo *= 1.0 - 0.45 * seep;
    // Dust settles on whatever faces up.
    let dust = smoothstep(0.6, 0.95, ng.y) * (0.3 + 0.5 * grime) * smoothstep(0.3, 0.7, fbm3(q * 2.0)) * (1.0 - cavity);
    albedo = mix(albedo, vec3<f32>(0.22, 0.2, 0.17), dust * 0.7);
    // Checks: deep and dark.
    albedo = mix(albedo, vec3<f32>(0.025, 0.02, 0.015), smoothstep(0.2, 0.8, b.check));

    // An iron staple on each side face, bleeding rust below.
    let fh = hash3(vec3<f32>(sign(ng.x) * 3.0 + sign(ng.z), 1.0, 2.0));
    let sc = vec2<f32>((fh.x - 0.5) * 0.6, (fh.y - 0.3) * 0.6);
    let sd = a - sc;
    let bar = length(vec2<f32>(max(abs(sd.x) - 0.12, 0.0), sd.y));
    let staple = (1.0 - smoothstep(0.012, 0.016 + fp / scale, bar)) * f32(!is_end) * f32(in.data.w > 0.5);
    let rust_run = exp(-pow(sd.x / 0.1, 4.0)) * smoothstep(0.0, -0.05, sd.y) * (1.0 - smoothstep(-0.05, -0.45, sd.y)) * f32(!is_end) * f32(in.data.w > 0.5);
    let rust = rust_run * smoothstep(0.35, 0.65, noise3(vec3<f32>(a.x * 40.0, a.y * 4.0, 1.0)));
    albedo = mix(albedo, vec3<f32>(0.24, 0.085, 0.03), rust * 0.7);
    albedo = mix(albedo, vec3<f32>(0.12, 0.06, 0.03) * (0.7 + 0.6 * noise3(vec3<f32>(a * 80.0, 3.0))), staple);
    let n_final = normalize(n + (n_geo - n) * staple * 0.6 + t_axis * staple * clamp(-sd.y / 0.016, -1.0, 1.0) * 0.5);

    let ao = (1.0 - 0.75 * smoothstep(0.2, 0.8, b.check)) * mix(0.75, 1.0, 1.0 - cavity);
    let view = normalize(scene.eye_time.xyz - in.world);
    let l = scene.dir_direction.xyz;
    let sun = scene.dir_color.rgb * scene_dir_lit(in.world, n_geo);
    var col = albedo * scene_light(in.world, n_final) * ao;
    let rough = clamp(mix(0.82, 0.4, damp * 0.7) - seep * 0.45 + dust * 0.15 - staple * 0.3, 0.2, 1.0);
    col += sun * ggx(n_final, view, l, rough) * ao;
    let env = scene.ambient.rgb * (0.6 + 0.6 * smoothstep(-0.3, 0.6, reflect(-view, n_final).y));
    col += env * env_fresnel(dot(n_final, view), rough) * ao;
    return vec4<f32>(scene_fog(in.world, col), 1.0);
}
