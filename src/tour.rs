//! Show every catalog shader on its own for a moment. A smoke test for the whole catalog:
//! natively `--shots <dir>` saves a screenshot of each and quits (a shader that fails to
//! compile panics); on the web `?tour` cycles them so device errors land in the console.
//! `--only id,id` (native) limits the tour to those shaders; `--shape pane` (or sphere,
//! cube, torus) puts every surface on that shape instead of taking turns; `--distance 2`
//! moves the camera closer for detail shots; `--bare` leaves out the painter demo scene
//! (text, shapes, dots) so backgrounds and filters show on their own.

use std::path::PathBuf;

use game_toolkit::prelude::*;

use crate::catalog::CATALOG;
use crate::gallery::Gallery;
use crate::geometry::Shape;

/// Frames each shader runs before its screenshot, so time-based effects get going.
const SETTLE_FRAMES: u32 = 45;

/// Frames after a switch left out of the frame-time average: pipeline builds and uploads.
const WARMUP_FRAMES: u32 = 15;

/// Progress through the catalog.
pub struct Tour {
    /// Where screenshots go; `None` on the web, which only cycles.
    dir: Option<PathBuf>,
    /// Catalog index being shown; `CATALOG.len()` once all are done.
    current: usize,
    /// Frames shown of the current shader.
    frames: u32,
    /// Shader ids to show; empty shows all.
    only: Vec<String>,
    /// Shape for every surface; `None` takes turns.
    shape: Option<Shape>,
    /// Camera distance to start from; `None` keeps the default.
    pub distance: Option<f32>,
    /// Leave the painter demo scene out of the shots (`--bare`).
    pub bare: bool,
    /// Seconds spent in the current shader's frames after [`WARMUP_FRAMES`].
    busy: f32,
}

impl Tour {
    /// A tour if the command line has `--shots <dir>`. Creates the directory.
    ///
    /// # Panics
    ///
    /// When the directory cannot be created.
    #[cfg(not(target_arch = "wasm32"))]
    #[must_use]
    pub fn from_args() -> Option<Self> {
        let mut args = std::env::args().skip_while(|a| a != "--shots").skip(1);
        let dir = PathBuf::from(args.next()?);
        std::fs::create_dir_all(&dir).expect("create the --shots directory");
        let only = std::env::args()
            .skip_while(|a| a != "--only")
            .nth(1)
            .map(|ids| ids.split(',').map(str::to_owned).collect())
            .unwrap_or_default();
        let shape = std::env::args()
            .skip_while(|a| a != "--shape")
            .nth(1)
            .and_then(|name| {
                Shape::ALL
                    .into_iter()
                    .find(|s| s.label().eq_ignore_ascii_case(&name))
            });
        let mut tour = Self::new(Some(dir), only);
        tour.shape = shape;
        tour.distance = std::env::args()
            .skip_while(|a| a != "--distance")
            .nth(1)
            .and_then(|d| d.parse().ok());
        tour.bare = std::env::args().any(|a| a == "--bare");
        Some(tour)
    }

    /// A tour if the page URL has `?tour`; `only=id,id` limits it to those shaders.
    #[cfg(target_arch = "wasm32")]
    #[must_use]
    pub fn from_args() -> Option<Self> {
        let search = web_sys::window()?.location().search().ok()?;
        let only = search
            .trim_start_matches('?')
            .split('&')
            .find_map(|kv| kv.strip_prefix("only="))
            .map(|ids| ids.split(',').map(str::to_owned).collect())
            .unwrap_or_default();
        search.contains("tour").then(|| Self::new(None, only))
    }

    /// A tour that has not started yet.
    fn new(dir: Option<PathBuf>, only: Vec<String>) -> Self {
        Self {
            dir,
            current: usize::MAX,
            frames: 0,
            only,
            shape: None,
            distance: None,
            bare: false,
            busy: 0.0,
        }
    }

    /// The first catalog index at or after `from` that the tour shows; `CATALOG.len()` if none.
    fn next(&self, from: usize) -> usize {
        (from..CATALOG.len())
            .find(|&i| self.only.is_empty() || self.only.iter().any(|id| id == CATALOG[i].id))
            .unwrap_or(CATALOG.len())
    }

    /// Advance one frame: switch shaders, take screenshots, quit at the end.
    pub fn step(&mut self, ctx: &mut Context, gallery: &mut Gallery) {
        if self.current == usize::MAX {
            self.show(self.next(0), gallery);
            return;
        }

        self.frames += 1;
        if self.frames > WARMUP_FRAMES && self.frames <= SETTLE_FRAMES {
            self.busy += ctx.time.delta.as_secs_f32();
        }

        if self.frames < SETTLE_FRAMES {
            return;
        }

        if self.current >= CATALOG.len() {
            if self.dir.is_some() {
                ctx.quit();
            } else {
                log::info!("tour: all {} shaders ran; starting over", CATALOG.len());
                self.show(self.next(0), gallery);
            }

            return;
        }

        // Shoot on one frame, switch on the next: the switch applies before that frame renders.
        if self.frames == SETTLE_FRAMES {
            #[expect(clippy::cast_precision_loss, reason = "a few dozen frames")]
            let ms = self.busy * 1000.0 / (SETTLE_FRAMES - WARMUP_FRAMES) as f32;
            log::info!("tour: {} {ms:.1} ms/frame", CATALOG[self.current].id);
            if let Some(dir) = &self.dir {
                let path = dir.join(format!(
                    "{:02}_{}.png",
                    self.current, CATALOG[self.current].id
                ));
                ctx.gfx.request_screenshot(path);
            }
        } else {
            self.show(self.next(self.current + 1), gallery);
        }
    }

    /// Solo catalog shader `index` (filters over the demo scene), or, past the end, wait for
    /// the last screenshot to be written.
    fn show(&mut self, index: usize, gallery: &mut Gallery) {
        self.current = index;
        self.frames = 0;
        self.busy = 0.0;
        let Some(shader) = CATALOG.get(index) else {
            return;
        };

        if !shader.category.is_generator() {
            gallery.chain.source = None;
        }

        if !shader.category.is_surface() {
            gallery.chain.surface = None;
        }

        gallery.chain.solo(index);
        gallery.focus(index);
        gallery.diorama = false;
        if !shader.category.is_surface() {
            gallery.prefer_shape(index);
        }

        // Surfaces take turns on every shape, so each shape gets exercised, unless they
        // are built for one.
        if shader.category.is_surface() {
            gallery.shape = Shape::ALL[(index + 1) % Shape::ALL.len()];
            gallery.prefer_shape(index);
            if let Some(shape) = self.shape {
                gallery.shape = shape;
            }
        }
    }
}
