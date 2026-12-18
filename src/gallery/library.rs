//! The left panel: title, search and the shader cards, grouped by category.

use game_toolkit::prelude::egui::{self, RichText, Sense};

use super::{Gallery, theme};
use crate::catalog::{CATALOG, Category, Shader};

/// What a click on a card asked for.
enum Pick {
    /// Show this shader alone.
    Solo(usize),
    /// Append it to the chain.
    Stack(usize),
}

/// Draw the library panel contents.
pub fn show(ui: &mut egui::Ui, gallery: &mut Gallery) {
    header(ui);
    ui.add(
        egui::TextEdit::singleline(&mut gallery.search)
            .hint_text("Search shaders…")
            .desired_width(f32::INFINITY),
    );
    ui.add_space(4.0);

    let mut pick = None;
    egui::ScrollArea::vertical()
        .auto_shrink(false)
        .show(ui, |ui| {
            for category in Category::ALL {
                let matches = matching(category, &gallery.search);
                if matches.is_empty() {
                    continue;
                }

                theme::section(ui, category.label());
                for index in matches {
                    let hot = gallery.focus == index || gallery.chain.contains(index);
                    if let Some(p) = card(ui, index, &CATALOG[index], hot) {
                        pick = Some(p);
                    }
                }
            }
        });

    match pick {
        Some(Pick::Solo(index)) => {
            gallery.chain.solo(index);
            gallery.prefer_shape(index);
            gallery.focus(index);
        }
        Some(Pick::Stack(index)) => {
            gallery.chain.push(index);
            gallery.prefer_shape(index);
            gallery.focus(index);
        }
        None => {}
    }
}

/// Title and tagline.
fn header(ui: &mut egui::Ui) {
    ui.horizontal(|ui| {
        diamond(ui);
        ui.heading(RichText::new("Shader Gallery").strong());
    });
    ui.label(
        RichText::new("WGSL effects for game-toolkit. Click to view, + to stack.")
            .small()
            .color(theme::MUTED),
    );
    ui.add_space(6.0);
}

/// The accent diamond before the title, painted: the default egui fonts (Ubuntu-Light and
/// Hack) have no symbol glyphs beyond a few like `×`, `»` and `•`.
fn diamond(ui: &mut egui::Ui) {
    let (rect, _) = ui.allocate_exact_size(egui::vec2(16.0, 16.0), Sense::hover());
    let c = rect.center();
    let r = 7.0;
    let points = vec![
        c + egui::vec2(0.0, -r),
        c + egui::vec2(r, 0.0),
        c + egui::vec2(0.0, r),
        c + egui::vec2(-r, 0.0),
    ];
    ui.painter().add(egui::Shape::convex_polygon(
        points,
        theme::ACCENT,
        egui::Stroke::NONE,
    ));
}

/// Catalog indices in `category` whose name or blurb contains `search` (any case).
fn matching(category: Category, search: &str) -> Vec<usize> {
    let needle = search.to_lowercase();
    CATALOG
        .iter()
        .enumerate()
        .filter(|(_, s)| s.category == category)
        .filter(|(_, s)| {
            needle.is_empty()
                || s.name.to_lowercase().contains(&needle)
                || s.blurb.to_lowercase().contains(&needle)
        })
        .map(|(i, _)| i)
        .collect()
}

/// One card. Clicking the card solos the shader; the `+` button stacks it.
fn card(ui: &mut egui::Ui, index: usize, shader: &Shader, hot: bool) -> Option<Pick> {
    let mut pick = None;
    // A sensing scope under the card: widgets inside (the button) still win their clicks.
    let scope = ui.scope_builder(egui::UiBuilder::new().sense(Sense::click()), |ui| {
        // Selectable labels would take clicks on the text for selection, not the card.
        ui.style_mut().interaction.selectable_labels = false;
        theme::card_frame(hot).show(ui, |ui| {
            ui.set_width(ui.available_width());
            ui.horizontal(|ui| {
                ui.label(RichText::new(shader.name).strong());
                if shader.history {
                    ui.label(RichText::new("history").small().color(theme::CYAN));
                }

                ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                    let (label, tip) = if shader.category.is_generator() {
                        ("»", "Use as background, keep the rest")
                    } else if shader.category.is_surface() {
                        ("»", "Put on the shape, keep the rest")
                    } else {
                        ("+", "Add to the chain")
                    };
                    if ui.small_button(label).on_hover_text(tip).clicked() {
                        pick = Some(Pick::Stack(index));
                    }
                });
            });
            ui.label(RichText::new(shader.blurb).small().color(theme::MUTED));
        });
    });

    let response = scope.response;
    if pick.is_none() && response.clicked() {
        pick = Some(Pick::Solo(index));
    }

    if response.hovered() {
        ui.ctx().set_cursor_icon(egui::CursorIcon::PointingHand);
    }

    pick
}
