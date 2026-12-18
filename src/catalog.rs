//! The shader catalog: every effect the gallery knows, with its WGSL source and the
//! sliders for its parameter block.
//!
//! Each `.wgsl` file under `shaders/` is a complete [`ShaderEffect`] body. It uses the
//! toolkit's post prelude (`VsOut`, `input_tex`, `post`, ...) and declares
//! `@group(1) @binding(0) var<uniform> params: Params;`, where `Params` is a struct of up to
//! [`MAX_PARAMS`] `f32` fields in the order of [`Shader::params`]. A game copies the file
//! and mirrors `Params` in a `#[repr(C)]` Rust struct, padded to a multiple of 16 bytes.
//!
//! Backgrounds composite under the game's drawing by its alpha: clear with alpha 0 and
//! whatever the game draws stays on top of the shader.
//!
//! [`ShaderEffect`]: game_toolkit::prelude::ShaderEffect

/// Most `f32` parameters a shader may declare; the gallery uploads this many floats.
pub const MAX_PARAMS: usize = 16;

/// A shader's parameter block as the gallery uploads it: the first `params.len()`
/// floats are the declared fields, the rest padding. 64 bytes, a valid uniform size.
pub type ParamBlock = [f32; MAX_PARAMS];

/// What a shader does with its input, which decides where it can sit in the chain.
#[derive(Copy, Clone, Debug, PartialEq, Eq)]
pub enum Category {
    /// Procedural image that ignores its input: a level background or title screen.
    Background,
    /// Camera and lens imitation: distortion, film, light.
    Lens,
    /// Rewrites the look of the image: cel shading, print, painting, pixel art.
    Stylize,
    /// Moves pixels around: waves, shock rings, glitches, feedback.
    Distort,
    /// Changes colour only: grading and false colour.
    Color,
}

impl Category {
    /// Every category, in the order the gallery lists them.
    pub const ALL: [Self; 5] = [
        Self::Background,
        Self::Lens,
        Self::Stylize,
        Self::Distort,
        Self::Color,
    ];

    /// Heading shown in the gallery list.
    #[must_use]
    pub fn label(self) -> &'static str {
        match self {
            Self::Background => "Backgrounds",
            Self::Lens => "Lens & light",
            Self::Stylize => "Stylize",
            Self::Distort => "Distort",
            Self::Color => "Colour",
        }
    }

    /// Whether shaders of this category generate an image instead of filtering one.
    #[must_use]
    pub fn is_generator(self) -> bool {
        self == Self::Background
    }
}

/// One slider: a named `f32` field of the shader's `Params` struct.
#[derive(Copy, Clone, Debug)]
pub struct Param {
    /// Field name, as written in the WGSL `Params` struct.
    pub name: &'static str,
    /// Lower slider bound.
    pub min: f32,
    /// Upper slider bound.
    pub max: f32,
    /// Starting value; also what "reset" restores.
    pub default: f32,
}

/// Shorthand for a [`Param`] in the [`CATALOG`] table.
const fn p(name: &'static str, min: f32, max: f32, default: f32) -> Param {
    Param {
        name,
        min,
        max,
        default,
    }
}

/// One gallery entry.
#[derive(Debug)]
pub struct Shader {
    /// Display name.
    pub name: &'static str,
    /// File stem under `shaders/<kind>/`, used for labels and copied snippets.
    pub id: &'static str,
    /// Where the gallery lists it and how it chains.
    pub category: Category,
    /// One-line description for the gallery card.
    pub blurb: &'static str,
    /// The WGSL body handed to `ShaderEffect::with_params`.
    pub wgsl: &'static str,
    /// The `Params` fields, in declaration order. Never more than [`MAX_PARAMS`].
    pub params: &'static [Param],
    /// Needs `ShaderEffect::with_history` (reads `history_tex`).
    pub history: bool,
}

impl Shader {
    /// The parameter block with every field at its default.
    #[must_use]
    pub fn defaults(&self) -> ParamBlock {
        let mut block = [0.0; MAX_PARAMS];
        for (slot, param) in block.iter_mut().zip(self.params) {
            *slot = param.default;
        }

        block
    }
}

/// Declares a [`Shader`] whose source is `shaders/<dir>/<id>.wgsl`.
macro_rules! shader {
    ($dir:literal, $id:literal, $name:literal, $cat:ident, $blurb:literal, [$($param:expr),* $(,)?] $(, $history:literal)?) => {
        Shader {
            name: $name,
            id: $id,
            category: Category::$cat,
            blurb: $blurb,
            wgsl: include_str!(concat!("../shaders/", $dir, "/", $id, ".wgsl")),
            params: &[$($param),*],
            history: false $(|| $history)?,
        }
    };
}

/// Every shader in the gallery, grouped by category.
pub static CATALOG: &[Shader] = &[
    shader!(
        "generators",
        "synthwave",
        "Synthwave",
        Background,
        "Striped sun over an endless neon grid.",
        [
            p("speed", 0.0, 4.0, 1.0),
            p("sun_size", 0.1, 0.5, 0.28),
            p("grid_glow", 0.0, 3.0, 1.2),
            p("horizon", 0.2, 0.7, 0.42)
        ]
    ),
    shader!(
        "generators",
        "nebula",
        "Nebula",
        Background,
        "Self-warped fractal noise and twinkling stars.",
        [
            p("speed", 0.0, 4.0, 1.0),
            p("warp", 0.0, 8.0, 4.0),
            p("zoom", 0.5, 8.0, 3.0),
            p("stars", 0.0, 2.0, 1.0)
        ]
    ),
    shader!(
        "generators",
        "aurora",
        "Aurora",
        Background,
        "Northern lights over a mountain ridge.",
        [
            p("speed", 0.0, 4.0, 1.0),
            p("intensity", 0.0, 3.0, 1.2),
            p("curtains", 1.0, 6.0, 4.0),
            p("hue", -1.0, 1.0, 0.0)
        ]
    ),
    shader!(
        "generators",
        "metaballs",
        "Metaballs",
        Background,
        "Ray-marched blobs melting into each other.",
        [
            p("speed", 0.0, 3.0, 0.8),
            p("blend", 0.05, 1.0, 0.45),
            p("count", 2.0, 10.0, 6.0),
            p("hue", 0.0, 1.0, 0.55)
        ]
    ),
    shader!(
        "generators",
        "hyperspace",
        "Hyperspace",
        Background,
        "Stars streaking past at warp speed.",
        [
            p("speed", 0.0, 4.0, 1.0),
            p("density", 0.1, 3.0, 1.0),
            p("streak", 0.0, 4.0, 1.5),
            p("tint", 0.0, 1.0, 0.5)
        ]
    ),
    shader!(
        "generators",
        "voronoi",
        "Neon cells",
        Background,
        "Animated Voronoi cells with glowing borders.",
        [
            p("speed", 0.0, 4.0, 0.8),
            p("scale", 2.0, 20.0, 7.0),
            p("glow", 0.0, 3.0, 1.0),
            p("fill", 0.0, 2.0, 1.0)
        ]
    ),
    shader!(
        "generators",
        "fire",
        "Fire",
        Background,
        "Turbulent flames on a black-body ramp.",
        [
            p("speed", 0.0, 4.0, 1.0),
            p("height", 0.2, 1.5, 0.8),
            p("turbulence", 0.0, 4.0, 1.5),
            p("heat", 0.3, 3.0, 1.3)
        ]
    ),
    shader!(
        "generators",
        "tunnel",
        "Hex tunnel",
        Background,
        "Endless glowing tube of hexagon tiles.",
        [
            p("speed", 0.0, 4.0, 1.0),
            p("twist", -10.0, 10.0, 2.0),
            p("tiles", 3.0, 24.0, 10.0),
            p("fog", 0.0, 4.0, 1.0)
        ]
    ),
    shader!(
        "generators",
        "caustics",
        "Caustics",
        Background,
        "Rippling light on a pool floor.",
        [
            p("speed", 0.0, 4.0, 1.0),
            p("scale", 1.0, 12.0, 5.0),
            p("brightness", 0.0, 3.0, 1.2),
            p("depth", 0.0, 1.0, 0.3)
        ]
    ),
    shader!(
        "generators",
        "digital_rain",
        "Digital rain",
        Background,
        "Falling columns of procedural glyphs.",
        [
            p("speed", 0.0, 3.0, 1.0),
            p("cell", 6.0, 32.0, 14.0),
            p("tail", 2.0, 40.0, 14.0),
            p("hue", 0.0, 1.0, 0.0)
        ]
    ),
    shader!(
        "generators",
        "plasma",
        "Plasma",
        Background,
        "Old-school demoscene plasma.",
        [
            p("speed", 0.0, 4.0, 1.0),
            p("scale", 1.0, 20.0, 6.0),
            p("hue", 0.0, 1.0, 0.0),
            p("contrast", 0.2, 3.0, 1.0)
        ]
    ),
    shader!(
        "filters",
        "lens",
        "Lens",
        Lens,
        "Barrel distortion, chromatic aberration, vignette.",
        [
            p("distortion", -0.5, 1.0, 0.25),
            p("aberration", 0.0, 1.0, 0.3),
            p("vignette", 0.0, 1.0, 0.5),
            p("zoom", 0.8, 1.5, 1.05)
        ]
    ),
    shader!(
        "filters",
        "glow",
        "Glow",
        Lens,
        "Single-pass bloom around bright pixels.",
        [
            p("threshold", 0.0, 1.0, 0.55),
            p("radius", 2.0, 64.0, 24.0),
            p("intensity", 0.0, 4.0, 1.2),
            p("warmth", 0.0, 1.0, 0.3)
        ]
    ),
    shader!(
        "filters",
        "film",
        "Old film",
        Lens,
        "Grain, sepia, flicker, gate weave, scratches.",
        [
            p("grain", 0.0, 1.0, 0.4),
            p("sepia", 0.0, 1.0, 0.8),
            p("flicker", 0.0, 1.0, 0.5),
            p("scratches", 0.0, 1.0, 0.4)
        ]
    ),
    shader!(
        "filters",
        "toon",
        "Toon",
        Stylize,
        "Posterized bands with Sobel ink outlines.",
        [
            p("bands", 2.0, 10.0, 4.0),
            p("edge", 0.05, 1.0, 0.25),
            p("thickness", 0.5, 4.0, 1.0),
            p("saturation", 0.0, 2.0, 1.3)
        ]
    ),
    shader!(
        "filters",
        "dither",
        "Retro dither",
        Stylize,
        "Pixelate and Bayer-dither, optional handheld palette.",
        [
            p("pixel", 1.0, 12.0, 4.0),
            p("levels", 2.0, 8.0, 3.0),
            p("handheld", 0.0, 1.0, 0.0),
            p("spread", 0.0, 2.0, 1.0)
        ]
    ),
    shader!(
        "filters",
        "halftone",
        "Halftone",
        Stylize,
        "CMYK dot screens on comic paper.",
        [
            p("dot_size", 3.0, 24.0, 8.0),
            p("sharpness", 0.3, 3.0, 0.8),
            p("ink", 0.0, 1.0, 0.9)
        ]
    ),
    shader!(
        "filters",
        "kuwahara",
        "Painterly",
        Stylize,
        "Kuwahara filter: brush strokes, sharp edges.",
        [
            p("radius", 1.0, 7.0, 4.0),
            p("sharpness", 0.5, 8.0, 2.0),
            p("saturation", 0.0, 2.0, 1.2)
        ]
    ),
    shader!(
        "filters",
        "underwater",
        "Underwater",
        Distort,
        "Wavy refraction, depth tint, light shafts.",
        [
            p("strength", 0.0, 10.0, 3.0),
            p("speed", 0.0, 4.0, 1.0),
            p("tint", 0.0, 1.0, 0.7),
            p("rays", 0.0, 3.0, 1.0)
        ]
    ),
    shader!(
        "filters",
        "shockwave",
        "Shockwave",
        Distort,
        "Expanding refraction ring with a colour fringe.",
        [
            p("center_x", 0.0, 1.0, 0.5),
            p("center_y", 0.0, 1.0, 0.5),
            p("period", 0.3, 5.0, 1.8),
            p("strength", 0.0, 3.0, 1.0)
        ]
    ),
    shader!(
        "filters",
        "glitch",
        "Glitch",
        Distort,
        "Displaced blocks, torn lines, channel split.",
        [
            p("intensity", 0.0, 1.0, 0.6),
            p("blocks", 2.0, 32.0, 10.0),
            p("rate", 1.0, 30.0, 12.0),
            p("split", 0.0, 3.0, 1.0)
        ]
    ),
    shader!(
        "filters",
        "feedback",
        "Feedback",
        Distort,
        "Previous frame zoomed back in: trails and tunnels.",
        [
            p("decay", 0.5, 0.99, 0.9),
            p("zoom", -3.0, 6.0, 1.5),
            p("rotate", -5.0, 5.0, 0.8),
            p("hue_drift", -2.0, 2.0, 0.5)
        ],
        true
    ),
    shader!(
        "filters",
        "grade",
        "Colour grade",
        Color,
        "Exposure, contrast, saturation, white balance, ACES.",
        [
            p("exposure", -3.0, 3.0, 0.0),
            p("contrast", 0.5, 2.0, 1.1),
            p("saturation", 0.0, 2.0, 1.15),
            p("temperature", -1.0, 1.0, 0.15),
            p("tint", -1.0, 1.0, 0.0),
            p("filmic", 0.0, 1.0, 0.0)
        ]
    ),
    shader!(
        "filters",
        "thermal",
        "Thermal",
        Color,
        "Infrared camera palette or night vision.",
        [
            p("gain", 0.2, 3.0, 1.2),
            p("noise", 0.0, 1.0, 0.3),
            p("resolution", 1.0, 8.0, 2.0),
            p("night_vision", 0.0, 1.0, 0.0)
        ]
    ),
];

#[cfg(test)]
mod tests {
    use super::*;

    /// Every declared slider exists in the WGSL, in order, and stays within the block.
    #[test]
    fn params_match_wgsl_structs() {
        for shader in CATALOG {
            assert!(
                shader.params.len() <= MAX_PARAMS,
                "{}: too many params",
                shader.id
            );
            let mut cursor = shader
                .wgsl
                .find("struct Params")
                .unwrap_or_else(|| panic!("{}: no Params", shader.id));
            for param in shader.params {
                let field = format!("{}: f32", param.name);
                let at = shader.wgsl[cursor..].find(&field).unwrap_or_else(|| {
                    panic!(
                        "{}: field `{}` missing or out of order",
                        shader.id, param.name
                    )
                });
                cursor += at;
                assert!(
                    param.min <= param.default && param.default <= param.max,
                    "{}.{}: default out of range",
                    shader.id,
                    param.name
                );
            }
        }
    }

    /// Only history shaders read `history_tex`, so no shader silently gets its input instead.
    #[test]
    fn history_flag_matches_source() {
        for shader in CATALOG {
            assert_eq!(
                shader.history,
                shader.wgsl.contains("history_tex"),
                "{}",
                shader.id
            );
        }
    }
}
