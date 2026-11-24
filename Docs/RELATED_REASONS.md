# Related-title explanations

First phase of the Constellation view in `Docs/IDEAS.md`: a short connection below a
recommended movie or series in the existing Related row. Collections retain their leading
positions and divider. Navigation and Jellyfin's recommendation order stay the same.

## Evidence and priority

The first supported connection wins:

1. A shared director: `Same director: …`
2. A shared cast member, including guest stars: `With …`
3. A shared studio: `Same studio: …`
4. A shared genre: `Genre: …`

People must have the same ID on the same server and the same credit category. Equal person
names alone are not evidence. Ties follow the current title's credit order. Studio and genre
names match without regard to capitalization or whitespace; names are not translated or
expanded into inferred themes. A missing detail response or missing metadata leaves the
poster without a caption. Episodes, seasons, collection tiles and the current title itself
receive no reason. Connections describe shared facts, not Jellyfin's internal ranking.

`Items/{id}/Similar` requests People, Studios and Genres alongside its usual fields and the
current Jellyfin user ID. No per-candidate detail calls, external metadata service or backend
are added. Metadata travels with `RelatedContent`, including through the collection wrapper,
and is compared with the current title's already-loaded detail. There is no new persistent or
cross-profile cache. A refresh recomputes the captions, including removing obsolete ones.

## Presentation

A row with reasons reserves a 64-point caption band for every tile so posters stay aligned.
Artwork dimensions, horizontal pitch and the collection divider's vertical center are
preserved. A row with no reasons keeps its original height. Captions wrap to two lines and
truncate long names; VoiceOver gets the full reason with the title. Reconfiguration, reuse
and placeholder display clear captions and accessibility text. The four label templates are
localized in all eight app languages.

The constellation/map has since been built, in build 31 (More on a film's or a show's page, Explore
Related). Inferred themes remain future work. Trailer playback and encoding preferences are
unaffected.

## Validation

`RemediaRelatedReasonTests` in `RemediaScopeTests.swift` covers priority, conservative person
identity, missing metadata, server scope, deterministic ties, Jellyfin request fields and
user scope, collection composition, refresh results, caption geometry, accessibility and reuse.
Run that class plus the existing Related-row tests on the dedicated Apple TV simulator.
The focused run is `python3 Scripts/run-tests.py RemediaRelatedReasonTests` on a Mac.

Compiled and run on 2026-11-18. The page tests are in the same file, under
"Why a related title is there": they open a film's page and read the words, the posters' places
and the row's height, also after a repaint. Walked with the remote in a 4K simulator against a
throwaway Jellyfin 12.4.0 of made-up films, in English and in Greek: the collection first with its
line, focus along the row, a long name cut after two lines, a title with no reason, a watched
title (which that server then leaves out of its similar titles), and Home with no captions.
Not checked: what VoiceOver speaks, an Apple TV, and tvOS 26.
