# Changelog

What changed in each build of the Apple TV app and the Apple Vision Pro app, newest first. What to test in a build is in
[WHAT_TO_TEST.md](WHAT_TO_TEST.md).

The App Store shows a version, such as 1.0.0. The app shows its version and its build under Settings, About,
such as 1.0.0 (39). Every build goes to TestFlight and has an entry below, under its build number. A version on
the App Store is one of those builds, and holds that build's entry and every entry under it. Each version is also a release on GitHub, linked here:

<!-- When a build is sent to the App Store, add its row here, newest first, and a GitHub release named for the version, tagged v<version> on the build's commit. -->
| Version on the App Store | Is build | Sent to Apple | New since the version before |
| --- | --- | --- | --- |
| [1.0.8](https://github.com/smidley/Remedia/releases/tag/v1.0.8) | 56 | 2026-12-21 | [Builds 54 to 56](#build-56-2026-12-21) |
| [1.0.7](https://github.com/smidley/Remedia/releases/tag/v1.0.7) | 53 | 2026-12-13 | [Build 53](#build-53-2026-12-13) |
| [1.0.6](https://github.com/smidley/Remedia/releases/tag/v1.0.6) | 52 | 2026-12-12 | [Build 52](#build-52-2026-12-12) |
| [1.0.5](https://github.com/smidley/Remedia/releases/tag/v1.0.5) | 51 | 2026-12-09 | [Build 51](#build-51-2026-12-09) |
| [1.0.4](https://github.com/smidley/Remedia/releases/tag/v1.0.4) | 50 | 2026-12-08 | [Build 50](#build-50-2026-12-08) |
| [1.0.3](https://github.com/smidley/Remedia/releases/tag/v1.0.3) | 48 | 2026-12-03 | [Builds 43 to 48](#build-48-2026-12-03) |
| [1.0.2](https://github.com/smidley/Remedia/releases/tag/v1.0.2) | 42 | 2026-11-30 | [Build 42](#build-42-2026-11-30) |
| [1.0.1](https://github.com/smidley/Remedia/releases/tag/v1.0.1) | 41 | 2026-11-29 | [Builds 40 and 41](#build-41-2026-11-29) |
| [1.0.0](https://github.com/smidley/Remedia/releases/tag/v1.0.0) | 39 | 2026-11-28 | [Builds 36 to 39](#build-39-2026-11-28) |
| [0.1.0](https://github.com/smidley/Remedia/releases/tag/v0.1.0) | 35 | 2026-11-25 | [Builds 1 to 35](#build-35-2026-11-25) |

A version is on the App Store once Apple has approved it. Builds 36 to 38 went to TestFlight numbered 0.1.0 and
are not in version 0.1.0 on the App Store: they are new in 1.0.0. Build 40 went to TestFlight numbered 1.0.0 and
is not in version 1.0.0 on the App Store: it is new in 1.0.1. Build 41 is numbered 1.0.1. Build 42 is numbered 1.0.2. Builds 43 to 48 are numbered 1.0.3, and version 1.0.3 is build 48. Build 49 is the Apple Vision Pro app, numbered 1.0. Build 50 is numbered 1.0.4, and version 1.0.4 is build 50. Build 51 is numbered 1.0.5, and version 1.0.5 is build 51. Build 52 is numbered 1.0.6, and version 1.0.6 is build 52. Build 53 is numbered 1.0.7, and version 1.0.7 is build 53. Builds 54, 55 and 56 are numbered 1.0.8, and version 1.0.8 is build 56.

## Next build

- A film, show or episode you have watched says when you last watched it, on a line on its page.
- Search finds a title spelled with a symbol for a letter, such as ¢ or $, when you type the letter.
- Fixed: the search keys could be gone after typing a name or words on a screen opened from Search.
- Search understands more than names. From three words it adds Matches by Description, and naming a show adds that show's episodes that match the rest. These rows don't wait for the server's name search, and stay when it fails.
- Find a Line: hold a film or an episode, say words you remember, and play from that line.
- With the Jellyfin X-Ray plugin on your server, pausing a title it has scanned shows In This Scene: the actors on screen and who they play. Press Up to reach them and Select for one's biography and films; selecting a film closes the player, your place kept, and opens its page. The row fades away when the backdrop comes in.
- A title from Seerr that is not out at home yet now says when it comes out on its page, on a line of its own above the facts line: a film's theatrical date, including one from the last 90 days, and its digital date while it is still to come ("In theaters Dec 18, 2026 · Digital Jan 20, 2027"), a series' first air date ("Premieres Jan 15, 2027"). A film whose digital date has passed or whose theatrical release was longer ago, and a title with no full date, keep the year.
- The playback engine is AetherEngine 8.0.0 (7.85.0 before). Its notes say that a Live TV channel whose broadcast clock restarts or jumps should no longer stall, go silent or drift out of sync, that a source which stops answering is tried again with waits in between instead of all at once, and that playback no longer freezes minutes after a long outage. Resuming or seeking in an MKV with no seek index no longer reads the file up to that point, TrueHD sound that ran a quarter to half a second late in some files is on time, some films stored as 1080i video can play at their own frame rate, a channel with both kinds of closed captions now shows the newer (CEA-708) text, and a Live TV channel that offers its own subtitles in your saved subtitle language now turns them on. It also adds H.266 (VVC) video, decoded in software.

## Build 56 (2026-12-21)

- Fixed: a film you have watched now shows a tick on its card in the holiday section, as a watched show does in a library.

## Build 55 (2026-12-21)

- The playback engine is AetherEngine 7.85.0 (7.82.0 before). Its notes say that Play/Pause resumes during the Atmos pause grace instead of only Select doing so, that the player no longer freezes for 2 to 5 s right after a title starts while the audio route comes up, that remote Matroska files could start and resume sooner on slow links, that sound no longer runs ahead for AAC and AC-3 titles and re-encoded TrueHD, and that a zero-length ASS subtitle event no longer shows for 5 s. A Dolby Vision title whose stream carries no Dolby Vision data now plays its HDR10 picture instead of a black one, SDR on the software route is no longer drawn darker than on the native route, and 7.1 sound on the software route plays its side and back pairs from the right speakers. With Upscale SD and 720p on, the picture is finished with a Lanczos filter, and H.264 and HEVC could use less processor time under the upscaler. Interlaced pictures that are deinterlaced on the GPU cost less.

- You May Also Like: the card now counts down 30 seconds in a ring and then goes away for good, without starting anything. Dismiss, or Back, puts it away at once. Either way it leaves no button behind and does not come back for the rest of the title, and the player closes when the title ends.

- Shortlist: an episode or a season in Search results can now be added to the Shortlist, as its show (hold Select on it and choose Add to Shortlist). A film or a show you have already watched can be added too. A title now leaves the Shortlist the next time you watch it after you added it, not because it was already watched.

## Build 54 (2026-12-15)

- Fixed: when you dismissed the Up Next card (or You May Also Like) during the credits, it came back at the end of the title and could start the next episode. A card you dismiss now stays away, and the player closes when the title ends. A card that folded away by itself after a short while still comes back at the end.

## Build 53 (2026-12-13)

- Spoiler-safe episodes: a new switch under Settings, Appearance, Details. With it on, an episode you have not watched, or have only started, shows the series' wide picture and its number instead of its own picture, title and plot, on a show's page, a season's page and the Up Next card. Hold Select on an episode and choose Reveal Episode to see it, and Hide Episode to hide it again. Watched episodes show as before, and each profile has its own choice.
- Switching seasons on a show's page now slides the episode list in from the side the season lies on, while the artwork, heading and season buttons stay still.
- Time Machine: the sky in the window changes once the dial has rested on a decade, instead of on every click, and the light reaches the metal rim a moment after the sky.
- Find something to watch: the time question has a new choice, Finish by. Pick a clock time and each pick shows when it would end if you start now. A film you left part way counts by what is left of it and offers Resume from that place.
- Subtitles: a line that the playback controls pushed up stays raised after the controls hide, until that line ends, instead of dropping back while you read it. The next line sits in its normal place.
- The audio language is remembered for each TV show: choosing an audio track in an episode applies to that show's other episodes, and leaves other shows and films alone. A show with no choice of its own follows the general audio setting.
- Shortlist: a film or a show can be set aside from its long-press menu or from More on its page (Add to Shortlist). While the Shortlist holds a title, Home has a Shortlist bar under Find something to watch. It opens the picks side by side, each with what it takes and when it would end if you started now. Select plays a title, and holding Select offers More Info and Remove from Shortlist. Each profile has its own shortlist, and a title leaves it by itself once it has been watched. A title that is watched already is not offered.
- Home's top picture: a title's logo is sized by its visible lettering, so wide wordmarks and stacked logos read about as large, and pale lettering over a bright part of the picture gets a soft shade behind it.

## Build 52 (2026-12-12)

- Fixed: on the Search tab with the Grid keyboard layout, the results now fit beside the keyboard. The holiday and year cards no longer run off the right edge, rows scroll to bring the selected poster fully into view, and a poster that scrolls away is cut at the keyboard instead of drawn over it.
- The playback engine is AetherEngine 7.82.0. With Upscale SD and 720p on, 720p titles are scaled with a sharper filter. A title in an Atmos soundtrack that played silent now falls back to its 5.1 core. A short network dropout is less likely to end a title or a Live TV channel, and a Matroska file with FLAC sound loads its subtitle fonts sooner.

## Build 51 (2026-12-09)

- Fixed: on the Search tab with the Grid keyboard layout, Down now moves between the keyboard's rows instead of jumping to the results.
- The playback engine is AetherEngine 7.80.0. After a seek or a resume, the clock and styled subtitles stay in step with the picture, and the remote no longer stalls for a moment after a title starts.

## Build 50 (2026-12-08)

- The playback engine is AetherEngine 7.79.1, with FFmpeg 9.1. Live TV channels packaged as fragmented MP4 now play, a 7.1.4 or 9.1.6 PCM soundtrack plays at full width, and interlaced channels are deinterlaced faster on the GPU.
- Home and Search: the holiday section's large card shows another of the holiday's five best unwatched films each day.
- Subtitles are remembered for each TV show: a subtitle choice made in an episode applies to that show's other episodes, and leaves other shows and films alone. A show with no choice of its own follows the general subtitle setting.

## Build 49 (2026-12-08)

- Remedia for Apple Vision Pro: the first TestFlight build, version 1.0. Browse your Jellyfin libraries in a window, watch in your room or in a dark full-immersion cinema, and watch Live TV, up to four channels at once.
- Apple Vision Pro: in the cinema, the Digital Crown lets your room back in at the edges, the walls take a soft light in the title's colour, and Seat moves the screen to Front, Middle or Back.

## Build 48 (2026-12-03)

- Who's Watching has a pencil under each face to change its picture, in place of holding Select.
- A picture changed on the Jellyfin server now replaces the one chosen on the Apple TV.
- Fixed: with one user, a picture chosen on Who's Watching was not set on Jellyfin.


## Build 47 (2026-12-03)

- Settings: the left panel shows a small sketch of what each row sets, and the sketch changes with the setting.
- Profiles: with one user, Settings lets you choose a picture (also set on Jellyfin) and set a PIN; with a PIN, Who's Watching asks it when the app opens.
- Settings, Appearance, Rows: a switch hides Home's Find Something to Watch bar.

## Build 46 (2026-12-03)

- Setting up from a phone: the number on the Apple TV is eight digits; its last four are the ones the phone page shows. A setup that names an address of the Apple TV itself is refused. The Apple TV now sends its key when it opens a code.
- Profiles: a PIN is kept scrambled, and the wait after wrong tries lasts across restarts. Forgot PIN checks one password at a time and refuses an empty one.
- Seerr: a profile is signed in by itself only over https or on the home network. A Seerr reached over plain http away from home shows a profile with limits no titles to request.
- A play link opens the title's page for a profile with limits instead of playing it.
- Live TV: a Dispatcharr or Tvheadend address typed with no scheme is https unless the server is at home. Logins and keys go only to the server they were saved for. Playlists, guides and pictures have smaller download limits.
- The speech model's download starts when the servers are read, not when a title starts.
- Lists fetch their posters ahead, and full-size pictures are asked for at the screen's size.
- Smoother Home rows, player and Guide: less redrawing, fewer timers, more work off the main thread.
- Crash reporting stays off unless a real project is set up.

## Build 45 (2026-12-02)

- A new episode of any show you can watch now gets a card in the corner, not only shows you watch or asked for.

## Build 44 (2026-12-02)

- Who's Watching: the face you pick travels into the closed side menu's picture.
- Scrubbing shows how far ahead or back of the film you are, beside the time (+2:10, −0:35).
- The Time Machine: a DVD or Blu-ray case catches a faint streak of its decade's colour as it opens.
- Setting up from a phone: when the setup arrives, the QR card turns over to show the server and the user, with Connect in focus, and a tick once the sign-in has worked.

## Build 43 (2026-12-02)

- The version number is 1.0.3.
- Fixed: You May Also Like and Up Next came up only at the very end of a film whose server marks no credits. They now come up at a chapter named for the credits, and otherwise about three minutes before a film's end.
- Fixed: a library's page, and a network's, genre's or mood's, showed its list first and then pushed it down as
  the large picture and the rows above it arrived. The page now shows Loading until those have answered, then
  appears whole.
- Settings, Appearance, Poster View: the left panel shows a sample shelf, as wide cards or as posters.
- Search: on an episode's card, the letters of its title that match what was typed are bolder.
- A film's Versions list shows each cut's running time in a column, and the cut in focus says how much longer or
  shorter it is than the chosen cut.
- Live TV's guide: a programme that runs past the right edge is cut square there with a notch, and its rounded
  end comes back once it is scrolled into view.
- The Time Machine's dial catches the window's light on its rim as it turns.

## Build 42 (2026-11-30)

- The version number is 1.0.2.
- Settings, Appearance has a new switch, Startup Video, on unless switched off. Off, the app opens without its
  opening film.
- Fixed: on a fresh start, Home's large picture could start a title's trailer beneath the opening film, and move
  on to its next title, while the film was still playing. Nothing plays beneath the film now, and the large
  picture's first title has its full time once the film has gone.
- Fixed: an Up Next card that counts nothing down (You May Also Like, a collection's next film) stood over
  the credits until they ended. Left alone for 15 seconds while the credits play, it now folds into its
  button, and the credits play on. At the title's end the card is back, as before.
- The log's line for the opening film also says how the film ran: the film's own time beside the time since it
  was told to play, how late its zoom began, and how often the sound's route changed.
- The playback engine is AetherEngine 7.78.0.
- Fixed: AV1 on an Apple TV that decodes AV1 in hardware could play its sound over a black picture. AV1 is
  decoded in software on every Apple TV now.
- Fixed: on a Matroska file whose first subtitle track is a forced track that starts late, a picture subtitle
  (PGS) could miss its lines right after a skip.
- Play/Pause pressed while a title is still loading does nothing until the title has loaded.
- On a TV or cable that refuses the HDR signal, the first HDR title finds that out once, and later HDR titles
  start without the same wait until the app next comes back from the background.
- A movie library's page and a TV show library's no longer list their own Continue Watching row. Settings,
  Appearance has a switch for each, under Movie Libraries and TV Show Libraries, to list it again. Home's row
  is as it was.
- Settings, Appearance, Movie Libraries, Collections Row, on unless switched off. Off, a movie library's page
  has no Collections row; its Collections view still lists them.
- Settings, Appearance, TV Show Libraries, Poster View, off unless switched on. On, a TV show library lists its
  shows as posters, and so does every row of shows, where they are wide cards.

## Build 41 (2026-11-29)

- The version number is 1.0.1.
- A hold menu keeps 60 pt from the top and bottom of the screen, tvOS's own safe area, where it kept 50. The
  edge of a menu beside a low tile, or of a menu too long for the screen, no longer stands in the strip a TV
  may cut off.
- A hold menu with more rows than fit, such as Add to Playlist with many playlists, fades its rows out toward
  the top or the foot of the panel while more rows lie that way, where it cut them off at a hard edge.
- Settings, Appearance, Rows has a new switch, Seasonal, on until it is switched off. Off, Home shows neither a
  holiday's section nor the year's ("Your 2026"), the server is asked for no holiday titles for Home, and Home's
  large picture no longer leaves those sections' titles out. The Search page keeps both sections.
- The switch is the Apple TV's own, so it holds for every profile on it. Reset on that page switches it back on.
- The playback engine is AetherEngine 7.77.0.
- Fixed: a stereo title played after a title the engine decodes itself (AV1, VP9, MPEG-2, VC-1, MPEG-4 Part 2)
  could go out to a receiver or soundbar as multichannel PCM until the app was started again.
- Fixed: a 7.1 title the engine decodes itself could reach a 5.1 soundbar as stereo. It is now offered as 5.1.
- Fixed: a film whose frames run a hair longer than the standard rate, as on some Blu-ray remuxes in Matroska,
  could hitch every few seconds once it had played for some minutes.
- Fixed: on a Live TV channel the engine decodes itself, going to the live edge after watching a channel that
  Apple's player plays could freeze the picture until the stream caught up.
- Fixed: a catch-up stream whose first keyframe comes after its first timestamp could fail within seconds of
  its start.
- Scrub pictures and chapter pictures the engine makes from the file now stand back while the stream is thin
  on titles the engine decodes itself, so they cannot stall such a title on a slow connection. They come again
  once the stream is healthy, or the title has been paused for a few seconds.

## Build 40 (2026-11-29)

- On a show's page, episode cards are five across and 16:9, so an episode's whole picture shows, where six
  narrower cards cut its sides off. A picture of another shape, such as 4:3, is fitted whole.
- An episode's number and name stand under its picture, where they were written over it and over any title
  that is part of the picture. The watched tick and the play mark stay on the picture.
- Time Machine: a case in focus is marked by its title alone, in amber, and keeps the plain border it rests
  with, where the border turned amber too.
- Time Machine: the row of decades beside the dial slides with each turn, as the dial does, where it changed
  in place. On a longer jump, such as a typed year, it runs through the decades between. With Reduce Motion
  it changes in place.

## Build 39 (2026-11-28)

- The version is 1.0.0, where it was 0.1.0. Nothing else in the app changed since build 38.
- This is the build sent to the App Store as version 1.0.0.

## Build 38 (2026-11-27)

- A film's page slides its title and buttons up off the page as you move down to its rows, and blurs the
  picture behind them, where the title faded. Up brings them back, and Up during the slide turns it round.
  On a show's page the title goes up with the rows once focus is under the episodes. With Reduce Motion
  nothing slides.
- A season's pill in focus grows its capsule, and the chosen season's grey fill gives way while another
  pill has focus.
- A row that holds only shows is drawn as wide cards, four across, where it was posters: Home's Recently
  Added row of a TV library, Top Unwatched Shows on the Search page, and any other row of shows. A show's
  lone new episode or season there is its show's card. Rows that mix films and shows, search results and a
  row with two episodes of one show stay posters.
- A holiday section's large card is always a film: the best rated one not watched since the holiday's days
  began. Once it is watched, the next film takes the card. A film kept in two libraries counts as watched
  when either copy is.
- A holiday section's row lists the holiday's films first, best rated first, then its series, then its
  episodes.
- When a holiday has more titles than its section shows, the row ends in a More card, which opens a page
  of every film, series and episode for that holiday.
- The video engine is AetherEngine 7.76.0. The Apple TV's player is handed each piece of a file while the
  piece is still being written, where it waited for the whole piece. On a slow connection, a file with
  long gaps between its keyframes could start sooner.
- Fixed: on most SDR H.264 films, a skip or a scrub over a slow connection fetched one to three pieces of
  the file before the place asked for, and a skip in a title's first seconds could wait on a download
  that was already too slow.
- Fixed: VC-1 video, decoded on several cores since build 35, could show a damaged strip near the top of
  the picture.
- Fixed: an ASS subtitle track whose file keeps its lines in the track's header and not in the stream
  could show no lines in the plain caption style, and the content filter could not read it.
- Fixed: on a title the engine draws itself and upscales or tone maps (Upscale SD and 720p among them),
  colour could sit half a pixel beside the edge it belongs to.
- Fixed: on an interlaced channel or file, a deinterlaced picture could keep the colour tags of an
  earlier one, so an HLG picture's brightness curve could stay on the pictures after it.
- Fixed: a Live TV channel the engine draws itself (an MPEG-2 or interlaced one, say) whose stream ends
  could stay on its last picture as if it still played.

## Build 37 (2026-11-26)

- Fixed: an Up Next card that asks and counts nothing down (after a film of its collection, for You May Also
  Like, or with the countdown off or stopped) stayed on a black screen for good once the title had ended and
  nothing was pressed. After a minute with nothing pressed the player now closes, as Dismiss closes it. The
  next title is not started by itself, and moving between the card's buttons begins the minute again.

## Build 36 (2026-11-25)

- Settings, Appearance has two more switches: Collections in Sidebar and Time Machine in Sidebar, beside
  Journeys in Sidebar. Off, that row stands under no movie library in the sidebar. A library's own page keeps
  its Collections row and its Collections view. The Time Machine is offered only while its switch is on.
- While you move along the progress bar, a small hollow tick marks where the title is: the place Back or
  Down leaves it. Select now plays from the place you moved to, also when the title was paused.
- A collection's Play button says the time a film in progress has left, such as "Resume (film) · 48m left",
  and the next film goes by the order the page shows. A sentence too long for the button gives up its time
  left first, then the end of the name, never the word Resume or Play.
- Fixed: Play on a collection whose first film was being watched again asked whether to continue with a
  later film. It now starts the film it names.
- Requests: the card for a series has Choose Seasons… under Cancel and Request. Its list shows each season as
  ticked, requested or already in your library, and only the ticked seasons are sent to Seerr. Request still
  asks for every season. Choose Seasons… is offered where Seerr allows partial series requests.
- After a request for some seasons, the page's button says which were requested and opens the card again for
  the rest. A request that fails offers Try Again.
- A show you have in part has Request More Seasons… under More, while Seerr is connected and a season is
  missing.
- A film whose versions are different cuts says its cut and running time on a line under its buttons. The
  line opens Versions, where each row leads with the cut and its running time and says where you stopped.
  Choosing a cut changes the page, and Play starts that cut from its own point. Jellyfin 12 and newer keep a
  point for each version; with an older server a film resumes as before.

## Build 35 (2026-11-25)

- New: an Apple TV can be set up from a phone. The first screen has a QR Code card. Scan its code, enter the
  Jellyfin server's address, a user name and its password on the phone, or send the page to whoever runs the
  server. The Apple TV shows what was sent and asks before it connects.
- The same page can also take a Seerr address, and a Live TV address with its user name and password (a
  Dispatcharr server or an Xtream Codes login). The Apple TV signs in to Jellyfin first, then connects Seerr
  and adds Live TV, and says so when one of them could not be added. An address that does not read as a
  server's is said on the phone, where it can be corrected.
- The video engine is AetherEngine 7.75.0. VC-1 video is decoded on several cores, interlaced channels and
  files are deinterlaced by a better method, and a file whose fonts carry the newer label starts sooner.
- A film or a filmed series from an NTSC DVD (film inside interlaced MPEG-2) plays as film, in its own
  frames at 23.976 frames a second, where it was deinterlaced. The TV is asked for that rate.
- Fixed: a title that was resumed and then rewound to before its resume point fetched the rest of its file
  a second time.
- Fixed: on a title the Apple TV decodes in software, Dolby Digital sound was quieter than on other titles,
  and some subtitles from before the resume point could be missing after a rewind.
- Fixed: a resumed title whose start had to be tried again could begin at 0:00, and a full disk at a
  title's start left it standing at 0:00.
- Fixed: lossless sound in 7.1 wide and other unusual speaker layouts played some channels on the wrong
  speakers.
- Fixed: on Home or a library's page with no top picture, the first row started under the capsule of the
  closed side menu. It now starts below it.
- Fixed: a library's page with no top picture could open with no highlight on screen, or on its list with
  its rows above the screen. It now opens at its top, on its first row.

## Build 34 (2026-11-23)

- A title's Cast & Crew row: more space between the cast and the crew, and a taller, clearer line between them.
- Fixed: on a title's Related row, the thin line after the collections was drawn over the covers that fan out of a collection in focus. The line now steps aside while that collection is in focus.

## Build 33 (2026-11-23)

- Playing a title from its page: the page's picture stays up while the title starts, and the film takes over from it.
- Live TV Guide: a small tick under the time ruler shows the time you are browsing as you move between channels.
- Collections: a collection's poster has two slim edges of its films behind it, which fan out a little in focus.
- Time Machine: an open disc case's lid casts a soft shadow on its tray, and a tape's window catches a light as it slides out.
- Continue Watching: when the row updates after you watch something, focus goes with the title you played.
- Library: a film or show with no poster gets a cover with its name and year in large type.
- Library filters: posters that still match glide to their new places, and new ones fade in.
- Sidebar: Collections, Time Machine and Journeys are joined to their library by a thin line.
- Live TV Guide: each channel logo sits on a tile chosen to contrast with it.
- Cast: a person's photo travels from the cast row into their page, and back.
- Posters: while Select is held on a poster, a line traces its top corner until the menu opens.
- Player: audio and subtitle rows say the language, then what tells tracks apart, with the format in small badges.
- Requests: when Seerr takes a request, the button's plus turns into a clock.
- Player: in the Chapters pane, the chapter that is playing shows how far through it you are.
- Journeys: each card shows another of its films' pictures each day, and no two cards show the same picture. Twenty new themes join the twelve; twelve are shown at a time, and the set moves on each Monday. A journey with a film part-watched, or watched in the last four weeks, stays.
- A fresh launch paints the R in cyan and violet over three soft notes, then zooms through its center into the app.
- Related map: a Home button under the middle poster closes the map and every page it was opened over, and shows Home.

## Build 32 (2026-11-22)

- The library's A to Z strip widens beside itself while you hold Up or Down on it: the letter in focus, large, with the letters before and after it. It folds back when you let go. The large letter in the middle of the screen is gone.
- While scrubbing, the picture over the bar unfolds from the needle when its first frame arrives; no empty box before it, or for a title with no scrub pictures.
- The Time Machine's year changes without flashing the whole readout: only the segments that go dark fade into the glass.
- On a show's page, the episode in focus has a brighter title and a short tick under its point on the season line; the ring stays on the episode up next.
- Home's top picture: paging through titles shows each title's name first; its details and synopsis appear once you stop.
- The Time Machine: Select on a case lifts its cover toward you as the film's page fades in, and Back returns to the same case. Fixed: Back pressed a moment after Select could leave the app.
- The Time Machine: turning the dial no longer empties the shelf. A decade you already visited is there at once; a new one keeps the old cases for a moment, and shows dim empty cases only when its films are slow to arrive.

## Build 31 (2026-11-22)

- Continue Watching: an episode you have not started reads "Next · S1, E2", and a title in progress says what is left
  ("S1, E2 · 35m left", "1h 19m left"). On bright artwork the card is shaded under the line, so the line can be read.
- A film's or a show's Cast & Crew row says where you have seen the person in focus: beside the
  heading, the poster of another title you watched with them and "You watched (name) in (title)",
  with the character they played under it.
- Fixed: a picture chosen for a user just added on a second Apple TV reaches Jellyfin; the question
  about replacing a user's Jellyfin picture opens on Replace.
- A film or a show has a related map: More on its page has Explore Related, which shows the title in
  the middle and up to six related titles round it, each joined by a line that says why (Collection,
  Director, Cast, Studio, Genre, Similar). Select on a related title makes it the middle, with a smooth
  move; Select on the middle opens its page; Play/Pause plays; Menu goes back one title. As focus
  lands on a related title, a short light runs once along its line, from the middle, through the
  word, to the poster.
- The library has Journeys: a theme's best films from your library (Leaving Earth, The Big Score,
  Whodunit and nine more), eight at most, in the order they were made, with how far along you are and
  one Play that starts the next film. A Journeys row under Movies in the side menu opens them;
  Settings, Appearance, Journeys in Sidebar moves them to a row on the Search page instead.
- You May Also Like: when a film, or a show's last episode, reaches its credits and nothing follows it,
  the Up Next card offers one title from your library that you have never played, with a line for why
  (the same director, an actor, a studio, a genre). It waits for the remote and does not count down. A
  next episode, a collection's next film and a playlist are as they were.
- A poster in focus casts a little of its cover's colour onto the shelf under it: a soft light that
  comes once focus rests and goes as focus moves on.
- Fixed: Skip Recap could come up on an episode with no recap and stay. A recap the server marks past
  the middle of an episode is now ignored, and the log names each skip marker's kind and times.
- Find something to watch: Back to a question shows the answer you gave there, in focus and with a
  tick, and changing an earlier answer forgets the later ones.
- Find something to watch: the answer and pick cards stay dark in focus, with a white rim and a brighter
  symbol, instead of turning white. On Select the symbol presses in and springs back.
- Who's Watching takes on the colour of the face you rest on: a soft light in that picture's colour
  behind it, copper behind the phoenix, teal behind the sea turtle.
- Menus: one highlight glides from row to row as you move, in place of a highlight that jumped; red only
  on a destructive row.
- While you scrub, a long chapter name stays on screen: it moves inward at either end of the bar and
  takes a second line. The last chapter's name stays up at the bar's very end.
- The Watched button under a title says what a press will do ("Mark as Watched", "Mark as Unwatched")
  while it is in focus. A mark the server refuses goes back, with a line that says why.
- Live TV's Guide: the day over the channel column follows what is on screen as you move past
  midnight, and midnight's half hour says its weekday.

## Build 30 (2026-11-21)

- Fixed: Who's Watching, opened by holding Play/Pause, could come up with no profile highlighted, and
  Select then did nothing.
- A Live TV source's guide download is freed as soon as it is unpacked, instead of being kept in memory
  for the whole time the guide is read. Nothing on screen changes.
- The video engine is AetherEngine 7.71.2. A Live TV channel that is still starting no longer floods its
  source with requests, 10-bit AV1 plays at a steady 24 fps, a software-decoded title's sound comes on
  after the TV switches modes, PGS-only files and seeks after an audio switch are mended, and the
  engine's scrub pictures come sooner.
- Settings, About no longer lists Input Diagnostics or Run Input Test, the two tools for reporting a
  remote problem.

## Build 29 (2026-11-21)

- A film's or a show's page has a sound button for the trailer and theme videos behind it: last on its
  row, after More. Every clip starts muted, Select switches the sound, and it goes off again when you
  move away or the last clip ends.
- A profile with limits sees requestable titles in a studio's and a network's All Titles too, each
  checked against its rating limit a page at a time as the list scrolls. Before, All Titles listed only
  the library for such a profile. The letter bar is not on those pages.
- Behind a film's or a show's own page, the trailer plays, then each theme video once, and then the page
  is back on its picture. Before, a theme video looped there for as long as you stayed.
- A Dispatcharr server away from home can be added with the Dispatcharr form: when its address has no
  Dispatcharr playlist (a proxy that lets only Xtream Codes through), the username and password are tried
  as an XC login, and the source is saved as Xtream Codes. The form's panels say so.
- The app is built in Swift 6 mode, with the compiler's full data-race checking: code it sees touching
  the same data from two threads at once no longer builds. Nothing on screen changes. In a few places
  the player now cleans up on the main thread when it closes.

## Build 28 (2026-11-20)

- Fixed: the seek bar stayed on screen for as long as an episode played, after a swipe on the remote or a
  held arrow that nobody confirmed. Left alone for eight seconds it now goes away with the other controls,
  and the episode stays where it was.
- Lists from your server (a library's page, a show's episodes, Home's rows, a playlist) are turned into
  titles in the background. Before, that work ran on the main thread and could hold up the remote for a
  moment on a long list.
- The Cinematic theme and Cinematic Browse, hidden since build 10, are deleted from the app. Nothing on screen
  changes.
- An episode's resume bar, on a show's or a season's page and in Search, fills in as the other
  progress bars do. Before, it was simply there at its length.
- Live TV's guide is no longer refreshed every half hour while you are elsewhere in the app: only while
  the Guide, a channel or multiview is on screen, and the app is in front.
- The picture cache keeps its files without holding up the pictures waiting to load: its list of files
  is read and the cache's folder measured in the background at a start, and each downloaded picture
  and the list are written there as well.

## Build 27 (2026-11-19)

- Settings, Appearance has a Teasers group with two switches, Hero Rotation and Backdrop, both On. Each
  stops the trailers and theme videos of its place: the large picture at the top of a page, or behind a
  title's own page.
- A film's or a show's own page plays the title's trailer behind the page first: three seconds after
  the page opens, once, with no sound. Then its theme video, as before.

## Build 26 (2026-11-19)

- A top picture's trailers and theme videos can have their sound: a sound button in its row of buttons
  switches it on and off. Every clip still starts muted, and sound goes back off when you move away.
- Find something to watch has a Home button beside Back on every page: one press goes back to Home.
  Before, it took up to four presses of Back.
- A Live TV source of your own with a guide link keeps about a day and a half of its guide in memory.
  Before, it kept every day of the guide for as long as Remedia was open. The guide link is now
  downloaded once more on the first visit to Live TV after each start.
- Styled (ASS/SSA) subtitles are set up once, in the background, as a title starts. Before, the set-up
  ran on the main thread, twice when the subtitles were already switched on, and could hold up the
  remote for a moment.

## Build 25 (2026-11-19)

- On Home, Find something to watch has a white line round it while it is in focus. Before, it was hard
  to tell that it was selected.
- Related titles can show a short connection beneath their posters: a shared director, cast member,
  studio or genre. Collections still come first. Titles without enough metadata have no caption.
- Fixed: in the Time Machine, Up from the dial could leave nothing highlighted after a turn to a decade
  with fewer cases, and so could Down from the list button after it switched to a shorter list. Both now
  land on the first case.
- Fixed: a logo that is an SVG file could hang the app, or stop it, when the file was made to. Such a
  file is now passed over, and its channel shows its name.
- Home no longer redraws itself each time the app checks the server and finds nothing changed. Before,
  every check redrew the whole page twice.
- Fixed: in the big picture at the top of Home, a title's second or third clip sometimes played with no
  picture, so the artwork stayed up while the clip ran unseen. Every clip now shows.
- Trailers and theme videos of up to 60 Mbit/s now play, in the big picture and on a title's own page.
  Ones over 20 Mbit/s were passed over.
- In the big picture a clip now plays once without being made ready to loop, so a large one no longer
  stalls shortly before its end.
- Live TV's guides and playlists are read without holding up the rest of the app. Before, a start with a
  large guide could slow Home while it loaded.

## Build 24 (2026-11-18)

- Rest on a title in the big picture at the top of Home for three seconds and its trailer plays there with
  no sound, then its theme videos, and the big picture then moves on to the next title. It plays trailers
  that are files on your Jellyfin server, and cuts one at 45 seconds.
- A theme video in the big picture now waits for those three seconds, and each of a title's theme videos
  plays once.
- A trailer file that is HEVC tagged hev1 is passed over: Apple's player shows no picture for one.
- The Time Machine plays a sound as it opens.

## Build 23 (2026-11-18)

- Open Time Machine under Movies in the sidebar to enter a damaged spacecraft. Jump to a different sky for each decade. Browse film reels, slide VHS tapes from their sleeves, or open DVD and Blu-ray cases to see the disc art from Jellyfin. Each decade features a movie per year, and matching release anniversaries appear with facts from your library.
- In the Time Machine, cases that scroll stay inside the main panel and go behind the frame at each side.
- Remedia is its own app now: Plex and Emby support is removed from the code, and nothing in it is named for the
  app it began as. Sign-ins, profiles with their PINs and Home's row order carry over.
- A title your server lacks shows no Watchlist button when Seerr is not connected. The button did nothing.
- After the update, artwork is downloaded once more.
- Going back to an older build after this one leaves you signed out there, with your profiles still listed: sign out and in again there.
- Fixed: a crash that could close the app while browsing on an Apple TV with a wide-colour picture. The empty poster and the grey circle shown before a picture arrives are drawn at 8 bits a channel now.

## Build 22 (2026-11-18)

- Find something to watch on Home: choose a movie or show, your time and your mood for up to three unwatched picks.
- Fixed: posters could turn into placeholders for a moment after you opened a few title pages. Cast
  photos no longer slow a page down.
- Fixed: "Your 2026" counted an episode toward no kind when the server sent no genre with it. It now counts
  under its show's kinds.

## Build 21 (2026-11-17)

- Fixed: Skip Recap stayed on screen through the intro when a recap ran straight into it, and pressing it
  went back. The button now changes to Skip Intro when the intro begins.
- Fixed: after Dismiss on Up Next, an Up Next button could stay on screen with nothing to follow. Dismiss once
  the episode is over, or paused at its very end, now closes the player, and skipping to the end after Dismiss
  brings Up Next back.
- iCloud Sync: a profile with limits (a child's, say) has no iCloud Sync row in Settings, and its Sign Out
  signs out that Apple TV only. It is not offered All Devices.
- A profile with limits is not offered Add Live TV Source, and has no Live TV row in Settings while it has no
  Live TV. A Live TV source that still arrives while such a profile is watching (from iCloud, say) is kept
  from it at once, and a source kept from a profile is not that profile's to remove.
- Search: six more moods on the Moods row: Settle In, Laugh Out Loud, Dark & Gritty, True Stories, Inspiring
  and Thought-Provoking.
- Search, before typing: on a first start, and right after a switch of profile, the Moods, Genres, Networks
  and Studios rows appear by themselves as soon as they are ready. They stayed missing until you left Search
  and came back.
- Fixed: on Home, a holiday's section that appeared above the row you were on, with nothing in Continue
  Watching, could push that row off the screen.
- From 26 December to 15 January, Home and the Search page have a section named for the year, "Your 2026":
  the kind you watched most, your top kinds as bars, and cards for your top three kinds, your top mood and
  your top show.
- Fixed: Continue Watching could come back with a title that had just left it (after Mark as Watched two rows
  down a library's list, for example), and Select on that card opened the next title. The same held for any
  row that changed while it was just off screen.
- Live TV: a source you added can be changed. Its page in Settings has Edit Source, which opens the form it was
  added with, filled in. Save checks the connection first. A source saved under a new link keeps its name and
  its favourites.
- Fixed: a removed Live TV source left the list only after every other source had answered a connection check,
  and a channel load that was still running could bring its channels back.
- Fixed: the guide went on saying "Guide data unavailable" for a source that had been removed.
- Search: the Moods and Genres cards show a new picture each day. Each card has up to four pictures of its
  own, and no picture is on two cards.
- Less work for nothing: the app no longer opens a database it never used when it starts, no longer asks the
  server for the newest albums of a music library (which it does not show), no longer reads each top
  picture for a swap that could not happen, and no longer asks the server for an episode's whole series when
  the episode starts. The top picture stays put while the screensaver is up.
- Fixed: Menu from a mood's or a genre's page could land on another card of the row than the one it was
  opened from.
- The playback engine is AetherEngine 7.70.0, from 7.68.0: three releases of its own fixes. A live channel at
  a low bitrate opens sooner, and a broken or hostile stream now ends where it could stop the app.
- Home and the sidebar show at once when the app starts, from what they showed last time, while your server
  is read. If the server can't be reached, they stay as they were.
- Fixed: Home showed its rows first and its big picture popped in after them, at a start, after picking a
  profile and after signing in again. Home now says Loading until the rows and the big picture can come
  together, for 3.5 seconds at most.
- Home's rows are read from the server once after a film ends and once when the app starts, where they were
  read up to four times. Coming back to the app within a minute of a read asks the server nothing.
- Fixed: with the server out of reach and nothing kept to show, Home said "Your library appears to be
  empty." It now says Unable to Load, with the reason and Try Again. Once the server is back, Home follows
  it by itself within about a minute.
- Security: a profile is signed in to Seerr by itself only at an address connected by an administrator of
  the Jellyfin server or by whoever set this Apple TV up. An address another profile connects is that
  profile's alone and stays out of iCloud. Where Seerr is connected already, nothing changes.
- Security: the search for a Jellyfin server on the home network lists every address that answers as a
  server, so one answer cannot keep the real server off the list.
- Send Log no longer holds up the remote while the log is made ready, and a sent log carries no print of
  the Apple account.
- Pictures: a Continue Watching card is built once, off the main thread, and posters and cards scrolled past
  stop loading.
- Fixed: a poster could flash its warning card while its picture loaded, and a poster given another title
  could keep the picture of the title before.
- Live TV: your Jellyfin server's own Live TV page says where it is changed or removed, and in Live TV
  Sources the panel on the left says what the row in focus is.
- Fixed: a Live TV source that did not answer lost its channels until the next load. It keeps them, and
  its guide.
- Fixed: the guide showed a spinner without end when the channels could not be loaded. It says Unable to
  Load, with Try Again.
- Security: Edit Source asks for a login's password again when its address moves to another server, and
  does not send the saved one there.
- Live TV: the guide no longer puts "Guide data unavailable" across its top. A source with no guide link
  says nothing extra, and a guide link that stops working is said in a small note under the programme's
  description. The note goes by itself once that source's guide is back, and with Combine Sources off it
  shows only on that source's own guide.

## Build 20 (2026-11-16)

- Languages: the app is now also in Spanish, Italian, Dutch and Portuguese (Brazil), beside English, German,
  French and Greek. It follows the Apple TV's own language. The four new ones were translated by machine,
  and nobody who speaks them has read them yet.
- Remedia's own screens (Who's Watching, collections, genres, moods, the holiday section, networks, Seerr)
  are translated too. They were English in every language.
- Home has the holiday's section while a holiday is near (Halloween, Thanksgiving, Christmas), right under
  Continue Watching: one large card with a row under it, as on the Search page. Home's large picture shows
  none of its titles.
- Home's Networks row is its last row. It stood under Continue Watching.
- Two more holidays have that section, on Home and on the Search page: Valentine's Day, from 1 to 14 February,
  and St. Patrick's Day, from 1 to 17 March.
- The Up Next card at the credits is smaller and no longer shows the next title's summary. A long name gets a
  second line.
- Settings: the Jellyfin Server row and the Seerr row say Connected or Add. They no longer show the server's
  name or Seerr's address.
- Top Shelf: Recently Added is the ten newest titles of all your libraries, the newest first, and a show is
  there once. It was the first library's ten.
- A film or an episode added to the server while the app is open shows on Home, and on Top Shelf, within
  about a minute. Nothing is asked of the server while something plays.
- A small card in the top right corner says when a movie is added to the server while the app is open,
  when a show you are watching gets a new episode, and when something you asked for in Seerr arrives.
  It stays six seconds and needs no press.
- Settings, Appearance has a New Title Cards switch for it.
- Profile pictures: 32 new ones, each a character, in place of the earlier ones with a character. They come
  first in Choose a Picture, then ten of the earlier pictures with no character. A profile whose picture
  is gone shows its Jellyfin picture or its initial until a new one is chosen.
- Profile pictures: fifteen more, each a scene or a thing with nobody in it (a lantern on a night sea, a
  lighthouse, northern lights, a film reel and so on). They come last in Choose a Picture.
- The closed side menu shows the picture of whoever is watching, beside the page's name. A profile with no
  picture shows its initial there, and in the open menu's top row.
- Choose a Picture scrolls: three rows on screen and the rest below. It opens with the picture in use on
  screen. Scrolled down, the foot of the row above shows under the name.
- A picture chosen for a profile is also set as that person's picture on the Jellyfin server, so other
  Jellyfin apps show it, when it is chosen right after they are added or after their PIN was typed. If they
  already have a picture there, a card asks first. For a profile with no PIN the picture stays on this
  Apple TV. Jellyfin 10.11.9 or newer.
- Coming back to Remedia after half a minute away closes a PIN screen, a menu or Choose a Picture left open
  on Who's Watching.
- Send Log: a Live TV source's user name, password or key is left out of a sent log wherever it stands,
  and out of what the app and the player write to the Apple TV's own log.
- The speech model behind Content Filtering and Generated Subtitles is one fixed version, fetched by the
  app itself, checked file by file, and checked again before it is used. A copy an earlier build fetched
  is checked and kept, with nothing downloaded again.
- Live TV: the Channels list in a channel's player opens as fast with thousands of channels as with a few,
  and it opens on the channel you are watching.
- Live TV: moving around the guide no longer stutters on a large lineup.
- Live TV: the guide filling in no longer holds up the remote, with thousands of channels too.
- Live TV: reading the schedule again every half hour no longer redraws the whole guide.
- Siri, with a Jellyfin server (not yet tried on an Apple TV): a search asked by voice opens Search with the
  words typed, a title asked for by its whole name plays, and "Turn on subtitles" turns full subtitles on.
- Pressing Play opens the player without waiting for the loading screen's picture. A picture that comes a
  moment later fades in.
- With Streaming Quality on Auto, the connection to the server is measured once in ten minutes, where every
  title was measured for up to two seconds before it started.
- iCloud Sync: the Settings row says On or Off from the press itself, where it said Off after being
  switched on. It says On, Settings Only while iCloud will not take the sign-in.
- A new Apple TV offers the Jellyfin sign-in you already have in iCloud, on a card on the first screen.
  One press signs in, with nothing typed, and turns iCloud Sync on there. Only where Remedia was never
  signed in: not after a sign-out, and not after it is deleted and installed again.
- iCloud signs no Apple TV in by itself. An Apple TV that was signed out stays signed out until
  someone signs in there, also after Sign Out, All Devices and a new sign-in on another one.
- iCloud Sync carries the Seerr address too, encrypted. An Apple TV that takes it connects to Seerr by
  itself.
- iCloud Sync's description says what follows you, and no longer promises iPhone, iPad and Mac.
- Fixed: a film that is in two libraries was on Top Shelf twice.
- Fixed: Siri told someone signed in to a Jellyfin server to sign in, and named a Plex server.
- Fixed: a title left during its credits, or one Up Next went on from, could stay in Continue Watching with
  a resume point though it was marked watched.
- Fixed: in Choose a Picture, Down from the right end of the row above the last did nothing, because the
  last row is short.
- Fixed: a settings description longer than its panel's three lines was cut off. Shortened where it happened,
  among them Top Shelf's in German and Greek.
- Fixed: the Up Next card read "End of Series" for a moment as it slid away, each time the next title started
  from it.

## Build 19 (2026-11-15)

- Fast user switching: with two or more users, hold Play/Pause on any page and Who's Watching opens. A short
  press on a poster now plays as the button is let go.
- Add User no longer lists the server's users. It shows a Quick Connect code to enter in Jellyfin, or takes
  the user's name and password.
- A profile's PIN is typed on tvOS's own number entry, so an iPhone's keyboard can type it. A wrong PIN
  says so.
- In the sidebar, the profile row at the top is lit when it has focus, and no other row is lit meanwhile.
- Continue Watching lists the next episode of a show you are in the middle of, where the show was last
  watched: on Home, on Top Shelf, on a network's page and in a library's own row. It was missing for an
  account with forty or more titles in progress.
- A skip button (Skip Intro, Skip Credits) stands alone on screen and in focus from the moment it is
  offered, so one press skips.
- The player's middle button says Collection for a collection's films, where it said Playlist.
- The holiday's section on the Search page is one large card, your best rated film or series of the
  holiday, with a row of up to twenty titles under it.
- Live TV has one layout, the Guide. The channel playing in its corner is marked there: its row is brighter
  and its programme says WATCHING.
- The playback engine is AetherEngine 7.68.0, from 7.66.0.
- Fixed: the Search keys could vanish after Who's Watching had asked for a PIN.
- Fixed: a skip button offered after the controls had gone was in focus but not drawn.
- Fixed: a page's slide stopped 2 pt short of where a row rests, and went on working behind the still page.
- Fixed: after a title's page was opened from the row under a top picture, the picture's title, buttons and
  dots stood 80 pt lower until the page was scrolled.

## Build 18 (2026-11-14)

- The Search page has a holiday's section while a holiday is near (Halloween, Thanksgiving, Christmas):
  large cards of your own films, series and episodes of the holiday, ten at most.

## Build 17 (2026-11-14)

- Moods on the Search page: a row of up to six moods (Feel-Good, Edge of Your Seat, Mind-Bending, A Good
  Cry, Family Night, Short & Sweet), each with a page of its own.
- A profile the server has said nothing of yet is held to limits until the server answers.
- The launch film hands over to the app by zooming through its R.

## Build 16 (2026-11-14)

- Profiles: each person can have one, a user of the Jellyfin server saved on the Apple TV. Who's Watching
  asks when the app opens, and the sidebar's top row opens it too.
- A profile can have a four-digit PIN and a picture, and is held to its Jellyfin user's limits, also for
  titles from Seerr.
- Genres on the Search page: a row of genre cards, each with a page of its own, and More to Request with
  Seerr connected.
- Fixed: on a network's page, the line with the network's name stayed hidden after Menu took the page to
  its top.

## Build 15 (2026-11-13)

- Search and Discover are one page: the Search tab shows Discover until two letters are typed, with its top
  picture behind the keys.
- With Seerr connected, a network's All Titles is every title on that network from A to Z, yours among the
  rest, each to open or to request.
- A collection's page shows the logo of the title in focus, where the collection's poster stood.
- A title's page lists the collections it is part of at the start of its Related row.
- A film of a collection is followed by the collection's next film: Up Next offers it at the credits and
  waits for an answer.
- The sidebar has a Collections row under Movies.
- A collection the server holds twice is listed once, and a library showing its collections no longer has
  a row of the same collections over them.
- The Seerr address: a home address typed with no port is also tried on Seerr's own port, slipped marks
  after http are read as meant, and each attempt writes a line to the log.
- Fixed: a page brought back to its top with Menu had its top picture's words 80 pt too high.

## Build 14 (2026-11-13)

- The film the app opens on is the new, sharper one.
- Adding a Jellyfin server starts with a search of the home network. A server it finds is chosen with one
  press, and Enter Server Address Manually is still there.

## Build 13 (2026-11-13)

- Fixed: the top picture of a network's page did not move on by itself.
- Top Shelf's Cards style no longer makes the pictures only its Full Screen style shows.

## Build 12 (2026-11-13)

- The playback engine is AetherEngine 7.66.0, from 7.61.0. A title whose sound the Apple TV refused now
  starts on the first try, and five releases of the engine's own fixes come with it.
- Networks and Studios are two rows. Home has Networks. Discover ends with Networks, then Studios. Every
  network and studio the library has three titles of gets a tile.
- Settings, Appearance, Rows has a Networks switch that takes the row off Home.
- A title that is already requested carries a clock in its corner, not a plus.
- Search shows what the server has as soon as it answers, and Available to Request joins when Seerr answers.
- Request on a series with no season yet says so and sends nothing.
- Discover says it could not load, with Try Again, when the libraries fail to load.
- A network's page lists no Recently Added row under its top picture, and its list is headed All Titles.
- Scrub pictures from the server's trickplay are asked for one at a time, the newest step first.
- Top Shelf's Cards style lists Recently Added as large cards too, after Continue Watching.
- A title's artwork dissolves into its theme video, and back.

## Build 11 (2026-11-13)

- Settings has a Seerr page. It connects to your own Seerr server with the Jellyfin sign-in the app holds.
- Home has a Networks row, and a network opens as a page of its own.
- A title the library does not have carries a plus and has a page of its own, with Request.
- Discover, in the sidebar: Top Unwatched Movies and Top Unwatched Shows, Seerr's rows when it is
  connected, then Networks.
- Search also lists what can be requested.

## Build 10 (2026-11-13)

- The app opens on Remedia's film: about three seconds, with its sound. Any button ends it.
- Top Shelf lists Continue Watching as large art cards, each with its progress bar.
- A show library lists its shows as landscape cards, four across.
- A collection opens as a page of its own: its picture across the top, Play and Shuffle, and its titles in
  rows.
- A library's own Continue Watching row lists the fifteen watched last, and a show once.
- A title says Dolby Vision where the player plays it as Dolby Vision though the server calls its record
  invalid.
- In a library, a sort or a filter no longer moves the page, and switching a filter off keeps focus on the
  View button.
- The Cinematic theme and Cinematic Browse are gone.
- The log says how a title played, from the player itself.

## Build 9 (2026-11-12)

- A show library's page lists no Recently Added row under its hero.

## Build 8 (2026-11-12)

- The player has no Quality button.
- A movie library's page lists no Recently Added row under its hero.
- Each mute writes a line to the log, and Send Log says what the app reads of the Apple TV's sound settings.
- Fixed: the subtitle menu could show a track as on that the player had turned off.

## Build 7 (2026-11-12)

- A file the Apple TV refuses is started again with its sound decoded on the Apple TV.
- Fixed: the system could close the app while a title loaded as the server's conversion.
- A title's page has no About row, and its Cast & Crew rail stops at twelve people.
- The long-press menu has no Refresh Metadata, no Go to Episode and no Delete.

## Build 6 (2026-11-11)

- The season line on a show's page fills as one flow.
- On a title's page, related titles are last, and the cast comes before the crew.
- A library opens from A to Z, a chosen sort is kept, and a fast scroll goes by letter.
- Continue Watching cards on Home are four across.
- The first screen offers the Jellyfin server alone, on a backdrop made from Remedia's mark.
- Settings shows no row that sets nothing on a Jellyfin server.

## Build 5 (2026-11-11)

- A file the Apple TV will not open plays as the server's conversion instead of ending in an error.
- Leaving a title before it starts keeps where you were, and a failed Up Next start is not counted as played.
- A Top Shelf item or a link opens its title with only Jellyfin signed in.
- A server address typed without a scheme signs in over https.

## Build 4 (2026-11-10, uploaded 2026-11-11)

- A show's page opens as a season timeline: the seasons, a line with one point for each episode, and six
  episode cards with the next one marked.

## Build 3 (2026-11-10)

- A title's page has three buttons: Play, Watched and More.

## Build 2 (2026-11-10)

- Shared animation timings, and progress bars that fill in.
- Settings, About has Send Log, which sends the app's log to the Jellyfin server.
- The app icon and the Top Shelf banners are the mark alone, with no name.

## Build 1 (2026-11-10)

- Remedia's name, icon and identity.
- The first screen offers a Jellyfin server and a Live TV source. Plex and Emby sign-in, music and photos
  are left out.
- Continue Watching lists the ten watched last, and a series once.
- A title with no critic score shows its community rating.
- Settings that need a backend Remedia does not have are hidden.
