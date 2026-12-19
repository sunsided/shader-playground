//! A small 3D town of stacked blocks on a dirt slab, drawn with the gallery's own textures:
//! real geometry at many depths, for filters that read the scene's depth (tilt-shift) and
//! to see the materials side by side.

use game_toolkit::prelude::*;

use crate::catalog::{CATALOG, MAX_SURFACE_PARAMS};
use crate::chain::Chain;

/// Half the edge of the cube mesh, in world units.
const CUBE_HALF: f32 = 0.8;

/// World height of the slab's top face, where every tower stands.
const GROUND: f32 = -0.5;

/// Half the width and depth of the dirt slab.
const SLAB_HALF: f32 = 1.6;

/// Half the slab's thickness.
const SLAB_THICK: f32 = 0.05;

/// The texture the slab is drawn with.
const SLAB_MATERIAL: &str = "dirt";

/// One stack of equal cubes: position on the slab, half edge, count and texture id.
struct Tower {
    /// Centre of the footprint on the slab, `[x, z]`.
    at: [f32; 2],
    /// Half the edge of each cube.
    half: f32,
    /// Cubes stacked on top of each other, at least one.
    count: u8,
    /// Turn about the vertical axis, in radians.
    turn: f32,
    /// Catalog id of the texture.
    material: &'static str,
}

/// The towers, spread over the slab front to back so they cover a range of depths.
const TOWERS: [Tower; 15] = [
    tower([-1.1, -1.1], 0.18, 3, 0.2, "castlewall"),
    tower([-0.4, -1.2], 0.14, 2, -0.3, "brick"),
    tower([0.5, -1.0], 0.2, 4, 0.1, "brick"),
    tower([1.2, -1.2], 0.15, 1, 0.5, "logcabin"),
    tower([-1.2, -0.3], 0.15, 2, -0.2, "clapboard"),
    tower([-0.5, -0.4], 0.12, 1, 0.7, "wood"),
    tower([0.2, -0.2], 0.16, 2, 0.3, "rock"),
    tower([1.0, -0.3], 0.13, 3, -0.4, "beam"),
    tower([-1.0, 0.6], 0.14, 1, 0.1, "clay"),
    tower([-0.2, 0.5], 0.18, 2, -0.1, "castlewall"),
    tower([0.6, 0.6], 0.12, 2, 0.6, "logcabin"),
    tower([1.25, 0.7], 0.16, 1, -0.5, "rock"),
    tower([-0.6, 1.2], 0.13, 3, 0.25, "brick"),
    tower([0.3, 1.25], 0.15, 1, -0.35, "clay"),
    tower([1.0, 1.2], 0.11, 2, 0.4, "wood"),
];

/// A [`Tower`]; a function so the table above stays one line per tower.
const fn tower(at: [f32; 2], half: f32, count: u8, turn: f32, material: &'static str) -> Tower {
    Tower {
        at,
        half,
        count,
        turn,
        material,
    }
}

/// The catalog index of texture `id`.
///
/// # Panics
///
/// If `id` is not in the catalog; the ids above are fixed, and a test checks them.
fn index(id: &str) -> usize {
    CATALOG
        .iter()
        .position(|s| s.id == id)
        .expect("diorama textures are catalog ids")
}

/// Every catalog shader the diorama draws with, each once.
pub fn shaders() -> Vec<usize> {
    let mut all = vec![index(SLAB_MATERIAL)];
    for t in &TOWERS {
        let i = index(t.material);
        if !all.contains(&i) {
            all.push(i);
        }
    }

    all
}

/// Draw the slab and towers with `cube`; `material(i)` gives catalog shader `i`'s material,
/// and each block uses that shader's current slider values from `chain`.
pub fn draw(
    painter: &mut Painter<'_>,
    cube: MeshId,
    chain: &Chain,
    material: impl Fn(usize) -> MaterialId,
) {
    let block = |painter: &mut Painter<'_>, id: &str, model: transform::Mat4| {
        let shader = index(id);
        let mut params = [0.0; MAX_SURFACE_PARAMS];
        params.copy_from_slice(&chain.values[shader][..MAX_SURFACE_PARAMS]);
        let instance = MeshInstance::new(model, [1.0; 4]).with_params(params);
        painter.mesh_ex(cube, instance, material(shader));
    };

    let slab = transform::mul(
        &transform::translation([0.0, GROUND - SLAB_THICK, 0.0]),
        &transform::scale([
            SLAB_HALF / CUBE_HALF,
            SLAB_THICK / CUBE_HALF,
            SLAB_HALF / CUBE_HALF,
        ]),
    );
    block(painter, SLAB_MATERIAL, slab);

    for t in &TOWERS {
        let s = t.half / CUBE_HALF;
        for k in 0..t.count {
            let y = GROUND + t.half * (1.0 + 2.0 * f32::from(k));
            let model = transform::mul(
                &transform::translation([t.at[0], y, t.at[1]]),
                &transform::mul(&transform::rotation_y(t.turn), &transform::scale([s; 3])),
            );
            block(painter, t.material, model);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Every texture the diorama names is a mesh material in the catalog (`index` panics on
    /// an unknown id).
    #[test]
    fn materials_are_catalog_materials() {
        for shader in shaders() {
            assert!(
                CATALOG[shader].category.is_surface(),
                "{}",
                CATALOG[shader].id
            );
        }
    }
}
