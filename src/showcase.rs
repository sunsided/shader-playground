//! The 3D stage for surface shaders: the shapes, an orbit camera, and the materials built
//! from each surface shader's current source.

use std::f32::consts::{FRAC_PI_2, PI, TAU};

use game_toolkit::prelude::*;

use crate::catalog::{CATALOG, MAX_SURFACE_PARAMS, ParamBlock};
use crate::chain::Chain;
use crate::geometry::{Meshes, Shape};

/// Radians of orbit per pixel of mouse drag.
const DRAG_SPEED: f32 = 0.008;
/// Radians per second of the automatic turn.
const SPIN_SPEED: f32 = 0.35;

/// Shapes, camera and material cache.
pub struct Showcase {
    /// The uploaded shapes.
    meshes: Meshes,
    /// Per catalog index: the source a material was built from and the material. Materials
    /// cannot be removed, so an edit adds one; the old one stays unused.
    materials: Vec<Option<(String, MaterialId)>>,
    /// Orbit angle around the Y axis in radians, in `[-PI, PI)`; 0 looks at the pane's front.
    yaw: f32,
    /// Orbit elevation in radians, kept short of the poles.
    pitch: f32,
    /// Camera distance from the origin in world units.
    distance: f32,
    /// The background whose `yaw` and `pitch` sliders follow the camera, and the angles last
    /// written into them; a slider no longer holding them was moved by hand.
    coupled: Option<(usize, [f32; 2])>,
}

/// What the camera needs from the frame's input.
pub struct Orbit {
    /// The pointer is free for the stage (egui doesn't want it).
    pub pointer_free: bool,
    /// Turn slowly on its own while not dragged.
    pub spin: bool,
    /// Seconds since the last frame.
    pub dt: f32,
}

impl Showcase {
    /// Upload the shapes and set up the scene lights.
    pub fn new(gfx: &mut Graphics) -> Self {
        gfx.lights = Lights::default();
        Self {
            meshes: Meshes::new(gfx),
            materials: vec![None; CATALOG.len()],
            yaw: 0.5,
            pitch: 0.3,
            distance: 3.4,
            coupled: None,
        }
    }

    /// Put the camera `distance` world units from the origin, within the zoom limits.
    pub fn set_distance(&mut self, distance: f32) {
        self.distance = distance.clamp(1.6, 10.0);
    }

    /// Drag to orbit, scroll to zoom, spin when idle; then place the camera.
    pub fn update_camera(&mut self, gfx: &mut Graphics, input: &Input, orbit: &Orbit) {
        let dragging = orbit.pointer_free && input.mouse_held(MouseButton::Left);
        if dragging {
            let (dx, dy) = input.mouse_delta();
            self.yaw -= dx * DRAG_SPEED;
            self.pitch = (self.pitch + dy * DRAG_SPEED).clamp(-FRAC_PI_2 + 0.05, FRAC_PI_2 - 0.05);
        } else if orbit.spin {
            self.yaw += orbit.dt * SPIN_SPEED;
        }

        self.yaw = (self.yaw + PI).rem_euclid(TAU) - PI;

        if orbit.pointer_free {
            let (_, wheel) = input.scroll();
            self.distance = (self.distance * (1.0 - wheel * 0.1)).clamp(1.6, 10.0);
        }

        let cam = &mut gfx.camera3d;
        cam.target = [0.0; 3];
        cam.eye = [
            self.distance * self.pitch.cos() * self.yaw.sin(),
            self.distance * self.pitch.sin(),
            self.distance * self.pitch.cos() * self.yaw.cos(),
        ];
    }

    /// Couple the background's `yaw` and `pitch` sliders, if it has them, with the orbit
    /// camera, the way a game feeds its camera into such a shader: a slider moved by hand
    /// turns the camera, otherwise the camera sets the slider. A newly chosen background
    /// hands its angles to the camera first, so it opens on its intended view.
    pub fn couple(&mut self, chain: &mut Chain) {
        let Some(source) = chain.source else {
            self.coupled = None;
            return;
        };

        let fresh = self.coupled.is_none_or(|(shader, _)| shader != source);
        let mut written = self.coupled.map_or([f32::NAN; 2], |(_, angles)| angles);
        let values = &mut chain.values[source];
        for (k, name) in ["yaw", "pitch"].into_iter().enumerate() {
            let Some(i) = CATALOG[source].params.iter().position(|p| p.name == name) else {
                continue;
            };

            let angle = if k == 0 {
                &mut self.yaw
            } else {
                &mut self.pitch
            };
            #[expect(clippy::float_cmp, reason = "exactly the value written last frame")]
            let moved = values[i] != written[k];
            if fresh || moved {
                *angle = values[i];
            }

            values[i] = *angle;
            written[k] = *angle;
        }

        self.coupled = Some((source, written));
    }

    /// The material for surface shader `shader` running `wgsl`, built on first use and
    /// rebuilt whenever the source changes. The editor has validated edited sources.
    pub fn material(&mut self, gfx: &mut Graphics, shader: usize, wgsl: &str) -> MaterialId {
        if let Some((built, id)) = &self.materials[shader]
            && built == wgsl
        {
            return *id;
        }

        let entry = &CATALOG[shader];
        let blend = if entry.transparent {
            MaterialBlend::Transparent
        } else {
            MaterialBlend::Opaque
        };
        let id = gfx.create_material(&MaterialDesc::new(entry.id, wgsl).with_blend(blend));
        self.materials[shader] = Some((wgsl.to_owned(), id));
        id
    }

    /// The cube with one quad per face, for scenes built from many small blocks.
    pub fn cube(&self) -> MeshId {
        self.meshes.block()
    }

    /// Draw `shape` at the origin with `material`; the first four `values` are its params.
    pub fn draw(
        &self,
        painter: &mut Painter<'_>,
        shape: Shape,
        material: MaterialId,
        values: &ParamBlock,
    ) {
        let mut params = [0.0; MAX_SURFACE_PARAMS];
        params.copy_from_slice(&values[..MAX_SURFACE_PARAMS]);
        let instance = MeshInstance::new(transform::identity(), [1.0; 4]).with_params(params);
        painter.mesh_ex(self.meshes.get(shape), instance, material);
    }
}
