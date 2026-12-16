# Demo tour

`tour-demo.html` is a single self-contained tour exported by the builder itself
(Publish Tour -> Standalone HTML). It needs no server: download it and open it in
a browser, or open it straight from this repository after cloning.

## What it shows

Three connected scenes with a route that revisits the same room, which is the
awkward case when authoring:

1. **Corridor** (start)
2. **Kitchen** — corridor links to the kitchen
3. **Corridor** again — the kitchen links back to the same corridor
4. **Living Room** — the corridor's second link goes on to the living room

Both corridor links sit close together on the panorama, so the tour's on-screen
hotspot list (and the keyboard shortcuts) is the reliable way to pick one. Use
`m` for manual mode, then the hotspot list to walk the route.

## Images

All three panoramas are from [Poly Haven](https://polyhaven.com), which releases
its HDRIs and their tonemapped JPG versions under
[CC0](https://polyhaven.com/license) (public domain dedication). They are
downscaled to 2048x1024 for the demo and embedded in the HTML as WebP.

| Scene | Source |
| --- | --- |
| Corridor | https://polyhaven.com/a/large_corridor |
| Kitchen | https://polyhaven.com/a/blinds |
| Living Room | https://polyhaven.com/a/lythwood_lounge |

No attribution is required by CC0; it is recorded here so the provenance of the
demo is not a mystery to anyone who finds it.

## Regenerating it

Build the tour in the editor, label every scene (Publish is blocked while a
scene is still "untagged"), then Publish Tour with **Standalone HTML** selected
and the web package unchecked. The single HTML is inside the downloaded zip at
`desktop/index.html`.
