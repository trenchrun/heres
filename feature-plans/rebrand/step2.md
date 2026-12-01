# Step 2: Logo and app icon

## Goal

Heres gets its mark: three concepts for the user to choose from, then the chosen mark as SVG sources, a macOS app icon generated from them and shipped in the bundle, and light and dark wordmarks for the README.

## Files affected

- `Sources/make-icon/main.swift` (new): renders an SVG into an iconset and builds an `.icns` from it.
- `Package.swift`: executable target `make-icon`. It uses AppKit and isn't a product.
- `branding/icon.svg` (new): the app icon source.
- `branding/mark.svg` (new): the logo mark without the icon's tile.
- `branding/wordmark-light.svg`, `branding/wordmark-dark.svg` (new): the mark beside "Heres", one for light backgrounds and one for dark.
- `branding/README.md` (new): what each asset is for, the palette, minimum size, the font credit if one is used, and the command that regenerates the icon.
- `resources/AppIcon.icns` (new, generated and committed).
- `resources/Info.plist`: `CFBundleIconFile` = `AppIcon`.
- `scripts/build.sh`: copies `resources/AppIcon.icns` into `Contents/Resources/` before signing.
- `CLAUDE.md`, as approved with the plan:
  - The icon command in Commands.
  - `Sources/make-icon` and `branding/` in Architecture.

## Change surface

**`make-icon`**, run from the package root:

```
swift run make-icon <input.svg> <output.icns>
swift run make-icon branding/icon.svg resources/AppIcon.icns
```

- It loads the SVG with `NSImage` and renders it into a temporary `.iconset`: the ten standard images, `icon_16x16.png` through `icon_512x512@2x.png`, in sRGB with alpha.
- It runs `/usr/bin/iconutil -c icns` and writes the output file.
- It exits non-zero with a message naming the problem if the SVG doesn't load, isn't square, or `iconutil` fails.
- It's dev-only: `build.sh` uses the committed `.icns` and never runs it.

**Concepts (the review gate).** This comes first, once `make-icon` exists.
- Three concepts, one per motif:
  1. Branch lanes and commit dots forming an "H": two lanes joined by a merge.
  2. A signet seal, the token an heir inherits, engraved with lanes and a merge.
  3. A Greek meander whose path reads as lanes.
- Each concept has an icon tile, a bare mark and a wordmark sketch.
- They go on a local review page in the scratchpad, opened with `open`. It shows each icon:
  - at 1024, 512, 128, 32 and 16 px;
  - on light and dark backgrounds;
  - beside a Dock-sized row;
  - twice, rendered by the browser from the SVG and by AppKit (`make-icon`, then `iconutil -c iconset` to unpack), so differences in AppKit's renderer show.
- The page's path goes on the `review:` line. The user picks one concept and may ask for changes. Only the chosen concept is committed.

**Design rules:**
- **Icon:**
  - A 1024×1024 canvas drawn to Apple's macOS icon grid: an 824×824 rounded-square body, centered, with a corner radius of about 185.
  - No drop shadow.
  - It must stay legible at 32 px: no detail thinner than about 48 units on the canvas.
- **SVG features:** only what AppKit's SVG renderer draws: paths, basic shapes, solid fills and strokes, linear and radial gradients, opacity, transforms. No filters, masks, embedded images, CSS or `<text>`.
- **Palette:** two or three colors that work on light and dark backgrounds, with hex values recorded in `branding/README.md`. Applying them to the app's UI is out of scope.
- **Wordmark letterforms are outlined paths,** either drawn for Heres or outlined from an OFL-licensed font. The font file isn't committed; its name, license and source go in `branding/README.md`.
- **Wordmark files:**
  - A tight `viewBox` and a transparent background.
  - The light version uses dark ink, the dark version light ink.
  - The README picks between them with `prefers-color-scheme` (step 3).

## Verification

There's no automated test for `make-icon`: it's a dev tool, and its output is checked below. That follows the `tdd` skill's levels.

- The concept review page: the user picks a concept (gate).
- `swift run make-icon branding/icon.svg resources/AppIcon.icns` succeeds. Then `iconutil -c iconset resources/AppIcon.icns -o <scratchpad>/check.iconset` unpacks ten PNGs, and `sips -g pixelWidth -g pixelHeight` shows each has its expected size.
- `make-icon` fails with a message for a missing file and for a non-square SVG.
- A final review page shows the chosen icon as AppKit renders it at every size, and both wordmarks on light and dark backgrounds.
- `scripts/build.sh release`, then:
  - `codesign --verify --deep --strict build/Heres.app` passes.
  - `plutil -extract CFBundleIconFile raw build/Heres.app/Contents/Info.plist` prints `AppIcon`.
  - `Contents/Resources/AppIcon.icns` exists.
- Launch, asked first: the icon shows in the Dock, in Finder's Get Info and in the About panel, in light and dark appearance. If Finder shows a cached icon, `touch build/Heres.app`.
- macOS 26 isn't available on this Mac. When a Tahoe Mac is available, check that the icon isn't wrapped in the gray fallback tile.
