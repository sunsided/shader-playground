//! Scene depth for post effects that run in the canvas stage: after the meshes are drawn, a
//! custom pass reads the depth buffer and writes every pixel's view-space position into a
//! texture the effects get as `source_tex` (`ShaderEffect::with_source`).
//!
//! The toolkit hands depth only to effects in its HDR scene stage, which would put bloom and
//! a tonemap on every material and run before the gallery's chain. Capturing it here keeps
//! depth-aware effects drop-in `ShaderEffect`s that a game can feed the same way.
//!
//! ```mermaid
//! flowchart LR
//!     meshes[meshes write depth] --> pass[capture pass: depth to view-space position]
//!     pass --> tex[Rgba16Float texture] -->|source_tex| effect[depth-aware ShaderEffect]
//! ```

use game_toolkit::prelude::transform::Mat4;
use game_toolkit::prelude::*;

/// The capture shader: a full-screen triangle that loads the depth at its pixel, unprojects
/// it and writes the position relative to the camera (x right, y up, z forward, in world
/// units) with `a = 1`; the empty background gets `z = 10000` and `a = 0`.
const WGSL: &str = r"
struct Capture {
    inv_view_proj: mat4x4<f32>,
    eye: vec4<f32>,
    right: vec4<f32>,
    up: vec4<f32>,
    forward: vec4<f32>,
};
@group(0) @binding(0) var depth_tex: texture_2d<f32>;
@group(0) @binding(1) var<uniform> cap: Capture;

@vertex
fn vs_main(@builtin(vertex_index) idx: u32) -> @builtin(position) vec4<f32> {
    let x = f32((idx << 1u) & 2u);
    let y = f32(idx & 2u);
    return vec4<f32>(x * 2.0 - 1.0, 1.0 - y * 2.0, 0.0, 1.0);
}

@fragment
fn fs_main(@builtin(position) pos: vec4<f32>) -> @location(0) vec4<f32> {
    let size = vec2<f32>(textureDimensions(depth_tex));
    let d = textureLoad(depth_tex, vec2<i32>(pos.xy), 0).x;
    if d >= 1.0 {
        return vec4<f32>(0.0, 0.0, 10000.0, 0.0);
    }
    let uv = pos.xy / size;
    let clip = cap.inv_view_proj * vec4<f32>(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0, d, 1.0);
    let rel = clip.xyz / clip.w - cap.eye.xyz;
    return vec4<f32>(dot(rel, cap.right.xyz), dot(rel, cap.up.xyz), dot(rel, cap.forward.xyz), 1.0);
}
";

/// The uniform block of [`WGSL`]'s `Capture`, laid out for WGSL (all 16-byte rows).
#[repr(C)]
#[derive(Copy, Clone, bytemuck::Pod, bytemuck::Zeroable)]
struct Uniform {
    /// Clip to world space for the frame's camera.
    inv_view_proj: Mat4,
    /// Camera position, `w` unused.
    eye: [f32; 4],
    /// Unit camera axes in world space, `w` unused.
    right: [f32; 4],
    /// See `right`.
    up: [f32; 4],
    /// See `right`; points from the eye towards the target.
    forward: [f32; 4],
}

/// The captured positions at one window size.
struct Target {
    /// Size in pixels, equal to the canvas's when captured.
    size: (u32, u32),
    /// The view the capture pass renders into (the registry owns the texture).
    view: wgpu::TextureView,
    /// The same texture as a painter texture, for `ShaderEffect::with_source`.
    id: TextureId,
}

/// The capture pipeline and its output texture.
pub struct DepthCapture {
    /// Full-screen pipeline writing [`FORMAT`] positions.
    pipeline: wgpu::RenderPipeline,
    /// Layout of the per-frame bind group (depth view plus uniform).
    layout: wgpu::BindGroupLayout,
    /// The [`Uniform`] block, rewritten every frame.
    uniform: wgpu::Buffer,
    /// The output, recreated when the window size changes; `None` before the first frame.
    target: Option<Target>,
}

/// Format of the captured positions: filterable, so the toolkit can register it, and with
/// enough precision for a scene of a few dozen world units.
const FORMAT: wgpu::TextureFormat = wgpu::TextureFormat::Rgba16Float;

impl DepthCapture {
    /// Build the pipeline.
    pub fn new(gfx: &Graphics) -> Self {
        let device = gfx.device();
        let module = device.create_shader_module(wgpu::ShaderModuleDescriptor {
            label: Some("depth capture"),
            source: wgpu::ShaderSource::Wgsl(WGSL.into()),
        });
        let layout = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("depth capture"),
            entries: &[
                wgpu::BindGroupLayoutEntry {
                    binding: 0,
                    visibility: wgpu::ShaderStages::FRAGMENT,
                    ty: wgpu::BindingType::Texture {
                        sample_type: wgpu::TextureSampleType::Float { filterable: false },
                        view_dimension: wgpu::TextureViewDimension::D2,
                        multisampled: false,
                    },
                    count: None,
                },
                wgpu::BindGroupLayoutEntry {
                    binding: 1,
                    visibility: wgpu::ShaderStages::FRAGMENT,
                    ty: wgpu::BindingType::Buffer {
                        ty: wgpu::BufferBindingType::Uniform,
                        has_dynamic_offset: false,
                        min_binding_size: None,
                    },
                    count: None,
                },
            ],
        });
        let pipeline_layout = device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
            label: Some("depth capture"),
            bind_group_layouts: &[Some(&layout)],
            immediate_size: 0,
        });
        let pipeline = device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
            label: Some("depth capture"),
            layout: Some(&pipeline_layout),
            vertex: wgpu::VertexState {
                module: &module,
                entry_point: Some("vs_main"),
                compilation_options: wgpu::PipelineCompilationOptions::default(),
                buffers: &[],
            },
            fragment: Some(wgpu::FragmentState {
                module: &module,
                entry_point: Some("fs_main"),
                compilation_options: wgpu::PipelineCompilationOptions::default(),
                targets: &[Some(FORMAT.into())],
            }),
            primitive: wgpu::PrimitiveState::default(),
            depth_stencil: None,
            multisample: wgpu::MultisampleState::default(),
            multiview_mask: None,
            cache: None,
        });
        let uniform = device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("depth capture"),
            size: std::mem::size_of::<Uniform>() as u64,
            usage: wgpu::BufferUsages::UNIFORM | wgpu::BufferUsages::COPY_DST,
            mapped_at_creation: false,
        });

        Self {
            pipeline,
            layout,
            uniform,
            target: None,
        }
    }

    /// The texture holding the positions, sized for the current window, after uploading
    /// this frame's camera; call before the frame begins so effects can bind it.
    pub fn prepare(&mut self, gfx: &mut Graphics) -> TextureId {
        let size = gfx.size();
        if self.target.as_ref().is_none_or(|t| t.size != size) {
            if let Some(old) = self.target.take() {
                gfx.remove_texture(old.id);
            }

            self.target = Some(create_target(gfx, size));
        }

        gfx.queue().write_buffer(
            &self.uniform,
            0,
            bytemuck::bytes_of(&uniform(&gfx.camera3d)),
        );
        self.target
            .as_ref()
            .map_or_else(|| gfx.white_texture(), |t| t.id)
    }

    /// Queue the capture after everything drawn so far in `frame`. Does nothing before
    /// [`Self::prepare`], without a bindable depth buffer, or when the window was resized
    /// since `prepare`.
    pub fn record(&self, gfx: &mut Graphics, frame: &mut Frame) {
        let Some(target) = &self.target else {
            return;
        };

        let (pipeline, layout, uniform) = (
            self.pipeline.clone(),
            self.layout.clone(),
            self.uniform.clone(),
        );
        let (view, size) = (target.view.clone(), target.size);
        frame.custom(gfx, move |pass| {
            let Some(depth) = pass.depth_view else {
                return;
            };

            if pass.size() != [size.0, size.1] {
                return;
            }

            let bind_group = pass.device.create_bind_group(&wgpu::BindGroupDescriptor {
                label: Some("depth capture"),
                layout: &layout,
                entries: &[
                    wgpu::BindGroupEntry {
                        binding: 0,
                        resource: wgpu::BindingResource::TextureView(depth),
                    },
                    wgpu::BindGroupEntry {
                        binding: 1,
                        resource: uniform.as_entire_binding(),
                    },
                ],
            });
            let mut rp = pass.encoder.begin_render_pass(&wgpu::RenderPassDescriptor {
                label: Some("depth capture"),
                color_attachments: &[Some(wgpu::RenderPassColorAttachment {
                    view: &view,
                    depth_slice: None,
                    resolve_target: None,
                    ops: wgpu::Operations {
                        load: wgpu::LoadOp::Clear(wgpu::Color {
                            r: 0.0,
                            g: 0.0,
                            b: 10000.0,
                            a: 0.0,
                        }),
                        store: wgpu::StoreOp::Store,
                    },
                })],
                depth_stencil_attachment: None,
                occlusion_query_set: None,
                timestamp_writes: None,
                multiview_mask: None,
            });
            rp.set_pipeline(&pipeline);
            rp.set_bind_group(0, &bind_group, &[]);
            rp.draw(0..3, 0..1);
        });
    }
}

/// A position texture of `size` pixels, registered with the painter.
fn create_target(gfx: &mut Graphics, size: (u32, u32)) -> Target {
    let texture = gfx.device().create_texture(&wgpu::TextureDescriptor {
        label: Some("depth capture"),
        size: wgpu::Extent3d {
            width: size.0.max(1),
            height: size.1.max(1),
            depth_or_array_layers: 1,
        },
        mip_level_count: 1,
        sample_count: 1,
        dimension: wgpu::TextureDimension::D2,
        format: FORMAT,
        usage: wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::TEXTURE_BINDING,
        view_formats: &[],
    });
    let view = texture.create_view(&wgpu::TextureViewDescriptor::default());
    let id = gfx.register_texture(texture, view.clone(), Some("depth capture"));
    Target { size, view, id }
}

/// The capture uniform for `camera`: its inverse view-projection and orthonormal axes.
fn uniform(camera: &Camera3D) -> Uniform {
    let view_proj = Camera::view_proj(camera);
    let inv_view_proj = transform::inverse(&view_proj).unwrap_or([[0.0; 4]; 4]);
    let forward = normalize(sub(camera.target, camera.eye));
    let right = normalize(cross(forward, camera.up));
    let up = cross(right, forward);
    let row = |v: [f32; 3]| [v[0], v[1], v[2], 0.0];
    Uniform {
        inv_view_proj,
        eye: row(camera.eye),
        right: row(right),
        up: row(up),
        forward: row(forward),
    }
}

/// `a - b`.
fn sub(a: [f32; 3], b: [f32; 3]) -> [f32; 3] {
    [a[0] - b[0], a[1] - b[1], a[2] - b[2]]
}

/// The cross product `a × b`.
fn cross(a: [f32; 3], b: [f32; 3]) -> [f32; 3] {
    [
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    ]
}

/// `v` scaled to unit length; zero stays zero.
fn normalize(v: [f32; 3]) -> [f32; 3] {
    let len = (v[0] * v[0] + v[1] * v[1] + v[2] * v[2]).sqrt();
    if len > 0.0 {
        [v[0] / len, v[1] / len, v[2] / len]
    } else {
        v
    }
}
