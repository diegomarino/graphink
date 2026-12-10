# Press images

`press.js` renders `site/press/`, the images for app directories and press listed in
[docs/press-kit.md](../../../docs/press-kit.md):

- **Icons.** `icon-flat-1024.png` is `UI/LogoStudy/Delivery/GraphSketcher.icon` rendered by Icon
  Composer's `ictool` (macOS, Default rendition). `icon-1024.png` puts an 824-pixel rendering on a
  transparent 1024 canvas with a soft shadow (the macOS icon grid); `icon-512.png` and
  `icon-256.png` are `sips` reductions of it.
- **Screenshots.** Each `screenshot-N-name.html` lays out one 2880×1800 image in the landing page's
  graph-paper style; it is saved as `screenshot-N-name.png` plus a 1440×900 JPEG (q 88).

## Sources

`sources/` holds what the pages show, all drawn by Graphink itself:

| File | Made by |
| --- | --- |
| `press-window-{lesson,example,paste,data}.png` | `tools/help/capture-screenshots.py --press` from a Debug build: whole document windows (1280 × 846 pt at 2×, light appearance) drawn offscreen by the app's own views, never shown or captured from the screen (`CapturePress` in `tools/help/HelpScreenshots.m`) |
| `presets/{paper,sketch,chalkboard,studio,editorial}.png` | `presets-spec.json` with `"style"` set to each preset, through `graphink create` and `graphink render --scale 2` |

The terminal on `screenshot-5-export` is HTML; its commands and output are copied from a real
`graphink` run on the tax incidence lesson and `presets-spec.json`. Re-run them if the tool's
output changes.

## Run

Needs Node and Playwright with Chromium (`npm install -g playwright && npx playwright install
chromium`) and Xcode with Icon Composer. From the repository root:

```bash
root=$(mktemp -d /private/tmp/graphink-build.XXXXXX)
.github/scripts/build.sh Debug "$root"
python3 tools/help/capture-screenshots.py --press --products "$root/Debug/Products/Debug" \
  --objects "$root/Debug/Intermediates/GraphSketcher.build/Debug/GraphSketcher.build/Objects-normal/arm64/Graphink.LinkFileList" \
  --output /private/tmp/press-shots
cp /private/tmp/press-shots/images/press-window-*.png tools/site/press/sources/

graphink=$root/Debug/Products/Debug/Graphink.app/Contents/Helpers/graphink
for style in paper sketch chalkboard studio editorial; do
  python3 -c "import json,sys; d=json.load(open('tools/site/press/presets-spec.json')); d['style']=sys.argv[1]; print(json.dumps(d))" "$style" > "/private/tmp/$style.json"
  "$graphink" create "/private/tmp/$style.json" -o "/private/tmp/$style.graphink" --force
  "$graphink" render "/private/tmp/$style.graphink" -o "tools/site/press/sources/presets/$style.png" --scale 2 --force
done

NODE_PATH="$(npm root -g)" node tools/site/press/press.js
```

Re-run it when the window, the examples, the tagline or the icon change.
