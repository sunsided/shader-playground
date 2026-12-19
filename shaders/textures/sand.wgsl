// Sand: aeolian ripples on dune swells. Crests run across the wind, wave and fork into
// Y-junctions (pairs of phase dislocations), with the physical asymmetric profile: a long
// gentle windward slope steepening into a sharp crest and a short steep lee. Ripple
// height varies in patches; the ripples fade where they would be finer than a few pixels.
// Heights are planar in world space with a sharp triplanar blend (one plane per cube face)
// and turn into the normal by surface gradient. Grains tilt the normal finely and speckle
// the colour, fading out under the pixel; grain clumps carry the texture further out.
// Crests are paler and warmer, troughs darker and cooler. Shading follows Journey: a
// wrapped sun term, a rim at grazing angles, a broad glossy sheen on sun-facing slopes, a
// grazing sheen along the crests, and sparse glints: single grains that flash as tiny
// mirrors, never smaller than a pixel, their cells growing in octaves with distance so
// they stay as dense in world space.
// params: x = ripples (across the pane), y = wind direction (angle), z = grain, w = sparkle.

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

// Ripple wavelengths per defect cell, along the wind and along the crests.
const CELL: vec2<f32> = vec2<f32>(5.0, 7.0);

// Sand height in world units at `c` (2D, world units) for wavelength `lam`, wind along
// `wd`: wavy crests that fork and end at dislocations, an asymmetric profile (long gentle
// windward slope, short steep lee), and slow dune swells. `fade` removes the ripples where
// they get finer than a few pixels. Returns the height and the ripple profile (0 trough, 1 crest).
fn sand_height(c: vec2<f32>, lam: f32, wd: vec2<f32>, fade: f32) -> vec2<f32> {
    let u = c / lam;
    let along = dot(u, wd);
    let across = dot(u, vec2<f32>(-wd.y, wd.x));
    var s = along;
    var core = 1.0;
    s += (noise3(vec3<f32>(u * 0.07, 1.0)) - 0.5) * 4.0;
    s += (noise3(vec3<f32>(u * 0.22, 2.0)) - 0.5) * 1.1;
    s += (noise3(vec3<f32>(along * 0.5, across * 0.12, 3.0)) - 0.5) * 0.5;

    // Dislocation pairs: a crest that starts at one point and ends at the other, so crests
    // fork into Y-junctions. The phase winds by one around each end; between them the jump
    // is a whole ripple, which `fract` hides; elsewhere the pair cancels.
    let w = vec2<f32>(along, across);
    let cell = floor(w / CELL);
    for (var j = -1; j <= 1; j++) {
        for (var i = -1; i <= 1; i++) {
            let id = cell + vec2<f32>(f32(i), f32(j));
            let r = hash3(vec3<f32>(id, 17.0));
            if r.z < 0.75 {
                let centre = (id + 0.3 + 0.4 * r.xy) * CELL;
                let len = 2.0 + 3.0 * fract(r.z * 7.7);
                let dir = select(-1.0, 1.0, fract(r.x * 5.3) > 0.5);
                let d = w - centre;
                let a1 = atan2(d.x, -(d.y - len * 0.5));
                let a2 = atan2(d.x, -(d.y + len * 0.5));
                let win = 1.0 - smoothstep(len * 0.5 + 0.6, len * 0.5 + 2.4, length(d * vec2<f32>(1.3, 1.0)));
                s += dir * (a1 - a2) / 6.2831853 * win;
                // Flatten the ripple right at each end, where every phase meets in a point.
                let e1 = length(d - vec2<f32>(0.0, len * 0.5));
                let e2 = length(d + vec2<f32>(0.0, len * 0.5));
                core = min(core, smoothstep(0.0, 0.9, min(e1, e2)));
            }
        }
    }

    let x = fract(s);
    // Windward slope steepens into a sharp crest; the lee drops off it and flattens out.
    let stoss = 0.78;
    let lee = (1.0 - x) / (1.0 - stoss);
    let h = select(lee * lee, pow(x / stoss, 1.6), x < stoss);
    let amp = 0.45 + 0.9 * noise3(vec3<f32>(c * 0.9, 5.0));
    let ripple = mix(0.5, h, core) * amp * lam / 8.0 * fade;
    // Dunes: broad swells with sharper ridges.
    let dune = (1.0 - abs(noise3(vec3<f32>(c * 0.45, 7.0)) * 2.0 - 1.0)) * 0.13 + noise3(vec3<f32>(c * 1.3, 8.0)) * 0.04;
    return vec2<f32>(ripple + dune, mix(0.5, h, fade));
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let lam = 2.0 / in.params.x;
    let wd = vec2<f32>(cos(in.params.y), sin(in.params.y));
    let grain = in.params.z;
    let sparkle = in.params.w;
    let n_geo = facing(in.normal, in.world);
    let p = in.world;
    let fw = max(length(dpdx(p)), length(dpdy(p)));
    let fade = 1.0 - smoothstep(0.12, 0.3, fw / lam);
    let e = max(fw * 0.6, lam * 0.01);

    // Sharp triplanar: each plane gives a height and slope; the cube's faces use one plane.
    var wts = pow(abs(n_geo), vec3<f32>(8.0));
    wts /= wts.x + wts.y + wts.z;
    var g = vec3<f32>(0.0);
    var h = 0.0;
    var crest = 0.0;
    // Planes: x looks along zy, y along xz, z along xy.
    if wts.z > 0.01 {
        let c = p.xy;
        let hc = sand_height(c, lam, wd, fade);
        let h0 = hc.x;
        let gx = (sand_height(c + vec2<f32>(e, 0.0), lam, wd, fade).x - h0) / e;
        let gy = (sand_height(c + vec2<f32>(0.0, e), lam, wd, fade).x - h0) / e;
        g += vec3<f32>(gx, gy, 0.0) * wts.z;
        h += h0 * wts.z;
        crest += hc.y * wts.z;
    }
    if wts.y > 0.01 {
        let c = p.xz;
        let hc = sand_height(c, lam, wd, fade);
        let h0 = hc.x;
        let gx = (sand_height(c + vec2<f32>(e, 0.0), lam, wd, fade).x - h0) / e;
        let gz = (sand_height(c + vec2<f32>(0.0, e), lam, wd, fade).x - h0) / e;
        g += vec3<f32>(gx, 0.0, gz) * wts.y;
        h += h0 * wts.y;
        crest += hc.y * wts.y;
    }
    if wts.x > 0.01 {
        let c = p.zy;
        let hc = sand_height(c, lam, wd, fade);
        let h0 = hc.x;
        let gz = (sand_height(c + vec2<f32>(e, 0.0), lam, wd, fade).x - h0) / e;
        let gy = (sand_height(c + vec2<f32>(0.0, e), lam, wd, fade).x - h0) / e;
        g += vec3<f32>(0.0, gy, gz) * wts.x;
        h += h0 * wts.x;
        crest += hc.y * wts.x;
    }
    // Surface-gradient bump: tilt the normal against the height's slope in the surface.
    var n = normalize(n_geo - (g - dot(g, n_geo) * n_geo));
    let n_smooth = n;

    // Grains: a fine random tilt, gone once a grain is smaller than a pixel.
    let grain_size = 0.004;
    let grain_fade = 1.0 - smoothstep(0.5, 1.2, fw / grain_size);
    let gp = p / grain_size;
    let gn = vec3<f32>(noise3(gp), noise3(gp + 17.3), noise3(gp + 41.9)) - 0.5;
    n = normalize(n + (gn - dot(gn, n) * n) * 0.55 * grain * grain_fade);
    // Grain clumps a few grains across: they keep the surface granular after single grains
    // drop below the pixel.
    let clump_size = 0.016;
    let clump_fade = 1.0 - smoothstep(0.4, 1.0, fw / clump_size);
    let clump = noise3(p / clump_size + 9.1);

    // Colour: warm desert sand, wind-sorted paler on the crests and darker in the troughs,
    // drifting tint over metres, sprinkled with dark and pale grains.
    let tint = noise3(p * 1.1 + 3.0);
    var albedo = mix(vec3<f32>(0.52, 0.35, 0.18), vec3<f32>(0.6, 0.44, 0.25), tint);
    albedo *= 0.94 + 0.12 * noise3(p * 6.0);
    let spk = noise3(gp * 0.7 + 5.0);
    let dark = smoothstep(0.8, 0.86, spk) * grain_fade;
    let pale = smoothstep(0.2, 0.14, spk) * grain_fade;
    albedo = mix(albedo, vec3<f32>(0.09, 0.08, 0.07), dark * 0.6 * grain);
    albedo = mix(albedo, vec3<f32>(0.66, 0.6, 0.5), pale * 0.5 * grain);
    albedo *= mix(1.0, 0.72 + 0.56 * clump, clump_fade * grain);
    // Wind-sorted: pale, warm crests; troughs darker and a little cooler.
    albedo *= mix(vec3<f32>(0.84, 0.86, 0.92), vec3<f32>(1.08, 1.05, 1.0), crest);

    let view = normalize(scene.eye_time.xyz - in.world);
    let l = scene.dir_direction.xyz;
    let nv = max(dot(n_smooth, view), 0.0);
    let ndl = dot(n, l);
    let shadow = scene_dir_lit(in.world, n_geo);
    // Journey-style diffuse: a slightly wrapped, contrasty sun term on top of the scene light.
    var col = albedo * scene_light(in.world, n);
    col += albedo * scene.dir_color.rgb * shadow * (saturate((ndl + 0.25) / 1.25) - max(ndl, 0.0)) * 0.4;
    // Rim: sand scatters light back at grazing angles.
    col += albedo * (scene.ambient.rgb * 2.0 + scene.dir_color.rgb * 0.15) * pow(1.0 - nv, 4.0) * 0.25;
    // "Ocean" sheen: a broad glossy lobe on slopes facing the sun.
    let hv = normalize(view + l);
    let sheen = pow(max(dot(n_smooth, hv), 0.0), 40.0) * (0.04 + 0.5 * pow(1.0 - max(dot(hv, view), 0.0), 5.0));
    col += scene.dir_color.rgb * shadow * sheen * 0.6;
    // Crest sheen: the sharp, wind-polished crests catch the light toward grazing angles.
    let crest_line = pow(saturate(crest), 6.0) * (0.15 + pow(1.0 - nv, 3.0));
    col += (scene.dir_color.rgb * shadow * saturate(ndl + 0.3) + scene.ambient.rgb) * albedo * crest_line * 0.35;

    // Glints: a few grains are tiny mirrors. One per cell at most, each a dot no smaller
    // than a pixel; when cells shrink below a few pixels they fade into the sheen above.
    // The cell grows in octaves with the pixel footprint, so glints stay as dense in world
    // space at any distance; a cell twice the size flashes as often per area.
    let lvl = max(ceil(log2(fw / (0.006 * 0.3))), 0.0);
    let cs = 0.006 * exp2(lvl);
    let cell = floor(p / cs);
    let r = hash3(cell + 0.5 + lvl * 101.0);
    let centre = (cell + 0.2 + 0.6 * r) * cs;
    let rad = max(cs * 0.12, fw * 0.7);
    var off = p - centre;
    off -= n_geo * dot(off, n_geo);
    let dot_mask = 1.0 - smoothstep(rad * 0.5, rad, length(off));
    let gr = hash3(cell + 7.5);
    let gnorm = normalize(n_smooth + (gr - 0.5) * 1.4);
    let facet = smoothstep(0.95, 0.99, dot(gnorm, hv));
    let chosen = step(fract(r.x * 11.3), min(0.25 * exp2(2.0 * lvl), 1.0));
    let glint_fade = 1.0 - smoothstep(0.25, 0.6, fw / 0.006) * 0.5;
    let glint = dot_mask * facet * chosen * glint_fade * min(cs * 0.12 / rad, 1.0);
    col += vec3<f32>(8.0, 7.5, 6.5) * scene.dir_color.rgb * shadow * glint * sparkle * step(0.0, ndl);
    col += scene.dir_color.rgb * shadow * sparkle * 0.08 * (1.0 - glint_fade) * pow(max(dot(n_smooth, hv), 0.0), 8.0) * 0.3;

    return vec4<f32>(scene_fog(in.world, col), 1.0);
}
