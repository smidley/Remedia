# Decision Funnel

First implementation of the Decision Funnel idea in [IDEAS.md](IDEAS.md#the-decision-funnel), for Apple TV.

Home has one compact **Find something to watch** action after Continue Watching and the seasonal section,
or after the hero when those are absent. The existing sidebar stays as it is.

1. **Movie or Show.**
2. **Time:** up to 90 or 120 minutes for a movie; up to 30 or 60 for a show's first episode; or Any length.
3. **Mood:** Feel-Good, Edge of Your Seat, or Surprise me (any mood).

The answer is at most three unwatched titles from the signed-in user's visible Jellyfin libraries.
Each card shows artwork, its title, runtime when known, the episode number for a show, and the mood
or Unwatched. Select or Play/Pause starts that exact movie or episode through the existing player.
Back moves through the questions and then returns to Home. Another three advances through the matches
without repeating a title in the visit. Changing choices starts a new selection.

## Selection

- Reads `RemediaLibraryListing`, the user-scoped full catalog used by Moods. It does not use Discover's
  hundred-title limit. No Seerr/request-only titles are offered.
- Reuses the current mood predicates and unwatched rules. Unknown mood metadata is not guessed.
- Ratings of 8+ come first, then 7+, then lower ratings, then unrated titles. A per-visit seed varies the
  order inside each band; the same visit and choices keep a stable order.
- De-duplicates matching copies by external id and identical item references.
- A time cap is inclusive and never relaxed. A missing, nonfinite or nonpositive duration cannot meet it.
  Any length allows an unknown duration.
- A show is timed by its earliest regular episode in season/episode order. Specials are skipped. The
  whole show is left out if any episode has been played or is in progress, including when the catalog's
  series counters were stale. A shorter later episode never replaces a long pilot.
- Requests episodes for at most four shows concurrently and retains the answers only for that visit.
  Ranking the catalog runs off the main actor.
- Network failures show Try Again and do not advance the cursor. Cancelled or superseded work cannot
  consume picks or publish a late result. Each screen/request checks the current provider identity;
  the existing profile gate dismisses the old user's page on a switch.

## Code and checks

- Rules: `RemediaCore/Remedia/RemediaDecisionFunnel.swift`.
- Visit and episode lookups: `Remedia/Remedia/RemediaFunnelSearch.swift`.
- Home entry and screens: the `RemediaFunnel*` files in `Remedia/Remedia/`.
- Existing integration points: `RemediaNetworkRow` and `ShelfRowCell`.
- Tests: `RemediaTests/Unit/RemediaDecisionFunnelTests.swift`.
- New strings are in all eight supported languages through `Scripts/translations` and the existing catalog generator.

Shared model code also compiles into the other app targets; those targets have not been checked.

On a dedicated test simulator with no real-server sign-in, run the focused tests before the full suite:

```sh
xcodebuild -project Remedia.xcodeproj -scheme Remedia \
  -destination 'platform=tvOS Simulator,name=Apple TV 4K (4th generation)' \
  -only-testing:RemediaTests/RemediaDecisionFunnelTests test
python3 Scripts/translate.py --check
```

Use `WHAT_TO_TEST.md` for the subsequent walk through the screen with a test Jellyfin library.

## As built

The text above describes the first implementation. Find something to watch has been in TestFlight since
build 22. Since then its screens have changed in these ways:

- **Home's bar** wears a white line while it is in focus (build 25).
- **Every step has a Home button** (build 26). It stands beside Back under the answers and under the picks,
  and alone on the first question, where Back went Home already. One press closes the page onto Home. The
  remote's Back still goes back one question.
- **A question that comes back shows the answer it was given**, in focus and with a small tick (build 31).
  The same answer given again keeps the answers after it; another one forgets them. The answers stand while
  the page is open, also after a pick is played, and nothing is kept after it.
- **The answer and pick cards stay dark in focus**, with a white rim and a brighter symbol, where they turned
  white (build 31). Under a held Select the card's symbol presses in, and it springs back as the answer is
  given.

One thing the text above leaves unsaid: a pick plays as Select or Play/Pause is let go, so with two or more
users saved a held Play/Pause opens Who's Watching and plays nothing.

- **Finish by** is a fourth choice of the time question, for a movie and for a show. It offers the next four
  whole hours that are at least an hour away. At 8:40 p.m.: 10:00, 11:00, midnight and 1:00 a.m. Every estimate
  counts from the moment of the answer: `now` plus what is left. A movie left part way counts too: with a
  resume point (`WatchProgressPolicy`) its remaining time is the runtime less the saved position, its card
  says Resume, and Play starts at exactly that position (`explicitStartOffset`). A saved position that is no
  resume point starts from the beginning and is timed from the full runtime. A show is still one never started,
  timed by its first regular episode. A runtime that is unknown never qualifies, and nothing is promised for it.
  Each pick shows the pause screen's line, "1 hr 15 min left · Ends at 9:55 PM" (`PauseScreenText.timeLine`).
  The deadline is a date, so a time after midnight needs no special case. The rules are
  `RemediaDecisionFunnel.landing`, `deadlines`, `fits` and `start`.
