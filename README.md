# 3D Pixel Art in Godot 4

![Showcase: each pass is wiped in on the basic scene, ending in a before/after split](docs/showcase.gif)

A pipeline that mimics a stable, crisp pixel art look on 3D scenes in Godot 4.7, GL Compatibility renderer (it also works on Forward+). 

It has four passes:

1. **Cel shading**: a toon material steps the light into bands, with a world-anchored 2×2 dither at the band seams.
2. **Pixelation**: the scene renders into a low-res `SubViewport` that is scaled up with nearest-neighbour filtering.
3. **Stabilization**: the orthographic camera snaps to the low-res pixel grid, and the leftover sub-pixel motion becomes a whole-pixel shift of the viewport. Edges stop crawling while the camera pans.
4. **Edge pass**: a full-screen quad inside the low-res viewport reconstructs normals from depth. It draws 1-pixel outlines on silhouettes and lit highlights (diffuse, Blinn specular, shadow-aware) on convex creases.

## Scenes

| Scene | What it is |
|---|---|
| `scenes/demo/demo.tscn` | **Main scene.** Interactive before/after: flip between pixel art and raw 3D, and switch scenes (keys are shown on screen). |
| `scenes/showcase/showcase.tscn` | Automated ~50 s showcase that wipes in each pass, then splits before/after. Framing and timing are set on the root node and in `_play_once()` in `scripts/showcase.gd`. |
| `scenes/basic_test/basic_test.tscn` | Primitives on a floor, with a panning camera. |
| `scenes/hex_test/hex_test.tscn` | Kenney Hexagon Kit island with a 30 s day/night cycle. |

## Reusing the pipeline in another project

Copy `shaders/toon.gdshader`, `shaders/edge_highlight.gdshader`, `materials/edge_post.tres` and these scripts: `pixel_snap_camera.gd` and `edge_light_feed.gd` (plus `pixel_art_toggle.gd` if you want a raw/pixel switch). Then build this tree, using `basic_test.tscn` as a reference:

```
YourScene (Node)
└─ PixelViewportContainer   SubViewportContainer: full-rect anchors, stretch = on,
   │                        stretch_shrink = pixel size (2–6), texture_filter = Nearest
   └─ PixelViewport          SubViewport (size is driven by the container)
      └─ World (Node3D)
         ├─ DirectionalLight3D  (and any other lights)
         ├─ your meshes         with a toon material (see below)
         └─ Camera3D            projection = Orthogonal, script = pixel_snap_camera.gd,
            │                   container = PixelViewportContainer
            └─ EdgeQuad         MeshInstance3D: QuadMesh 2×2, material = edge_post.tres,
                                extra_cull_margin = 16384, script = edge_light_feed.gd,
                                lights = [your DirectionalLight3D(s), max 2]
```

- **Toon materials:** create a `ShaderMaterial` with `toon.gdshader` per colour or texture. Set `albedo` / `albedo_texture`, `cuts` (bands, about 3) and `use_dither`. See `materials/toon_*.tres` for examples.
- **Camera movement:** animate the camera's *parent* (e.g. a `CameraRig` node), not the camera itself. The snap camera re-derives its position from its parent every frame. Translation stays perfectly stable; rotation still re-rasterizes edges, which is inherent to the technique.
- **Edge tuning** (on `edge_post.tres`):
  - `depth_threshold` and `normal_threshold` control where edges fire.
  - `outline_strength` and `highlight_strength` control how strong they are.
  - The **lighting** group controls the specular and light tint.
  - `debug_view` shows the masks and normals, which helps with tuning.
- **Pixel size** is just `stretch_shrink` on the container.

## Credits

- [Kenney Hexagon Kit](https://kenney.nl/assets/hexagon-kit) by Kenney (CC0)
- Pixel fonts m3x6, m5x7, m6x11 by [Daniel Linssen](https://managore.itch.io/), and Pixel Operator by Jayvee Enaguas.
