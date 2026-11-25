# What to test

What to try in each TestFlight build of the Apple TV app, and what should happen. Newest build first.
A build's list is also the text TestFlight shows for it. What changed in a build is in
[CHANGELOG.md](CHANGELOG.md). The lists start at build 34.

## Next build

Setting up from a phone (new)
- You need an Apple TV where Remedia is not signed in: a new install, or after Settings, Jellyfin Server, Sign Out.
- On Welcome to Remedia the second card is QR Code. Select it. A QR code and a four-digit number appear, with "Waiting for your phone…".
- Point a phone's camera at the code and open the link. The page should be headed with the same four-digit number.
- Enter your server's address, a user name and its password, and choose Send to the Apple TV. Within a few seconds the Apple TV should ask "Connect This Apple TV?" and show that server and user. Use an address that works from where the Apple TV is.
- Choose Connect. Remedia should sign in and open Home.
- Sign out and send again, this time with the page's optional part: open Also set up Seerr or Live TV and enter a Seerr address, a Live TV address with its user name and password (a Dispatcharr server or an Xtream Codes login), or both. The Apple TV's question should list them under the server and the user. After Connect, Settings should say Seerr is Connected, and the side menu should have Live TV with that source's channels.
- Send a setup with a Seerr or Live TV address that is wrong. Remedia should still sign in, and a card should say which was not added. OK opens Home.
- On the page, type a letter into an address's port (requests.example.com:5O55) and choose Send. The page should say that it doesn't read as a server's address, and send nothing.
- Sign out and do it again, and this time choose Don't Connect. The first screen should come back, with the card saying Set Up with Your Phone again.
- Try Send This Page: open the link on another phone or a computer and fill it in there.
- Open the code's screen, leave it with Back, and only then send from the page. Go to the Apple TV's Home Screen and open Remedia again: the QR Code card should say Ready to Connect and have focus.
- Send a wrong password. The Apple TV should say so after Connect, and take a corrected setup sent from the same page.

Playback (the video engine is new: AetherEngine 7.75.0)
- Play a few titles of different kinds that you know well: a 4K film, an older episode, a Live TV channel. Each should start, play, skip and stop as before.
- Play a title with styled subtitles (ASS, as most anime has). The lines should look as before, in their own fonts and places.
- Resume a title part way through, then skip back to before the point you resumed from. It should carry on after a short wait, and skipping forward again should be quick.
- If you have VC-1 video (many older Blu-ray rips are), play one and skip around. The picture should stay smooth.
- On an interlaced Live TV channel (1080i or 576i), moving edges should be clean, with no comb pattern.
- If you have a film or a filmed series ripped from an NTSC DVD (MPEG-2), play it. Motion should be even, without a repeated frame several times a second, and with Match Frame Rate on the TV switches to 24 Hz.

A page with no top picture
- A page has no top picture when none of its newest titles has a wide picture, or with Hero switched off under Settings, Appearance, Library. Its first row should start below the capsule at the top left, with nothing of the row under it. Up, Left and Back from the first row still open the side menu.
- Open such a library from the side menu. It should open at its top, with the first card of its first row highlighted.
- A page with a top picture looks and moves as before, and opens on Play.

## Build 34 (2026-11-23)

A title's page
- Open a film with a cast and a director, and go down to Cast & Crew. The cast and the crew should stand clearly apart, with a tall line between them. Move Right across it: focus goes straight from the last actor to the first of the crew.
- Open a film that is part of a collection and go down to Related. Rest on the collection: its covers fan out to the right, and no line is drawn over them. Move Right to the next title: a moment later the thin line is back between the collection and the related titles.

Still to confirm from earlier builds (all of it is in this build)
- Build 33: the related map's Home button; the opening film's three notes and its zoom; Play carrying the page's picture into the film; the audio and subtitle rows' badges; the Chapters line; Continue Watching keeping its place; a collection's stacked covers; a poster with no artwork; a filter's glide; the sidebar's branch line; a cast photo's travel; the line while Select is held; Request's clock; the Journeys' weekly turns; the Guide's tick and logo tiles; the Time Machine's tape light and lid shadow.
- Build 32: a Time Machine case carried into its film's page, and its shelf while a decade loads; Home's top picture paged quickly; the A to Z strip's large letter; the episode in focus on a show's page; the scrub picture's box.
- Build 31: Continue Watching's "Next" line; where you have seen a cast member; You May Also Like; the Watched line; the Guide's day; Skip Recap on short episodes.
- Builds 28 to 30: the sound button on a film's page; a Dispatcharr away from home; the seek bar going by itself; Who's Watching after a held Play/Pause.
- Earlier: the two Teasers switches; the big picture's sound button; All Titles for a profile with a rating limit; subtitles while muted.

If something is wrong or slow: Settings, About, Send Log, and report the name it shows.
