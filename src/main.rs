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
mod editor;
mod gallery;
mod scene;
mod tour;

use game_toolkit::prelude::*;

use crate::gallery::Gallery;

/// The game-toolkit app: the overlay, the gallery state and, for `--shots`, the tour.
struct App {
    /// egui integration.
    ui: Ui,
    /// Panels, chain and editor.
    gallery: Gallery,
    /// Smoothed frames per second for the inspector.
    fps: f32,
    /// Catalog tour started with `--shots` or `?tour`.
    tour: Option<tour::Tour>,
}

impl Game for App {
    fn init(ctx: &mut Context) -> Result<Self> {
        Ok(Self {
            ui: Ui::new(&ctx.gfx)?,
            gallery: Gallery::new(),
            fps: 60.0,
            tour: tour::Tour::from_args(),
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

        self.gallery
            .editor
            .update(&ctx.gfx, &mut self.gallery.chain);
        // Before the frame begins: a canvas created mid-frame would not be drawn into.
        self.gallery.chain.sync(&mut ctx.gfx);
    }

    fn render(&mut self, ctx: &mut Context, frame: &mut Frame) {
        let view = scene_view(ctx, self.gallery.chain.source.is_some());
        scene::draw(&mut frame.painter(&mut ctx.gfx), view);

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
        web_preload: Some(Vec::new()),
        backends: backends(),
        // Browsers on dual-GPU laptops often give a black canvas for the high-performance
        // adapter; the integrated GPU runs these shaders fine.
        power_preference: if cfg!(target_arch = "wasm32") {
            wgpu::PowerPreference::LowPower
        } else {
            wgpu::PowerPreference::HighPerformance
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
