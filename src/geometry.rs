//! The shapes surface shaders are shown on: a pane, a sphere, a cube and a torus, each
//! centred on the origin with a radius of about one.
//!
//! Every shape is a plain triangle list (no shared corners), so each vertex can carry its
//! triangle's barycentric coordinates in `data.xyz`, which wireframe-style materials read.
//! `data.y` is 0 along each quad's diagonal, so a wireframe can draw quads instead of
//! triangles. `data.w` is 1 on the cube's and pane's flat faces and 0 elsewhere.

use std::f32::consts::{PI, TAU};

use game_toolkit::prelude::*;

/// Which mesh a surface shader is drawn on.
#[derive(Copy, Clone, Debug, Default, PartialEq, Eq)]
pub enum Shape {
    /// A flat square facing the camera: the shader as a 2D picture.
    Pane,
    /// A smooth UV sphere, dense enough for vertex displacement.
    #[default]
    Sphere,
    /// A cube with subdivided faces.
    Cube,
    /// A ring torus.
    Torus,
}

impl Shape {
    /// Every shape, in the order the inspector lists them.
    pub const ALL: [Self; 4] = [Self::Pane, Self::Sphere, Self::Cube, Self::Torus];

    /// The shape the material `id` is built for, if it only makes sense on one: the
    /// ray-marched orbs need the unit sphere, and the scenes laid out on uv need the pane.
    #[must_use]
    pub fn preferred(id: &str) -> Option<Self> {
        match id {
            "galaxy" | "seeingstone" => Some(Self::Sphere),
            "wineglass" | "curtain" | "window" => Some(Self::Pane),
            _ => None,
        }
    }

    /// Name shown in the shape picker.
    #[must_use]
    pub fn label(self) -> &'static str {
        match self {
            Self::Pane => "Pane",
            Self::Sphere => "Sphere",
            Self::Cube => "Cube",
            Self::Torus => "Torus",
        }
    }

    /// Position in [`Shape::ALL`] and in [`Meshes`].
    fn index(self) -> usize {
        match self {
            Self::Pane => 0,
            Self::Sphere => 1,
            Self::Cube => 2,
            Self::Torus => 3,
        }
    }
}

/// The uploaded shapes.
pub struct Meshes {
    /// One mesh per [`Shape`], in [`Shape::ALL`] order.
    ids: [MeshId; 4],
    /// The cube with one quad per face, for scenes of many small blocks: the subdivided
    /// cube's tiny triangles there make the GPU shade far more pixels than it draws.
    block: MeshId,
}

impl Meshes {
    /// Build and upload every shape.
    pub fn new(gfx: &mut Graphics) -> Self {
        let mut upload = |surface: Surface| {
            let vertices = surface.into_triangles();
            let count = u32::try_from(vertices.len()).expect("meshes stay far below 2^32 vertices");
            let indices = (0..count).collect::<Vec<u32>>();
            gfx.create_mesh(&vertices, &indices)
        };
        Self {
            ids: [
                upload(pane()),
                upload(sphere()),
                upload(cube(24)),
                upload(torus()),
            ],
            block: upload(cube(1)),
        }
    }

    /// The mesh of `shape`.
    #[must_use]
    pub fn get(&self, shape: Shape) -> MeshId {
        self.ids[shape.index()]
    }

    /// The unsubdivided cube: same size, uvs and face layout as [`Shape::Cube`]'s mesh.
    #[must_use]
    pub fn block(&self) -> MeshId {
        self.block
    }
}

/// Maps grid coordinates `(u, v)` in `[0, 1]` to a position and unit normal.
type Placement = Box<dyn Fn(f32, f32) -> ([f32; 3], [f32; 3])>;

/// A grid of vertices `(u, v)` in `0..=n` and how to place one.
struct Surface {
    /// Quads across.
    nu: u16,
    /// Quads down.
    nv: u16,
    /// Position and unit normal of the point at `u`, `v` (both 0..1).
    place: Placement,
    /// `data.w` for every vertex: 1 for flat faces.
    flat: f32,
    /// Further copies of the grid, each transformed by its function: the cube's faces.
    copies: Vec<fn([f32; 3]) -> [f32; 3]>,
}

impl Surface {
    /// Turn the grid into a triangle list, two triangles per quad, with UVs and barycentrics.
    fn into_triangles(self) -> Vec<MeshVertex> {
        let mut out = Vec::with_capacity(usize::from(self.nu) * usize::from(self.nv) * 6);
        let identity: fn([f32; 3]) -> [f32; 3] = |p| p;
        let copies = if self.copies.is_empty() {
            vec![identity]
        } else {
            self.copies.clone()
        };
        for copy in copies {
            for j in 0..self.nv {
                for i in 0..self.nu {
                    let corner = |di: u16, dj: u16| {
                        let u = f32::from(i + di) / f32::from(self.nu);
                        let v = f32::from(j + dj) / f32::from(self.nv);
                        let (pos, normal) = (self.place)(u, v);
                        (copy(pos), copy(normal), [u, v])
                    };
                    let quad = [corner(0, 0), corner(1, 0), corner(1, 1), corner(0, 1)];
                    // Both triangles list the quad diagonal's corners first and last, so the diagonal is
                    // always where `data.y` is 0 and wireframes can leave it out.
                    for corners in [[0, 1, 2], [0, 3, 2]] {
                        for (k, c) in corners.into_iter().enumerate() {
                            let (pos, normal, uv) = quad[c];
                            let mut bary = [0.0; 3];
                            bary[k] = 1.0;
                            out.push(
                                MeshVertex::new(pos, normal)
                                    .with_uv(uv)
                                    .with_data([bary[0], bary[1], bary[2], self.flat]),
                            );
                        }
                    }
                }
            }
        }

        out
    }
}

/// A 2 by 2 square in the XY plane, facing +Z.
fn pane() -> Surface {
    Surface {
        nu: 32,
        nv: 32,
        place: Box::new(|u, v| ([u * 2.0 - 1.0, 1.0 - v * 2.0, 0.0], [0.0, 0.0, 1.0])),
        flat: 1.0,
        copies: Vec::new(),
    }
}

/// A unit sphere; `u` runs around, `v` from the north pole to the south pole.
fn sphere() -> Surface {
    Surface {
        nu: 128,
        nv: 64,
        place: Box::new(|u, v| {
            let (theta, phi) = (u * TAU, v * PI);
            let n = [phi.sin() * theta.cos(), phi.cos(), -phi.sin() * theta.sin()];
            (n, n)
        }),
        flat: 0.0,
        copies: Vec::new(),
    }
}

/// A cube with half-size 0.8, six faces of `n` by `n` quads made from one +Z face turned
/// six ways.
fn cube(n: u16) -> Surface {
    Surface {
        nu: n,
        nv: n,
        place: Box::new(|u, v| {
            (
                [(u * 2.0 - 1.0) * 0.8, (1.0 - v * 2.0) * 0.8, 0.8],
                [0.0, 0.0, 1.0],
            )
        }),
        flat: 1.0,
        copies: vec![
            |p| p,
            |p| [-p[0], p[1], -p[2]],
            |p| [p[2], p[1], -p[0]],
            |p| [-p[2], p[1], p[0]],
            |p| [p[0], p[2], -p[1]],
            |p| [p[0], -p[2], p[1]],
        ],
    }
}

/// A torus around the Y axis: ring radius 0.75, tube radius 0.3.
fn torus() -> Surface {
    Surface {
        nu: 128,
        nv: 48,
        place: Box::new(|u, v| {
            let (a, b) = (u * TAU, v * TAU);
            let n = [b.cos() * a.cos(), b.sin(), -b.cos() * a.sin()];
            let ring = [0.75 * a.cos(), 0.0, -0.75 * a.sin()];
            (
                [
                    ring[0] + 0.3 * n[0],
                    ring[1] + 0.3 * n[1],
                    ring[2] + 0.3 * n[2],
                ],
                n,
            )
        }),
        flat: 0.0,
        copies: Vec::new(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Every shape is a whole triangle list with unit normals and one barycentric corner set.
    #[test]
    fn shapes_are_valid_triangle_lists() {
        for surface in [pane(), sphere(), cube(24), cube(1), torus()] {
            let vertices = surface.into_triangles();
            assert_eq!(vertices.len() % 3, 0);
            for v in &vertices {
                let n = v.normal;
                let len = (n[0] * n[0] + n[1] * n[1] + n[2] * n[2]).sqrt();
                assert!((len - 1.0).abs() < 1e-4, "normal {n:?}");
                assert!((v.data[0] + v.data[1] + v.data[2] - 1.0).abs() < 1e-6);
            }
        }
    }
}
