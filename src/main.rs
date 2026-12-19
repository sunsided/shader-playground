//! Shader gallery: a browsable, tweakable collection of WGSL post effects and procedural
//! backgrounds, running on game-toolkit's own `ShaderEffect`, so every shader here drops
//! straight into a game.
//!
//! Keys: `H` / `F1` toggle the panels, `F12` saves a screenshot (desktop), `Esc` quits.
//! Desktop only: `shader-gallery --shots <dir>` renders every shader to `<dir>/<id>.png`
//! and exits.

#![forbid(unsafe_code)]

mod catalog;
mod chain;
mod depth;
mod diorama;
mod editor;
mod gallery;
mod geometry;
mod scene;
mod showcase;
mod tour;

use game_toolkit::prelude::*;

use crate::gallery::Gallery;

/// The game-toolkit app: the overlay, the gallery state and, for `--shots`, the tour.
struct App {
    /// egui integration.
    ui: Ui,
    /// Panels, chain and editor.
    gallery: Gallery,
    /// Shapes, camera and materials for surface shaders.
    showcase: showcase::Showcase,
    /// Scene depth for depth-aware filters.
    depth: depth::DepthCapture,
    /// Smoothed frames per second for the inspector.
    fps: f32,
    /// Catalog tour started with `--shots` or `?tour`.
    tour: Option<tour::Tour>,
}

impl Game for App {
    fn init(ctx: &mut Context) -> Result<Self> {
        let tour = tour::Tour::from_args();
        let mut showcase = showcase::Showcase::new(&mut ctx.gfx);
        if let Some(distance) = tour.as_ref().and_then(|t| t.distance) {
            showcase.set_distance(distance);
        }

        Ok(Self {
            ui: Ui::new(&ctx.gfx)?,
            gallery: Gallery::new(),
            showcase,
            depth: depth::DepthCapture::new(&ctx.gfx),
            fps: 60.0,
            tour,
        })
    }

    fn raw_window_event(&mut self, _ctx: &mut Context, event: &winit::event::WindowEvent) -> bool {
        self.ui.on_window_event(event)
    }

    fn update(&mut self, ctx: &mut Context, dt: f32) {
        self.fps = self.fps * 0.95 + 0.05 / dt.max(1e-4);
        self.handle_keys(ctx);

        if let Some(tour) = &mut self.tour {
            tour.step(ctx, &mut self.gallery);
        }

        let orbit = showcase::Orbit {
            pointer_free: !self.gallery.pointer_busy,
            spin: self.gallery.spin,
            dt,
        };
        self.showcase
            .update_camera(&mut ctx.gfx, &ctx.input, &orbit);
        self.showcase.couple(&mut self.gallery.chain);

        self.gallery
            .editor
            .update(&ctx.gfx, &mut self.gallery.chain);
        // shortcut: on GL (WebGL2) the captured depth reads back wrong, as the toolkit's own
        // scene effects found, so depth-aware filters keep their screen-space look there.
        let staged_3d = (self.gallery.diorama || self.gallery.chain.surface.is_some())
            && ctx.gfx.backend() != wgpu::Backend::Gl;
        let depth = staged_3d.then(|| self.depth.prepare(&mut ctx.gfx));
        self.gallery.chain.set_depth(depth);
        // Before the frame begins: a canvas created mid-frame would not be drawn into.
        self.gallery.chain.sync(&mut ctx.gfx);
    }

    fn render(&mut self, ctx: &mut Context, frame: &mut Frame) {
        let chain = &self.gallery.chain;
        let surface = chain
            .surface
            .map(|s| (s, self.showcase.material(&mut ctx.gfx, s, chain.wgsl(s))));
        let diorama = (surface.is_none() && self.gallery.diorama).then(|| {
            diorama::shaders()
                .into_iter()
                .map(|s| (s, self.showcase.material(&mut ctx.gfx, s, chain.wgsl(s))))
                .collect::<Vec<_>>()
        });
        let view = scene_view(ctx, chain.source.is_some());
        let mut painter = frame.painter(&mut ctx.gfx);
        match (surface, &diorama) {
            (Some((shader, material)), _) => {
                scene::backdrop(&mut painter, view);
                let values = &chain.values[shader];
                self.showcase
                    .draw(&mut painter, self.gallery.shape, material, values);
            }
            (None, Some(materials)) => {
                scene::backdrop(&mut painter, view);
                let material = |s: usize| {
                    materials
                        .iter()
                        .find_map(|&(i, m)| (i == s).then_some(m))
                        .expect("diorama::shaders lists every material it draws")
                };
                diorama::draw(&mut painter, self.showcase.cube(), chain, material);
            }
            (None, None) if self.tour.as_ref().is_some_and(|t| t.bare) => {
                painter.clear([0.0; 4]);
            }
            (None, None) => scene::draw(&mut painter, view),
        }

        drop(painter);
        if (surface.is_some() || diorama.is_some()) && ctx.gfx.backend() != wgpu::Backend::Gl {
            self.depth.record(&mut ctx.gfx, frame);
        }

        let (gallery, fps) = (&mut self.gallery, self.fps);
        self.ui
            .run(&mut ctx.gfx, frame, |ectx| gallery.show(ectx, fps));
    }
}

impl App {
    /// Global shortcuts, ignored while a text field has the keyboard.
    fn handle_keys(&mut self, ctx: &mut Context) {
        if self.gallery.typing {
            return;
        }

        if ctx.input.key_pressed(Key::KeyH) || ctx.input.key_pressed(Key::F1) {
            self.gallery.visible = !self.gallery.visible;
        }

        #[cfg(not(target_arch = "wasm32"))]
        {
            if ctx.input.key_pressed(Key::Escape) {
                ctx.quit();
            }

            if ctx.input.key_pressed(Key::F12) {
                ctx.gfx.request_screenshot("screenshot.png");
            }
        }
    }
}

/// The drawing size and time the demo scene animates with; `foreground_only` while a
/// background shader runs behind it.
#[expect(
    clippy::cast_precision_loss,
    reason = "window sizes are far below 2^24 pixels"
)]
fn scene_view(ctx: &Context, foreground_only: bool) -> scene::View {
    let (width, height) = ctx.gfx.size();
    scene::View {
        width: width as f32,
        height: height as f32,
        time: ctx.time.elapsed.as_secs_f32(),
        foreground_only,
    }
}

/// Start the gallery.
fn main() -> Result<()> {
    #[cfg(not(target_arch = "wasm32"))]
    env_logger::Builder::from_env(env_logger::Env::default().default_filter_or("warn")).init();

    run::<App>(AppConfig {
        title: "Shader Gallery · game-toolkit".into(),
        width: 1600,
        height: 900,
        // Web: render into index.html's canvas, sized by its CSS (the whole page).
        canvas_id: Some("game".into()),
        web_css_size: true,
        // Surface shaders draw meshes, which need a depth buffer.
        depth_format: Some(wgpu::TextureFormat::Depth32Float),
        web_preload: Some(Vec::new()),
        backends: backends(),
        // Browsers on dual-GPU laptops often give a black canvas for the high-performance
        // adapter; the integrated GPU runs these shaders fine.
        // `WGPU_POWER_PREF=low` picks the integrated GPU natively, to time shaders there.
        power_preference: if cfg!(target_arch = "wasm32") {
            wgpu::PowerPreference::LowPower
        } else {
            wgpu::PowerPreference::from_env().unwrap_or(wgpu::PowerPreference::HighPerformance)
        },
        ..Default::default()
    })
}

/// The toolkit's default backends, or WebGL2 only when the page URL has `?webgl` (for
/// browsers whose WebGPU is missing or broken).
fn backends() -> wgpu::Backends {
    #[cfg(target_arch = "wasm32")]
    if web_sys::window()
        .and_then(|w| w.location().search().ok())
        .is_some_and(|q| q.contains("webgl"))
    {
        return wgpu::Backends::GL;
    }

    AppConfig::default().backends
}
