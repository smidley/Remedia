REMEDIA — FICTIONAL DEMO MEDIA

Four original fictional movie concepts created for Remedia's screenshots, app demos and website mockups:

Signal at the Edge (2026) — Science Fiction / Mystery
The universe has been listening.
At a remote desert observatory, a radio astronomer receives a transmission in her own voice—recorded tomorrow. As the messages draw closer, she must decide which future deserves an answer.

The Velvet Switch (2025) — Crime / Thriller
One perfect night. Two impossible exits.
A meticulous art restorer agrees to switch a priceless painting during the final gala at a landmark hotel. When the guests vanish and the doors lock, she discovers someone else has planned a very different theft.

Where the Pines Remember (2025) — Drama
Some paths lead you back.
Returning to close her father's mountain workshop, a furniture maker finds a series of unfinished chairs, each intended for someone he never managed to thank. Delivering them becomes the journey she thought she had left behind.

Milo & the Lantern Sea (2026) — Family / Animation / Adventure
Small paws. A very big ocean.
When the moon's lantern falls into the sea, a young otter and a stubborn little seabird set sail in a leaf boat to return it. Their only map is a trail of glowing creatures that appears after everyone else falls asleep.

EACH MOVIE FOLDER CONTAINS

- poster.png: 1024 × 1536, finished portrait artwork with title and tagline.
- fanart.png: 1672 × 941, approximately 16:9, matching backdrop without text. Subjects are placed mainly on the right to leave space for Remedia's title and controls.
- movie.nfo: title, year, synopsis, tagline, genres, sample age classification and fictional feature runtime.
- Title (Year).mp4: a 12-second, silent, 1280 × 720 preview displaying the backdrop. These are sample clips, not animated trailers or full movies.
- prompts.json: the exact poster and backdrop prompts.

content.json contains all four movie records, relative asset paths, prompts and preview durations. Its title/year/genres/rating/minutes/tagline/summary fields follow the existing demo library's vocabulary. It uses generated artwork paths instead of the old FLUX renderer's seeds and is not a drop-in input for the old render.py/build.py pipeline.

USING THE ASSETS

For website or UI mockups, use poster.png in portrait shelves and fanart.png behind app text. Keep the fictional title and story paired with their matching artwork.

For a Jellyfin demo, add the included movies/ folder as a Movies library. A separate library called Movies-demo fits the repository's screenshot-mode naming convention. The folders use local movie.nfo, poster.png and fanart.png files. Disable external metadata and artwork fetchers for this demo library if you want to avoid matching these fictional titles to real releases. No server has been changed by creating this pack.

The movie.nfo runtime is fictional feature-length metadata; the included MP4 actually lasts 12 seconds. Jellyfin may display the probed 12-second duration. Replace the preview clips with longer test videos if you need feature-length playback or Continue Watching testing.

All four titles, stories, dates and classifications are invented demonstration content. PG and PG-13 values are sample UI metadata, not official ratings. Artwork was made with built-in image generation, with the poster supplied as the reference for its matching backdrop. No actor likenesses, studio marks or existing franchise characters were requested.

REFERENCE DOCUMENTATION

Jellyfin movie organization:
https://jellyfin.org/docs/general/server/media/movies/

Jellyfin local NFO metadata:
https://jellyfin.org/docs/general/server/metadata/nfo/

Created November 10, 2026.
