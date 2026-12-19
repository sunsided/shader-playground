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
//! Surface and texture shaders (`shaders/surfaces/`, `shaders/textures/`) are mesh materials instead: a `MaterialDesc` body
//! compiled after the toolkit's `MATERIAL_WGSL`. They have no parameter block; their up to
//! [`MAX_SURFACE_PARAMS`] sliders arrive per instance as `in.params.x` to `.w`.
//!
//! [`ShaderEffect`]: game_toolkit::prelude::ShaderEffect

use std::f32::consts::PI;

/// Most `f32` parameters a shader may declare; the gallery uploads this many floats.
pub const MAX_PARAMS: usize = 32;

/// Most parameters of a surface shader: the four floats of `MeshInstance::params`.
pub const MAX_SURFACE_PARAMS: usize = 4;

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
    /// A mesh material, drawn on the shape picked in the inspector.
    Surface,
    /// A mesh material imitating a real-world material: cloth, wood, stone, windows.
    Texture,
}

impl Category {
    /// Every category, in the order the gallery lists them.
    pub const ALL: [Self; 7] = [
        Self::Surface,
        Self::Texture,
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
            Self::Surface => "Surfaces",
            Self::Texture => "Textures",
        }
    }

    /// Whether shaders of this category generate an image instead of filtering one.
    #[must_use]
    pub fn is_generator(self) -> bool {
        self == Self::Background
    }

    /// Folder under `shaders/` holding this category's sources.
    #[must_use]
    pub fn dir(self) -> &'static str {
        match self {
            Self::Background => "generators",
            Self::Lens | Self::Stylize | Self::Distort | Self::Color => "filters",
            Self::Surface => "surfaces",
            Self::Texture => "textures",
        }
    }

    /// Whether shaders of this category are mesh materials rather than post effects.
    #[must_use]
    pub fn is_surface(self) -> bool {
        matches!(self, Self::Surface | Self::Texture)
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
    /// Surface shaders only: blended see-through (`MaterialBlend::Transparent`).
    pub transparent: bool,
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
            transparent: false,
        }
    };
}

/// Declares a mesh material [`Shader`] of `category` whose source is
/// `shaders/<dir>/<id>.wgsl`; `transparent` makes it a see-through material.
macro_rules! material {
    ($category:ident, $dir:literal, $id:literal, $name:literal, $blurb:literal, [$($param:expr),* $(,)?] $(, $transparent:literal)?) => {
        Shader {
            name: $name,
            id: $id,
            category: Category::$category,
            blurb: $blurb,
            wgsl: include_str!(concat!("../shaders/", $dir, "/", $id, ".wgsl")),
            params: &[$($param),*],
            history: false,
            transparent: false $(|| $transparent)?,
        }
    };
}

/// Declares a [`Category::Surface`] material from `shaders/surfaces/<id>.wgsl`.
macro_rules! surface {
    ($($rest:tt)*) => { material!(Surface, "surfaces", $($rest)*) };
}

/// Declares a [`Category::Texture`] material from `shaders/textures/<id>.wgsl`.
macro_rules! texture {
    ($($rest:tt)*) => { material!(Texture, "textures", $($rest)*) };
}

/// Every shader in the gallery, grouped by category.
pub static CATALOG: &[Shader] = &[
    surface!(
        "hologram",
        "Hologram",
        "See-through scanlines, fresnel rim and glitch flicker.",
        [
            p("speed", 0.0, 4.0, 1.0),
            p("lines", 10.0, 200.0, 80.0),
            p("rim", 0.5, 6.0, 2.5),
            p("flicker", 0.0, 1.0, 0.3)
        ],
        true
    ),
    surface!(
        "planet",
        "Planet",
        "Continents, oceans, clouds, city lights, atmosphere.",
        [
            p("speed", 0.0, 4.0, 1.0),
            p("sea_level", 0.3, 0.7, 0.5),
            p("clouds", 0.0, 1.0, 0.5),
            p("atmosphere", 0.0, 3.0, 1.2)
        ]
    ),
    surface!(
        "galaxy",
        "Galaxy in glass",
        "Ray-marched spiral galaxy inside a glass ball.",
        [
            p("speed", 0.0, 3.0, 0.5),
            p("twist", 0.5, 6.0, 2.5),
            p("brightness", 0.2, 4.0, 1.5),
            p("dust", 0.0, 1.0, 0.6)
        ]
    ),
    surface!(
        "lava",
        "Lava rock",
        "Basalt plates split by pulsing molten cracks.",
        [
            p("speed", 0.0, 4.0, 1.0),
            p("scale", 1.0, 8.0, 3.0),
            p("width", 0.01, 0.2, 0.06),
            p("heat", 0.0, 1.5, 0.9)
        ]
    ),
    surface!(
        "dissolve",
        "Dissolve",
        "Burns away along noise with a white-hot edge.",
        [
            p("speed", 0.0, 3.0, 1.0),
            p("scale", 1.0, 10.0, 3.5),
            p("edge", 0.01, 0.2, 0.06),
            p("shine", 0.0, 2.0, 1.0)
        ]
    ),
    surface!(
        "forcefield",
        "Force field",
        "Energy shell with a cell lattice and impact ripples.",
        [
            p("speed", 0.0, 3.0, 1.0),
            p("cells", 2.0, 16.0, 6.0),
            p("impacts", 0.0, 2.0, 1.0),
            p("rim", 0.5, 6.0, 2.5)
        ],
        true
    ),
    surface!(
        "iridescent",
        "Iridescent chrome",
        "Studio-lit mirror with thin-film interference.",
        [
            p("thickness", 0.1, 2.0, 0.6),
            p("film", 0.0, 1.0, 0.8),
            p("light_speed", 0.0, 4.0, 1.0),
            p("roughness", 0.0, 0.5, 0.06)
        ]
    ),
    surface!(
        "bubble",
        "Soap bubble",
        "Swirling, draining thin film; see-through.",
        [
            p("speed", 0.0, 3.0, 1.0),
            p("thickness", 0.1, 2.0, 0.8),
            p("opacity", 0.0, 1.0, 0.6),
            p("drain", 0.0, 1.0, 0.7)
        ],
        true
    ),
    surface!(
        "wireframe",
        "Neon wireframe",
        "Glowing quad edges with travelling pulses.",
        [
            p("speed", 0.0, 4.0, 1.0),
            p("width", 0.5, 6.0, 1.5),
            p("glow", 0.0, 3.0, 1.0),
            p("hue", 0.0, 1.0, 0.55)
        ]
    ),
    surface!(
        "blob",
        "Blob",
        "Vertex stage displaces the mesh by flowing noise.",
        [
            p("speed", 0.0, 3.0, 1.0),
            p("frequency", 0.5, 4.0, 1.6),
            p("amplitude", 0.0, 0.6, 0.25),
            p("hue", 0.0, 1.0, 0.8)
        ]
    ),
    surface!(
        "seeingstone",
        "Seeing stone",
        "Dark crystal orb with a fire storm inside.",
        [
            p("speed", 0.0, 3.0, 1.0),
            p("smoke", 0.0, 3.0, 1.2),
            p("fire", 0.0, 3.0, 1.0),
            p("hue", 0.0, 1.0, 0.0)
        ]
    ),
    surface!(
        "glass",
        "Glass",
        "Fresnel reflection and dispersive refraction; see-through.",
        [
            p("ior", 1.0, 2.4, 1.5),
            p("dispersion", 0.0, 1.0, 0.4),
            p("tint", 0.0, 1.0, 0.2),
            p("opacity", 0.0, 1.0, 0.15)
        ],
        true
    ),
    surface!(
        "underwater",
        "Underwater caustics",
        "Rippling light threads projected from above.",
        [
            p("speed", 0.0, 4.0, 1.0),
            p("scale", 0.5, 8.0, 3.0),
            p("brightness", 0.0, 3.0, 1.2),
            p("depth", 0.0, 1.0, 0.6)
        ]
    ),
    surface!(
        "dichroic",
        "Dichroic glass",
        "Each face its own coating; colours shift with angle.",
        [
            p("thickness", 0.1, 2.0, 0.5),
            p("angle_shift", 0.0, 1.0, 0.7),
            p("reflectivity", 0.0, 2.0, 1.0),
            p("opacity", 0.0, 1.0, 0.35)
        ],
        true
    ),
    texture!(
        "wineglass",
        "Wine glass caustics",
        "Red light focused by a glass of wine on linen. Pane.",
        [
            p("speed", 0.0, 3.0, 1.0),
            p("wine", 0.0, 1.0, 0.85),
            p("brightness", 0.0, 3.0, 1.2),
            p("sun_angle", -PI, PI, 0.35)
        ]
    ),
    texture!(
        "tablecloth",
        "Tablecloth",
        "Woven gingham with threads, fuzz and folds.",
        [
            p("checks", 1.0, 12.0, 4.0),
            p("hue", 0.0, 1.0, 0.0),
            p("weave", 0.0, 1.0, 0.8),
            p("folds", 0.0, 1.0, 0.5)
        ]
    ),
    texture!(
        "curtain",
        "Lace curtain",
        "Sheer lace swaying in folds, back-lit. Pane.",
        [
            p("wind", 0.0, 4.0, 1.0),
            p("folds", 2.0, 20.0, 9.0),
            p("lace", 1.0, 12.0, 4.0),
            p("opacity", 0.0, 1.0, 0.8)
        ],
        true
    ),
    texture!(
        "window",
        "Window",
        "Frame, muntins and a parallax landscape behind glass. Pane.",
        [
            p("daylight", 0.0, 1.0, 0.7),
            p("panes", 1.0, 6.0, 2.0),
            p("dirt", 0.0, 1.0, 0.4),
            p("reflection", 0.0, 1.0, 0.6)
        ]
    ),
    texture!(
        "wood",
        "Wood planks",
        "Staggered planks with rings, knots, pores and varnish.",
        [
            p("planks", 2.0, 16.0, 6.0),
            p("rings", 10.0, 120.0, 30.0),
            p("tone", 0.0, 1.0, 0.35),
            p("coat", 0.0, 2.0, 0.5)
        ]
    ),
    texture!(
        "marble",
        "Marble",
        "Solid veined stone, optionally gold-filled, polished.",
        [
            p("scale", 0.3, 4.0, 1.2),
            p("turbulence", 0.0, 2.0, 1.0),
            p("gold", 0.0, 1.0, 0.0),
            p("polish", 0.0, 2.0, 1.0)
        ]
    ),
    texture!(
        "rock",
        "Rock",
        "Layered boulder stone with cracks and lichen.",
        [
            p("scale", 0.3, 4.0, 1.2),
            p("strata", 0.0, 1.0, 0.5),
            p("lichen", 0.0, 1.0, 0.35),
            p("roughness", 0.0, 1.0, 0.6)
        ]
    ),
    texture!(
        "cobblestone",
        "Cobblestones",
        "Rounded setts in packed dirt joints.",
        [
            p("stones", 2.0, 16.0, 6.0),
            p("rounding", 0.0, 1.0, 0.6),
            p("moss", 0.0, 1.0, 0.3),
            p("wetness", 0.0, 1.0, 0.2)
        ]
    ),
    texture!(
        "castlewall",
        "Castle wall",
        "Irregular weathered ashlar with deep mortar.",
        [
            p("rows", 2.0, 16.0, 6.0),
            p("irregularity", 0.0, 1.0, 0.5),
            p("weathering", 0.0, 1.0, 0.5),
            p("moss", 0.0, 1.0, 0.3)
        ]
    ),
    texture!(
        "brick",
        "Brick wall",
        "Running bond, varied clay bricks, chipped, recessed mortar.",
        [
            p("rows", 4.0, 40.0, 16.0),
            p("mortar", 0.0, 1.0, 0.4),
            p("variation", 0.0, 1.0, 0.6),
            p("wear", 0.0, 1.0, 0.4)
        ]
    ),
    texture!(
        "sand",
        "Sand",
        "Wind ripples, grains and glinting crystals.",
        [
            p("ripples", 1.0, 30.0, 10.0),
            p("wind", -PI, PI, 0.4),
            p("grain", 0.0, 1.0, 0.6),
            p("sparkle", 0.0, 2.0, 1.0)
        ]
    ),
    texture!(
        "dirt",
        "Dirt floor",
        "Packed earth with pebbles, cracks and damp patches.",
        [
            p("scale", 0.5, 6.0, 2.0),
            p("pebbles", 0.0, 1.0, 0.5),
            p("cracks", 0.0, 1.0, 0.4),
            p("moisture", 0.0, 1.0, 0.3)
        ]
    ),
    texture!(
        "clay",
        "Clay wall",
        "Adobe plaster with straw, cracks and flaking.",
        [
            p("scale", 0.5, 6.0, 2.0),
            p("cracks", 0.0, 1.0, 0.5),
            p("straw", 0.0, 1.0, 0.5),
            p("tone", 0.0, 1.0, 0.4)
        ]
    ),
    texture!(
        "logcabin",
        "Log cabin",
        "Stacked round logs with chinking, weathered.",
        [
            p("logs", 3.0, 20.0, 8.0),
            p("weathering", 0.0, 1.0, 0.6),
            p("chinking", 0.0, 1.0, 0.5),
            p("tone", 0.0, 1.0, 0.4)
        ]
    ),
    texture!(
        "clapboard",
        "Clapboard siding",
        "Overlapping boards, sun-bleached, peeling paint.",
        [
            p("boards", 4.0, 40.0, 14.0),
            p("weathering", 0.0, 1.0, 0.6),
            p("paint", 0.0, 1.0, 0.5),
            p("hue", 0.0, 1.0, 0.55)
        ]
    ),
    texture!(
        "beam",
        "Mine beam",
        "Rough-hewn timber: adze marks, checks, grime.",
        [
            p("scale", 0.5, 4.0, 1.5),
            p("grime", 0.0, 1.0, 0.5),
            p("cracks", 0.0, 1.0, 0.5),
            p("tone", 0.0, 1.0, 0.4)
        ]
    ),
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
        "generators",
        "blackhole",
        "Black hole",
        Background,
        "Ray-bent accretion disk, Doppler beaming, lensed stars.",
        [
            p("speed", 0.0, 4.0, 1.0),
            p("disk", 0.0, 3.0, 1.0),
            p("distance", 8.0, 30.0, 16.0),
            p("yaw", -PI, PI, 0.0),
            p("pitch", -1.5, 1.5, 0.12)
        ]
    ),
    shader!(
        "generators",
        "clouds",
        "Cloudscape",
        Background,
        "Volumetric clouds with self-shadowing over a sunset sky.",
        [
            p("speed", 0.0, 8.0, 1.0),
            p("coverage", 0.0, 1.0, 0.55),
            p("density", 0.2, 3.0, 1.0),
            p("sun_height", 0.02, 1.0, 0.18),
            p("yaw", -PI, PI, 0.0),
            p("pitch", -1.5, 1.5, -0.34)
        ]
    ),
    shader!(
        "generators",
        "mandelbulb",
        "Mandelbulb",
        Background,
        "Ray-marched 3D fractal with orbit-trap colours.",
        [
            p("yaw", -PI, PI, 0.0),
            p("pitch", -1.5, 1.5, 0.3),
            p("power", 2.0, 12.0, 8.0),
            p("glow", 0.0, 3.0, 1.0),
            p("hue", 0.0, 1.0, 0.6)
        ]
    ),
    shader!(
        "generators",
        "ocean",
        "Ocean",
        Background,
        "Ray-marched waves with reflections, glitter and foam.",
        [
            p("speed", 0.0, 3.0, 1.0),
            p("height", 0.2, 1.2, 0.6),
            p("choppy", 1.0, 8.0, 4.0),
            p("sun_height", 0.02, 0.8, 0.25),
            p("yaw", -PI, PI, 0.0),
            p("pitch", -1.5, 1.5, 0.09)
        ]
    ),
    shader!(
        "generators",
        "sky",
        "Sky",
        Background,
        "Day and night: suns, moons with real phases, stars, Milky Way.",
        [
            p("time_of_day", 0.0, 1.0, 0.7),
            p("speed", 0.0, 10.0, 0.2),
            p("suns", 1.0, 3.0, 1.0),
            p("sun_size", 0.005, 0.08, 0.02),
            p("moons", 0.0, 3.0, 1.0),
            p("moon_age", 0.0, 1.0, 0.72),
            p("moon_size", 0.01, 0.15, 0.05),
            p("stars", 0.0, 1.0, 0.35),
            p("milky_way", 0.0, 3.0, 1.0),
            p("haze", 0.0, 1.0, 0.4),
            p("twinkle", 0.0, 1.0, 0.5),
            p("yaw", -PI, PI, 0.0),
            p("pitch", -1.5, 1.5, -0.29),
            p("star_size", 0.3, 4.0, 1.0),
            p("sky_hue", -0.5, 0.5, 0.0),
            p("sun_hue", -0.5, 0.5, 0.0),
            p("atmosphere", 0.0, 3.0, 1.0)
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
        "kaleidoscope",
        "Kaleidoscope",
        Distort,
        "Mirrored wedges turning around the centre.",
        [
            p("segments", 2.0, 16.0, 6.0),
            p("speed", 0.0, 3.0, 1.0),
            p("zoom", 0.3, 2.0, 0.8),
            p("blend", 0.0, 1.0, 1.0)
        ]
    ),
    shader!(
        "filters",
        "tiltshift",
        "Tilt-shift",
        Lens,
        "Miniature look: a tilted plane of focus that follows the 3D scene's depth.",
        [
            p("focus", 0.0, 1.0, 0.55),
            p("band", 0.0, 0.6, 0.12),
            p("blur", 0.0, 24.0, 10.0),
            p("saturation", 0.5, 2.0, 1.35),
            p("tilt", -1.2, 1.2, 0.0)
        ]
    ),
    shader!(
        "filters",
        "rain",
        "Rainy window",
        Lens,
        "Fogged glass; drops refract the scene and wipe trails.",
        [
            p("amount", 0.0, 1.0, 0.7),
            p("speed", 0.0, 4.0, 1.0),
            p("fog", 0.0, 1.0, 0.7),
            p("refraction", 0.0, 3.0, 1.0)
        ]
    ),
    shader!(
        "filters",
        "frost",
        "Frosted glass",
        Lens,
        "Ice crystals grow from the edges, blurring the view.",
        [
            p("coverage", 0.0, 1.0, 0.55),
            p("blur", 0.0, 24.0, 10.0),
            p("scale", 2.0, 12.0, 5.0),
            p("sparkle", 0.0, 2.0, 1.0)
        ]
    ),
    shader!(
        "filters",
        "lake",
        "Lake",
        Distort,
        "Water below a horizon mirrors whatever is above it.",
        [
            p("horizon", 0.3, 0.9, 0.62),
            p("ripples", 0.0, 3.0, 1.0),
            p("speed", 0.0, 4.0, 1.0),
            p("darkness", 0.0, 1.0, 0.5)
        ]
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
        for shader in CATALOG.iter().filter(|s| !s.category.is_surface()) {
            assert!(
                shader.params.len() <= MAX_PARAMS,
                "{}: too many params",
                shader.id
            );
            let mut cursor = shader
                .wgsl
                .find("struct Params")
                .unwrap_or_else(|| panic!("{}: no Params", shader.id));
            let block = &shader.wgsl[cursor..];
            let block = &block[..block.find("};").expect("Params is closed")];
            assert!(
                block.matches(": f32,").count() % 4 == 0,
                "{}: Params must fill whole 16-byte rows (WebGL2); pad with `_padN: f32`",
                shader.id
            );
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

    /// Surface shaders use at most four sliders, each read as `in.params.<xyzw>`, and declare
    /// no parameter block of their own.
    #[test]
    fn surface_params_are_instance_params() {
        for shader in CATALOG.iter().filter(|s| s.category.is_surface()) {
            assert!(
                shader.params.len() <= MAX_SURFACE_PARAMS,
                "{}: too many params",
                shader.id
            );
            assert!(
                !shader.wgsl.contains("@group("),
                "{}: surfaces have no bind groups",
                shader.id
            );
            for (param, lane) in shader.params.iter().zip(["x", "y", "z", "w"]) {
                assert!(
                    shader.wgsl.contains(&format!("params.{lane}")),
                    "{}.{}: in.params.{lane} unused",
                    shader.id,
                    param.name
                );
                assert!(
                    param.min <= param.default && param.default <= param.max,
                    "{}.{}",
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
