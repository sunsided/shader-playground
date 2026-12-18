//! The "copy as Rust" export: game-toolkit code that loads a shader with the values
//! currently on the sliders.

use std::fmt::Write as _;

use crate::catalog::{ParamBlock, Shader};

/// Rust for a game using `shader` with `values`: the `#[repr(C)]` params struct, the
/// `include_str!` and the `add_post_effect` call.
#[must_use]
pub fn rust(shader: &Shader, values: &ParamBlock) -> String {
    let ty = type_name(shader.id);
    let konst = shader.id.to_uppercase();
    let fields = shader.params.len();
    // WGSL uniform structs must be a multiple of 16 bytes; mirror the padding.
    let pad = fields.next_multiple_of(4) - fields;

    let mut out = String::new();
    let dir = if shader.category.is_generator() {
        "generators"
    } else {
        "filters"
    };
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
        for shader in CATALOG {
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
