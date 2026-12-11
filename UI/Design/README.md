# Graphink control glyphs (original vector family)

The toolbar and inspector images of the Mac app: 54 original SVG masters and the PDFs the app
loads. The PDFs ship in the asset catalog `GraphSketcher/App/Images/Icons.xcassets` under the
names nibs, `Graph.toolbar` and code request (`lockIcon`, `axisTitleX`...). The original
images of those names are deleted, so nothing (the app, a check, the help screenshot tool)
can load them, and no registration step runs at launch.

## Production deliverables

- [54 original editable SVG masters](Production) and
  [machine-readable meanings/provenance index](Production/meanings.json).
- [The asset catalog](../../GraphSketcher/App/Images/Icons.xcassets): one
  `<name>.imageset` per icon, holding `<name>.pdf` and its `Contents.json`.
- [Per-file hashes and dimensions of the 85 original images](asset-inventory.json), a
  baseline from 2026-11-12 (all but `experimental.png` are now deleted), and
  [provenance](PROVENANCE.md).

Coverage: all 18 toolbar names; all 35 used inspector images/sections; the used
12×51pt error-bar sheet diagram. No fancy-checkbox files, cursors, experimental
badge, branding, app/document icons or dependency assets. The originals these
replace, the cursors and the fancy checkboxes were deleted on 2026-12-11; licenses
are unchanged. Generated shape/dash menu artwork is Objective-C,
outside these exported resource names.

Toolbar masters use the authorized 24pt grid, 1.5pt rounded strokes and graph
nodes. Inspector point sizes/aspect ratios match the originals: 32pt axis
controls, 24pt section tabs, 19×12/24×12pt line samples, 12pt point/shadow
samples, 14×18pt canvas indicators and 84×12pt arrow illustrations. Tiny
illustrations use a calibrated 1.25pt stroke. All masters contain geometry,
not fonts, embedded legacy art or raster images.

## Catalog contract

`Icons.xcassets` holds exactly 54 imagesets, one per name in Production/meanings.json.
Each holds one single-scale PDF named after the imageset and a `Contents.json` with
`preserves-vector-representation` and `template-rendering-intent` (`template` for all 54
today; reduced alpha is intentional for contextual axes, transparent-window and disabled
previews). actool compiles it into `Assets.car`; AppKit takes each image's point size from
its PDF page box, which matches the original image's size and the master's viewBox.

Control meanings, sizes and source names live in Production/meanings.json. No PNG, TIFF or
PDF of these names exists outside the catalog: a loose file of the same name would compete
with it.

Native section labels, tooltips, localization and accessibility come from the app, not
the artwork: the sidebar's sections are labelled Style, Axes, Canvas and Data.

## Reproduce and verify

Use existing Python 3/Pillow, librsvg and Poppler; no new packages were added.
Export reads SVG masters; it does not recreate their geometry from legacy art.
Default export regenerates the 54 imagesets in Icons.xcassets (PDF and
Contents.json). Export failure is nonzero and partial outputs are retained;
do not hand off a failed regeneration.

```sh
python3 UI/Design/export-production-icons.py --help
python3 UI/Design/export-production-icons.py
python3 UI/Design/check-production-icons.py
python3 UI/Design/check-production-rendering.py
```

Use `--output` with a new directory to export a review copy instead. Checks
pin all 54 names and original inspector sizes, the exact catalog layout and
template intent, source geometry-only elements, one-page PDF boxes, zero raster
PDF images, the removal of the originals, unclipped/nonempty rendered alpha and
SVG/PDF alpha agreement.
The rendering check renders every exported PDF in light and dark, using
transient raster intermediates. PDF creation timestamps may vary; the SVG
masters are the reproducible geometric authority. Product builds need none
of these export tools because the PDFs are pre-generated and committed.

## Studies

- [Representative seven-glyph sheet](representative-icons.svg), exported with
  `export-icons.py`.
- [Sidebar study](sidebar-mockup-light-dark.png), with its [editable SVG](sidebar-mockup.svg)
  and [builder](build-sidebar-mockup.py): a 520 × 440 pt canvas beside a 280 pt sidebar with
  the four-section icon and label selector, as later implemented. Its menu presentation and
  sample values were design proposals; the native controls are the app's.

File and render checks establish resource completeness and geometry. `Checks/ModernImagesChecks.m`
loads the 54 images from a built app (see docs/CONTRIBUTING-CI.md); custom-cell tinting, Retina
optical quality and VoiceOver behavior remain native checks.
