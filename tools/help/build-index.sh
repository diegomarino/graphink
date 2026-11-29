#!/bin/bash
# Regenerate the search indexes of Graphink Help with hiutil (macOS): Graphink Help.helpindex (the
# older format) and Graphink Help.cshelpindex (Core Spotlight), with anchors. Run after any change to
# the help pages; Checks/check-help-book.py fails when their pages or anchors are out of date.
# hiutil's output is not byte-for-byte reproducible, so only rerun it when the pages changed.
set -euo pipefail
cd "$(dirname "$0")/../../GraphSketcher/App/English.lproj"
book="Graphink Help"
hiutil -I lsm -C -a -s en -f "$book/$book.helpindex" "$book"
hiutil -I corespotlight -C -a -s en -l en -f "$book/$book.cshelpindex" "$book"
echo "Indexed $(find "$book" -name '*.html' | wc -l | tr -d ' ') pages into $book/$book.helpindex and .cshelpindex"
