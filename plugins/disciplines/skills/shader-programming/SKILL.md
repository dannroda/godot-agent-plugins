---
name: shader-programming
description: >
  Godot 4 shader effect maths and recipes in .gdshader: how dissolve, outline, fresnel
  rim, scrolling UVs and post effects work. Use when the math of an effect is the
  question, or for specks or mobile shimmer. For Godot shader syntax/pipeline see `godot-shaders`,
  and for advanced Godot 4.6+ techniques see `godot-shader-techniques`. Not for particles.
---

# Shader programming (effect math)

Shaders run per vertex and per pixel on the GPU. This skill owns the math behind common 2D and
3D effects (tint, scroll, dissolve, outline, rim, vignette, grading) in Godot 4 `.gdshader`.
Load `godot-shaders` for shading-language syntax, built-ins, and `ShaderMaterial` wiring, or
`godot-shader-techniques` for advanced lighting, SDFs, and ray marching.

## When to use

- Designing or debugging an effect's maths: tint, scroll, dissolve, outline, rim, vignette,
  grading.
- Reasoning about stages, spaces, interpolation and precision.

**Not this skill:** Godot shading language syntax and pipeline (`godot-shaders`),
advanced Godot 4.6+ lighting/SDF/ray-marching (`godot-shader-techniques`),
particle systems, per-pixel cost in a profiler (`performance-optimization`).

## Core workflow

1. **Name the stage.** The vertex stage moves vertices to clip space and passes data on; the
   fragment stage runs per pixel and outputs a colour. Most game effects are fragment work.
2. **Pick one space** for lighting maths (world or view) and convert every vector into it.
3. **Drive effects with UVs, uniforms and time.** UVs are 0..1; uniforms are constant per draw;
   varyings are interpolated from vertex to fragment.
4. **Prefer `mix`, `step`, `smoothstep` and `clamp` to branches** on per-pixel values: pixels run
   in lockstep, so a branch that differs between neighbours runs both sides. A branch on a
   uniform is cheap.
5. **Keep texture samples few**; they are usually the main cost.
6. **Compile before looking** (see "Check it").
7. **Ask for a visual check on the target device** with specific questions.

## Patterns

Godot 4 `.gdshader` snippets (`canvas_item` for 2D, `spatial` for 3D). Longer effects (2D outline,
vignette, color grading) are in `references/effects.md`.

### 1. Sample, tint, combine

```gdshader
shader_type canvas_item;
uniform vec4 tint : source_color = vec4(1.0);  // multiply tints without clipping; (1,1,1,1) is unchanged

void fragment() {
    vec4 c = texture(TEXTURE, UV);
    COLOR = c * tint;
}
```

### 2. Scrolling UVs, frame-rate independent

```gdshader
shader_type canvas_item;
uniform vec2 scroll_speed = vec2(0.2, 0.0);  // UV units per second

void fragment() {
    vec2 scrolled = fract(UV + scroll_speed * TIME);
    COLOR = texture(TEXTURE, scrolled);
}
// Drive with TIME, not a per-frame accumulator. With mipmaps, fract() leaves a thin seam
// where the UV jumps from 1 to 0; prefer repeat_enable on the texture/sampler and drop fract().
```

### 3. Dissolve with a glowing edge

```gdshader
shader_type canvas_item;
// Hide pixels where noise < threshold; tint a thin band at the boundary.
uniform sampler2D noise_tex;                     // grayscale noise, 0..1
uniform float amount : hint_range(0.0, 1.0) = 0.0;
uniform float edge = 0.05;                       // width of the glowing edge band
uniform vec4 edge_color : source_color = vec4(1.0, 0.4, 0.1, 1.0);

void fragment() {
    vec4 c = texture(TEXTURE, UV);
    float n = texture(noise_tex, UV).r;
    float cut = amount * (1.0 + edge) - edge;  // edge band starts below 0 -> none at amount 0
    if (n <= cut) discard;                     // cut away dissolved pixels (all of them at 1)
    float e = smoothstep(cut, cut + edge, n);  // 0 at the edge -> 1 inside; keep edge > 0
    COLOR = mix(edge_color, c, e);
}
// WRONG: thresholding at `amount` directly — at amount 0 every pixel with
// n < edge is still tinted, so the "fully visible" sprite shows glowing specks.
```

### 4. Fresnel rim light

```gdshader
shader_type spatial;
uniform float power = 3.0;
uniform vec3 rim_color : source_color = vec3(0.4, 0.8, 1.0);

void fragment() {
    // NORMAL and VIEW are already in view space in Godot spatial shaders; normalize after interpolation.
    float f = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), power);
    EMISSION = rim_color * f;   // f peaks at the silhouette
}
```

## Check it

1. **Compile every GLSL file** with `glslangValidator path/to/effect.frag` (the stage comes from
   the suffix: `.vert`, `.frag`). Compile the ES variant too when it ships to the web: put
   `#version 300 es` and `precision highp float;` at the top. For Godot `.gdshader` files use the headless compile check in
   `godot-shaders`.
2. **Check the endpoints numerically** where the effect has parameters: dissolve at `amount` 0
   shows no edge colour and at 1 discards everything; a vignette at `strength` 0 leaves the image
   unchanged. Read the maths off the code, or render a test quad in the engine and read pixels
   back.
3. **Ask the user to look on the target hardware** and report specific things: "Does the dissolve
   show specks at 0? Is the outline cut off at the sprite edge? Does the effect shimmer or band on
   your phone? Is the texture upside down?" Desktop drivers forgive things mobile GPUs do not.

## Gotchas

- **Mixed coordinate spaces** (a world-space normal lit by a view-space light) give subtly wrong
  shading. Convert everything into one space.
- **Unnormalized interpolated vectors** shorten between vertices, so `dot()` drifts. Normalize in
  the fragment stage.
- **V flipped between engines or APIs.** Texture and framebuffer origins differ; a ported
  effect can appear upside down or mirrored.
- **Reversed `smoothstep` edges.** The GLSL spec leaves `smoothstep(e0, e1, x)` undefined when
  `e0 >= e1`, so `smoothstep(1.0, 0.5, d)` may work on one GPU and not another. Write
  `1.0 - smoothstep(0.5, 1.0, d)`.
- **`discard` disables early depth testing** and can cost more on tiled mobile GPUs; use alpha
  blending where the effect allows it.
- **Precision on mobile.** `mediump` time or large UVs shimmer and step. Use `highp` for
  coordinates and time, and wrap time in the engine before it grows large.
- **Outline clipped at the quad edge**: the sprite needs a transparent margin as wide as the
  outline, and atlas frames need UV clamping or neighbours bleed in.

## References

- `references/effects.md`: read when you need the full 2D outline, vignette and colour-grading
  `.gdshader` recipes, Godot notes, or the performance checklist.

## Related skills

- `godot-shaders`: Godot shading language, built-ins, render modes and a compile check.
- `godot-shader-techniques`: these techniques written for Godot, with its spaces and `light()`.
- `procedural-gen`: the noise that drives dissolve and procedural textures.
- `performance-optimization`: measuring what an effect costs per frame.

## Version notes

Last verified: 2026-11-30.

- Snippets use Godot 4 `.gdshader` (`canvas_item` and `spatial` built-ins); see `godot-shaders`
  for headless compile checks.
  under `#version 330`, and under `#version 300 es` once uniform initializers are removed; with
  initializers the ES compile fails with "cannot initialize this type of qualifier"
  (https://github.com/KhronosGroup/glslang/releases/tag/16.6.0).
