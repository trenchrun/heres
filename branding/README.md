# Branding

The Heres mark: two branch lanes joined by a merge, forming an H.

| File | Use |
|---|---|
| `icon.svg` | The app icon source: a 1024 canvas drawn to Apple's macOS icon grid, an 824 rounded square with a corner radius of 185 and no shadow. |
| `mark.svg` | The mark alone, on a transparent background, for light or dark backgrounds. |
| `wordmark-light.svg` | The mark as the H of "Heres", in dark ink for light backgrounds. |
| `wordmark-dark.svg` | The same in light ink for dark backgrounds. |
| `screenshots/` | The README's and the website's screenshots, each in light and dark: the window, 1600 px wide, the notes and review crops, 1200 px wide, and the worktree overview at 2x. |
| `social-preview.png` | The repository's social preview, 1280 × 640, as uploaded in Settings › General, and the website's link preview. |

`resources/AppIcon.icns` is generated from `icon.svg` and committed; `scripts/build.sh` copies it into the app. After changing `icon.svg`, regenerate it:

```
swift run make-icon branding/icon.svg resources/AppIcon.icns
```

The Claude Code plugin's icon, `plugin/.claude-plugin/icon.png`, is the icon's 1024 px image. After regenerating the icon, extract it again:

```
iconutil -c iconset resources/AppIcon.icns -o /tmp/AppIcon.iconset
cp /tmp/AppIcon.iconset/icon_512x512@2x.png plugin/.claude-plugin/icon.png
```

## Palette

| Colour | Hex | Use |
|---|---|---|
| Navy | `#26355A` → `#121A2B` | The icon's tile, a top-to-bottom gradient |
| Teal | `#3DD6C3` on navy, `#14B8A6` elsewhere | The left lane |
| Amber | `#FFB547` on navy, `#F59E0B` elsewhere | The right lane and the merge |
| Ink | `#141B2D` light, `#F2F4F8` dark | The wordmark's letters |

## Minimum sizes

- Icon: 16 px, the smallest iconset image.
- Mark: 16 px high.
- Wordmark: 20 px high.

## Editing the SVGs

AppKit renders `icon.svg` into the icon, so the sources use only what its SVG renderer draws: paths, basic shapes, solid fills and strokes, linear and radial gradients, opacity and transforms. No filters, masks, embedded images, CSS or `<text>`. On the icon canvas, no detail is thinner than about 48 units, so the icon stays legible at 32 px.

## Font

The wordmark's letters are outlines of Mukta Mahee Bold by Ek Type, licensed under the [SIL Open Font License 1.1](https://openfontlicense.org). It ships with macOS (`/System/Library/Fonts/MuktaMahee.ttc`) and is on [Google Fonts](https://fonts.google.com/specimen/Mukta+Mahee). The font file isn't committed.
