REMEDIA — BRAND & SETTINGS ASSET KIT / V3
Designed November 11, 2026

START HERE
brand-overview.png previews the app icon family and Apple TV artwork.
settings-overview.png previews the settings tiles beside their small glyphs.
revision-comparison.png shows the Appearance, Playback and Live TV corrections.

WHAT IS INCLUDED
• Four app icon editions: Cinema (primary), Colour, White, Pixel.
• Matching Apple TV tiles in 400×240, 800×480 and 1280×768.
• Square app icon exports from 16×16 through 1024×1024.
• Standard Top Shelf banners: 1920×720 and 3840×1440.
• Wide Top Shelf banners: 2320×720 and 4640×1440.
• A transparent brand mark and a restrained welcome starfield.
• 41 original settings glyphs, including 39 for current or conditional video-app pages and two optional Music/Photos glyphs.
• Settings tiles at 540×540 and 1080×1080, matching the current Apple TV panel size.
• Editable SVG originals, monochrome PNG glyphs at 24/48/72 pixels, and two importable Xcode asset catalogs.
• Exact repository-to-artwork mappings and the complete raster generation prompts.

DESIGN
The existing R/play idea is retained with a broader, clearer aperture and a more restrained cyan, cobalt and periwinkle treatment. Cinema adds a shallow satin edge and subtle projector light; Colour removes that dimensionality; White is monochrome; Pixel deliberately uses a stepped silhouette.

Settings artwork uses one 24-unit drawing grid, 1.8-unit strokes, rounded joins and simple silhouettes. Category colors retain useful distinctions: violet for appearance, blue for playback, teal for Live TV, amber for servers and filters, and cool neutrals for storage and About. The symbols are original authored paths, not extracted SF Symbol artwork. Small glyphs have transparent backgrounds and can be tinted by the app. Large tiles keep the same geometry, with a dark category-tinted surface.

FOLDERS
masters/                  Original image-generation outputs
app-icons/                Square PNG icon exports and smaller sizes
tv-tiles/                 Flattened landscape tile exports
top-shelf/                Standard and wide banner exports
brand/                    Transparent mark
welcome/                  Starfield texture exports
settings/svg/             Monochrome editable SVG glyphs
settings/color-svg/       Category-colored editable SVG glyphs
settings/tiles-svg/       Editable large SVG tiles
settings/png/             24/48/72-pixel transparent glyphs
settings/tiles/           540/1080-pixel tiles
SettingsIcons.xcassets/   Named template-image glyph catalog
SettingsTiles.xcassets/   Named original-color tile catalog

REPOSITORY MAPPING
Reviewed smidley/Remedia at commit db51d9418801d4d532327d85aa08a633648a8b39.
asset-map.json and asset-map.csv identify the existing raster assets and their new exports.
settings-map.json and settings-map.csv map all 40 SettingsPage entries in SettingsDescriptors.swift. The JSON also maps all five focus-dependent Appearance sections: Home, Library, Details, Live TV and Extras, plus iOS/macOS categories such as Account and Downloads.

REVISION 3
Appearance uses a clean paint roller with a continuous handle. Playback has a centered play symbol and connected monitor stand. Live TV has balanced antennae, a centered play symbol and connected stand. The set also corrects glyph placement, theme margins, skip-control spacing, the Custom Words plus sign, the source icon and cloud bounds. Small glyphs are aligned with their preview tiles. alignment-check.json records visible bounds for all 41 glyphs: at most 0.13 units from the center of a 24-unit grid, with at least a one-unit outer margin.

ADOPTION NOTES
This directory contains design sources and prepared exports. Its catalogs are not yet included in an app target, and no runtime image-loading code has been changed. The shipping app-icon pipeline remains Scripts/make-icons.py, followed by Scripts/mac-icon.py, using Branding/remedia-logo.png. Adopt a selected master through that pipeline rather than hand-editing its generated PNGs. Keep icons and Top Shelf banners mark-only, as required by the repository guide.

SettingsLeftPanelView currently creates its images with UIImage(systemName:) and changes section icons with a symbol-specific transition. To adopt the custom images, load the named catalog assets and use an image crossfade for section changes. Preserve the existing page descriptions, focus behavior, titles and visibility rules. Choose either the glyph catalog inside the existing icon container or the complete tile catalog; do not stack both backgrounds. A native app build and device review are still needed after integration.

Apple TV home-screen tiles in this pack are flattened visual designs. They are not replacement .imagestack parallax layers. The repo's Front/Middle/Back layers need aligned new exports during integration. The square icon exports are opaque and unmasked; platform-specific macOS icon presentation also needs integration review.

The large Top Shelf outputs are resampled exports, not independently generated native-resolution artwork. Cropping preserves the lockup proportions. The transparent symbol has a different canvas from LaunchRiver and requires a layout check before substitution.

WelcomeFlow.png and WelcomeSpill.png are numerical control textures used by WelcomeGlowShader, not decorative images. They were intentionally not redesigned as pictures. If the new mark is adopted in that animation, regenerate its control maps through the existing tools/welcome/flow_map.py pipeline and test the effect. The supplied starfield is the decorative background texture.

Music and Photos are disabled by the current RemediaScope flags; those two optional glyphs are included only to cover the inherited source definitions. Likewise, a source mapping does not enable hidden Plex/Emby or other conditional pages. Third-party brand artwork such as TMDBLogo is outside this redesign.

PROVENANCE & CHECKS
Brand raster artwork was created with the built-in image-generation tool using the repo imagery as visual reference. Exact prompts are in generation-prompts.json. Settings vectors were authored directly for this set and rasterized without modifying their paths. All SVG files parse, catalog filenames resolve, page mappings are complete, and PNG export dimensions were checked. The preview boards were visually inspected, including the transparent mark on a light background.
