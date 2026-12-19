// Window: a painted wooden frame with muntins dividing the glass, and through the glass a
// landscape at real distances. Frame members carry a height field: a rounded ovolo where
// they meet the glass, a putty bead, an outer bevel, wood grain and brush marks telegraphing
// through the paint, and paint chipped to bare wood near edges and on the sill rail; the
// slopes bend the normal and the cavity darkens the junction with the glass. Outside, the
// eye ray through each point of the glass is intersected with layered silhouettes (a tree
// line a few metres off, hills, distant mountains) and a meadow, so the view shifts with
// true parallax; each layer fades into blue haze with its distance, under a sky with sun,
// clouds and stars, exposed brighter than the room. The glass reflects the dim room by
// Fresnel and gathers grime in its corners and along the frame, wipe smears and dried
// water spots, all lit by the room light.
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
    // The frame comes out scaled by dot(n, dp1 x dp2), which is negative on every surface
    // facing the camera (screen y points down): undo the sign, or bumps turn into dents.
    let flip = select(1.0, -1.0, dot(n, cross(dp1, dp2)) < 0.0);
    let inv = flip * inverseSqrt(max(max(dot(t, t), dot(b, b)), 1e-20));
    return normalize(n - (t * slope.x + b * slope.y) * inv);
}

// The normal facing the eye: both sides of a sheet are drawn.
fn facing(n: vec3<f32>, world: vec3<f32>) -> vec3<f32> {
    let n0 = normalize(n);
    return select(-n0, n0, dot(n0, scene.eye_time.xyz - world) > 0.0);
}

// 1D ridge line of `amp` around `base`, from two octaves of value noise.
fn ridge(x: f32, seed: f32, base: f32, amp: f32) -> f32 {
    return base + amp * (noise3(vec3<f32>(x, seed, 0.5)) * 0.7 + noise3(vec3<f32>(x * 3.1, seed + 3.0, 0.5)) * 0.3);
}

/// A row of trees one unit apart at `x`: (crown top height in metres, shade).
fn tree_row(x: f32, seed: f32) -> vec2<f32> {
    let tree = hash3(vec3<f32>(floor(x), seed, 1.0));
    let c = fract(x) * 2.0 - 1.0;
    let dome = sqrt(max(1.0 - c * c, 0.0));
    return vec2<f32>((3.0 + 5.0 * tree.x) * (0.5 + 0.5 * dome) * step(0.2, tree.y), tree.z);
}

/// Sky in direction `d` (local: x right, y up, z away from the room).
fn sky(d: vec3<f32>, t: f32, day: f32, sun: vec3<f32>) -> vec3<f32> {
    let dusk = 1.0 - smoothstep(0.2, 0.6, day);
    let up = d.y;
    var c = mix(mix(vec3<f32>(0.9, 0.55, 0.32), vec3<f32>(0.7, 0.82, 0.97), 1.0 - dusk),
                mix(vec3<f32>(0.1, 0.12, 0.3), vec3<f32>(0.22, 0.45, 0.88), 1.0 - dusk), smoothstep(0.0, 0.5, up));
    c *= 0.04 + 0.96 * smoothstep(0.0, 0.3, day);
    let sd = max(dot(d, sun), 0.0);
    c += vec3<f32>(1.0, 0.8, 0.5) * (pow(sd, 800.0) * 10.0 + pow(sd, 10.0) * 0.3) * smoothstep(0.0, 0.2, day);
    // Clouds on a plane far above, lit on the sun side.
    let cp = d.xz / max(up, 0.05) + vec2<f32>(t * 0.02, 0.0);
    let cloud = smoothstep(0.5, 0.75, fbm3(vec3<f32>(cp * 1.5, 0.0))) * smoothstep(0.0, 0.15, up);
    c = mix(c, vec3<f32>(1.0, 0.95, 0.9) * (0.08 + 0.92 * day) * (0.8 + 0.3 * sd), cloud * 0.8);
    c += vec3<f32>(pow(hash3(floor(d * 300.0)).x, 200.0) * 3.0) * (1.0 - smoothstep(0.0, 0.25, day));
    return c;
}

/// The view through the glass from `o` along `d` (both local, metres; z away from the room)
/// for an eye at height `eye_y`.
fn outside(o: vec3<f32>, d: vec3<f32>, eye_y: f32, t: f32, day: f32) -> vec3<f32> {
    let sun = normalize(vec3<f32>(0.4, mix(-0.1, 0.6, day), 1.0));
    let dusk = 1.0 - smoothstep(0.2, 0.6, day);
    let lit = (0.04 + 0.96 * smoothstep(0.0, 0.35, day)) * mix(vec3<f32>(1.0, 0.97, 0.9), vec3<f32>(1.0, 0.7, 0.5), dusk);
    let haze = mix(vec3<f32>(0.55, 0.65, 0.8), vec3<f32>(0.75, 0.55, 0.5), dusk) * (0.04 + 0.8 * day);
    let dz = max(d.z, 0.03);
    // The ground keeps a fixed drop below the eye (an upper-floor window), so the horizon
    // stays near eye level from any camera height; sideways parallax is untouched.
    let ground_y = eye_y - 4.0;
    // Ray depth at which it meets the meadow.
    let ground_depth = select(1e6, (ground_y - o.y) / d.y * dz, d.y < 0.0);

    var col = sky(d, t, day, sun);
    // Meadow wherever the ray meets the ground: mown stripes and patches, hazed by distance.
    let gx = o.x + d.x * ground_depth / dz;
    // Patchwork fields, each its own green or straw tone, edged by dark hedgerows.
    let fp = vec2<f32>(gx / 28.0, ground_depth / 16.0);
    // Field, mowing and noise detail fade to their mean once a field nears a few pixels.
    let far_k = smoothstep(0.05, 0.3, length(fwidth(fp)));
    let field = hash3(vec3<f32>(floor(fp), 12.0));
    let fe = min(fract(fp), 1.0 - fract(fp)) * vec2<f32>(28.0, 16.0);
    let soft_m = 0.01 * ground_depth / dz + 0.2;
    let hedge = (1.0 - smoothstep(0.5, 0.5 + soft_m, min(fe.x, fe.y))) * (1.0 - far_k) + 0.06 * far_k;
    let tone = mix(mix(vec3<f32>(0.1, 0.19, 0.05), vec3<f32>(0.3, 0.26, 0.1), step(0.75, field.x)) * (0.75 + 0.4 * field.y), vec3<f32>(0.14, 0.2, 0.06), far_k);
    let mown = 0.85 + 0.15 * (1.0 - far_k) * sin(gx * 1.2 + noise3(vec3<f32>(gx * 0.2, ground_depth * 0.1, 3.0)) * 3.0);
    let meadow = mix(tone * mown * (1.0 + (1.0 - far_k) * 0.5 * (noise3(vec3<f32>(gx * 0.4, ground_depth * 0.3, 8.0)) - 0.5)), vec3<f32>(0.03, 0.07, 0.02), hedge);
    col = mix(col, mix(meadow * lit, haze, 1.0 - exp(-ground_depth * 0.006)), step(ground_depth, 1e5));
    // Far to near, each layer overdraws what lies behind it.
    let depths = array<f32, 3>(420.0, 90.0, 26.0);
    for (var k = 0; k < 3; k++) {
        let dk = depths[k];
        let x = o.x + d.x * dk / dz;
        let y = o.y + d.y * dk / dz;
        var top: f32;
        var base: vec3<f32>;
        if k == 0 {
            top = ridge(x * 0.005, 11.0, 50.0, 150.0);
            base = vec3<f32>(0.2, 0.22, 0.26);
        } else if k == 1 {
            top = ridge(x * 0.02, 23.0, 6.0, 26.0);
            base = vec3<f32>(0.12, 0.2, 0.08);
        } else {
            // Tree line: two staggered rows of domed crowns, varied in height, with gaps.
            let ta = tree_row(x * 0.45, 4.0);
            let tb = tree_row(x * 0.7 + 0.37, 9.0);
            top = max(ta.x, tb.x) - 0.3 + noise3(vec3<f32>(x * 5.0, y * 5.0, 2.0)) * 0.5;
            base = vec3<f32>(0.05, 0.11, 0.04) * (0.7 + 0.6 * select(tb.y, ta.y, ta.x > tb.x));
        }
        let h = y - ground_y;
        let soft = 0.004 * dk / dz;
        let cover = (1.0 - smoothstep(top - soft, top + soft, h)) * step(dk, ground_depth);
        // Lighter towards the sunlit tops, and leafy texture on the near trees.
        let shade = 0.6 + 0.4 * clamp(h / max(top, 0.1), 0.0, 1.0) + select(0.0, noise3(vec3<f32>(x * 9.0, y * 9.0, 5.0)) * 0.4 - 0.2, k == 2);
        let fog = 1.0 - exp(-dk * 0.006);
        col = mix(col, mix(base * shade * lit, haze, fog), cover);
    }
    return col;
}

/// Frame height at `uv` for `panes` panes: (height in profile units, opening distance).
/// The opening distance is positive inside a member and negative over the glass.
fn frame_height(uv: vec2<f32>, panes: f32) -> vec2<f32> {
    let border = min(min(uv.x, 1.0 - uv.x), min(uv.y, 1.0 - uv.y));
    let g = fract(uv * panes);
    let bar = min(min(g.x, 1.0 - g.x), min(g.y, 1.0 - g.y)) / panes;
    let s = max(FRAME_W - border, BAR_W - bar);
    // Ovolo round-over from the glass, putty bead below it, outer bevel and a groove.
    let x = clamp(s / 0.012, 0.0, 1.0);
    var h = sqrt(1.0 - (1.0 - x) * (1.0 - x));
    h = max(h, 0.3 * smoothstep(-0.005, 0.0, s));
    h -= 0.25 * exp(-pow((FRAME_W - border - 0.04) * 400.0, 2.0)) * step(border, FRAME_W);
    h *= smoothstep(0.0, 0.01, border);
    return vec2<f32>(h, s);
}

const FRAME_W: f32 = 0.07;
const BAR_W: f32 = 0.012;

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let t = scene.eye_time.w;
    let day = in.params.x;
    let panes = max(round(in.params.y), 1.0);
    let dirt = in.params.z;
    let view = normalize(scene.eye_time.xyz - in.world);
    let n_geo = facing(in.normal, in.world);
    let px = max(length(dpdx(in.uv)), length(dpdy(in.uv)));

    // Members: which way the grain runs (mitred corners fall out of the comparison).
    let border = min(min(in.uv.x, 1.0 - in.uv.x), min(in.uv.y, 1.0 - in.uv.y));
    let g = fract(in.uv * panes);
    let on_bar = BAR_W - min(min(g.x, 1.0 - g.x), min(g.y, 1.0 - g.y)) / panes > FRAME_W - border;
    let stile_outer = min(in.uv.x, 1.0 - in.uv.x) < min(in.uv.y, 1.0 - in.uv.y);
    let stile_bar = min(g.x, 1.0 - g.x) < min(g.y, 1.0 - g.y);
    let vertical = select(stile_outer, stile_bar, on_bar);
    let along = select(in.uv.x, in.uv.y, vertical);
    let across = select(in.uv.y, in.uv.x, vertical);
    let grain = noise3(vec3<f32>(across * 260.0, along * 6.0, 3.0)) * 0.7 + noise3(vec3<f32>(across * 900.0, along * 20.0, 6.0)) * 0.3;
    let brush = noise3(vec3<f32>(across * 120.0, along * 2.0, 9.0));
    // Chips: near the edges and on the bottom (sill) rail, more with dirt.
    let fh = frame_height(in.uv, panes);
    let edge_near = 1.0 - smoothstep(0.0, 0.02, min(fh.y, border));
    let sill = smoothstep(0.93, 0.95, in.uv.y) * (1.0 - f32(on_bar));
    let chip_n = fbm3(vec3<f32>(in.uv * 60.0, 4.0));
    let chip = smoothstep(0.75, 0.78, chip_n + edge_near * 0.1 + sill * 0.1 + dirt * 0.04);

    // Slopes from finite differences of the profile, plus grain and brush under the paint.
    let e = 0.0015;
    let hx = frame_height(in.uv + vec2<f32>(e, 0.0), panes).x;
    let hy = frame_height(in.uv + vec2<f32>(0.0, e), panes).x;
    var slope = vec2<f32>(hx - fh.x, hy - fh.x) / e * 0.012;
    let fine = vec2<f32>(dpdx(grain * 0.3 + brush * 0.2 - chip * 0.4), dpdy(grain * 0.3 + brush * 0.2 - chip * 0.4));
    let du = vec2<f32>(dpdx(in.uv.x), dpdy(in.uv.x));
    let dv = vec2<f32>(dpdx(in.uv.y), dpdy(in.uv.y));
    let det = du.x * dv.y - du.y * dv.x;
    let fine_uv = vec2<f32>(fine.x * dv.y - fine.y * dv.x, du.x * fine.y - du.y * fine.x) / select(det, 1e-12, abs(det) < 1e-12);
    slope += clamp(fine_uv * 0.002, vec2<f32>(-0.5), vec2<f32>(0.5));
    let in_frame = smoothstep(-0.005 - px, -0.005 + px, fh.y);
    let n = bump_normal(n_geo, in.world, in.uv, slope * in_frame);
    let light = scene_light(in.world, n);

    // Frame colour: off-white gloss paint, bare weathered wood where chipped, grey putty.
    let paint = vec3<f32>(0.78, 0.77, 0.72) * (0.94 + 0.06 * brush) * (0.97 + 0.03 * hash3(vec3<f32>(floor(in.uv * panes), 2.0)).x);
    let wood = mix(vec3<f32>(0.3, 0.2, 0.11), vec3<f32>(0.42, 0.3, 0.18), grain);
    let putty = vec3<f32>(0.5, 0.47, 0.4);
    var albedo = mix(paint, wood, chip);
    albedo = mix(putty, albedo, smoothstep(-px, px, fh.y));
    // Cavity where the frame meets the glass, and grime in the inside corners.
    let cavity = mix(0.55, 1.0, smoothstep(-0.005, 0.008, fh.y));
    albedo *= cavity * (1.0 - 0.2 * dirt * edge_near);
    let half_vec = normalize(view + scene.dir_direction.xyz);
    let gloss = pow(max(dot(n, half_vec), 0.0), 60.0) * 0.12 * (1.0 - chip) * max(dot(n, scene.dir_direction.xyz), 0.0);
    let frame_col = albedo * light + gloss * scene.dir_color.rgb;

    // Glass: the outside at true depth, in the pane's own frame (x right, y up, z away).
    let right = normalize(cross(vec3<f32>(0.0, 1.0, 0.0), n_geo) + vec3<f32>(1e-5, 0.0, 0.0));
    let up = cross(n_geo, right);
    let d = -view;
    let o = vec3<f32>(dot(in.world, right), dot(in.world, up), 0.0);
    let dl = vec3<f32>(dot(d, right), dot(d, up), dot(d, -n_geo));
    let outside_col = outside(o, dl, dot(scene.eye_time.xyz, up), t, day) * 1.35;
    let fresnel = 0.04 + 0.96 * pow(1.0 - max(dot(n_geo, view), 0.0), 5.0);
    let room = mix(vec3<f32>(0.05, 0.04, 0.035), vec3<f32>(0.25, 0.22, 0.18), smoothstep(-0.3, 0.5, reflect(-view, n_geo).y));
    let glass_ao = mix(0.6, 1.0, smoothstep(0.0, 0.02, -fh.y));
    var glass = mix(outside_col, room * glass_ao, clamp(fresnel + 0.06, 0.0, 1.0) * in.params.w);

    // Grime gathers along the frame and most in the corners of each pane.
    let cell = fract(in.uv * panes);
    let cell_id = floor(in.uv * panes);
    let to_edge = min(cell, 1.0 - cell) / panes - BAR_W;
    let rim = 1.0 - smoothstep(0.0, 0.05, min(to_edge.x, to_edge.y));
    let corner = (1.0 - smoothstep(0.0, 0.06, to_edge.x)) * (1.0 - smoothstep(0.0, 0.06, to_edge.y));
    let blotch = fbm3(vec3<f32>(in.uv * 14.0, 5.0));
    var grime = (rim * 0.55 + corner * 1.0) * smoothstep(0.3, 0.6, blotch + rim * 0.2);
    // Wipe smears: arcs around a point per pane, streaky along the arc.
    let wc = (hash3(vec3<f32>(cell_id, 7.0)).xy * 0.6 + 0.2);
    let rel = cell - wc;
    let arc = noise3(vec3<f32>(length(rel) * 40.0, atan2(rel.y, rel.x) * 1.5, cell_id.x * 3.0 + cell_id.y));
    let smear = smoothstep(0.55, 0.75, arc) * smoothstep(0.45, 0.15, length(rel)) * 0.5;
    // Dried water spots, mostly low on each pane.
    let spot_cell = floor(in.uv * 160.0);
    let spot_h = hash3(vec3<f32>(spot_cell, 3.0));
    let spot_d = length(fract(in.uv * 160.0) - 0.3 - spot_h.xy * 0.4);
    let spots = step(0.93 - 0.1 * cell.y, spot_h.z) * (1.0 - smoothstep(0.08, 0.2, spot_d)) * smoothstep(0.5, 0.0, px * 160.0);
    grime = clamp(grime + smear + spots * 0.4, 0.0, 1.0) * dirt;
    // Grime scatters room light and dims the view behind it.
    let room_light = scene_light(in.world, n_geo);
    glass = mix(glass, vec3<f32>(0.5, 0.47, 0.4) * (room_light + outside_col * 0.35), grime * 0.85);

    let col = mix(glass, frame_col, in_frame);
    return vec4<f32>(col, 1.0);
}
