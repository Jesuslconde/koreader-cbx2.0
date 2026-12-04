# KOReader Dynamic Panel Zoom

A KOReader plugin that automatically detects and displays comic and manga panels one by one for a seamless reading experience on E-Ink devices. 

No pre-processing, external scripts, or JSON files required — it analyzes the page on the fly. Comics that carry **embedded CBXY panel metadata** use it instead, for exact, reproducible panels.

<p align="center">
  <img src="https://github.com/user-attachments/assets/839285a6-00c0-4308-82cb-ba637a2e0284" width="300" alt="Demo GIF showing Dynamic Panel Zoom in action" style="border: 5px solid #ccc; border-radius: 4px;">
</p>

## Features
- **🤖 Real-time Detection:** Analyzes pages instantly using KOReader's native engine.
- **📖 Focused View:** Centers each panel and masks adjacent content to reduce distractions.
- **⚡ Smart Pre-loading:** Renders the next panel in the background for zero-lag transitions.
- **🔄 Reading Direction:** Supports Left-to-Right (Western) and Right-to-Left (Manga).
- **🔍 Hold-to-Zoom Mode:** Long-press on any panel to instantly enter a free-zoom state with smart text padding to read cut-off speech bubbles or admire wide landscape art.
- **📐 Embedded CBXY metadata (CBZ):** if a page ships authored panel geometry inside the file, those panels are used verbatim instead of being detected. No re-processing, no sidecar files.
- **↔️ Landscape rows:** on a wide screen, the panels of a row are shown together as one unit instead of one narrow strip at a time.

## Embedded CBXY metadata

[CBXY](https://github.com/ngafar/cbxy) is an open format for authored panel
geometry. This plugin reads the **embedded** layout: page documents live in a
reserved `cbxy/` directory inside the comic, mirroring the page path. (The
published CBXY v0.1.0 specification describes a *sidecar* `.cbxy` file instead;
embedding is the direction proposed for v0.2, because a sidecar has to be
imported, exported and kept in sync by every library manager.)

```text
MyComic.cbz
├── page-001.jpg
├── page-002.jpg
├── Art/page-003.png
└── cbxy/
    ├── page-001.json
    ├── page-002.json
    └── Art/page-003.json
```

```json
{"page": "page-001.jpg", "width": 1680, "height": 2583,
 "panels": [{"x": 0.035, "y": 0.058, "w": 0.388, "h": 0.286}]}
```

Behaviour:

- Coordinates are normalized fractions with the origin at the top-left, and the
  **array order is the reading order**. Authored panels are never re-sorted,
  merged or divided — unlike detected ones.
- A page **without** a document keeps the on-the-fly detector.
- An explicit `"panels": []` means "show the whole page" and suppresses
  detection for that page.
- Malformed metadata is ignored and falls back to detection.
- Only **CBZ** is supported for now (CBR/CBT later).
- The panel you stop on is remembered per document, so reopening returns to it.
  Progress sync (kosync) is page-level, as always.

**Expected page order:** the page list matches MuPDF's CBZ reader exactly (same
extension list, same case-insensitive natural sort), so `page-2.jpg` sorts
before `page-10.jpg` and metadata lands on the right page.

You can turn the feature off in **Panel Zoom → Embedded CBXY metadata → Prefer
authored panels when present**.

## Landscape: one row per view

On a portrait screen a single panel fills the display, so one panel per view is
right. On a landscape screen the same panel becomes a narrow strip in the
middle, wasting most of it; the natural unit there is **the row**.

With **Standard panel settings → Landscape: group each row into one view** (on by
default) the panels the author laid out side by side are shown together:

- a row is detected from geometry: panels whose vertical centres are close
  (relative to the median panel height) belong together;
- the row's box is the union of its panels, so the gutter and any speech bubbles
  between them come along;
- a panel much taller than the rest (one that spans two rows) is kept as its own
  unit, so it doesn't swallow a row and a half;
- turning the device rebuilds the units automatically.

This applies to detected panels too, and it only ever runs in landscape.
Portrait behaviour is unchanged.

## Installation
1. Download the latest `dynamic_panelzoom.koplugin.zip` from [Releases](https://github.com/JorgeTheFox/koreader-dynamic-panelzoom/releases).
2. Unzip and copy the `dynamic_panelzoom.koplugin` folder to your KOReader's `plugins/` directory.
3. Restart KOReader.

## Usage
1. Open a comic (`.cbz`, `.pdf`, etc.) in "full page mode": fit = full and view mode = page (see the gif above).
2. Go to the top menu, tap on the document tab and check **Allow panel zoom**.
3. Select **Reading direction**:
   - **Left-to-Right (LTR)** for Western comics
   - **Right-to-Left (RTL)** for Manga/Eastern comics
4. **Standard panel settings** (Optional):
   - **Show adjacent page content:** Toggle whether parts of the page outside the current panel are masked or visible. On a very tall phone screen this used to grow a wide panel by 2–3×, pulling in the rows above and below; growth is now capped at 20% per side, so it only adds a little context.
   - **Landscape: group each row into one view:** on a wide screen, show all panels of a row as one unit (see below).
   - **Padding around panel:** Adds a margin (`0%` to `10%`) around the detected panel for the standard panel view.
5. **Hold-to-Zoom settings** (Optional):
   - **Hold-to-Zoom padding:** Adds a safe margin (`2%` to `20%`) around the detected panel to capture overlapping speech bubbles when long-pressing.
   - **Initial zoom level:** Choose how the zoom mode starts (`1.0x Fit` to `2.0x Heavy Zoom`).
6. **Navigation:**
   - Long-press on a panel to enable panel view.
   - Tap the **edges** of the screen to move between panels or pages.
   - **Hold (Long-press)** anywhere while viewing a panel to trigger the **Free Zoom Mode**.
   - Tap the **center** to exit panel view.
   - Swipes and pans are deliberately ignored while a panel is shown: KOReader binds them to page turns, and letting them through would change the page behind the viewer so that the next tap skipped it.

## Known Issues
- **Full page mode Only:** If you use the plugin without full page view, you may see some repeated panels.

- *Tested primarily on Linux (Native/AppImage) and Kindle Colorsoft (2025).*

## Credits & License
Inspired by Kaito0's [panelreader.koplugin](https://github.com/Kaito0/panelreader.koplugin), but built from scratch to use on-the-fly detection via Leptonica instead of pre-generated JSON files.

Embedded CBXY support was contributed on top of that: authored metadata is used when present, detection when it is not.

Licensed under the MIT License.

## Tests

The CBXY module has pure-Lua tests that run without KOReader:

```bash
lua tests/run.lua
# without a JSON library installed:
DKJSON_PATH=/path/to/dkjson.lua lua tests/run.lua
```
