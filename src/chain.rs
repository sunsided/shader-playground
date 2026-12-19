//! The live effect chain: which shaders run, in which order, with which values.
//!
//! The chain owns every [`ShaderEffect`] it registers with [`Graphics`]. Any structural
//! change (source, order, enabling, an edited shader) marks it dirty, and the next
//! [`Chain::sync`] tears the old effects down and adds the new ones in order. Slider changes
//! only re-upload parameter blocks.
//!
//! A surface shader is not a post effect: it is drawn as a mesh material before the chain
//! runs, so backgrounds composite behind it and filters apply on top.
//!
//! ```mermaid
//! flowchart LR
//!     mesh[surface on a mesh] --> src
//!     scene[Painter demo scene] --> src{source}
//!     src -->|None| f1[filter 1]
//!     src -->|Some generator| gen[background shader] --> f1
//!     f1 --> f2[filter 2] --> dots[...] --> window
//!     depth[captured depth] -.->|source_tex| f1
//! ```

use game_toolkit::prelude::*;

use crate::catalog::{CATALOG, ParamBlock, Shader};

/// One filter in the chain.
#[derive(Copy, Clone, Debug)]
pub struct Layer {
    /// Index into [`CATALOG`].
    pub shader: usize,
    /// Skipped when `false`, but kept in place.
    pub enabled: bool,
}

/// Source, filters and per-shader state.
pub struct Chain {
    /// Background shader (index into [`CATALOG`]), or `None` for the painter demo scene.
    pub source: Option<usize>,
    /// Filters applied after the source, first to last.
    pub filters: Vec<Layer>,
    /// Surface shader drawn on the inspector's shape (index into [`CATALOG`]), if any.
    pub surface: Option<usize>,
    /// Current parameter block of every catalog shader, indexed like [`CATALOG`]. Kept while
    /// a shader is out of the chain, so values survive swapping back and forth.
    pub values: Vec<ParamBlock>,
    /// WGSL that replaced a shader's built-in source after a successful edit, indexed like
    /// [`CATALOG`].
    edited: Vec<Option<String>>,
    /// Effects currently registered with [`Graphics`]: catalog index and handle, in order.
    live: Vec<(usize, PostEffectId)>,
    /// `live` no longer matches `source` and `filters`.
    dirty: bool,
    /// The captured scene positions that depth-aware filters bind as `source_tex`, while a
    /// 3D stage is drawn; see [`crate::depth`].
    depth: Option<TextureId>,
}

impl Chain {
    /// A chain with the first background running and every shader at its defaults.
    #[must_use]
    pub fn new() -> Self {
        Self {
            source: CATALOG.iter().position(|s| s.category.is_generator()),
            filters: Vec::new(),
            surface: None,
            values: CATALOG.iter().map(Shader::defaults).collect(),
            edited: vec![None; CATALOG.len()],
            live: Vec::new(),
            dirty: true,
            depth: None,
        }
    }

    /// The WGSL a shader currently runs: its edited source if any, else the built-in one.
    #[must_use]
    pub fn wgsl(&self, shader: usize) -> &str {
        self.edited[shader]
            .as_deref()
            .unwrap_or(CATALOG[shader].wgsl)
    }

    /// Whether `shader` runs an edited source.
    #[must_use]
    pub fn is_edited(&self, shader: usize) -> bool {
        self.edited[shader].is_some()
    }

    /// Replace a shader's source (`None` restores the built-in one) and rebuild.
    pub fn set_wgsl(&mut self, shader: usize, wgsl: Option<String>) {
        self.edited[shader] = wgsl;
        self.dirty = true;
    }

    /// Whether `shader` is the source, the surface or one of the filters.
    #[must_use]
    pub fn contains(&self, shader: usize) -> bool {
        self.source == Some(shader)
            || self.surface == Some(shader)
            || self.filters.iter().any(|l| l.shader == shader)
    }

    /// Show `shader` on its own: a background replaces the source and drops the surface; a
    /// surface replaces the surface over the current source; a filter becomes the only
    /// filter. Filters are cleared in every case.
    pub fn solo(&mut self, shader: usize) {
        let category = CATALOG[shader].category;
        self.filters.clear();
        if category.is_generator() {
            self.surface = None;
        }

        self.push(shader);
    }

    /// Add `shader` to the chain: a background becomes the source, a surface the surface, a
    /// filter is appended.
    pub fn push(&mut self, shader: usize) {
        let category = CATALOG[shader].category;
        if category.is_generator() {
            self.source = Some(shader);
        } else if category.is_surface() {
            self.surface = Some(shader);
        } else {
            self.filters.push(Layer {
                shader,
                enabled: true,
            });
        }

        self.dirty = true;
    }

    /// Record that `source` or `filters` were edited in place.
    pub fn mark_dirty(&mut self) {
        self.dirty = true;
    }

    /// Hand depth-aware filters the captured scene positions, or `None` without a 3D stage
    /// (they then fall back to a screen-space look). Rebuilds when it changes.
    pub fn set_depth(&mut self, depth: Option<TextureId>) {
        if self.depth != depth {
            self.depth = depth;
            self.dirty = true;
        }
    }

    /// Bring the registered effects in line with the chain and upload this frame's
    /// parameter blocks.
    pub fn sync(&mut self, gfx: &mut Graphics) {
        if self.dirty {
            self.rebuild(gfx);
        }

        for &(shader, id) in &self.live {
            if let Some(effect) = gfx.post_effect_mut::<ShaderEffect>(id) {
                effect.set_params(&self.values[shader]);
            }
        }
    }

    /// Remove every live effect and register the source and enabled filters, in order.
    fn rebuild(&mut self, gfx: &mut Graphics) {
        for (_, id) in self.live.drain(..) {
            gfx.remove_post_effect(id);
        }

        let order = self
            .source
            .into_iter()
            .chain(self.filters.iter().filter(|l| l.enabled).map(|l| l.shader))
            .collect::<Vec<_>>();
        for shader in order {
            let wgsl = self.wgsl(shader);
            let mut effect = build_effect(gfx, shader, wgsl, &self.values[shader]);
            if let Some(depth) = self.depth.filter(|_| crate::gallery::reads_depth(wgsl)) {
                effect = effect.with_source(depth);
            }

            self.live
                .push((shader, gfx.add_post_effect(PostStage::Canvas, effect)));
        }

        self.dirty = false;
    }
}

/// Compile `wgsl` as catalog shader `shader`, the way a game would: `with_params`, plus
/// `with_history` when the shader reads the previous frame.
#[must_use]
pub fn build_effect(
    gfx: &Graphics,
    shader: usize,
    wgsl: &str,
    values: &ParamBlock,
) -> ShaderEffect {
    let entry = &CATALOG[shader];
    let effect = ShaderEffect::with_params(gfx, entry.id, wgsl, values);
    if entry.history {
        effect.with_history()
    } else {
        effect
    }
}
