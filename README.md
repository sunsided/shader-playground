# Shader Gallery for game-toolkit

[![Built with game-toolkit](https://img.shields.io/badge/built%20with-game--toolkit-ffb85c)](https://game-toolkit.dev/)

A browsable, tweakable gallery of WGSL shaders built on
[game-toolkit](https://game-toolkit.dev/). Every shader is a plain
`ShaderEffect` body, so what you see here drops into a game unchanged.

![The gallery: shader list, black hole background, chain and live WGSL editor](docs/images/gallery.jpg)

- **16 backgrounds:** synthwave, nebula, aurora, ray-marched metaballs,
  hyperspace, neon Voronoi cells, fire, hex tunnel, caustics, digital rain,
  plasma, a black hole with gravitational lensing, volumetric clouds, a
  Mandelbulb, an ocean, and a full sky (time of day, up to three suns, moons
  with real phases, stars, Milky Way).
- **18 post effects:** lens, glow, old film, toon, retro dither, halftone,
  painterly (Kuwahara), underwater, shockwave, glitch, feedback, colour grade,
  thermal, kaleidoscope, tilt-shift, rainy window, frosted glass, lake
  reflection.
- **14 surfaces** (mesh materials): hologram, planet, galaxy in glass, lava,
  dissolve, force field, iridescent chrome, soap bubble, neon wireframe,
  vertex-displaced blob, seeing stone, glass, underwater caustics, dichroic
  glass.
- **16 textures:** wine glass caustics on linen, gingham tablecloth, lace
  curtain (vertex-animated), window with a parallax landscape, wood planks,
  marble, rock, cobblestones, castle wall, brick, sand, dirt floor, clay wall,
  log cabin, clapboard siding and a mine beam.
- Surfaces and textures go on a pane, sphere, cube or torus. Drag the stage to
  orbit, scroll to zoom.
- A 3D diorama of stacked textured blocks (the **3D** box in the chain) gives
  filters real geometry. Tilt-shift reads its depth: the plane of focus follows
  the scene and the `tilt` slider turns it like a tilted lens.
- Backgrounds with `yaw` and `pitch` sliders (sky, ocean, clouds, black hole,
  Mandelbulb) follow the same orbit camera, the way a game feeds its camera
  in. Drag to look around.
- Click a card to view a shader on its own. Press `+` to stack filters. Reorder
  or disable them in the chain.
- Sliders for every parameter. **Copy Rust** exports game-toolkit code with the
  current values.
- Live WGSL editor (`Ctrl+Enter`). Edits compile inside a wgpu error scope, so
  a typo shows an error instead of crashing.

## Screenshots

| | | | |
|---|---|---|---|
| ![Black hole](docs/images/blackhole.jpg)<br>Black hole | ![Mandelbulb](docs/images/mandelbulb.jpg)<br>Mandelbulb | ![Ocean](docs/images/ocean.jpg)<br>Ocean | ![Aurora](docs/images/aurora.jpg)<br>Aurora |
| ![Synthwave](docs/images/synthwave.jpg)<br>Synthwave | ![Nebula](docs/images/nebula.jpg)<br>Nebula | ![Volumetric clouds](docs/images/clouds.jpg)<br>Volumetric clouds | ![Galaxy in glass](docs/images/galaxy.jpg)<br>Galaxy in glass |
| ![Lava rock](docs/images/lava.jpg)<br>Lava rock | ![Planet](docs/images/planet.jpg)<br>Planet | ![Tilt-shift over the 3D diorama](docs/images/diorama.jpg)<br>Tilt-shift over the 3D diorama | ![Rainy window](docs/images/rain.jpg)<br>Rainy window |

## Run

```sh
cargo run --release                       # desktop
cargo run --release -- --shots shots      # screenshot every shader to shots/ and exit
cargo run --release -- --shots shots --only brick,rock --shape cube --distance 2
                                          # only some shaders, on one shape, up close
                                          # (--bare leaves out the demo scene overlay)
trunk serve --release                     # browser, http://localhost:8080
```

Keys: `H`/`F1` hide the panels, `F12` takes a screenshot (desktop), `Esc` quits.

Web URL flags:

- `?webgl` forces WebGL2 when WebGPU is missing or broken.
- `?tour` cycles every shader, so shader errors show up in the console;
  `&only=id,id` limits it to those shaders.

The web build asks for the low-power GPU, because some browsers on dual-GPU
laptops give a black canvas for the high-performance one.

GitHub Pages: `.github/workflows/pages.yml` builds with trunk and deploys
`dist/`. Enable Pages with *Source: GitHub Actions* first.

## Using a shader in a game

Copy `shaders/<kind>/<id>.wgsl` into your game. Then use **Copy Rust** in the
gallery, or write the code by hand:

```rust
#[repr(C)]
#[derive(Copy, Clone, bytemuck::Pod, bytemuck::Zeroable)]
struct GlowParams { threshold: f32, radius: f32, intensity: f32, warmth: f32 }

let glow = ShaderEffect::with_params(&ctx.gfx, "glow", include_str!("glow.wgsl"),
    &GlowParams { threshold: 0.55, radius: 24.0, intensity: 1.2, warmth: 0.3 });
let id = ctx.gfx.add_post_effect(PostStage::Canvas, glow);
```

How a shader file is written:

- The toolkit prepends its post prelude: `VsOut`, `input_tex`, `history_tex`,
  the samplers, `post.size` / `post.time`, and the `bayer4`/`bayer8` helpers.
  Don't redefine those names.
- `Params` holds only `f32` fields, in slider order, and the Rust mirror is
  padded to a multiple of 16 bytes. `cargo test` checks the catalog against
  the WGSL.
- Colours are linear. Palettes authored in display space are squared to get
  approximately linear light.
- Hashes use an integer PCG hash on the float's bits. `fract(sin(x) * k)`
  stripes and loses precision.
- Backgrounds draw *behind* the game: clear with alpha 0
  (`painter.clear([0.0; 4])`), and everything you draw stays on top
  (`over_scene` in each generator).
- Surfaces and textures are `MaterialDesc` bodies, compiled after the
  toolkit's `MATERIAL_WGSL`. They get up to four sliders per instance as
  `in.params.xyzw` (`MeshInstance::with_params`) and need a depth buffer
  (`AppConfig::depth_format`). The galaxy and the seeing stone march a unit
  sphere around the mesh origin.
- Post effects cannot see the scene behind a mesh, so screen-space glass
  (rain, frost, lake) is a filter. The glass surfaces refract a built-in
  studio instead.
- Depth-aware filters read the scene's view-space positions from `source_tex`
  (`ShaderEffect::with_source`): after the meshes, a custom pass turns the
  depth buffer into a texture (`src/depth.rs`). Without one, and on WebGL2,
  where the depth reads back wrong, tilt-shift falls back to a screen band.
- `Feedback` needs `.with_history()`. Its history is the previous output of
  the whole stage, so filters after it feed back too.

## License

Licensed under any of, at your option:

- [European Union Public Licence v. 1.2](LICENSE-EUPL-1.2) (`EUPL-1.2`)
- [MIT License](LICENSE-MIT) (`MIT`)
- [Apache License, Version 2.0](LICENSE-APACHE-2.0) (`Apache-2.0`)

Unless you explicitly state otherwise, any contribution intentionally submitted for inclusion in
this work by you shall be licensed as above, without any additional terms or conditions.
