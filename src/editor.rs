//! Live WGSL editing. An edit is compiled inside a wgpu validation error scope, so a typo
//! reports an error in the panel instead of taking the device down, and the chain only
//! switches to the new source once the GPU has accepted it.
//!
//! Post effects are probed by building a throwaway `ShaderEffect`. Surface materials cannot
//! be removed once created, so they are probed by compiling `MATERIAL_WGSL` plus the edit as
//! a bare shader module; the material itself is only created after that passed.
//!
//! Natively the scope resolves at once; in the browser WebGPU answers asynchronously, so the
//! result is polled once per frame with a no-op waker.

use std::future::Future;
use std::pin::Pin;
use std::task::{Context as TaskContext, Poll, Waker};

use game_toolkit::prelude::*;

use crate::catalog::CATALOG;
use crate::chain::{Chain, build_effect};

/// The pending result of a validation error scope: `Some` holds the error.
type ScopeResult = Pin<Box<dyn Future<Output = Option<wgpu::Error>>>>;

/// Outcome of the last compile, for the status line.
#[derive(Clone, Debug, Default)]
pub enum Status {
    /// Nothing compiled since the shader was opened.
    #[default]
    Idle,
    /// Waiting for the GPU's verdict.
    Compiling,
    /// The edit compiled and is running.
    Applied,
    /// The edit was rejected; the previous source keeps running.
    Failed(String),
}

/// A compile waiting for its error scope to resolve.
struct Pending {
    /// Catalog index the source belongs to.
    shader: usize,
    /// The source being checked.
    wgsl: String,
    /// The error scope's verdict.
    result: ScopeResult,
}

/// Text buffer and compile state of the code panel.
#[derive(Default)]
pub struct Editor {
    /// Catalog index of the shader in the buffer, `None` before the first focus.
    pub shader: Option<usize>,
    /// The text being edited.
    pub text: String,
    /// Result of the last compile.
    pub status: Status,
    /// The panel asked for a compile; [`Editor::update`] runs it, as it needs the GPU.
    pub compile_requested: bool,
    /// Compile in flight, if any.
    pending: Option<Pending>,
}

impl Editor {
    /// Load `shader`'s current source into the buffer, unless it is already open.
    pub fn open(&mut self, shader: usize, chain: &Chain) {
        if self.shader == Some(shader) {
            return;
        }

        self.shader = Some(shader);
        chain.wgsl(shader).clone_into(&mut self.text);
        self.status = Status::Idle;
    }

    /// Whether the buffer differs from what the shader runs.
    #[must_use]
    pub fn is_modified(&self, chain: &Chain) -> bool {
        self.shader.is_some_and(|s| chain.wgsl(s) != self.text)
    }

    /// Start a requested compile and collect a finished one.
    pub fn update(&mut self, gfx: &Graphics, chain: &mut Chain) {
        if std::mem::take(&mut self.compile_requested) {
            self.start(gfx, chain);
        }

        self.poll(chain);
    }

    /// Compile the buffer inside a validation error scope. The probe is dropped; the chain or
    /// the showcase builds the real thing once the scope comes back clean.
    fn start(&mut self, gfx: &Graphics, chain: &Chain) {
        let Some(shader) = self.shader else {
            return;
        };

        let scope = gfx.device().push_error_scope(wgpu::ErrorFilter::Validation);
        if CATALOG[shader].category.is_surface() {
            drop(
                gfx.device()
                    .create_shader_module(wgpu::ShaderModuleDescriptor {
                        label: Some(CATALOG[shader].id),
                        source: wgpu::ShaderSource::Wgsl(
                            format!("{MATERIAL_WGSL}{}", self.text).into(),
                        ),
                    }),
            );
        } else {
            drop(build_effect(gfx, shader, &self.text, &chain.values[shader]));
        }

        self.pending = Some(Pending {
            shader,
            wgsl: self.text.clone(),
            result: Box::pin(scope.pop()),
        });
        self.status = Status::Compiling;
    }

    /// Check the pending scope once; on success hand the source to the chain.
    fn poll(&mut self, chain: &mut Chain) {
        let Some(pending) = &mut self.pending else {
            return;
        };

        let mut cx = TaskContext::from_waker(Waker::noop());
        let Poll::Ready(error) = pending.result.as_mut().poll(&mut cx) else {
            return;
        };

        let Pending { shader, wgsl, .. } = self.pending.take().expect("checked above");
        self.status = if let Some(error) = error {
            Status::Failed(error.to_string())
        } else {
            chain.set_wgsl(shader, Some(wgsl));
            Status::Applied
        };
    }

    /// Restore the shader's built-in source, in the buffer and the chain.
    pub fn revert(&mut self, chain: &mut Chain) {
        let Some(shader) = self.shader else {
            return;
        };

        chain.set_wgsl(shader, None);
        chain.wgsl(shader).clone_into(&mut self.text);
        self.status = Status::Idle;
    }
}
