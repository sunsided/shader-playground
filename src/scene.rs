//! The demo scene filters run over when no background shader is chosen: the kind of thing
//! a 2D game draws (sky, sun, terrain, sprites, text), so effects show how they treat real
//! content, edges, small details and motion.

use std::f32::consts::TAU;

use game_toolkit::prelude::*;

/// Size of the target and the time, shared by every layer of the scene.
#[derive(Copy, Clone)]
pub struct View {
    /// Target width in pixels.
    pub width: f32,
    /// Target height in pixels.
    pub height: f32,
    /// Seconds since start; drives every animation.
    pub time: f32,
    /// Draw only the foreground (orbs, spinners, title) on a transparent clear, for a
    /// background shader to show through.
    pub foreground_only: bool,
}

/// Draw the scene into `painter`.
pub fn draw(painter: &mut Painter<'_>, view: View) {
    if view.foreground_only {
        painter.clear([0.0; 4]);
    } else {
        painter.clear([0.02, 0.02, 0.05, 1.0]);
        sky(painter, view);
        sun(painter, view);
        hills(painter, view);
    }

    orbs(painter, view);
    spinners(painter, view);
    painter.text(
        [view.width * 0.5 - 150.0, view.height * 0.12],
        "game-toolkit",
        48.0,
        Color::WHITE,
    );
}

/// The clear behind a surface shader: transparent over a background shader, otherwise a
/// deep blue-black that lets the material's light and rim read clearly.
pub fn backdrop(painter: &mut Painter<'_>, view: View) {
    let color = if view.foreground_only {
        [0.0; 4]
    } else {
        [0.012, 0.014, 0.03, 1.0]
    };
    painter.clear(color);
}

/// Banded sunset gradient over the top two thirds.
fn sky(painter: &mut Painter<'_>, view: View) {
    let bands: u16 = 24;
    let band_height = view.height * 0.66 / f32::from(bands);
    for i in 0..bands {
        let f = f32::from(i) / f32::from(bands - 1);
        painter.rect(
            [0.0, f32::from(i) * band_height],
            [view.width, band_height + 1.0],
            [0.05 + 0.7 * f * f, 0.03 + 0.15 * f, 0.2 + 0.15 * f, 1.0],
        );
    }
}

/// A bright sun with a halo, the thing glow and lens effects love.
fn sun(painter: &mut Painter<'_>, view: View) {
    let center = [
        view.width * 0.68,
        view.height * (0.5 + (view.time * 0.3).sin() * 0.03),
    ];
    painter.circle(center, view.height * 0.2, [1.0, 0.45, 0.25, 0.25]);
    painter.circle(center, view.height * 0.15, [1.0, 0.8, 0.4, 1.0]);
    painter.circle(center, view.height * 0.11, [1.0, 0.97, 0.85, 1.0]);
}

/// Two layers of scrolling hills and a ground strip, built from convex slices.
fn hills(painter: &mut Painter<'_>, view: View) {
    let layers = [
        (0.0, 0.62, 0.06, 20.0, [0.18, 0.06, 0.25, 1.0]),
        (1.7, 0.72, 0.05, 45.0, [0.06, 0.03, 0.1, 1.0]),
    ];
    for (seed, base, amp, speed, color) in layers {
        let slices: u16 = 48;
        let phase = view.time * speed / view.width * TAU;
        let ground = |x: f32| {
            let u = x / view.width * TAU * 2.0 + phase + seed;
            view.height * (base - amp * (u.sin() + 0.5 * (u * 2.3).sin()))
        };
        for i in 0..slices {
            let x0 = f32::from(i) / f32::from(slices) * view.width;
            let x1 = f32::from(i + 1) / f32::from(slices) * view.width + 1.0;
            let quad = [
                [x0, ground(x0)],
                [x1, ground(x1)],
                [x1, view.height],
                [x0, view.height],
            ];
            painter.polygon(&quad, color, 0);
        }
    }

    painter.rect(
        [0.0, view.height * 0.85],
        [view.width, view.height * 0.15],
        [0.03, 0.02, 0.05, 1.0],
    );
}

/// Bouncing coloured orbs: small, saturated, moving fast.
fn orbs(painter: &mut Painter<'_>, view: View) {
    let palette = [
        (0.0, [0.2, 0.9, 1.0, 1.0]),
        (1.0, [1.0, 0.3, 0.7, 1.0]),
        (2.0, [0.5, 1.0, 0.3, 1.0]),
        (3.0, [1.0, 0.85, 0.2, 1.0]),
        (4.0, [0.6, 0.4, 1.0, 1.0]),
    ];
    for (seed, color) in palette {
        let t = view.time;
        let x = view.width * (0.1 + 0.8 * (0.5 + 0.5 * (t * (0.4 + seed * 0.13) + seed).sin()));
        let bounce = (t * (1.6 + seed * 0.2) + seed * 1.3).sin().abs();
        let y = view.height * (0.85 - bounce * 0.35) - 14.0;
        let shadow = 12.0 * (0.5 + 0.5 * (1.0 - bounce));
        painter.circle([x, view.height * 0.86], shadow, [0.0, 0.0, 0.0, 0.35]);
        painter.circle([x, y], 14.0, color);
    }
}

/// Spinning outlined squares on the left: thin rotating edges for outline and dither tests.
fn spinners(painter: &mut Painter<'_>, view: View) {
    let center = [view.width * 0.18, view.height * 0.45];
    for ring in [0.0_f32, 1.0, 2.0] {
        let radius = view.height * (0.06 + 0.05 * ring);
        let angle = view.time * (0.8 - ring * 0.3);
        let corner = |k: f32| {
            let a = angle + k * TAU / 4.0;
            [center[0] + radius * a.cos(), center[1] + radius * a.sin()]
        };
        let color = [0.3 + 0.3 * ring, 1.0 - 0.3 * ring, 0.9, 1.0];
        for k in [0.0, 1.0, 2.0, 3.0] {
            painter.line(corner(k), corner(k + 1.0), 3.0, color);
        }
    }
}
