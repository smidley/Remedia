# Remedia artwork collection

The final revision of the Remedia brand and settings designs, with original sources, prepared exports, and asset catalogs. The website and fictional demo library use the companion artwork linked below.

![App icon editions and Apple TV artwork](brand-overview.png)

![Corrected Appearance, Playback and Live TV icons](revision-comparison.png)

![Settings icon family](settings-overview.png)

## Included

| Artwork | Files |
| --- | --- |
| Cinema, Colour, White and Pixel app icons | `masters/`, `app-icons/` |
| Apple TV tiles, Top Shelf banners, welcome background and transparent mark | `tv-tiles/`, `top-shelf/`, `welcome/`, `brand/` |
| 41 settings glyphs and matching tiles | `settings/`, `SettingsIcons.xcassets/`, `SettingsTiles.xcassets/` |
| Current asset and settings-page mappings | `asset-map.json`, `settings-map.json` and their CSV copies |
| Exact raster generation prompts | `generation-prompts.json` |
| Dimension, catalog and alignment results | `validation.json`, `alignment-check.json` |
| Four fictional movies and four Live TV programs | [Demo library](../../tools/screenshots/demo/remedia/) |
| Website with optimized image exports | Kept with the website, which is not part of this repository |

## Integration status

These assets are added for review and adoption. No app target includes these catalogs yet, and existing runtime icons are unchanged. [README.txt](README.txt) describes the export sizes and integration details.

The current app icon pipeline remains `Scripts/make-icons.py` followed by `Scripts/mac-icon.py`, using `Branding/remedia-logo.png`. Adopt a chosen master through that pipeline. The supplied Apple TV tiles are flattened artwork, not finished parallax layers. The welcome animation's numerical flow/spill maps require regeneration if its mark changes.

The custom settings glyphs are original SVG paths. Load their catalog names as images rather than SF Symbols, and use an image crossfade for section changes. Music and Photos glyphs are optional source coverage; they do not change Remedia's disabled feature flags.

Artwork follows the repository license. Generation prompts and fictional-media notices travel with the assets.
