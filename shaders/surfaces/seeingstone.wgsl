// Seeing stone: a dark crystal orb with a storm inside. The view ray is marched through a
// unit sphere around the mesh's origin, through smoke that spirals around a burning core
// and flares when the vortex tightens. Polished glass reflections sit on top. Needs the
// mesh at the origin (identity model), like the galaxy.
// params: x = swirl speed, y = smoke density, z = fire, w = hue shift (0 = ember).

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

fn rotate_y(p: vec3<f32>, a: f32) -> vec3<f32> {
    let c = cos(a);
    let s = sin(a);
    return vec3<f32>(c * p.x + s * p.z, p.y, -s * p.x + c * p.z);
}

// Smoke density and fire glow at `p` inside the orb.
fn storm(p: vec3<f32>, t: f32) -> vec2<f32> {
    let r = length(p);
    // The storm turns as a whole; the inner layers lead and fall back by a bounded angle.
    // A twist that grew with time would wind every feature into thin threads.
    let q = rotate_y(p, t * 0.4 + sin(t * 0.25) * 1.2 * (1.0 - r));
    // The smoke itself boils: the warp field drifts through time.
    let drift = vec3<f32>(0.0, t * 0.15, t * 0.1);
    let warp = vec3<f32>(fbm3(q * 2.0 + drift), fbm3(q * 2.0 + 4.0 - drift), fbm3(q * 2.0 - 3.0 + drift.zxy));
    let smoke = smoothstep(0.35, 0.8, fbm3(q * 3.0 + warp * 1.6)) * smoothstep(1.0, 0.75, r);
    let core = exp(-r * r * 10.0) * 1.5;
    let tendrils = pow(fbm3(q * 5.0 - warp + drift * 0.5), 3.0) * exp(-r * 4.5) * 5.0;
    return vec2<f32>(smoke, core + tendrils);
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let t = scene.eye_time.w * in.params.x;
    let eye = scene.eye_time.xyz;
    let rd = normalize(in.world - eye);

    let b = dot(eye, rd);
    let c = dot(eye, eye) - 1.0;
    let h = sqrt(max(b * b - c, 0.0));
    let t_enter = max(-b - h, 0.0);
    let t_exit = -b + h;

    // Ember by default; the hue slider swaps in other colours (0.6 is a cold blue).
    let ember = vec3<f32>(1.0, 0.42, 0.12);
    let other = 0.5 + 0.5 * cos(6.28318 * (in.params.w + vec3<f32>(0.0, 0.33, 0.67)));
    let fire_col = mix(ember, other, smoothstep(0.0, 0.05, in.params.w));
    let steps = 48;
    let dt = (t_exit - t_enter) / f32(steps);
    var light = vec3<f32>(0.0);
    var trans = 1.0;
    for (var i = 0; i < steps; i++) {
        let p = eye + rd * (t_enter + (f32(i) + 0.5) * dt);
        let s = storm(p, t);
        let glow = fire_col * fire_col * s.y * in.params.z * 3.0;
        // Smoke is lit by the fire behind it: brighter near the core.
        let smoke_col = mix(vec3<f32>(0.01, 0.01, 0.015), fire_col * 0.3, exp(-length(p) * 4.0));
        let a = 1.0 - exp(-s.x * in.params.y * dt * 8.0);
        light += trans * (glow * dt + smoke_col * a);
        trans *= 1.0 - a;
        if trans < 0.02 {
            break;
        }
    }

    // Glass: dark tint, Fresnel reflection of a soft room light, sharp highlight.
    let n0 = normalize(in.normal);
    let view = -rd;
    let n = select(-n0, n0, dot(n0, view) > 0.0);
    let fresnel = 0.04 + 0.96 * pow(1.0 - max(dot(n, view), 0.0), 5.0);
    let r = reflect(rd, n);
    let room = mix(vec3<f32>(0.01), vec3<f32>(0.12, 0.13, 0.15), smoothstep(-0.2, 0.8, r.y));
    let spec = pow(max(dot(r, normalize(vec3<f32>(0.5, 0.8, 0.3))), 0.0), 400.0) * 6.0;
    let col = light * (1.0 - fresnel) + room * fresnel + vec3<f32>(spec);
    return vec4<f32>(col, 1.0);
}
