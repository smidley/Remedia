# What to test

What to try in each TestFlight build of the Apple TV app and the Apple Vision Pro app, and what should happen. Newest build first.
A build's list is also the text TestFlight shows for it. What changed in a build is in
[CHANGELOG.md](CHANGELOG.md). The lists start at build 34.

## Next build

- Open a film you have watched: a line above the year should say "Last watched" and the date. An episode and a film you are part way through should too, and a show should give the date you last finished one of its episodes. A title you have not watched shows no such line. Mark a watched film unwatched: the line should go.
- If you have a title spelled with a symbol for a letter, such as ¢ or $, search for it with the letters: it should be listed under Movies & TV.
- On Search, describe a film in a sentence instead of naming it: "Matches by Description" should list films whose descriptions hold your words. Name a show in the sentence, with something that happens in one episode: a row of that show's episodes should appear. When the server is slow to answer, Matches by Description can come first, and the name matches then join above it without moving the row you are on.
- Hold a film or an episode and choose Find a Line, then say a few words somebody says in it: the matching lines should be listed with their times, and selecting one should play from just before it. A title with only picture subtitles should say it has no text subtitles.
- With the Jellyfin X-Ray plugin on your server, play a film it has scanned and pause: "In This Scene" should name the actors on screen. Press Up, then Left or Right, then Select on one: a box should show their biography and films, and Back should close it and leave you on their face. Down from a face should go to the progress bar. Select one of the films in the box: the player should close and that film's page should open, and the title you were watching should resume where you left it. Leave the title paused for 30 seconds: the row should fade as the backdrop comes in. A film the plugin has not scanned should show no row.
- With Seerr connected, open a film from Seerr's Upcoming Movies row on the Search page: its page should say when it comes out, on a line of its own just above the line with the year, such as "In theaters Jan 15, 2027 · Digital Feb 20, 2027". A film that came out in theaters in the last three months should say "In theaters" with its date, plus its digital date if one is known. Open an upcoming series: it should say "Premieres" and its first air date. An older film, or one already out at home, should show its year as before.
- The playback engine is updated to AetherEngine 8.0.0. Play a few titles of different kinds (HDR, Dolby Vision, styled subtitles, TrueHD or Atmos sound): each should start, pause, resume, skip and seek as before, with picture and sound together.
- Live TV: watch several channels for a while and change between them. None should stall, fall silent or drift out of sync. Closed captions should still show, though the text can differ a little on a channel that sends both kinds. If you last chose subtitles in a language a channel offers, they should come on by themselves each time you tune the channel, and Off should turn them off until you change channel.
- If you have a film stored as 1080i in an MKV file (some Blu-ray rips are), play it: it may take a moment longer to start, the TV may switch to a film frame rate, and motion should be even.
- If you have an H.266 (VVC) video, play it. It is decoded in software, so see whether it plays smoothly.

## Build 56 (2026-12-21)

- Christmas (or another holiday) section: a film you have watched should show a small tick in the top-right corner of its card, on the large card and the row cards. Unwatched films should show none.

## Build 55 (2026-12-21)

- Play a few titles of different kinds (a film, an episode, one with several audio tracks, one with styled subtitles) and check that each starts, pauses, resumes and seeks as before. Right after a title starts, the picture should not freeze for a few seconds.
- On an Apple TV connected to a Dolby Atmos receiver or soundbar: pause a title, then press Play/Pause on the remote within the first minute. It should resume.
- Settings, Playback, Upscale SD and 720p on: play a 720p or standard-definition title. The picture should look sharp and play smoothly.
- Play a Dolby Vision title, an SDR title and, if you have one, a 7.1 sound title: each should look and sound as before or better, with no black picture and no dark SDR picture.

- Play a film (or a show's last episode) to its credits until You May Also Like appears. A ring on the card should count down from 30 and the card should then disappear, with no small button left behind, without starting the suggested title. It should not come back when the title ends, and the player should close at the end. Try it again and press Dismiss (or Back) during the countdown: the card should go at once and not return. Play on the card should still start the suggested title. An episode's Up Next card and a collection's next film should behave as before.

- Search for a show with a few episodes so some appear under Episodes & Seasons. Hold Select on an episode: Add to Shortlist should be in the menu. Choose it, then open the menu on that episode, or on another episode of the same show: it should say Remove from Shortlist, and Home's Shortlist bar should list the show. Then hold Select on a film or show you have already watched, in Search and in a library, and add it too: it should stay on the Shortlist. Watch that film again to the end (or mark it unwatched and then watched): it should leave the list at the next read. A film you add unwatched should leave once it is watched, as before.

## Build 54 (2026-12-15)

- Play an episode with a next episode to its credits so the Up Next card appears, then press Dismiss (or Back) and let the credits play to the end. The card should not come back, the next episode should not start, and the player should close at the end. Do the same at the end of a film that offers a next film or You May Also Like. If you leave the card alone for about 15 seconds instead, it folds into its small button and should still come back at the end.

## Build 53 (2026-12-13)

- Home's top picture: each title's logo should read about as large as the others, wide and stacked logos alike. Over a bright part of the picture, pale lettering gets a soft dark shade behind it; over a dark picture nothing changes.
- Spoiler-Safe Episodes (Settings, Appearance, Details): with it on, open a show with watched, part-watched and unwatched episodes. Unwatched and part-watched cards should show the series' wide picture and "Episode N" with no title; watched ones show their own picture and title. Hold Select on a hidden episode, choose Reveal Episode, then hold Select again and choose Hide Episode: it should dissolve into its own picture and back, and nothing should be marked watched. A season's own page and Up Next should hide episodes the same way.
- Shortlist: Add to Shortlist should be in the long-press menu of a film or show on Home, in a library and in Search, and under More on its own page (and say Remove from Shortlist once added). Episodes, collections, playlists and watched titles should not offer it.
- With a title on the Shortlist, a bar appears on Home under Find something to watch. Open it: each title shows how long it has left and when it would end if started now. Select plays or resumes a title; hold Select offers More Info and Remove. A title you watch to its end leaves the list. The page should stay open until you press Menu or it is empty, and the list should still be there after quitting the app, with a separate list for each profile.
- Pick a different audio language in an episode of a show: the show's next episode should start on it. Other shows and films should follow the general audio setting. An episode without that language should fall back to the general setting.
- Play a title with a two-line subtitle and show the controls: the subtitle should lift to clear them and stay raised until that line ends.
- Move between a show's season buttons: the episode list should slide in a short way from the side the season lies on. The artwork and buttons should not move.
- Time Machine: turning the dial should answer every click at once, and the sky should change only after you stop on a decade.
- Find something to watch, Movie, then Finish by: pick a clock time at least an hour away and a mood. Each pick should show how long it has left and when it ends, and none should end after your time. A part-watched film should show Resume.

## Build 52 (2026-12-12)

- With the Apple TV keyboard set to Grid, open Search. The big card (a holiday's or Your year) should fit between the keyboard and the right edge. Type two letters and press Right along a row of results: the selected poster should always be fully on screen, and nothing should be drawn over the keyboard. With the Linear keyboard nothing should look different.
- The playback engine is updated to AetherEngine 7.82.0. Play a few titles of different kinds (HDR, Dolby Vision, AV1, a title with styled subtitles) and some Live TV channels: each should start, seek and sound as before.
- With Upscale SD and 720p on (Settings, Playback), play a 720p title on a 4K TV: it should look at least as sharp as before.
- Play a Dolby Digital Plus Atmos title: it should have sound, in Atmos or in plain 5.1, never silent.
- Play a Matroska file with FLAC sound and styled subtitles: the subtitles should show in their own fonts within a second or so of the first frame.

## Build 51 (2026-12-09)

- With the Apple TV keyboard set to Grid (Settings, General, Keyboard Layout), open Search and press Down on the keys: focus should move to the next row of letters, and Right should reach the results. With the Linear keyboard, Down from the keys should still reach the results.
- The playback engine is updated to AetherEngine 7.80.0. Resume a title part way and skip forward and back a few times: the picture, the time on the seek bar and styled subtitles should stay in step.
- Right after a title starts, press the remote's buttons: the controls should answer at once, with no stall.

## Build 50 (2026-12-08)

- The playback engine is updated to AetherEngine 7.79.1 with FFmpeg 9.1. Play a few titles of different kinds (HDR, Dolby Vision, AV1, a title with styled subtitles) and some Live TV channels: each should start, seek and sound as before.
- A Live TV channel that would not play before (a source that packages channels as fragmented MP4) should now play.
- An interlaced Live TV channel should play smoothly.
- A title with a 7.1.4 PCM soundtrack should play with all its channels on a system that has them.
- Turn subtitles on (or off) in an episode of a show, then play another episode of it: the same choice should come back. Play an episode of a different show and a film: they should follow the general subtitle setting, not that choice.

## Build 49 (2026-12-08)

The first build for Apple Vision Pro.

Getting started
- Sign in to your Jellyfin server with its address, or with the QR code from your phone. A sign-in from your Apple TV in iCloud is offered on the first screen.
- With two users or more, Who's Watching comes up at a start: pick a face, and type the PIN where there is one.

Browsing
- Home, your libraries, Collections, the Time Machine, Journeys and Search are in the sidebar at the window's left edge, which opens when you look at it.
- A title's page has its trailers and extras, cast, related titles, and Play, Watched and More.

Watching
- Play a title: it opens in a player window in your room. The player's buttons hold chapters, subtitles, audio, speed and the title's details.
- Choose Away: the room goes dark and the title plays on a large screen, from where it was. Come back: it carries on in the window.
- While Away, turn the Digital Crown down and back up, and pick a seat with the chair button: the title keeps playing through each, and the room takes a soft light in the title's colour.
- Press the Digital Crown while Away: the title should pause and come back to its window.
- At the credits, Up Next offers the next episode, or a title you may also like.

Live TV
- Add a Live TV source in Settings, or use your server's. Open the Guide and play a channel; channel up and down step through the lineup.
- Open Multiview and add up to four channels.

Tell us where it differs from the Apple TV app, and anything that looks out of place in your room.

## Build 48 (2026-12-03)

Profile pictures
- On Who's Watching, press Down from a face to its pencil and press Select: the picture selector opens (after the PIN, where there is one).
- With one user, choose a picture there: it should show on your Jellyfin account.
- Change your picture in Jellyfin, then leave Remedia and come back: the new picture should show.


## Build 47 (2026-12-03)

Profiles (one user)
- Settings, Jellyfin Server, your user's row: choose a picture. It should show in the side menu and on your Jellyfin account.
- Set a PIN there, then reopen the app: Who's Watching should ask for it. Without a PIN the app opens straight in.
- A held Play/Pause on a Home tile opens Who's Watching; a short press plays when you let go.

Settings
- Move along the rows of Settings: the left panel should show a sketch of what each row sets.
- Change a setting: the sketch's parts should move, appear or fade, not swap all at once.

Home
- Settings, Appearance, Rows: switch Find Something to Watch off; Home should lose its bar. On again, it comes back.

## Build 46 (2026-12-03)

Version
- Settings, About should say 1.0.3 (46).
- After the update, your sign-in, profiles, PINs, Live TV sources and settings should be as you left them.

Setting up from a phone
- Open the QR Code card on a new install: the number should be eight digits, and the phone page should show its last four.
- Send a setup from a phone: it should arrive and sign in as before.

Profiles
- On a profile with a PIN, enter it: it should open as before.
- Type a wrong PIN five times, quit the app and open it again: the wait should still be running.
- Forgot PIN with an empty password should be refused.

Live TV
- Add a Dispatcharr or Tvheadend source with no http:// at an address away from home: it should connect over https.
- Your existing Live TV sources should load their channels and guide as before.

Browsing and playback
- Scroll Home rows and libraries quickly: posters should come in ahead of you, with no jumps.
- Play a film, scrub and leave it: it should behave as before.

## Build 45 (2026-12-02)

Version
- Settings, About should say 1.0.3 (45).

New title cards
- With the app on Home, add a new episode of a show you have never watched: a card should come up in the corner within about a minute.
- On a profile with limits, add an episode of a show that profile cannot see: no card should come up.

## Build 44 (2026-12-02)

Version
- Settings, About should say 1.0.3 (44).
- After the update, your sign-in, profiles, Live TV sources and settings should be as you left them.

Who's Watching
- With two or more profiles, pick another face: it should travel into the picture of the closed side menu as the screen fades.
- Pick the profile already watching: nothing should travel.

Scrubbing
- While a film plays, swipe or hold Right: beside the time over the bar, the distance from where the film is should show (+0:30, then more). Go back past the film's place: it should show −.
- Let the scrub go away, or press Select: the offset should go with it.

Time Machine
- Rest on a DVD or Blu-ray case: as its lid opens, a faint streak of light in its decade's colour should cross it once.
- With Reduce Motion on, no streak.

Setting up from a phone
- On a new install, open the QR Code card and send a setup from a phone: the card should turn over to show the server and the user, with Connect in focus.
- Press Connect: a tick should show once the sign-in has worked. With a wrong password, the card should say so and keep its details.

## Build 43 (2026-12-02)

Version
- Settings, About should say 1.0.3 (43).
- After the update, your sign-in, profiles, Live TV sources and settings should be as you left them.

Opening a library
- Open a movie library, a TV show library and a network from Home: the page should show Loading, then appear whole, with nothing pushed down after it appears.
- With a library's large picture switched off (Settings, Appearance, Library), the same.

Up Next when the server marks no credits
- Play a film whose Jellyfin server has no credits segment for it (no plugin that marks intros and credits), and that has no film of its collection after it. About three minutes before its end, the You May Also Like card should come up, not at the last frame.
- If the film's file has a chapter named End Credits or Credits, the card should come up as that chapter starts.
- A film whose server marks its credits should open the card where the credits start, as before.
- An episode should open Up Next as before: one countdown before its end, or at its credits where they are marked or where a chapter is named for them.

Smaller changes
- Settings, Appearance: with focus on Poster View, the left panel should show a sample shelf that matches the switch.
- Search for part of an episode's title: on its card, the matching letters should be bolder.
- Open a film with more than one cut and choose its line under the buttons: each cut should show its running time, and the cut in focus how much longer or shorter it is.
- Live TV's guide: a long programme at the right edge should end square with a small notch, and round off once scrolled into view.
- Turn the Time Machine's dial: its rim should catch a light as it turns.

## Build 42 (2026-11-30)

Version
- Settings, About should say 1.0.2 (42).
- After the update, your sign-in, profiles, Live TV sources and settings should be as you left them.

Opening film
- Close Remedia from the app switcher and open it again, several times: the film should play smoothly each time, with no stutter in its picture and no break in its three notes.
- After the film, Home's large picture should show its first title for about three seconds before a trailer starts, and should not have moved on to a second title already.
- Settings, Appearance: a row named Startup Video should be listed before Skip Preview, and say On.
- Switch Startup Video off, close Remedia from the app switcher and open it again: the app should open with no film and no sound.
- Switch it back on and open Remedia fresh again: the film should play.

Up Next during the credits
- Play a film that nothing follows to its credits: You May Also Like should come up. Press nothing: after about 15 seconds the card should fold into a small button, and the credits should play on.
- Select on that button should bring the card back. Moving between the card's buttons should keep it up for another 15 seconds.
- Let the film end: the card should come back, and a minute later the player should close.
- A next episode's countdown should count down and start the episode, as before.

Playback engine (AetherEngine 7.78.0)
- Play a film and an episode, pause, skip back and forward, scrub, leave and resume: all should be as before.
- Play an AV1 title: it should show its picture.
- Turn subtitles on, off and on again, with text and picture (PGS) tracks: lines should show as before.
- Press Play/Pause right as a title starts: it should play or pause, and a second press should always work.
- Live TV: start a channel, pause it and play it again, change channels: all should be as before.

Library pages
- Open a movie library and a TV show library: neither should list its own Continue Watching row. Home's Continue Watching row should be there as before.
- Settings, Appearance: under Library, two new groups, Movie Libraries (Continue Watching Off, Collections Row On) and TV Show Libraries (Continue Watching Off, Poster View Off).
- Switch Continue Watching on for movie libraries: a movie library's page should list its Continue Watching row again, and a TV show library's should not.
- Switch Collections Row off: a movie library's page should have no Collections row, and its view button should still offer Collections.
- Switch Poster View on: a TV show library should list its shows as posters, six across, and Home's TV row of shows should be posters too. Switch it off: wide cards again.

## Build 41 (2026-11-29)

Version
- Settings, About should say 1.0.1 (41).
- After the update, your sign-in, profiles, Live TV sources and settings should be as you left them.

Hold menus
- Hold Select on a tile low on the screen: the whole menu should show, with its lower edge clear of the screen's edge.
- With more than 14 playlists, hold Select on a title and choose Add to Playlist: the list should stop short of the top and bottom of the screen, and moving down should reach its last row.
- In that long list, the lowest rows should fade out while more rows are below. Moving down, the top rows should fade too, and at the last row the foot should be clear, with the row in focus never dimmed.
- An ordinary hold menu, whose rows all fit, should look as it did.

Seasonal section on Home
- Settings, Appearance, Rows: a row named Seasonal should be listed with the rows that are on, and say On.
- While a holiday is near (1 to 14 February, 1 to 17 March, or 1 October to 25 December), switch Seasonal off and go to Home: the holiday's section under Continue Watching should be gone at once, with no restart.
- The Search page with nothing typed should still show the holiday's section.
- Back in Settings the row should stand under Hidden from Home. Switch it on: the section should be back on Home.
- Switch it off and choose Reset on that page: Seasonal should be on again.
- With two profiles, switch it off as one and pick the other on Who's Watching: Home should have no holiday section for that profile either.
- From 26 December to 15 January the same switch should hide "Your 2026" on Home, and the Search page should keep it.

Playback engine (AetherEngine 7.77.0)
- Play a film and an episode, pause, skip back and forward, scrub, leave and resume: all should be as before.
- With a receiver or soundbar: play an AV1, VP9, MPEG-2 or VC-1 title with 5.1 sound, then a stereo title. The stereo title should arrive as stereo.
- A 7.1 title of those kinds on a 5.1 soundbar should arrive as 5.1, not stereo.
- A film that used to hitch every few seconds after some minutes should play evenly.
- Scrub a title that has no scrub pictures from the server: pictures should still come while it plays on a good connection, and once it has been paused for a few seconds.
- Live TV: change channels a few times, pause one and return to live. The picture should not freeze.

## Build 40 (2026-11-29)

Episode cards on a show's page
- Open a show: its episodes should be five across, each picture whole, with the episode's number and name under the picture and nothing written over it.
- Move along the episodes: the card in focus grows, its name brightens, and no card covers another's name. A long name ends in "…".
- An older show with 4:3 pictures: each picture should show whole, between bands at its sides.
- Press Down to the rows under the episodes and Up again, and switch seasons: focus should return to an episode each time.

Time Machine
- Move Up to a case: its title should turn amber and bold, and its border should stay as it is at rest.
- On the dial, press Left and Right one decade at a time: the row of decades should slide with the dial and settle, the decade arriving under the pointer growing and turning amber.
- Press Left or Right several times quickly: the row should follow each press and end on the right decade.
- Select on the dial and type a year far from where you are: the row should run through to it. Turn the clickpad's ring too.
- With Reduce Motion on, the row should simply change.

## Build 39 (2026-11-28)

This is build 38 with a new version number, 1.0.0, made for the App Store. Nothing else in the app changed.
- Settings, About should say 1.0.0 (39).
- After the update, everything should be as you left it: your sign-in, your profiles and their PINs, your Live TV sources and your settings.

Rows of shows
- Home: Recently Added for your TV library should be wide cards, four across, each with the show's logo or name and its count of episodes left. The films row stays posters.
- Search page with nothing typed: Top Unwatched Shows should be wide cards.
- Select on a card opens the show. Hold Select for its menu. Back returns to the same card.

A holiday's section (Christmas, from late November)
- The large card should be a film. Hold Select on it and mark it watched: within a few seconds the next film should take the card.
- The row under it should start with films. Move right to its end: when the holiday has more titles, the last card says More.
- Select on More: a page named for the holiday, with its best films on top, a row of episodes, and a list of every film and series. Back returns to More.

A film's page
- Open a film and press Down from its buttons: the title and buttons should slide up off the page, the picture behind should blur, and the first row should come in with focus on it.
- Press Up: the title and buttons come back, with focus on the buttons. Press Down and Up quickly, several times: it should follow each press and never stick.
- On a show with two seasons or more, move along the season pills, then down past the episodes to the rows under them.
- With Reduce Motion on (the Apple TV's Settings, Accessibility, Motion), nothing should slide.

Playback (the video engine is new: AetherEngine 7.76.0)
- Play a few titles you know well: a 4K film, an older episode, a Live TV channel. Each should start, play, skip and stop as before.
- On a slow connection or away from home, start a film and skip forward a few times in its first minute. It should start and land at least as fast as before, and never stall where it played before.
- Skip and scrub around an ordinary 1080p film, then leave it and resume it. Each skip should land where asked, and it should resume where you left it.
- A title with styled subtitles (ASS, as most anime has) should show each line once, in its own fonts and places.
- VC-1 video (many older Blu-ray rips) should show a clean picture while you skip around.
- With Upscale SD and 720p on, an SD title should look as before, or a little cleaner at colour edges.
- An interlaced Live TV channel (1080i or 576i) should look as before.

Still to confirm from earlier builds (all of it is in this build)
- Build 37: an Up Next card left alone for a minute over a finished film closes the player.
- Build 36: the progress bar's hollow tick; a collection's Play button with the time left; Choose Seasons… for requests; a film's cut line; the sidebar's Collections and Time Machine switches.
- Build 35: setting up from a phone with the QR Code card.
- Builds 33 and 34: the related map's Home button; Play carrying the page's picture into the film; the track rows' badges; a collection's stacked covers; the wider gap between cast and crew.
- Earlier: Continue Watching's "Next" line; You May Also Like; the sound buttons; subtitles while muted.

If something is wrong or slow: Settings, About, Send Log, and report the name it shows.

## Build 38 (2026-11-27)

Rows of shows
- Home: Recently Added for your TV library should be wide cards, four across, each with the show's logo or name and its count of episodes left. The films row stays posters.
- Search page with nothing typed: Top Unwatched Shows should be wide cards.
- Select on a card opens the show. Hold Select for its menu. Back returns to the same card.

A holiday's section (Christmas, from late November)
- The large card should be a film. Hold Select on it and mark it watched: within a few seconds the next film should take the card.
- The row under it should start with films. Move right to its end: when the holiday has more titles, the last card says More.
- Select on More: a page named for the holiday, with its best films on top, a row of episodes, and a list of every film and series. Back returns to More.

A film's page
- Open a film and press Down from its buttons: the title and buttons should slide up off the page, the picture behind should blur, and the first row should come in with focus on it.
- Press Up: the title and buttons come back, with focus on the buttons. Press Down and Up quickly, several times: it should follow each press and never stick.
- On a show with two seasons or more, move along the season pills, then down past the episodes to the rows under them.
- With Reduce Motion on (the Apple TV's Settings, Accessibility, Motion), nothing should slide.

Playback (the video engine is new: AetherEngine 7.76.0)
- Play a few titles you know well: a 4K film, an older episode, a Live TV channel. Each should start, play, skip and stop as before.
- On a slow connection or away from home, start a film and skip forward a few times in its first minute. It should start and land at least as fast as before, and never stall where it played before.
- Skip and scrub around an ordinary 1080p film, then leave it and resume it. Each skip should land where asked, and it should resume where you left it.
- A title with styled subtitles (ASS, as most anime has) should show each line once, in its own fonts and places.
- VC-1 video (many older Blu-ray rips) should show a clean picture while you skip around.
- With Upscale SD and 720p on, an SD title should look as before, or a little cleaner at colour edges.
- An interlaced Live TV channel (1080i or 576i) should look as before.

Still to confirm from earlier builds (all of it is in this build)
- Build 37: an Up Next card left alone for a minute over a finished film closes the player.
- Build 36: the progress bar's hollow tick; a collection's Play button with the time left; Choose Seasons… for requests; a film's cut line; the sidebar's Collections and Time Machine switches.
- Build 35: setting up from a phone with the QR Code card.
- Builds 33 and 34: the related map's Home button; Play carrying the page's picture into the film; the track rows' badges; a collection's stacked covers; the wider gap between cast and crew.
- Earlier: Continue Watching's "Next" line; You May Also Like; the sound buttons; subtitles while muted.

If something is wrong or slow: Settings, About, Send Log, and report the name it shows.

## Build 37 (2026-11-26)

Up Next left alone
- Play a film of a collection to its end and press nothing. The Up Next card should stay over the film's end for a minute, and then the player should close back to the page you started from. The next film should not start.
- Do it again, and after half a minute move between Play Next and Dismiss. The minute should begin again from that move.
- While the credits still play, the card should stay for as long as they do, however long that is.
- The same holds for a You May Also Like card left alone after a film, and for an episode's card with the countdown off.
- After an episode, the countdown should still start the next episode as before.

Still to confirm from earlier builds (all of it is in this build)
- Build 36: the progress bar's hollow tick, and Select playing from a paused scrub; a collection's Play button with the time left; Choose Seasons… and Request More Seasons… for requests; a film's cut line under its buttons; the Collections and Time Machine switches for the sidebar.
- Build 35: setting up from a phone with the QR Code card; a page with no top picture starting below the capsule.
- Build 34: the wider gap and line between cast and crew; the Related row's line stepping aside for a collection's fanned covers.
- Build 33: the related map's Home button; the opening film; Play carrying the page's picture into the film; the audio and subtitle rows' badges; the Chapters line; a collection's stacked covers; a filter's glide; the Journeys' weekly turns; the Guide's tick and logo tiles.
- Earlier: Continue Watching's "Next" line; where you have seen a cast member; You May Also Like; the sound buttons; subtitles while muted.

If something is wrong or slow: Settings, About, Send Log, and report the name it shows.

## Build 36 (2026-11-25)

The progress bar's tick
- Pause a title, hold Right for a second and let go. A small hollow tick should stand on the bar where the title is paused, and stay there while you move either way.
- Back or Down gives the place up: the tick goes and the title is still paused where it was. While a title plays, the tick moves along with it, and Back leaves it playing on with no jump.
- Select plays from the place you moved to, also from a paused title. At a paused title's very end it finishes the title and does not start it over.

A collection's Play button
- For a film you are partway through, Play says Resume, the film's name and the time left, such as "48m left", and plays on from there.
- After that film it names the next film you have not watched. With every title watched it says Play Again.
- A very long name: the time left gives way first, then the name ends in dots. The word Resume or Play is never cut.
- Play on a collection whose first film you are watching again starts that film, with no question about a later one.

Requesting seasons (needs Seerr)
- Request on a series you do not have: the card has Cancel and Request, and under them Choose Seasons…. Request asks for every season, as before.
- Choose Seasons… lists each season: ticked, Requested, Partly in your library or In your library. Untick some and press the button. Only the ticked seasons should show in Seerr.
- Afterwards the page's button says which seasons were requested, and Select opens the card again for the rest.
- A show you have in part has Request More Seasons… under More.
- Choose Seasons… is not offered where Seerr's partial series requests are switched off, or when only one season is left.

A film in more than one cut
- A film whose versions are different cuts, such as Theatrical and Extended, has a line under its buttons with the cut and its running time. A film with one file, or with files that differ only in quality, looks as before.
- Down from Play lands on the line, and Up goes back. Select opens Versions: each row leads with the cut and its running time, and the cut you started says Resume with its time.
- Choose another cut. The line, Play and the facts line change, and nothing plays. Play then starts that cut, from its own point.

The sidebar's rows under a movie library
- Settings, Appearance has Collections in Sidebar and Time Machine in Sidebar beside Journeys in Sidebar. Off, that row is gone from under every movie library at once. On, it is back.
- A library's own page keeps its Collections row and view. With its switch off, nothing else opens the Time Machine.

Still to confirm from earlier builds (all of it is in this build)
- Build 35: setting up from a phone with the QR Code card; a page with no top picture starting below the capsule.
- Build 34: the wider gap and line between cast and crew; the Related row's line stepping aside for a collection's fanned covers.
- Build 33: the related map's Home button; the opening film; Play carrying the page's picture into the film; the audio and subtitle rows' badges; the Chapters line; a collection's stacked covers; a filter's glide; the Journeys' weekly turns; the Guide's tick and logo tiles.
- Earlier: Continue Watching's "Next" line; where you have seen a cast member; You May Also Like; the sound buttons; subtitles while muted.

If something is wrong or slow: Settings, About, Send Log, and report the name it shows.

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
