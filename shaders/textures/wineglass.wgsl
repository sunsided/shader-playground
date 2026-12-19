// Wine glass caustics on a linen tablecloth: a glass of red wine stands in low sunlight.
// Its foot throws a faint shadow ringed by refracted light; the solid stem, a small
// cylinder lens, casts a soft band whose edges darken and whose middle carries a bright
// line, its penumbra widening with distance. The bowl transmits, so its shadow is faint
// with darker walls and a thin bright line inside its far edge; the wine absorbs to a
// dim red and focuses the rest into a cardioid caustic: a fold whose intensity rises as
// one over the square root of the distance inside its sharp edge, meeting at a white-hot
// cusp that points back at the glass. The swaying wine warps the ray grid; the caustic
// is scaled by the warped grid's area change (its Jacobian, from screen derivatives), so
// it shimmers in bright filaments. The receiver is a fine linen plain weave that fades to
// its mean colour when threads go sub-pixel. Built for the pane (uv); the glass is off
// the mesh.
// params: x = sway speed, y = wine colour amount, z = caustic brightness, w = sun angle.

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

const LINEN: f32 = 170.0;

// Linen: a plain weave of slubby threads, nearly white; fades to its mean when sub-pixel.
fn linen(uv: vec2<f32>, footprint: f32) -> vec3<f32> {
    let th = uv * LINEN;
    let cell = floor(th);
    let f = fract(th);
    let warp_top = ((i32(cell.x) + i32(cell.y)) & 1) == 0;
    let across = select(f.y, f.x, warp_top) * 2.0 - 1.0;
    let idx = select(cell.y, cell.x, warp_top);
    let along = select(th.x, th.y, warp_top);
    let slub = noise3(vec3<f32>(idx * 5.3, along * 0.05, select(2.0, 6.0, warp_top)));
    let shade = 0.9 + 0.1 * hash3(vec3<f32>(idx, select(1.0, 3.0, warp_top), 8.0)).x;
    let profile = sqrt(max(1.0 - across * across * (1.1 - 0.4 * slub), 0.0));
    let woven = (0.62 + 0.38 * profile) * shade * (0.92 + 0.12 * slub);
    let k = smoothstep(0.2, 0.5, footprint);
    // Thick slub threads and faint streaks along warp and weft survive at every distance.
    let streak = noise3(vec3<f32>(uv.x * LINEN * 0.5, uv.y * 3.0, 9.0)) + noise3(vec3<f32>(uv.x * 3.0, uv.y * LINEN * 0.5, 13.0));
    let cloud = 0.93 + 0.07 * streak;
    return vec3<f32>(0.84, 0.82, 0.76) * mix(woven, 0.88, k) * cloud;
}

/// Fold caustic of a cardioid with its cusp at `w = 0` pointing along -x, size `a`.
/// Inside the fold the intensity falls as 1/sqrt(depth); `px` softens the edge.
fn cardioid_caustic(w: vec2<f32>, a: f32, px: f32) -> f32 {
    let r = length(w);
    let c = select(w.x / r, -1.0, r < 1e-5);
    let edge = a * (1.0 + c);
    let depth = (edge - r) / a;
    let inside = smoothstep(-px / a, px / a, depth);
    let fold = inside / sqrt(max(depth, 0.0) + 0.015 + px / a);
    let cusp = exp(-r * r / (a * a * 0.02));
    return fold * 0.12 + cusp * 2.5 * inside;
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let t = scene.eye_time.w * in.params.x;
    let p = (in.uv - vec2<f32>(0.3, 0.5)) * 2.0;
    let px = max(length(dpdx(p)), length(dpdy(p)));
    let footprint = max(length(dpdx(in.uv * LINEN)), length(dpdy(in.uv * LINEN)));

    // Light direction across the table; the shadow and caustic fall along it.
    let a = in.params.w;
    let dir = vec2<f32>(cos(a), sin(a));
    let side = vec2<f32>(-dir.y, dir.x);
    let along = dot(p, dir);
    let across = dot(p, side);

    // Foot: faint shadow (glass), dark thin edge, refracted bright ring just outside.
    let foot = length(p);
    let foot_shadow = (1.0 - smoothstep(0.15, 0.16, foot)) * 0.15 + exp(-pow((foot - 0.15) * 90.0, 2.0)) * 0.35;
    let foot_ring = exp(-pow((foot - 0.175) * 55.0, 2.0)) * 0.7;

    // Stem: a cylinder lens; soft band, dark edges, bright line inside, penumbra widening.
    let stem_w = 0.022 + along * 0.03;
    let sx = across / stem_w;
    let stem_on = smoothstep(0.0, 0.04, along) * (1.0 - smoothstep(0.4, 0.5, along));
    let stem_band = 1.0 - smoothstep(0.7, 1.3, abs(sx));
    let stem_shadow = stem_band * (0.55 - 0.5 * exp(-sx * sx * 9.0)) * stem_on;
    let stem_line = exp(-sx * sx * 30.0) * stem_on * 0.6;

    // Bowl: faint transmitted shadow with darker walls; a bright line inside the far edge.
    let b = vec2<f32>((along - 0.9) / 0.48, across / 0.27);
    let br = length(b);
    let bowl_in = 1.0 - smoothstep(1.0 - px * 3.0, 1.0 + px * 3.0, br);
    let bowl_shadow = bowl_in * (0.18 + 0.45 * smoothstep(0.75, 1.0, br));
    let rim_line = exp(-pow((br - 0.9) * 30.0, 2.0)) * smoothstep(0.2, 0.8, b.x);

    // Wine: absorbs to a dim red over the lower bowl's shadow, focuses the rest.
    let wv = vec2<f32>((along - 0.78) / 0.36, across / 0.22);
    let wine_in = 1.0 - smoothstep(0.95, 1.05, length(wv));
    // The swaying surface warps the ray grid; intensity follows the grid's area change.
    let sway = vec2<f32>(sin(t * 1.3), cos(t * 0.9)) * 0.025;
    let gp = vec2<f32>(along, across) * 9.0;
    let warp = vec2<f32>(
        noise3(vec3<f32>(gp, t * 0.7)) + 0.5 * noise3(vec3<f32>(gp * 2.3, t * 1.1 + 4.0)),
        noise3(vec3<f32>(gp, t * 0.7 + 17.0)) + 0.5 * noise3(vec3<f32>(gp * 2.3, t * 1.1 + 31.0)),
    ) * 0.035;
    let m = vec2<f32>(along, across) + warp + sway;
    let jx = dpdx(m);
    let jy = dpdy(m);
    let ox = vec2<f32>(dpdx(along), dpdx(across));
    let oy = vec2<f32>(dpdy(along), dpdy(across));
    let area_src = abs(ox.x * oy.y - ox.y * oy.x);
    let area_dst = abs(jx.x * jy.y - jx.y * jy.x);
    let jac = clamp(area_src / max(area_dst, 1e-12), 0.4, 2.5);
    let cw = vec2<f32>(m.x - 0.62, m.y * 1.2);
    let caustic = cardioid_caustic(cw, 0.14, px) * jac;

    // Beer-Lambert through the wine: green and blue die first, so deep wine is a saturated red.
    let wine_col = exp(-vec3<f32>(0.15, 3.6, 3.0) * in.params.y);
    let wine_shadow = wine_in * mix(0.6, 0.93, in.params.y);
    let sun = vec3<f32>(1.0, 0.93, 0.82);
    let sky = vec3<f32>(0.09, 0.09, 0.11);
    let base = linen(in.uv, footprint);
    let occl = (1.0 - foot_shadow) * (1.0 - stem_shadow) * (1.0 - max(bowl_shadow, wine_shadow));
    // The dim light that gets through the wine is red.
    let through_wine = wine_in * wine_col * 0.22 * (1.0 - stem_shadow);
    var col = base * (sun * (occl + through_wine) + sky);
    col += base * sun * wine_col * caustic * wine_in * in.params.z * 2.0;
    col += base * sun * (foot_ring + stem_line + rim_line * 0.5) * in.params.z * 0.6;
    return vec4<f32>(col, 1.0);
}
