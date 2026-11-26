# What to test

What to try in each TestFlight build of the Apple TV app, and what should happen. Newest build first.
A build's list is also the text TestFlight shows for it. What changed in a build is in
[CHANGELOG.md](CHANGELOG.md). The lists start at build 34.

## Next build

The sidebar's rows under a movie library
- Settings, Appearance lists Collections in Sidebar, Time Machine in Sidebar and Journeys in Sidebar together. Each should say On.
- Switch Collections in Sidebar off and open the sidebar. No movie library should have a Collections row, and the thin line under a library should end at the last row that is left. The library's own page should still have its Collections row and its Collections view.
- Switch it on again. The row should be back at once, with no restart.
- Switch Time Machine in Sidebar off. No movie library should have a Time Machine row, and nothing else should open the Time Machine. Switch it on: the row is back.
- Switch all three off. The libraries should stand with no row and no line under them, and focus should move through the sidebar as usual.

The progress bar's tick
- Pause a title, hold Right for a second and let go. A small hollow tick should stand on the bar where the title is paused, and stay there while you move either way.
- Press Back or Down. The place you moved to is given up, the tick goes, and the title is still paused where it was.
- Do it again and press Select. The title should play from the place you moved to.
- While a title plays, hold Right and let go. The tick should move along with the title. Back leaves the title playing on, with no jump.
- On a paused title, move to the very end and press Select. The title should finish as it does when it plays to its end, and not start over.

A collection's Play button
- Open a collection with a film you are partway through. Play should say Resume, the film's name and the time left, such as "48m left", and play on from where you stopped.
- Finish that film and go back to the collection. The button should name the next film you have not watched, which starts from its beginning.
- With every title watched it should say Play Again.
- For a film with a very long name, the time left gives way first, and then the name ends in dots. The word Resume or Play should never be cut.
- Play on a collection whose first film you are watching again should start that film, with no question about a later one.

## Build 35 (2026-11-25)

Setting up from a phone (new)
- You need an Apple TV where Remedia is not signed in: a new install, or after Settings, Jellyfin Server, Sign Out.
- On Welcome to Remedia the second card is QR Code. Select it. A QR code and a four-digit number appear.
- Point a phone's camera at the code and open the link. The page should be headed with the same number.
- Enter your server's address, a user name and its password, and choose Send to the Apple TV. Within a few seconds the Apple TV should ask "Connect This Apple TV?" and show that server and user. Use an address that works from where the Apple TV is.
- Choose Connect. Remedia should sign in and open Home.
- Sign out and send again with the page's optional part: a Seerr address, a Live TV address with its user name and password (a Dispatcharr server or an Xtream Codes login), or both. The question should list them too. After Connect, Settings should say Seerr is Connected, and the side menu should have Live TV.
- Send a wrong Seerr or Live TV address. Remedia should still sign in, and a card should say which was not added.
- On the page, type a letter into an address's port (requests.example.com:5O55). The page should say it doesn't read as a server's address, and send nothing.
- Choose Don't Connect once. The first screen should come back.
- Try Send This Page: open the link on another phone or a computer and fill it in there.
- Send a wrong password. The Apple TV should say so after Connect, and take a corrected setup from the same page.

Playback (the video engine is new: AetherEngine 7.75.0)
- Play a few titles you know well: a 4K film, an older episode, a Live TV channel. Each should start, play, skip and stop as before.
- A title with styled subtitles (ASS, as most anime has) should show them as before, in their own fonts and places.
- Resume a title part way through, then skip back to before that point. It should carry on after a short wait.
- VC-1 video (many older Blu-ray rips) should stay smooth while you skip around.
- An interlaced Live TV channel (1080i or 576i) should have clean moving edges.
- A film from an NTSC DVD (MPEG-2) should move evenly, and with Match Frame Rate on the TV switches to 24 Hz.

A page with no top picture
- With Hero switched off under Settings, Appearance, Library, or where no new title has a wide picture, the page's first row should start below the capsule at the top left. Up, Left and Back from the first row still open the side menu.
- Open such a library from the side menu. It should open at its top, with the first card of its first row highlighted.

Still to confirm from earlier builds (all of it is in this build)
- Build 34: the wider gap and line between cast and crew; the Related row's line stepping aside for a collection's fanned covers.
- Build 33: the related map's Home button; the opening film; Play carrying the page's picture into the film; the audio and subtitle rows' badges; the Chapters line; a collection's stacked covers; a filter's glide; the Journeys' weekly turns; the Guide's tick and logo tiles.
- Builds 31 and 32: Continue Watching's "Next" line; where you have seen a cast member; You May Also Like; the Guide's day; a Time Machine case carried into its film's page.
- Earlier: the sound buttons; a Dispatcharr away from home; the seek bar going by itself; subtitles while muted.

If something is wrong or slow: Settings, About, Send Log, and report the name it shows.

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
