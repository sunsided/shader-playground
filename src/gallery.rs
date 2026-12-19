//! The egui overlay: a library of shaders on the left, an inspector on the right, and
//! the running chain in between. The panels are translucent so the shader stays the star.

mod inspector;
mod library;
mod snippet;
mod theme;

use game_toolkit::prelude::egui::{self, RichText};

use crate::catalog::CATALOG;
use crate::chain::Chain;
use crate::editor::Editor;
use crate::geometry::Shape;

/// Everything the panels edit.
#[expect(
    clippy::struct_excessive_bools,
    reason = "independent UI flags, not a state machine"
)]
pub struct Gallery {
    /// The shaders that run.
    pub chain: Chain,
    /// The code panel's buffer and compile state.
    pub editor: Editor,
    /// Catalog index whose sliders and code the inspector shows.
    pub focus: usize,
    /// Text in the library's search box.
    search: String,
    /// Panels shown; `false` leaves only a hint so the shader fills the window.
    pub visible: bool,
    /// Whether egui currently takes keyboard input (a text field has focus), so the game
    /// must not treat keys as shortcuts.
    pub typing: bool,
    /// Whether the pointer is over or held by a panel, so the stage must not orbit.
    pub pointer_busy: bool,
    /// The mesh surface shaders are drawn on.
    pub shape: Shape,
    /// Turn the shape slowly while it is not dragged.
    pub spin: bool,
    /// Without a surface, draw the 3D block diorama instead of the 2D demo scene.
    pub diorama: bool,
    /// The theme has been installed on the egui context.
    themed: bool,
}

impl Gallery {
    /// The gallery with its default chain, focused on the running background.
    #[must_use]
    pub fn new() -> Self {
        let chain = Chain::new();
        let focus = chain.source.unwrap_or(0);
        let mut gallery = Self {
            chain,
            editor: Editor::default(),
            focus,
            search: String::new(),
            visible: true,
            typing: false,
            pointer_busy: false,
            shape: Shape::default(),
            spin: true,
            diorama: false,
            themed: false,
        };
        gallery.focus(focus);
        gallery
    }

    /// Show `shader`'s sliders and code in the inspector.
    pub fn focus(&mut self, shader: usize) {
        self.focus = shader;
        self.editor.open(shader, &self.chain);
    }

    /// Switch to the stage `shader` is built for: the shape it needs (see
    /// [`Shape::preferred`]), or the 3D diorama for filters that read the scene's depth.
    pub fn prefer_shape(&mut self, shader: usize) {
        if let Some(shape) = Shape::preferred(CATALOG[shader].id) {
            self.shape = shape;
        }

        if reads_depth(self.chain.wgsl(shader)) {
            self.diorama = true;
            self.chain.surface = None;
        }
    }

    /// Build this frame's panels; `fps` is shown in the inspector.
    pub fn show(&mut self, ctx: &egui::Context, fps: f32) {
        if !self.themed {
            theme::apply(ctx);
            self.themed = true;
        }

        ctx.root_ui(|ui| {
            if self.visible {
                self.panels(ui, fps);
            } else {
                hidden_hint(ui);
            }
        });
        self.typing = ctx.egui_wants_keyboard_input();
        self.pointer_busy = ctx.egui_wants_pointer_input() || ctx.is_pointer_over_egui();
    }

    /// The library and inspector side panels.
    fn panels(&mut self, ui: &mut egui::Ui, fps: f32) {
        egui::Panel::left("library")
            .frame(theme::panel_frame())
            .default_size(290.0)
            .resizable(true)
            .show(ui, |ui| library::show(ui, self));
        egui::Panel::right("inspector")
            .frame(theme::panel_frame())
            .default_size(430.0)
            .resizable(true)
            .show(ui, |ui| inspector::show(ui, self, fps));
    }
}

/// Whether a filter's source reads the captured scene depth (`source_tex`).
#[must_use]
pub fn reads_depth(wgsl: &str) -> bool {
    wgsl.contains("source_tex")
}

/// A faint note in the corner saying how to bring the panels back.
fn hidden_hint(ui: &mut egui::Ui) {
    egui::Area::new(egui::Id::unique("gallery.hint"))
        .anchor(egui::Align2::LEFT_BOTTOM, egui::vec2(12.0, -10.0))
        .show(ui.ctx(), |ui| {
            ui.label(
                RichText::new("H or F1: show panels")
                    .small()
                    .color(theme::MUTED),
            );
        });
}
