// Polished marble: a solid 3D texture, so it carves cleanly through any shape. The body is
// a warm white with low-contrast grey-beige clouds. Main veins follow a turbulence-warped
// sine field whose width swells and pinches along its length; thinner secondary veins and a
// hairline crackle branch between them, fading in and out. Every vein has a sharp core and
// a soft halo sampled a little deeper along the view ray, so it seems to lie under the
// polished surface (fake subsurface depth). Gold optionally fills the main veins. The polish
// is a clear coat: a sharp GGX sun highlight and a studio environment reflection, broken up
// by faint polishing scratches that roughen the coat in patches. Veins are filtered by
// their screen footprint so they hold up from afar.
// params: x = vein scale, y = turbulence, z = gold, w = polish.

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

/// Octave rotation: breaks up the value-noise lattice.
const ROT: mat3x3<f32> = mat3x3<f32>(
    vec3<f32>(0.00, 0.80, 0.60),
    vec3<f32>(-0.80, 0.36, -0.48),
    vec3<f32>(-0.60, -0.48, 0.64),
);

// A sine vein field: 1 on the vein core, falling to 0 across `width` (in field units),
// filtered so it never gets thinner than a pixel.
fn vein_line(band: f32, width: f32, fw: f32) -> f32 {
    let d = abs(band);
    let w = max(width, fw);
    // Coverage of a thin line shrinks as the pixel grows: energy stays constant.
    return (1.0 - smoothstep(0.0, w + fw, d)) * min(width / w, 1.0);
}

// The vein fields at `p` (marble units) for a warp vector `warp`: x = main veins,
// y = secondary veins, z = hairline crackle, w = soft halo of the main veins.
fn veins(p: vec3<f32>, warp: vec3<f32>, turb: f32, fw: f32) -> vec4<f32> {
    // Main veins: a sine across a fixed bedding direction, kinked by turbulence (summed
    // |noise| creases) and bent by the smooth warp; the phase moves only a few radians, so
    // veins run long and roughly parallel instead of closing into contour loops.
    var t = 0.0;
    var tp = p * 1.5;
    var ta = 0.5;
    for (var i = 0; i < 4; i++) {
        t += ta * abs(noise3(tp) - 0.5) * 2.0;
        tp = ROT * tp * 2.1 + 3.7;
        ta *= 0.5;
    }
    let ph = dot(p, vec3<f32>(0.75, 0.55, -0.35)) * 2.2 + turb * (1.4 * warp.x + 1.1 * t);
    let band = sin(ph);
    let swell = noise3(p * 1.1 + 7.0);
    let main_w = 0.008 + 0.3 * swell * swell * swell;
    let fw_b = fw * 2.2 * (1.0 + 2.0 * turb);
    let main = vein_line(band, main_w, fw_b) * smoothstep(0.05, 0.3, swell + 0.1);
    let halo = exp(-abs(band) / (main_w * 5.0 + 0.1)) * (0.5 + 0.5 * swell);
    // Secondary veins: another direction, thin, appearing in stretches.
    let ph2 = dot(p, vec3<f32>(-0.3, 0.8, 0.5)) * 6.0 + turb * (2.0 * warp.y + 2.5 * t);
    let sec_gate = smoothstep(0.35, 0.6, noise3(p * 0.9 + 21.0));
    let b2 = sin(ph2);
    let sec = (vein_line(b2, 0.02 + 0.06 * noise3(p * 3.0), fw * 6.0 * (1.0 + 2.0 * turb)) * 0.6
        + 0.4 * exp(-abs(b2) / 0.25)) * sec_gate;
    // Hairline crackle: where a warped noise crosses its mean, short and broken.
    let cr = noise3(ROT * p * 4.0 + warp * 2.0 * turb) - 0.5;
    let crackle = vein_line(cr, 0.012, fw * 4.0 * 0.5) * smoothstep(0.5, 0.7, noise3(p * 1.7 + 40.0));
    return vec4<f32>(main, sec, crackle, halo);
}

// A studio environment: dark floor, soft grey walls, a big softbox overhead and a window
// strip, for the polished reflection.
fn studio(r: vec3<f32>) -> vec3<f32> {
    var col = mix(vec3<f32>(0.04, 0.038, 0.035), vec3<f32>(0.32, 0.33, 0.35), smoothstep(-0.3, 0.4, r.y));
    let box = smoothstep(0.75, 0.85, dot(r, normalize(vec3<f32>(0.3, 0.9, 0.2))));
    col += vec3<f32>(1.6, 1.55, 1.5) * box;
    let window = smoothstep(0.08, 0.0, abs(r.y - 0.15)) * smoothstep(0.2, 0.6, r.x);
    return col + vec3<f32>(0.9, 0.95, 1.0) * window;
}

// GGX highlight of the sun with Schlick Fresnel for `f0`, times N.L.
fn sun_spec(n: vec3<f32>, v: vec3<f32>, a: f32, f0: vec3<f32>) -> vec3<f32> {
    let l = scene.dir_direction.xyz;
    let h = normalize(v + l);
    let nl = max(dot(n, l), 0.0);
    let nh = max(dot(n, h), 0.0);
    let lh = max(dot(l, h), 0.0);
    let a2 = a * a;
    let dd = nh * nh * (a2 - 1.0) + 1.0;
    let d = a2 / (3.14159 * dd * dd);
    let f = f0 + (1.0 - f0) * pow(1.0 - lh, 5.0);
    return d * f * nl / (4.0 * max(lh * lh, 0.1) * (1.0 + a));
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let turb = in.params.y;
    let gold = in.params.z;
    let polish = in.params.w;
    let p = in.world * in.params.x;
    let fw = max(length(fwidth(p)), 1e-4);

    let view = normalize(scene.eye_time.xyz - in.world);
    let n0 = normalize(in.normal);
    let n = select(-n0, n0, dot(n0, view) > 0.0);

    let warp = vec3<f32>(fbm3(p), fbm3(p + 5.2), fbm3(p + 9.7)) - 0.5;
    let v = veins(p, warp, turb, fw);
    // The same veins seen a little deeper under the surface: blurred, offset along the view.
    let pd = p - view * 0.06 * in.params.x;
    let vd = veins(pd, warp, turb, fw * 3.0 + 0.04);

    // Body: warm white with cloudy grey-beige drifts at two scales.
    let cloud = fbm3(p * 1.4 + warp * 1.5);
    let mist = fbm3(ROT * p * 5.0 + 3.0);
    var body = mix(vec3<f32>(0.8, 0.79, 0.76), vec3<f32>(0.56, 0.56, 0.57), smoothstep(0.3, 0.7, cloud));
    // Soft drifts follow the vein direction, as the sediment lay.
    let drift = sin(dot(p, vec3<f32>(0.75, 0.55, -0.35)) * 1.1 + warp.z * 3.0);
    body *= 0.92 + 0.08 * drift;
    body *= 0.93 + 0.14 * mist;
    // Veins tint the stone around them, as if seen through it.
    let vein_grey = vec3<f32>(0.2, 0.21, 0.24);
    let deep = clamp(v.w * 0.45 + vd.x * 0.35 + vd.y * 0.3, 0.0, 1.0);
    var albedo = mix(body, mix(body, vein_grey, 0.7), deep);
    albedo = mix(albedo, vein_grey * 1.4, v.y * 0.5);
    albedo = mix(albedo, vein_grey * 1.6, v.z * 0.35);
    albedo = mix(albedo, vein_grey, v.x * 0.9);
    // Gold fills the main veins.
    let gold_m = v.x * gold;
    albedo = mix(albedo, vec3<f32>(0.0), gold_m);

    // Polish: a clear coat whose roughness rises along faint polishing scratches.
    let scratch = vein_line(noise3(vec3<f32>(p.x * 60.0, p.y * 3.0, p.z * 60.0)) - 0.5, 0.01, fw * 60.0 * 0.5);
    let haze = smoothstep(0.4, 0.8, noise3(p * 2.0 + 60.0));
    let rough = mix(0.5, 0.04, clamp(polish, 0.0, 1.0)) + 0.06 * haze + 0.12 * scratch * haze;
    let kappa = length(fwidth(n));
    let a = sqrt(rough * rough + min(2.0 * kappa * kappa, 0.18));

    var col = albedo * scene_light(in.world, n);
    let nv = max(dot(n, view), 0.0);
    let fres = 0.04 + 0.96 * pow(1.0 - nv, 5.0);
    let gloss = (1.0 - a) * (1.0 - a);
    let coat = clamp(polish, 0.0, 2.0);
    col += studio(reflect(-view, n)) * fres * gloss * coat;
    col += scene.dir_color.rgb * sun_spec(n, view, a, vec3<f32>(0.04)) * coat;
    // Gold is a metal: tinted reflection instead of diffuse.
    let gold_f0 = vec3<f32>(1.0, 0.78, 0.34);
    let gold_a = 0.18;
    col += gold_m * (studio(reflect(-view, n)) * gold_f0 * 0.6
        + scene.dir_color.rgb * sun_spec(n, view, gold_a, gold_f0)
        + gold_f0 * scene_light(in.world, n) * 0.25);
    return vec4<f32>(scene_fog(in.world, col), 1.0);
}
