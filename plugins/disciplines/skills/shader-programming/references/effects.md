# Shader effects in Godot 4 (.gdshader)

Contents: 2D sprite outline; vignette; colour grading; Godot notes; performance checklist.

## 2D sprite outline (sample the alpha neighborhood)

```gdshader
shader_type canvas_item;
// Draw an outline where a transparent pixel is adjacent to an opaque one.
uniform vec4 outline_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);

void fragment() {
    vec4 c = texture(TEXTURE, UV);
    if (c.a > 0.5) {
        COLOR = c;                                // inside the sprite: unchanged
    } else {
        // sample 4 neighbors; if any is opaque, this empty pixel is on the border
        float a = max(max(texture(TEXTURE, UV + vec2( TEXTURE_PIXEL_SIZE.x, 0.0)).a,
                          texture(TEXTURE, UV + vec2(-TEXTURE_PIXEL_SIZE.x, 0.0)).a),
                      max(texture(TEXTURE, UV + vec2(0.0,  TEXTURE_PIXEL_SIZE.y)).a,
                          texture(TEXTURE, UV + vec2(0.0, -TEXTURE_PIXEL_SIZE.y)).a));
        COLOR = (a > 0.5) ? outline_color : vec4(0.0);
    }
}
```

For thicker or smoother outlines, sample 8 neighbors (include diagonals) or do a
small distance-field pass. Two traps: the outline can only be drawn inside the
sprite's quad, so the texture needs a transparent margin at least as wide as the
outline; and on an atlas, neighbour samples at the frame edge read the next sprite,
so clamp the UV to the frame. In 3D, outlines are usually done differently: render
back-faces scaled outward along normals, or detect edges from depth/normal
discontinuities in a post-process.

## Vignette (darken the screen edges) — post-process

```gdshader
shader_type canvas_item;
// Darken pixels by distance from screen center. SCREEN_UV is 0..1 across the view.
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float strength : hint_range(0.0, 1.0) = 0.6;   // 0 = none, 1 = strong
uniform float radius = 0.75;                            // full darkness at this distance

void fragment() {
    vec3 c = texture(screen_tex, SCREEN_UV).rgb;
    float d = distance(SCREEN_UV, vec2(0.5));           // 0 center .. ~0.707 corner
    float v = 1.0 - smoothstep(radius * 0.5, radius, d); // 1 in center, ->0 at edges
    COLOR = vec4(c * mix(1.0 - strength, 1.0, v), 1.0);
}
// smoothstep needs edge0 < edge1; smoothstep(radius, radius * 0.5, d) is undefined.
```

## Color grading via a curve (brightness/contrast/saturation)

```gdshader
shader_type canvas_item;
// Order matters: contrast around 0.5, then saturation, then brightness.
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float brightness = 0.0;   // additive
uniform float contrast   = 1.0;   // multiplicative around mid-gray
uniform float saturation = 1.0;

void fragment() {
    vec3 c = texture(screen_tex, SCREEN_UV).rgb;
    c = (c - 0.5) * contrast + 0.5;                       // contrast
    float luma = dot(c, vec3(0.2126, 0.7152, 0.0722));    // Rec.709 luminance
    c = mix(vec3(luma), c, saturation);                   // saturation
    c += brightness;                                      // brightness
    COLOR = vec4(clamp(c, 0.0, 1.0), 1.0);
}
```

The luminance weights `(0.2126, 0.7152, 0.0722)` are the Rec.709 coefficients —
green dominates perceived brightness. For LUT-based grading, sample a color
lookup texture indexed by the pixel's RGB instead.

## Godot notes

- **Godot 4 `gdshader` built-ins:** `shader_type` (`canvas_item` for 2D, `spatial` for 3D),
  `UV`, `COLOR`, `TIME`, `TEXTURE`, `TEXTURE_PIXEL_SIZE` (2D), `NORMAL`, `VIEW` (3D).
  Since Godot 4.0 `SCREEN_TEXTURE` was removed: declare
  `uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;`
  and sample it with `SCREEN_UV`. See `godot-shaders` and `godot-shader-techniques`.
- **Web export** runs the Compatibility renderer on WebGL 2 (GLSL ES 3.00), so test effects in
  that renderer before shipping to the web.

## Performance checklist

- Minimize texture samples; they are the dominant cost. Reuse a sample instead of
  re-reading.
- Prefer math (`smoothstep`, `mix`) to branches and `discard`.
- Compute heavy values per vertex (then interpolate) when per-pixel precision
  isn't required.
- Use appropriate precision on mobile (`mediump` for color, higher for UV/time).
- Avoid dependent texture reads (sampling using a value read from another texture)
  on low-end GPUs where possible.
