# Shader Gallery for game-toolkit

A browsable, tweakable gallery of WGSL shaders built on
[game-toolkit](https://game-toolkit.dev/). Every shader is a plain
`ShaderEffect` body, so what you see here drops into a game unchanged.

- **11 backgrounds:** synthwave, nebula, aurora, ray-marched metaballs,
  hyperspace, neon Voronoi cells, fire, hex tunnel, caustics, digital rain,
  plasma.
- **13 post effects:** lens, glow, old film, toon, retro dither, halftone,
  painterly (Kuwahara), underwater, shockwave, glitch, feedback, colour grade,
  thermal.
- Click a card to view a shader on its own. Press `+` to stack filters. Reorder
  or disable them in the chain.
- Sliders for every parameter. **Copy Rust** exports game-toolkit code with the
  current values.
- Live WGSL editor (`Ctrl+Enter`). Edits compile inside a wgpu error scope, so
  a typo shows an error instead of crashing.

## Run

```sh
cargo run --release                       # desktop
cargo run --release -- --shots shots      # screenshot every shader to shots/ and exit
trunk serve --release                     # browser, http://localhost:8080
```

Keys: `H`/`F1` hide the panels, `F12` takes a screenshot (desktop), `Esc` quits.

Web URL flags:

- `?webgl` forces WebGL2 when WebGPU is missing or broken.
- `?tour` cycles every shader, so shader errors show up in the console.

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
- `Feedback` needs `.with_history()`. Its history is the previous output of
  the whole stage, so filters after it feed back too.

## License

Licensed under any of, at your option:

- [European Union Public Licence v. 1.2](LICENSE-EUPL-1.2) (`EUPL-1.2`)
- [MIT License](LICENSE-MIT) (`MIT`)
- [Apache License, Version 2.0](LICENSE-APACHE-2.0) (`Apache-2.0`)

Unless you explicitly state otherwise, any contribution intentionally submitted for inclusion in
this work by you shall be licensed as above, without any additional terms or conditions.
