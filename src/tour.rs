//! Show every catalog shader on its own for a moment. A smoke test for the whole catalog:
//! natively `--shots <dir>` saves a screenshot of each and quits (a shader that fails to
//! compile panics); on the web `?tour` cycles them so device errors land in the console.

use std::path::PathBuf;

use game_toolkit::prelude::*;

use crate::catalog::CATALOG;
use crate::gallery::Gallery;

/// Frames each shader runs before its screenshot, so time-based effects get going.
const SETTLE_FRAMES: u32 = 45;

/// Progress through the catalog.
pub struct Tour {
    /// Where screenshots go; `None` on the web, which only cycles.
    dir: Option<PathBuf>,
    /// Catalog index being shown; `CATALOG.len()` once all are done.
    current: usize,
    /// Frames shown of the current shader.
    frames: u32,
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
        Some(Self::new(Some(dir)))
    }

    /// A tour if the page URL has `?tour`.
    #[cfg(target_arch = "wasm32")]
    #[must_use]
    pub fn from_args() -> Option<Self> {
        let search = web_sys::window()?.location().search().ok()?;
        search.contains("tour").then(|| Self::new(None))
    }

    /// A tour that has not started yet.
    fn new(dir: Option<PathBuf>) -> Self {
        Self {
            dir,
            current: usize::MAX,
            frames: 0,
        }
    }

    /// Advance one frame: switch shaders, take screenshots, quit at the end.
    pub fn step(&mut self, ctx: &mut Context, gallery: &mut Gallery) {
        if self.current == usize::MAX {
            self.show(0, gallery);
            return;
        }

        self.frames += 1;
        if self.frames < SETTLE_FRAMES {
            return;
        }

        if self.current >= CATALOG.len() {
            if self.dir.is_some() {
                ctx.quit();
            } else {
                log::info!("tour: all {} shaders ran; starting over", CATALOG.len());
                self.show(0, gallery);
            }

            return;
        }

        // Shoot on one frame, switch on the next: the switch applies before that frame renders.
        if self.frames == SETTLE_FRAMES {
            if let Some(dir) = &self.dir {
                let path = dir.join(format!(
                    "{:02}_{}.png",
                    self.current, CATALOG[self.current].id
                ));
                ctx.gfx.request_screenshot(path);
            }
        } else {
            self.show(self.current + 1, gallery);
        }
    }

    /// Solo catalog shader `index` (filters over the demo scene), or, past the end, wait for
    /// the last screenshot to be written.
    fn show(&mut self, index: usize, gallery: &mut Gallery) {
        self.current = index;
        self.frames = 0;
        let Some(shader) = CATALOG.get(index) else {
            return;
        };

        if !shader.category.is_generator() {
            gallery.chain.source = None;
        }

        gallery.chain.solo(index);
        gallery.focus(index);
    }
}
