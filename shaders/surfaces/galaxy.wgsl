// Galaxy in a glass ball: the view ray is marched through a unit sphere inside the mesh,
// collecting light from a tilted spiral galaxy (warm core, blue arms, dark dust lanes,
// stars). Opaque glass with a reflective rim. Needs the mesh at the origin (identity
// model) or the world positions moved into the ball's space.
// params: x = rotation speed, y = arm twist, z = brightness, w = dust.

// Integer PCG hash on the float's bits.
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

// Value noise with three independent channels for the price of one: every lattice hash
// already gives three values.
fn noise3v(p: vec3<f32>) -> vec3<f32> {
    let i = floor(p);
    let f = fract(p);
    let u = f * f * (3.0 - 2.0 * f);
    let a = mix(hash3(i), hash3(i + vec3<f32>(1.0, 0.0, 0.0)), u.x);
    let b = mix(hash3(i + vec3<f32>(0.0, 1.0, 0.0)), hash3(i + vec3<f32>(1.0, 1.0, 0.0)), u.x);
    let c = mix(hash3(i + vec3<f32>(0.0, 0.0, 1.0)), hash3(i + vec3<f32>(1.0, 0.0, 1.0)), u.x);
    let d = mix(hash3(i + vec3<f32>(0.0, 1.0, 1.0)), hash3(i + vec3<f32>(1.0, 1.0, 1.0)), u.x);
    return mix(mix(a, b, u.y), mix(c, d, u.y), u.z);
}

// Four octaves of three-channel fbm, scaled to the range five octaves of one channel had.
fn fbm3v(p0: vec3<f32>) -> vec3<f32> {
    var p = p0;
    var amp = 0.5;
    var sum = vec3<f32>(0.0);
    for (var i = 0; i < 4; i++) {
        sum += amp * noise3v(p);
        p = p * 2.03 + vec3<f32>(1.7, 9.2, 4.1);
        amp *= 0.5;
    }
    return sum * (0.96875 / 0.9375);
}

// Light and dust density at point `p` in galaxy space (disk in the XZ plane).
fn galaxy_light(p: vec3<f32>, t: f32, twist: f32, dust: f32) -> vec3<f32> {
    let r = length(p.xz);
    let disk = exp(-p.y * p.y * 120.0) * exp(-r * 3.0);
    let core = exp(-dot(p, p) * 60.0) * 3.0;
    // Most of a ray runs above or below the thin disk, where the arms add nothing visible:
    // skip their noise there.
    if disk < 1e-3 {
        return vec3<f32>(1.0, 0.75, 0.45) * core;
    }

    let angle = atan2(p.z, p.x);
    let arms = pow(0.5 + 0.5 * cos(2.0 * (angle - log(r + 0.05) * twist) + t), 3.0);
    // One vector fbm: the first channel clumps the stars, the second carves the dust lanes.
    let field = fbm3v(p * 11.0 + vec3<f32>(0.0, t * 0.05, 0.0));
    let clumps = field.x;
    let lanes = smoothstep(0.45, 0.75, field.y) * dust * arms;
    let arm_light = disk * (0.2 + arms * clumps * 2.0) * (1.0 - lanes);
    return vec3<f32>(1.0, 0.75, 0.45) * core + mix(vec3<f32>(0.35, 0.55, 1.0), vec3<f32>(1.0, 0.6, 0.5), exp(-r * 4.0)) * arm_light * 4.0;
}

// One layer of point stars on the unit direction `d`: a jittered star per cell, drawn as a
// gaussian about `pixel` wide (the direction's footprint) so it stays a crisp dot at any
// distance instead of lighting the whole cell.
fn star_layer(d: vec3<f32>, scale: f32, pixel: f32, density: f32) -> vec3<f32> {
    let p = d * scale;
    let cell = floor(p);
    let h = hash3(cell);
    let star = cell + 0.2 + 0.6 * hash3(cell + 31.0);
    let dist = length(p - star) / scale;
    let size = pixel * (0.6 + 0.6 * h.y * h.y);
    let brightness = pow(h.y, 10.0) * 5.0 + 0.12 * h.y;
    let colour = mix(vec3<f32>(0.65, 0.78, 1.0), vec3<f32>(1.0, 0.82, 0.62), h.z);
    return colour * brightness * step(h.x, density) * exp(-dist * dist / (size * size));
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let t = scene.eye_time.w * in.params.x;
    let eye = scene.eye_time.xyz;
    let rd = normalize(in.world - eye);

    // Where the ray leaves the unit sphere.
    let b = dot(eye, rd);
    let c = dot(eye, eye) - 1.0;
    let h = sqrt(max(b * b - c, 0.0));
    let t_enter = max(-b - h, 0.0);
    let t_exit = -b + h;

    // Tilt the galaxy so the disk shows.
    let tilt = mat3x3<f32>(1.0, 0.0, 0.0, 0.0, 0.94, -0.34, 0.0, 0.34, 0.94);
    // Fewer steps, each started at a per-pixel offset, so step bands become fine grain.
    let steps = 32;
    let dt = (t_exit - t_enter) / f32(steps);
    let jitter = fract(52.9829189 * fract(dot(in.clip.xy, vec2<f32>(0.06711056, 0.00583715))));
    var light = vec3<f32>(0.0);
    for (var i = 0; i < steps; i++) {
        let p = eye + rd * (t_enter + (f32(i) + jitter) * dt);
        light += galaxy_light(tilt * p * 1.2, t, in.params.y, in.params.w) * dt;
    }

    // Background stars inside the ball.
    let star_dir = normalize(rd + in.world * 0.2);
    let pixel = max(length(fwidth(star_dir)), 1e-4);
    let star = star_layer(star_dir, 60.0, pixel, 0.25) + star_layer(star_dir, 150.0, pixel, 0.06) * 0.5;

    let n0 = normalize(in.normal);
    let view = -rd;
    let n = select(-n0, n0, dot(n0, view) > 0.0);
    let fresnel = pow(1.0 - max(dot(n, view), 0.0), 4.0);
    let glass = vec3<f32>(0.6, 0.7, 0.9) * fresnel * 0.6 + vec3<f32>(3.0) * pow(max(dot(reflect(rd, n), scene.dir_direction.xyz), 0.0), 120.0);
    return vec4<f32>(light * in.params.z + star + glass, 1.0);
}
