# Graphink Help

The help book is `GraphSketcher/App/English.lproj/Graphink Help/` (Help ▸ Graphink Help). It is the
only source of the user manual: `tools/site/manual/build.py` turns it into the web manual,
`site/manual/` (see `site/README.md`).

- **Pages.** One HTML file per topic, listed in order in `top.html`. Each page has a `Destination`
  block and a `bottom-nav` block with links to the previous and next pages (the first and last
  link to `top.html`). Link pages with plain relative links (`DrawTool.html`), never `help:` URLs.
  `CommandLineTool.html` describes the helper of the Developer ID build; a Mac App Store build
  leaves it out (see the comment in the page).
- **Screenshots** (`images/`) are drawn by the app's own views in nib-loaded windows that are never
  shown, light appearance, 2 pixels per point (1 for canvases wider than 600 points, shown at half
  size). Regenerate them from a Debug build of the same source, in a logged-in session:

      python3 tools/help/capture-screenshots.py --products BUILD/Debug/Products/Debug \
        --objects BUILD/Debug/Intermediates/GraphSketcher.build/Debug/GraphSketcher.build/Objects-normal/arm64/Graphink.LinkFileList \
        --output /private/tmp/help-shots --install

  Every `<img>` gives `width` and `height` as half its pixels; `build.py --check` enforces it.
- **Search index.** After changing pages, run `tools/help/build-index.sh` (hiutil) and commit both
  `Graphink Help.helpindex` and `Graphink Help.cshelpindex`.
- **Checks.** `tools/site/manual/build.py --check` (fast tier: pages, links, images and
  `site/manual/` up to date) and `Checks/check-help-book.py` (products tier: the help as the built
  app ships it, and the indexes).
