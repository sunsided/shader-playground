//! The gallery's look: a dark, glassy egui theme with a hot pink and cyan accent, so the
//! panels sit over the running shader without competing with it.

use game_toolkit::prelude::egui::{
    self, Color32, CornerRadius, FontFamily, FontId, Frame, Margin, Stroke, TextStyle, Visuals,
};

/// Primary accent: selection, active cards, headings.
pub const ACCENT: Color32 = Color32::from_rgb(255, 64, 140);
/// Secondary accent: links, background badges, the "compiled" status.
pub const CYAN: Color32 = Color32::from_rgb(64, 220, 255);
/// Body text.
pub const TEXT: Color32 = Color32::from_rgb(226, 226, 236);
/// Secondary text: blurbs, hints.
pub const MUTED: Color32 = Color32::from_rgb(140, 140, 160);
/// Card background at rest.
pub const CARD: Color32 = Color32::from_rgba_unmultiplied_const(255, 255, 255, 8);
/// Card background when hovered or selected.
pub const CARD_HOT: Color32 = Color32::from_rgba_unmultiplied_const(255, 64, 140, 30);

/// Install the theme on `ctx`. Cheap, but only needs to run once.
pub fn apply(ctx: &egui::Context) {
    ctx.set_visuals(visuals());
    ctx.all_styles_mut(|style| {
        style.spacing.item_spacing = egui::vec2(8.0, 6.0);
        style.spacing.button_padding = egui::vec2(10.0, 5.0);
        style.spacing.slider_width = 170.0;
        style.spacing.interact_size.y = 22.0;
        style.text_styles = [
            (
                TextStyle::Heading,
                FontId::new(22.0, FontFamily::Proportional),
            ),
            (TextStyle::Body, FontId::new(14.5, FontFamily::Proportional)),
            (
                TextStyle::Button,
                FontId::new(14.0, FontFamily::Proportional),
            ),
            (
                TextStyle::Small,
                FontId::new(12.0, FontFamily::Proportional),
            ),
            (
                TextStyle::Monospace,
                FontId::new(13.0, FontFamily::Monospace),
            ),
        ]
        .into();
    });
}

/// Dark visuals with translucent fills and the accent colours.
fn visuals() -> Visuals {
    let mut v = Visuals::dark();
    let radius = CornerRadius::same(6);
    v.override_text_color = Some(TEXT);
    v.panel_fill = Color32::from_rgba_premultiplied(9, 9, 16, 226);
    v.window_fill = Color32::from_rgba_premultiplied(14, 14, 24, 240);
    v.extreme_bg_color = Color32::from_rgba_premultiplied(4, 4, 10, 230);
    v.faint_bg_color = CARD;
    v.hyperlink_color = CYAN;
    v.selection.bg_fill = ACCENT.gamma_multiply(0.55);
    v.selection.stroke = Stroke::new(1.0, ACCENT);
    v.slider_trailing_fill = true;
    v.window_corner_radius = CornerRadius::same(10);

    for w in [
        &mut v.widgets.noninteractive,
        &mut v.widgets.inactive,
        &mut v.widgets.hovered,
        &mut v.widgets.active,
        &mut v.widgets.open,
    ] {
        w.corner_radius = radius;
    }

    v.widgets.inactive.weak_bg_fill = Color32::from_white_alpha(14);
    v.widgets.inactive.bg_fill = Color32::from_white_alpha(22);
    v.widgets.hovered.weak_bg_fill = CARD_HOT;
    v.widgets.hovered.bg_fill = CARD_HOT;
    v.widgets.hovered.bg_stroke = Stroke::new(1.0, ACCENT.gamma_multiply(0.7));
    v.widgets.active.weak_bg_fill = ACCENT.gamma_multiply(0.6);
    v.widgets.active.bg_fill = ACCENT;
    v.widgets.noninteractive.bg_stroke = Stroke::new(1.0, Color32::from_white_alpha(18));

    v
}

/// Frame for the two side panels: the glass pane with comfortable margins.
pub fn panel_frame() -> Frame {
    Frame::new()
        .fill(Color32::from_rgba_premultiplied(9, 9, 16, 226))
        .inner_margin(Margin::same(14))
        .stroke(Stroke::new(1.0, Color32::from_white_alpha(14)))
}

/// Frame of one gallery card.
pub fn card_frame(hot: bool) -> Frame {
    Frame::new()
        .fill(if hot { CARD_HOT } else { CARD })
        .stroke(Stroke::new(
            1.0,
            if hot {
                ACCENT.gamma_multiply(0.8)
            } else {
                Color32::from_white_alpha(10)
            },
        ))
        .corner_radius(CornerRadius::same(8))
        .inner_margin(Margin::symmetric(10, 8))
}

/// A small upper-case section heading in the accent colour.
pub fn section(ui: &mut egui::Ui, text: &str) {
    ui.add_space(6.0);
    ui.label(
        egui::RichText::new(text.to_uppercase())
            .small()
            .strong()
            .color(ACCENT)
            .extra_letter_spacing(1.5),
    );
}
