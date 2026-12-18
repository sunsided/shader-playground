// Window: a painted wooden frame with muntins dividing the glass, and through the glass a
// landscape far away (sky, sun, drifting clouds, hills), looked up by view direction so
// it shifts with parallax as you move. The glass also reflects the dim room (Fresnel), and
// carries a little dust and a few smudges. Laid out on the mesh's uv; best on the pane.
// params: x = time of day (0 night, 1 noon), y = panes per side, z = dirt, w = reflection.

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

fn outside(d: vec3<f32>, t: f32, day: f32) -> vec3<f32> {
    let sun = normalize(vec3<f32>(0.3, mix(-0.1, 0.6, day), -1.0));
    let dusk = 1.0 - smoothstep(0.2, 0.6, day);
    let up = d.y;
    var sky = mix(mix(vec3<f32>(0.8, 0.5, 0.3), vec3<f32>(0.65, 0.78, 0.95), 1.0 - dusk),
                  mix(vec3<f32>(0.1, 0.12, 0.3), vec3<f32>(0.2, 0.42, 0.85), 1.0 - dusk), smoothstep(0.0, 0.5, up));
    sky *= 0.05 + 0.95 * smoothstep(0.0, 0.3, day);
    let sd = max(dot(d, sun), 0.0);
    sky += vec3<f32>(1.0, 0.8, 0.5) * (pow(sd, 800.0) * 10.0 + pow(sd, 10.0) * 0.3) * smoothstep(0.0, 0.2, day);
    // Clouds on a plane far above.
    let cp = d.xz / max(up, 0.05) + vec2<f32>(t * 0.02, 0.0);
    let cloud = smoothstep(0.5, 0.75, fbm3(vec3<f32>(cp * 1.5, 0.0))) * smoothstep(0.0, 0.15, up);
    sky = mix(sky, vec3<f32>(1.0, 0.95, 0.9) * (0.1 + 0.9 * day), cloud * 0.8);
    // Stars at night.
    sky += vec3<f32>(pow(hash3(floor(d * 300.0)).x, 200.0) * 3.0) * (1.0 - smoothstep(0.0, 0.25, day));
    // Hills: two silhouettes against the horizon.
    let az = atan2(d.x, -d.z);
    let far_hill = 0.06 + 0.05 * fbm3(vec3<f32>(az * 3.0, 0.0, 1.0));
    let near_hill = 0.0 + 0.07 * fbm3(vec3<f32>(az * 6.0, 0.0, 7.0));
    let haze = mix(vec3<f32>(0.35, 0.45, 0.6), vec3<f32>(0.6, 0.45, 0.45), dusk) * (0.05 + 0.6 * day);
    sky = mix(sky, haze, step(up, far_hill));
    sky = mix(sky, vec3<f32>(0.1, 0.2, 0.08) * (0.05 + 0.6 * day), step(up, near_hill));
    return sky;
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let t = scene.eye_time.w;
    let day = in.params.x;
    let panes = max(round(in.params.y), 1.0);
    let view = normalize(scene.eye_time.xyz - in.world);
    let n0 = normalize(in.normal);
    let n = select(-n0, n0, dot(n0, view) > 0.0);

    // Frame and muntins: distance to the outer border and the nearest dividing bar.
    let border = min(min(in.uv.x, 1.0 - in.uv.x), min(in.uv.y, 1.0 - in.uv.y));
    let g = fract(in.uv * panes);
    let bar = min(min(g.x, 1.0 - g.x), min(g.y, 1.0 - g.y)) / panes;
    let frame_w = 0.07;
    let bar_w = 0.012;
    let is_frame = border < frame_w || bar < bar_w;
    if is_frame {
        // Painted wood: off-white, with a bevel shading at the inner edge.
        let edge = select(bar / bar_w, border / frame_w, border < frame_w);
        let bevel = 0.75 + 0.25 * smoothstep(0.6, 1.0, 1.0 - edge);
        let paint = vec3<f32>(0.85, 0.84, 0.8) * (0.95 + 0.05 * noise3(in.world * 40.0)) * bevel;
        return vec4<f32>(paint * scene_light(in.world, n), 1.0);
    }

    let outside_col = outside(-view, t, day);
    let fresnel = 0.04 + 0.96 * pow(1.0 - max(dot(n, view), 0.0), 5.0);
    let room = mix(vec3<f32>(0.05, 0.04, 0.035), vec3<f32>(0.25, 0.22, 0.18), smoothstep(-0.3, 0.5, reflect(-view, n).y));
    var col = mix(outside_col, room, clamp(fresnel + 0.06, 0.0, 1.0) * in.params.w);
    // Dust specks and smudges catch the light.
    let dust = smoothstep(0.85, 1.0, noise3(vec3<f32>(in.uv * 300.0, 2.0))) * 0.5
        + smoothstep(0.55, 0.8, fbm3(vec3<f32>(in.uv * 6.0, 5.0))) * 0.35;
    col += vec3<f32>(0.6, 0.58, 0.55) * dust * in.params.z * (0.2 + 0.8 * day);
    // Soft shadow of the frame on the glass near the bars.
    col *= 0.85 + 0.15 * smoothstep(bar_w, bar_w * 2.5, min(bar, border - frame_w + bar_w));
    return vec4<f32>(col, 1.0);
}
