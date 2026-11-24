# Ideas

Features of Remedia's own: things worth building that are not about catching up with another app. Catching up lives in [FEATURE_PARITY.md](FEATURE_PARITY.md).

Each entry states the idea, then notes on what the app already has to build it on and what is still undecided. **Six of the eight are built for Apple TV: the Constellation view, Seasonal picks, Season progress, the Time Machine, the Decision Funnel and Journeys. Hidden Gems and Movie Night are ideas**, and for those the notes are a starting point, not decisions. For a built idea the table names the TestFlight build that first had it. What was reported after a build was tried is in `WHAT_TO_TEST.md`, under that build.

Added 2026-11-10. The backlog is the repository's issue list on GitHub.

| Idea | In one line | Status |
|---|---|---|
| [Constellation view](#constellation-view) | Explore related titles visually | Built for Apple TV from a concept mockup: a reason under a Related poster (build 25), and the map itself behind More on a film's or a show's page (build 31) |
| [Hidden Gems](#hidden-gems) | Underrated movies and shows | Idea |
| [Movie Night](#movie-night) | Top picks based on other movies that have been watched in the evening | Idea |
| [Seasonal picks](#seasonal-picks) | Knowing what time of year it is, for holiday movies and episodes | Built for Apple TV as the holiday's section: on the Search page in build 18, on Home in build 20 |
| [Season progress](#season-progress) | See at a glance how far you are through a season | Built for Apple TV from a mockup, in build 4 |
| [The Time Machine](#the-time-machine) | Browse a movie library along a timeline | Built for Apple TV, in build 23, for a movie library's films |
| [The Decision Funnel](#the-decision-funnel) | Two or three simple choices, then three excellent titles | Built for Apple TV as Home's Find something to watch, in build 22 |
| [Journeys](#journeys) | Smart collections that take you through similar titles | Built for Apple TV as themed paths, in build 31 |

## Constellation view

**The idea:** explore related titles visually.

**The concept mockup (2026-11-10).** One title's poster sits in the middle with six related titles around it, and each line carries a label saying why the two belong together (Director, Themes, Similar Vibes, Franchise, Sci-Fi Epics, Cast). The title, its facts, Play and an add button are on the left, and six filters run along the bottom (Related, Cast, Director, Themes, Franchise, More Like This).

Notes on the mockup: as drawn it offers about twenty things to choose from (four tabs, search, a profile, two buttons, the titles, six filters), which is more than the guiding principle allows. The middle title with its six labelled links is the part that carries the idea. "Themes" and "Similar Vibes" need more than Jellyfin's genres and tags give reliably.

**What it could be.** One title in the middle of the screen with the titles related to it around it, joined by lines. Each line says why the two belong together: the same director, shared cast, the same collection, the same studio, or simply "similar". Selecting a neighbour moves it to the middle and draws its own neighbours, so you wander through the library instead of scrolling a list.

**A first step is built** (2026-11-19, in build 25): in the Related row under a film or a show, one line under a poster says why that title is there. It is the first of four that holds: the same director, a cast member both titles have, the same studio, a genre both have. The app works the reasons out itself from what the Jellyfin server says of each related title, which is the first thing "What it needs" below lists. The rules are in `Docs/RELATED_REASONS.md`.

**The map is built** (2026-11-21, for the Apple TV app, in build 31): More on a film's or a show's page has a line Explore Related, which opens the title in the middle of a screen with up to six related titles round it, each on a line with the word for why it is there (Collection, Director, Cast, Studio, Genre, Similar). Selecting a related title moves it to the middle and draws its own six; selecting the middle opens its page. Play/Pause plays the title in focus, Menu goes back one title, and from build 33 a Home button under the middle poster closes the map and whatever it was opened over, and shows Home. The mockup's top bar, its bottom filters and its Play and + buttons are left out, and Themes and Similar Vibes still need outside data. Of "Undecided" below: six titles; it starts from one film or show; Apple TV only.

**What the app already has**
- Similar titles from Jellyfin: `MediaProvider.related(for:kind:)`, which asks the server's `Items/{id}/Similar` (`RemediaCore/MediaProvider/Jellyfin/JellyfinProvider.swift`). Today it fills the Related row on a detail page.
- Cast and crew for a title, and a page per person that lists their titles on the server.
- Genres and studios for a title (`MediaItemDetail`), and collections.

**What it needs**
- The reason for each link. Jellyfin's Similar returns a list with no reasons, so the app would work them out itself from shared people, genre, studio and collection.
- A new screen in UIKit, where focus moves from title to title along the lines.
- A way in: a button on a detail page, and perhaps a choice in a library's View menu beside Titles, Collections and Folders.

**Undecided**
- How many neighbours fit on a TV before it stops being readable.
- Whether it starts from one title, or can start from a person, a genre or a whole library.
- Whether it should work on iPhone and Mac too, or is an Apple TV screen first.

**Elsewhere.** None of the five apps describes a visual map. Neptune browses by person, studio and tag, and Zuno shows a person's frequent collaborators, both as lists.

## Hidden Gems

**The idea:** underrated movies and shows.

**What it could be.** A Home row, and perhaps a row at the top of a library, of titles from your own library that are well regarded and that you have not watched.

**What "underrated" can mean with what a Jellyfin server knows**
- A high community rating (0 to 10) or critic rating (0 to 100), both of which the app already reads (`JFItem.communityRating`, `.criticRating`).
- Not watched by this user, and never started.
- Not already in front of you: not recently added, not in Continue Watching.

**The limit.** Jellyfin gives a score but not how many people voted or how well known a title is. "Well reviewed but little known" needs that from outside (TMDB's vote count and popularity), and outside data is off until Remedia has a backend or a key of the user's own. A first version can be "well rated and unwatched"; the name promises a little more than that.

**What the app already has**
- A Highest Rated sort and an Unwatched Only filter in libraries.
- Top Unwatched Movies and Top Unwatched Shows, on the Search page while nothing is typed (on Discover, in the sidebar, in build 11; on the Search page since build 15): twenty each by community rating, of titles never played. The page's top picture shows ten other well-rated unwatched titles, another ten each day. They are the best rated, not the little known, and they are on the Search page, not on Home.
- The Home row system, where rows can be reordered and hidden (`RemediaCore/Home/`), and `PersonalRows`, which already adds favorites and playlist rows.

**Undecided**
- The threshold: how high a score counts.
- Whether titles change daily, or stay until watched.
- Movies and shows in one row, or one row each.

**Elsewhere.** Zuno has a "Best Unwatched" view. Infuse has twenty random picks a day.

## Movie Night

**The idea:** top picks based on other movies that have been watched in the evening.

**What it could be.** A Home row, or a source for the Home hero, of unwatched movies chosen to resemble the ones this household actually watches in the evening.

**What the app already has**
- When each title was last played: Jellyfin's `LastPlayedDate`, kept by the app as `lastViewedAt`, and how many times (`JFUserData.playCount`).
- Similar titles for any movie, as above, and each movie's genres.
- Live TV's "For You" row, which already learns on the device from what is watched.
- Find something to watch on Home (build 22) and the moods of the Search page (build 17), which pick unwatched titles by kind, length and mood. Neither looks at when a title was watched.

**How it could work.** Take the movies whose last play began in the evening, in the device's own time zone. Collect what they have in common. Rank unwatched movies against that.

**The limits**
- The server keeps only the last time each title was played, not a history, so a movie watched twice counts once.
- One Jellyfin user is one history. A household sharing a user gets shared picks.

**Undecided**
- What counts as evening.
- Whether the row shows all day, or only appears in the evening.
- Movies only, as the name says, or a matching row for shows.

**Elsewhere.** Neptune has "Recommended" and a plugin-based "Because You Watched". Zuno has "Zuno Picks". None of the five describes picks tied to the time of day.

## Seasonal picks

**The idea:** awareness about what time of year it is, for holiday movies and episodes.

**Built** (2026-11-14, for the Apple TV app) as the holiday's section: on the Search page since build 18, and on Home, right under Continue Watching, since build 20. While a holiday is near, one large card of your best rated film or series of that holiday stands over a row of up to twenty more of your films, series and single episodes of it. Five holidays, one at a time: Valentine's Day (1 to 14 February), St. Patrick's Day (1 to 17 March), Halloween (October), Thanksgiving (1 November to Thanksgiving Day, on a device whose region is the United States) and Christmas (from the day after, or from 1 December elsewhere, to the 25th). It was built differently from the notes below in three ways. It is a section with a fixed place and no switch, not a Home row to reorder or hide. A film or a series counts by its tags on the server, which are TMDB's keywords as Jellyfin files them, or by its name, and an episode by its name alone, with no backend. And no holiday can be switched off by itself. Of "Undecided" below: the five holidays above, each from a fixed day; an episode's card is its show's picture over the episode's number and name. The notes below were written before it was built.

**What it could be.** A Home row that appears as a holiday approaches and goes when it has passed: Halloween titles in October, Christmas titles in December. It includes single episodes as well as movies, such as the Thanksgiving episode of a show you are watching.

**How a title could be recognised as seasonal, on the device**
- A Jellyfin genre such as Holiday, a tag, or a collection named for a holiday.
- Words in the title and overview.
- For episodes, the episode's own title and overview.

TMDB's keywords would do this better, and they need the backend.

**What the app already has**
- Date-aware code to follow: the Halloween easter egg (`HalloweenBats`, October 31 only) and the Year in Review card (`YearInReview.year(showingOn:)`, December to mid January).
- The Home row system, so the row can be reordered and switched off like any other.

**Undecided**
- Which holidays, and for which countries. Holidays differ by country and hemisphere.
- How many days before a holiday the row appears.
- How an episode is shown: on its own, or as "the Christmas episode of" its show.
- Whether each holiday can be switched off separately.

**Elsewhere.** Moonfin has a seasonal row of holiday movies for nine holidays, each of which can be switched off, with the country following the device. It needs Moonfin's server plugin and does not mention episodes. Holiday episodes, and needing no plugin, would be the difference.

## Season progress

**The idea:** a screen where a user can see the progress of the season they are on of a show, with a simple layout and an easy to understand visual representation of that progress. It came with a mockup (2026-11-10).

**What the mockup shows.** The show's artwork across the whole screen. Over it, from the top: the title, one line of facts and a two-line overview; three buttons (Resume S3 E4, mark watched, more); the seasons in one line with the current one picked out; a progress line with one point per episode, filled through the episodes watched and part of the way to the one in progress; and under it the season's episodes as cards, with the episode number and title on the still, a tick on the watched ones and the next one in focus. All of it is on one screen.

**Added while it was being built (2026-11-10):** rather than a conventional vertical episode list, you move along a season timeline. Completed episodes are marked, the next episode is highlighted, and switching seasons happens without leaving the screen.

**Built, for Apple TV (2026-11-10, in build 4).** A show's page opens the way the mockup lays it out: under the title and its buttons come the seasons in one line, the progress line, and six episode cards.
- **The line** has one point per episode, over its card, and moves with the cards. It is filled through the episodes watched and part of the way to the one in progress. A watched episode's point is ticked and the next episode's is a ring. Each season's line starts at its first episode and ends at its last: it breaks where the rail has a season divider. It moves with the app's one set of timings, as one bar (`RemediaMotion.flow`): one continuous flow for a season, not one for each episode. A single front runs along it, through the episodes in order: when the page arrives, once the rail has slid to another season, and when progress changes while the page is open, forward or back. A watched episode's point fills as the front crosses it. The line is simply there for a card you move to. The first build (2026-11-10) drew each card's piece as a bar of its own, so it arrived as short dashes that joined (`season-progress-fill-in.png`, `season-progress-season-change.png`).
- **A card** is the episode's still with its number and title on it, a tick in the corner once it is watched, and a play mark on the episode to watch next.
- **In focus** (build 32), a card has a brighter title and a short tick from its point on the line down to the card. The ring stays on the episode up next.
- **Moving.** The page opens on the Resume button, as before. Down lands on the next episode and the page stays put. Left and Right move along the season and on into the next one. Moving across the seasons brings that season's episodes under the line.
- **Further down** are the rows the page had before: cast, extras, related, reviews.
- **Where it lives.** Which episode is next and how far the line is filled is `RemediaSeasonProgress` in `RemediaCore/Remedia/`. The views are in `Remedia/Remedia/`. The inherited page files call them in a few lines marked "Remedia:".

**Decided while building.** Any of them can change.
- The mockup's "Series > The Expanse" trail is left out. The app has none, and the guiding principle asks for minimal navigation. (The mockup's logo and the bar across its top are left out as well: the app keeps its sidebar.)
- Focus and the line keep the app's white. Purple would be a change on every screen, so it is its own question (below).
- The rows below the episodes stay, further down. The page's buttons are the app's (Play, Watched and More), and the two lines of facts under the title stay.
- The next episode is worked out from the episodes' own watched state, so the line moves on as soon as an episode is finished. It agrees with the server's Next Up when episodes are watched in order. Specials wait their turn, as they do in Next Up: one is next only while it is in progress, or once nothing else is left.
- A long season rests with the next episode fourth of the six on screen, and the line runs off both edges.
- A card has no description, duration or progress bar. The line carries the progress, and More Info is in the menu a held Select opens.
- A movie's page is unchanged.

**Still undecided**
- Purple as the app's accent, as the mockup has it on the selected season, the line and the focused card.
- Select on a season still opens the inherited season page, which is a vertical list of episodes.
- A show with one season lists no seasons, which leaves a gap between the buttons and the line.

**Not verified.** When it was built it had been seen only in the simulator, with a made-up show: the layout in pictures, Down and Up through simulated presses, the line drawing in (as the page opens, and on a jump to another season) in screen recordings. Left and Right along the line are the focus engine's own moves and could not be simulated. Not on an Apple TV, not with a real remote, and not against a live Jellyfin server. The animation that opens a carousel card into the page had not been watched.

## The Time Machine

**The idea:** browse movies and television along a continuous timeline. Move left toward older decades or right toward newer releases, and the titles change fluidly as you move through time.

**Built** (2026-11-18, in build 23), for one movie library's films. It differs from the idea in two ways: it has no television, and it moves by decade and by year on a dial, not along one unbroken line.

Time Machine under a Movies library in the sidebar opens a full-screen console in the available decade nearest the 1990s. Turn the Siri Remote’s clickpad ring or press Left and Right to travel. Select the dial to enter a four-digit year. Up moves to the cases. Select a case for title details and press Back to return to it. A sound plays as it opens (build 24). Turning the dial does not empty the shelf (build 32): a decade already visited is there at once, and a slower one keeps the old cases for a moment, then shows dim empty cases until its films arrive.

Each decade opens with the highest community-rated movie from each year in that movie library. Ties favor the current profile’s most-played movie. All titles orders the movies by play count, then rating. On this day shows a movie released on today’s month and day in an earlier year, with a credit or studio fact when Jellyfin has one.

The open sidebar breaks into staggered falling strips to reveal a damaged spacecraft cabin. Steam and sparks return from alternating ports while browsing. The port lamp dips at irregular intervals. Crossing into another decade takes the ship through star trails to a new view. Moving between titles bends the same view briefly.

The release year determines what sits on the shelf. Movies appear on silver film reels before 1977, illustrated VHS sleeves through 1996, charcoal DVD cases through 2005 and translucent blue Blu-ray cases from 2006. Focus slides a cassette partway out of its sleeve or opens a disc case at its hinge. The disc uses the movie’s Jellyfin Disc artwork when available, with a title-printed silver disc as the fallback.

## The Decision Funnel

**Built** (2026-11-17, in build 22) as Find something to watch on Home: Movie or Show, a length, then Feel-Good, Edge of Your Seat or Surprise me, and up to three unwatched titles. It differs from the idea in its answers: the second and third questions have three each, not two (two lengths or Any length; two moods or Surprise me). Since then every step has a Home button (build 26), a question that comes back shows the answer it was given, and the cards stay dark in focus (both build 31). Of "Undecided" below: the questions do not change with the time of day; a show is timed by its first regular episode; and a show with an episode started or played is left out. The notes below were written before it was built; the design and what was built since are in `Docs/DECISION_FUNNEL.md`.

**The idea:** start with two or three simple choices: Movie or Show, Quick or Long, Light or Intense. Each selection narrows the library until you have three excellent choices.

**What it could be.** Three questions, one to a screen, two large answers each. After the last, three titles and nothing else: play one, or ask again.

**What the app already has**
- Movie or show: the kind of every title.
- Quick or long: every title's runtime.
- Genres from the server, a community rating and often a critic rating, and what has been watched.

**What it needs**
- A rule for "Light or Intense". Genres can carry it (comedy, family and animation on one side; thriller, horror and war on the other), and many titles sit in between.
- A rule for "excellent": unwatched, well rated, and not the same three every time.
- A new screen, and a way in that is one press from Home.

**Undecided**
- Which questions, and whether they change with the time of day. Movie Night is a neighbour of this idea.
- What "quick" means for a show: one episode, or a short series.
- Whether titles in Continue Watching are left out, or offered as the first answer.

**Note.** Of the ideas on this page, this one is the guiding principle as a screen: fewer choices, but better choices at every step.

## Journeys

**The idea:** a smart collection of movies that have similarities and can take the user on a journey.

**Built (2026-11-21, in build 31), as themed paths.** A journey is a theme in the app (twelve of them in build 31 and thirty-two from build 33, told by the films' tags): its eight best rated films, in the order they were made, with the watched ones ticked and Play on the next. They live under Movies in the sidebar, or as a row on the Search page, by a switch in Settings, Appearance (Journeys in Sidebar). From build 33 twelve are shown at a time and the set moves on each Monday, a journey with a film part-watched, or watched in the last four weeks, stays, and each card shows another of its films' pictures each day. It differs from the idea and its mockups in three ways: the app makes the journeys, from themes it knows; the films' order is the year they were made; and no reason is said under a film. What follows is the idea as it stood before.

**Two mockups (2026-11-10):**
- A collection as a page. A wide picture, the word Collection, the name "Epic Journeys", one sentence saying what holds it together ("Thoughtfully chosen movies and shows about exploration, discovery, and the human spirit."), one button (Browse Collection), and under "In This Collection" a row of six posters with View All.
- A path through titles. "Watch Journey" over one title with Play and Details, then "Your Watch Journey": four titles joined by a line, the watched one ticked, the current one larger, and under each the reason it follows ("Similar Themes", "Similar Tone", "Shared Director"). Below them, four ways onward: an actor, the director and two themes.

**What the app already has**
- The server's own collections, as a view of a library and as a row on a title's page.
- Similar titles from Jellyfin, a title's cast and crew, its genres and studios.
- What has been watched, for the ticks.

**What it needs**
- Something to make a collection "smart": the app would group titles itself, by shared people, genre, studio or the server's collections. A theme such as exploration is more than genres give. Jellyfin's tags might carry it, and the app does not read tags today.
- A sentence for each collection. With no backend, the app can only assemble one from what it knows ("Films directed by ...").
- An order that makes a path: what comes next, and why. The reasons are the ones the Constellation view needs, so the two ideas share their hardest part.

**Undecided**
- Who makes a journey: the app, the person who runs the server (a collection with an order), or both.
- How Journeys and the Constellation view differ in use. A path has a next step and a map has neighbours; they may be one feature seen two ways.
- Where a journey is reached from. Both mockups draw a bar across the top (Home, Discover, Collections or Journey, Library, search, a profile); the app keeps its sidebar, so there is no such bar, and a Jellyfin sign-in has no Discover or Collections section today.

## What the first four share

- The first four on this page work from your own library on your own Jellyfin server. A first version of each needs no outside service; Hidden Gems is the one that gets better with one.
- Three are Home rows. Each should arrive as a row that can be reordered and switched off in Settings, like every other row.
- The logic that picks titles belongs in `RemediaCore/`, on the shared provider code, so iPhone and Mac get it as well as Apple TV.
- None has been ordered against the build list in [FEATURE_PARITY.md](FEATURE_PARITY.md#what-to-build-in-order).
- Two of the four are built since this was written, neither as a Home row with a switch: the Constellation view as a screen behind More on a title's page, and Seasonal picks as a section with a fixed place on Home and on the Search page.
