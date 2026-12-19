//! The right panel: the running chain, the focused shader's sliders, and its code.

use game_toolkit::prelude::egui::{self, Key, Modifiers, RichText};

use super::{Gallery, snippet, theme};
use crate::catalog::CATALOG;
use crate::editor::Status;
use crate::geometry::Shape;

/// Draw the inspector panel contents.
pub fn show(ui: &mut egui::Ui, gallery: &mut Gallery, fps: f32) {
    ui.horizontal(|ui| {
        theme::section(ui, "Chain");
        ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
            ui.label(
                RichText::new(format!("{fps:.0} fps"))
                    .small()
                    .color(theme::MUTED),
            );
        });
    });
    chain(ui, gallery);
    ui.separator();
    params(ui, gallery);
    ui.separator();
    code(ui, gallery);
}

/// Source row and the filter list with enable, reorder and remove controls.
fn chain(ui: &mut egui::Ui, gallery: &mut Gallery) {
    ui.horizontal(|ui| {
        ui.label(RichText::new("source").small().color(theme::MUTED));
        let name = gallery.chain.source.map_or(
            if gallery.diorama {
                "3D diorama"
            } else {
                "Demo scene"
            },
            |s| CATALOG[s].name,
        );
        if ui
            .selectable_label(
                gallery.chain.source.is_some_and(|s| s == gallery.focus),
                name,
            )
            .clicked()
            && let Some(source) = gallery.chain.source
        {
            gallery.focus(source);
        }

        if gallery.chain.source.is_some()
            && ui
                .small_button("use scene")
                .on_hover_text("Run the filters over the painter demo scene")
                .clicked()
        {
            gallery.chain.source = None;
            gallery.chain.mark_dirty();
        }

        if gallery.chain.surface.is_none() {
            ui.checkbox(&mut gallery.diorama, "3D").on_hover_text(
                "Stage the 3D block diorama (real depth, for depth-aware filters) instead of \
                 the 2D demo scene; drag on the stage to orbit",
            );
        }

        let has_camera = gallery
            .chain
            .source
            .is_some_and(|s| CATALOG[s].params.iter().any(|p| p.name == "yaw"));
        if has_camera && gallery.chain.surface.is_none() {
            ui.checkbox(&mut gallery.spin, "spin").on_hover_text(
                "Its yaw and pitch follow the camera: drag on the stage to look around",
            );
        }
    });
    surface(ui, gallery);

    if gallery.chain.filters.is_empty() {
        ui.label(
            RichText::new("No filters. Click one in the gallery, or + to stack several.")
                .small()
                .color(theme::MUTED),
        );
        return;
    }

    let mut action = None;
    let count = gallery.chain.filters.len();
    for (i, layer) in gallery.chain.filters.iter_mut().enumerate() {
        ui.horizontal(|ui| {
            if ui.checkbox(&mut layer.enabled, "").changed() {
                action = Some(Row::Toggled);
            }

            let name = CATALOG[layer.shader].name;
            if ui
                .selectable_label(gallery.focus == layer.shader, format!("{}. {name}", i + 1))
                .clicked()
            {
                action = Some(Row::Focus(layer.shader));
            }

            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                if ui.small_button("×").on_hover_text("Remove").clicked() {
                    action = Some(Row::Remove(i));
                }

                if ui
                    .add_enabled(i + 1 < count, egui::Button::new("down").small())
                    .clicked()
                {
                    action = Some(Row::Swap(i, i + 1));
                }

                if ui
                    .add_enabled(i > 0, egui::Button::new("up").small())
                    .clicked()
                {
                    action = Some(Row::Swap(i - 1, i));
                }
            });
        });
    }

    apply_row(gallery, action);
}

/// The surface row: which material is on the stage, the shape it is drawn on, and spin.
fn surface(ui: &mut egui::Ui, gallery: &mut Gallery) {
    let Some(shader) = gallery.chain.surface else {
        return;
    };

    ui.horizontal(|ui| {
        ui.label(RichText::new("surface").small().color(theme::MUTED));
        if ui
            .selectable_label(gallery.focus == shader, CATALOG[shader].name)
            .clicked()
        {
            gallery.focus(shader);
        }

        if ui
            .small_button("×")
            .on_hover_text("Remove the surface")
            .clicked()
        {
            gallery.chain.surface = None;
        }
    });
    ui.horizontal(|ui| {
        ui.label(RichText::new("shape").small().color(theme::MUTED));
        for shape in Shape::ALL {
            ui.selectable_value(&mut gallery.shape, shape, shape.label());
        }

        ui.checkbox(&mut gallery.spin, "spin")
            .on_hover_text("Drag on the stage to orbit, scroll to zoom");
    });
}

/// A change requested from one filter row.
#[derive(Copy, Clone)]
enum Row {
    /// The enable checkbox flipped.
    Toggled,
    /// Show this shader's sliders and code.
    Focus(usize),
    /// Drop the filter at this position.
    Remove(usize),
    /// Exchange two neighbouring filters.
    Swap(usize, usize),
}

/// Carry out a [`Row`] action after the list was drawn.
fn apply_row(gallery: &mut Gallery, action: Option<Row>) {
    match action {
        Some(Row::Toggled) => gallery.chain.mark_dirty(),
        Some(Row::Focus(shader)) => gallery.focus(shader),
        Some(Row::Remove(i)) => {
            gallery.chain.filters.remove(i);
            gallery.chain.mark_dirty();
        }
        Some(Row::Swap(a, b)) => {
            gallery.chain.filters.swap(a, b);
            gallery.chain.mark_dirty();
        }
        None => {}
    }
}

/// Sliders for the focused shader.
fn params(ui: &mut egui::Ui, gallery: &mut Gallery) {
    let shader = &CATALOG[gallery.focus];
    ui.horizontal(|ui| {
        theme::section(ui, shader.name);
        ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
            if ui.small_button("reset").clicked() {
                gallery.chain.values[gallery.focus] = shader.defaults();
            }
        });
    });

    if !gallery.chain.contains(gallery.focus) {
        ui.label(
            RichText::new("Not in the chain: click its card to see it.")
                .small()
                .color(theme::MUTED),
        );
    }

    let values = &mut gallery.chain.values[gallery.focus];
    egui::Grid::new("params")
        .num_columns(2)
        .spacing([10.0, 6.0])
        .show(ui, |ui| {
            for (param, value) in shader.params.iter().zip(values.iter_mut()) {
                ui.label(RichText::new(param.name).monospace().color(theme::MUTED));
                ui.add(egui::Slider::new(value, param.min..=param.max));
                ui.end_row();
            }
        });
}

/// Status, actions and the WGSL editor for the focused shader.
fn code(ui: &mut egui::Ui, gallery: &mut Gallery) {
    ui.horizontal(|ui| {
        theme::section(ui, "WGSL");
        ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
            status(ui, gallery);
        });
    });
    code_actions(ui, gallery);

    if let Status::Failed(error) = &gallery.editor.status {
        egui::ScrollArea::vertical()
            .id_salt("error")
            .max_height(90.0)
            .show(ui, |ui| {
                ui.label(
                    RichText::new(error)
                        .small()
                        .monospace()
                        .color(ui.visuals().error_fg_color),
                );
            });
    }

    if ui.input_mut(|i| i.consume_key(Modifiers::COMMAND, Key::Enter)) {
        gallery.editor.compile_requested = true;
    }

    let theme = egui_extras::syntax_highlighting::CodeTheme::from_style(ui.style());
    let mut layouter = |ui: &egui::Ui, text: &dyn egui::TextBuffer, wrap: f32| {
        let mut job = egui_extras::syntax_highlighting::highlight(
            ui.ctx(),
            ui.style(),
            &theme,
            text.as_str(),
            "rs",
        );
        job.wrap.max_width = wrap;
        ui.fonts_mut(|f| f.layout_job(job))
    };
    egui::ScrollArea::both()
        .id_salt("code")
        .auto_shrink(false)
        .show(ui, |ui| {
            ui.add(
                egui::TextEdit::multiline(&mut gallery.editor.text)
                    .code_editor()
                    .desired_width(f32::INFINITY)
                    .desired_rows(30)
                    .layouter(&mut layouter),
            );
        });
}

/// Compile state, right-aligned in the WGSL heading.
fn status(ui: &mut egui::Ui, gallery: &Gallery) {
    let (text, color) = match &gallery.editor.status {
        Status::Idle if gallery.editor.is_modified(&gallery.chain) => ("modified", theme::ACCENT),
        Status::Idle if gallery.chain.is_edited(gallery.focus) => ("edited", theme::CYAN),
        Status::Idle => ("built-in", theme::MUTED),
        Status::Compiling => ("compiling…", theme::MUTED),
        Status::Applied => ("running", theme::CYAN),
        Status::Failed(_) => ("error", ui.visuals().error_fg_color),
    };
    ui.label(RichText::new(text).small().color(color));
}

/// Apply, revert and the two copy buttons.
fn code_actions(ui: &mut egui::Ui, gallery: &mut Gallery) {
    ui.horizontal_wrapped(|ui| {
        if ui
            .button("Apply")
            .on_hover_text("Compile and run (Ctrl+Enter)")
            .clicked()
        {
            gallery.editor.compile_requested = true;
        }

        if ui
            .button("Revert")
            .on_hover_text("Back to the built-in source")
            .clicked()
        {
            gallery.editor.revert(&mut gallery.chain);
        }

        if ui.button("Copy WGSL").clicked() {
            copy(ui, gallery.editor.text.clone());
        }

        if ui
            .button("Copy Rust")
            .on_hover_text("game-toolkit code with the current slider values")
            .clicked()
        {
            let shader = &CATALOG[gallery.focus];
            copy(
                ui,
                snippet::rust(shader, &gallery.chain.values[gallery.focus]),
            );
        }
    });
}

/// Put `text` on the system clipboard. On the web egui-winit only keeps copies inside the
/// app, so the browser's async clipboard API is used there too.
fn copy(ui: &egui::Ui, text: String) {
    #[cfg(target_arch = "wasm32")]
    if let Some(window) = web_sys::window() {
        // The promise is fire-and-forget: a refused copy only means nothing lands outside.
        drop(window.navigator().clipboard().write_text(&text));
    }

    ui.ctx().copy_text(text);
}
