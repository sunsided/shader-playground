//! The "copy as Rust" export: game-toolkit code that loads a shader with the values
//! currently on the sliders.

use std::fmt::Write as _;

use crate::catalog::{ParamBlock, Shader};

/// Rust for a game using `shader` with `values`.
#[must_use]
pub fn rust(shader: &Shader, values: &ParamBlock) -> String {
    if shader.category.is_surface() {
        surface(shader, values)
    } else {
        effect(shader, values)
    }
}

/// A surface shader: the `create_material` call and a `mesh_ex` draw carrying the slider
/// values as instance params.
fn surface(shader: &Shader, values: &ParamBlock) -> String {
    let konst = shader.id.to_uppercase();
    let lanes = (0..4)
        .map(|i| match shader.params.get(i) {
            Some(_) => format!("{:?}", values[i]),
            None => "0.0".to_owned(),
        })
        .collect::<Vec<_>>()
        .join(", ");
    let names = shader
        .params
        .iter()
        .map(|p| p.name)
        .collect::<Vec<_>>()
        .join(", ");
    let blend = if shader.transparent {
        "\n    .with_blend(MaterialBlend::Transparent)"
    } else {
        ""
    };

    let mut out = String::new();
    let _ = writeln!(
        out,
        "// Copy shaders/{}/{}.wgsl next to this file.",
        shader.category.dir(),
        shader.id
    );
    let _ = writeln!(
        out,
        "// Needs a depth buffer: AppConfig {{ depth_format: Some(wgpu::TextureFormat::Depth32Float), .. }}"
    );
    let _ = writeln!(
        out,
        "const {konst}_WGSL: &str = include_str!(\"{}.wgsl\");\n",
        shader.id
    );
    let _ = writeln!(out, "// Once, in init:");
    let _ = writeln!(
        out,
        "let material = ctx.gfx.create_material(&MaterialDesc::new(\"{}\", {konst}_WGSL){blend});\n",
        shader.id
    );
    let _ = writeln!(out, "// Every frame; params are [{names}]:");
    let _ = writeln!(
        out,
        "let instance = MeshInstance::new(model, [1.0; 4]).with_params([{lanes}]);"
    );
    let _ = writeln!(out, "painter.mesh_ex(mesh, instance, material);");
    out
}

/// A post effect: the `#[repr(C)]` params struct, the `include_str!` and the
/// `add_post_effect` call.
fn effect(shader: &Shader, values: &ParamBlock) -> String {
    let ty = type_name(shader.id);
    let konst = shader.id.to_uppercase();
    let fields = shader.params.len();
    // WGSL uniform structs must be a multiple of 16 bytes; mirror the padding.
    let pad = fields.next_multiple_of(4) - fields;

    let mut out = String::new();
    let dir = shader.category.dir();
    let _ = writeln!(
        out,
        "// Copy shaders/{dir}/{}.wgsl next to this file.",
        shader.id
    );
    if shader.category.is_generator() {
        let _ = writeln!(
            out,
            "// Background: clear with alpha 0 (painter.clear([0.0; 4])); what you draw stays on top."
        );
    }
    let _ = writeln!(
        out,
        "const {konst}_WGSL: &str = include_str!(\"{}.wgsl\");\n",
        shader.id
    );
    let _ = writeln!(out, "/// Mirrors `Params` in {}.wgsl.", shader.id);
    let _ = writeln!(out, "#[repr(C)]");
    let _ = writeln!(
        out,
        "#[derive(Copy, Clone, bytemuck::Pod, bytemuck::Zeroable)]"
    );
    let _ = writeln!(out, "struct {ty} {{");
    for param in shader.params {
        let _ = writeln!(out, "    {}: f32,", param.name);
    }

    if pad > 0 {
        let _ = writeln!(out, "    _pad: [f32; {pad}],");
    }

    let _ = writeln!(out, "}}\n");
    let _ = writeln!(out, "let params = {ty} {{");
    for (param, value) in shader.params.iter().zip(values) {
        let _ = writeln!(out, "    {}: {value:?},", param.name);
    }

    if pad > 0 {
        let _ = writeln!(out, "    _pad: [0.0; {pad}],");
    }

    let _ = writeln!(out, "}};");
    let history = if shader.history {
        "\n    .with_history()"
    } else {
        ""
    };
    let _ = writeln!(
        out,
        "let effect = ShaderEffect::with_params(&ctx.gfx, \"{}\", {konst}_WGSL, &params){history};",
        shader.id
    );
    if super::reads_depth(shader.wgsl) {
        let _ = writeln!(
            out,
            "// Reads the scene depth: bind a texture of view-space positions (xyz, a = 1 where\n\
             // geometry is), e.g. from the gallery's src/depth.rs, with\n\
             // `let effect = effect.with_source(positions);` Without it, a screen-space fallback runs."
        );
    }

    let _ = writeln!(
        out,
        "let id = ctx.gfx.add_post_effect(PostStage::Canvas, effect);"
    );
    let _ = writeln!(
        out,
        "// Later: ctx.gfx.post_effect_mut::<ShaderEffect>(id).unwrap().set_params(&params);"
    );
    out
}

/// `digital_rain` to `DigitalRainParams`.
fn type_name(id: &str) -> String {
    let mut name: String = id
        .split('_')
        .map(|word| {
            let mut chars = word.chars();
            chars
                .next()
                .map(|c| c.to_ascii_uppercase().to_string() + chars.as_str())
                .unwrap_or_default()
        })
        .collect();
    name.push_str("Params");
    name
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::catalog::CATALOG;

    /// Padding brings every exported struct to a multiple of 16 bytes.
    #[test]
    fn exported_structs_are_padded() {
        for shader in CATALOG.iter().filter(|s| !s.category.is_surface()) {
            let code = rust(shader, &shader.defaults());
            let fields = shader.params.len()
                + code
                    .find("_pad: [f32; ")
                    .map_or(0, |i| usize::from(code.as_bytes()[i + 12] - b'0'));
            assert_eq!(fields % 4, 0, "{}", shader.id);
        }
    }

    /// Snake case ids become upper camel case type names.
    #[test]
    fn type_names() {
        assert_eq!(type_name("digital_rain"), "DigitalRainParams");
        assert_eq!(type_name("fire"), "FireParams");
    }
}
