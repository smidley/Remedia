# The docs' screenshots

Every picture on docs.remediatv.com is the real Apple TV app, in a simulator, signed in to a throwaway Jellyfin server that holds a made-up library. No picture is of a real film or show, and none comes from a real server: the pictures show made-up content only.

## What is here

- `art.py` draws the artwork: a sky, a sun or moon and a few layers of land, from a kind, a palette and a seed. `python3 art.py sheet.jpg` writes a sheet of samples.
- `library.py <work>/library` writes the library: twenty films and eight shows drawn by `art.py`, and the four painted fictional films of `tools/screenshots/demo/remedia`. Each title is a Jellyfin-style folder with a video (one still picture, as long as the title says it is), an `.nfo`, `poster.png`, `fanart.png` and `logo.png`. Every name, person and plot in it is invented.
- `server.py <work>` starts the official Jellyfin image in Docker on `127.0.0.1:18496`, cut off from the internet, adds the two libraries, and marks a few titles watched, half-watched and favourite. `--remove` takes it away. The account's password is written to `<work>/password`, never to the repository.
- `people.py <work>` makes two more users on that server, sam and mia, for the profile pictures, enters an Add User code as one of them, and can give one a made-up picture on the server.
- `arrive.py <work>` adds one more made-up film while the app is open, for the picture of a new title's card, and takes it away again.
- `livetv.py <port> <work>` serves a made-up Live TV source on this Mac's loopback: fourteen invented channels, a guide of invented programmes, and a stream for each. It also serves a second source of three channels, for the picture of the guide's note.
- `year.py <work>` plays twelve films and two shows through 2026 on that server, for the picture of Your 2026, and `year.py <work> clear` takes the plays away again.
- `eras.py <work>` adds seventeen older made-up films, dated from 1958 to 2014, for the pictures of the Time Machine, and `eras.py <work> --remove` takes them away again.
- `clips.py <work>` gives every made-up film and show a made-up trailer, forty seconds of its own fanart drifting under a silent sound track, so a large picture has a clip to play, and `clips.py <work> --remove` takes them away again.
- `journeys.py <work>` files the made-up films under themes with invented tags, so the library has journeys, and `journeys.py <work> --remove` takes the tags off again.
- `boxes.py <work>` adds four more made-up collections, each with a drawn poster, for the picture of the covers behind a collection's poster, and `boxes.py <work> --remove` takes them away again.
- `nocover.py <work>` adds one made-up film that has no poster, for the picture of the cover set in type, and `nocover.py <work> --remove` takes it away again.
- `marks.py <work>` is a loopback pass-through in front of the server that marks an intro and the credits of the titles named in `<work>/segments.json`.
- `web.py <shot.png> <name>` writes `docs-site/public/shots/<name>.webp` at 1600 px and prints the `<figure>` for a page.

`<work>` is a folder outside git, such as `build/docs-shots`. The library is about 1 GB.

## Taking a picture

1. Build the app for a simulator of your own, never the one signed in to a real server, and never one the unit tests run on.
2. Sign that simulator's app in to the throwaway server (a throwaway unit test that calls `JellyfinSession.signIn` and sets `setupComplete` does it without typing).
3. Start the app with `SIMCTL_CHILD_REMEDIA_LAUNCH_CLIP=off xcrun simctl launch <simulator> com.smidley.remedia`, so the launch film is not over the first seconds.
4. Move with the remote from a throwaway UI test (`XCUIRemote.shared.press`), and take the picture with `xcrun simctl io <simulator> screenshot`.

One test run at a time on this Mac. Start each of those throwaway tests, the sign-in and the remote alike, as `lockf -k /tmp/remedia-tests.lock xcodebuild test …`: it then waits while another test run is under way, and a later one waits for it.

## The screen that finds a server

Never open Connect Your Jellyfin Server in an app started the plain way in a simulator: the simulator is on this Mac's network, and the search would go out for real. Its picture is taken with the screen held open from a throwaway unit test that hands it a search of its own (`RemediaConnectionViewController(scan:)`) with one stand-in server, named Home Server at `192.168.1.100:8096`, the example address the app itself shows.

## A holiday's section

The library has two made-up Christmas films and five episodes named for the holiday, one a show, so the Search page has a Christmas section in season: the large card is a film, and the row under it is the other film and the episodes. Its picture is taken with the start naming the day: `SIMCTL_CHILD_REMEDIA_SEASON_DAY=2026-12-10 SIMCTL_CHILD_REMEDIA_LAUNCH_CLIP=off xcrun simctl launch <simulator> com.smidley.remedia`. From the day after Thanksgiving to the 25th of December a plain start shows the section too: for any other picture of the Search page in those weeks, name a day out of season.

Since build 21 a mood's card and a genre's show another of their titles each day, so name the day for every picture of the Search page: `2026-09-11` has no holiday, and each card shows its first picture on it.

## Your 2026

The section shows from the 26th of December to the 15th of January, for an account with ten hours watched in the year. The library's own watched marks do not count: `server.py` makes them in one go, and Remedia takes titles dated within two minutes of each other for marks. `python3 docs-site/shots/year.py <work>` plays twelve films and two shows, each on an evening of its own through 2026. Start the app with `SIMCTL_CHILD_REMEDIA_SEASON_DAY=2026-12-28`: the section is on Home under Continue Watching, and on the Search page two presses of Down from the keys. Afterwards `year.py <work> clear` marks those titles unplayed, and a start on `2026-09-11` shows Home as the other pictures have it.

On this server an episode carries no genres of its own. Since build 22 such an episode counts under its show's kinds, so the picture's kinds are the films' and the two shows' together.

## The sound button

A large picture has its sound button only while a clip plays, and the library has no trailer and no theme video. `python3 docs-site/shots/clips.py <work>` gives every title a trailer. Start the app and leave focus on Play: three seconds later the first title's clip plays, and the button joins the row, its speaker crossed out. Right twice from Play lands on it (`home-sound.webp`). Select switches it to a speaker with waves, and Select again back. A clip is forty seconds long and the next title's follows a few seconds after it, so there is time for the presses.

The clips' sound tracks are silence, so a press of the button is heard by nobody: a simulator plays sound through the Mac's speakers. A film's own page has the button too. With the clips in, open the page of a film that has not been started by its link, give its trailer three seconds to start, and Right three times from Play lands on the button, last on the row (`title-sound.webp`).

Afterwards `clips.py <work> --remove` takes the clips out again, or every later picture of a large picture has a clip and a fourth button in it.

## Find something to watch

The bar is on Home under Continue Watching. With the start on `2026-09-11`, Down from Play lands on Continue Watching, with the bar under the row: that is `home-rows.webp`. Down again lands on the bar, and Select opens the first question (`find-question.webp`). Select on Movie, Right twice and Select for Any length, then Select on Feel-Good gives the picks (`find-picks.webp`). The picks' order changes each time the bar is opened, so a retake shows other films.

## A title's Related row

`xcrun simctl openurl <simulator> "remedia://detail?ratingKey=<item id>&server=jellyfin:<server id>"` opens a title's page. On the page of Meridian: Low Orbit, Down three times lands on the Related row, on the tile of the film's collection (`title-related.webp`). Each made-up title has five actors, a director and a writer drawn from sixteen invented people, so most lines under the posters name a director or an actor. The library names no studio, so no picture shows a Same studio line.

On a film's page, Right from Play or Resume puts focus on the tick, and the line Mark as Watched stands at the end of the row (`title-watched-line.webp`). Down from the buttons lands on Cast & Crew. The line at its right end shows only for a person whom the profile has watched in another title, and names the character when that title's credit has one: on the page of Quiet Engines the second person has such a line (`title-cast.webp`).

The related map is behind More: on the page of Meridian: Low Orbit, Right twice from Play, Select, Down twice to Explore Related, Select. It opens with focus on the middle poster, and Right moves to the poster beside it (`related-map.webp`).

## A library's page

The library has one collection, so its Collections row is one poster. `python3 docs-site/shots/boxes.py <work>` adds four more, each of three or four of the library's films, with a drawn poster. Start the app again, open Movies, and press Down twice from Play: focus is on the row's first poster. Rest on a poster for a few seconds and the covers behind it fan out and show the collection's next films (`collection-stack.webp`). Afterwards `boxes.py <work> --remove` takes them out again.

Every made-up film has a poster. `python3 docs-site/shots/nocover.py <work>` adds one that has a wide picture and none: Remedia sets its cover in type, second in the list from A to Z (`poster-typeset.webp`). Afterwards `nocover.py <work> --remove` takes it out again.

## Journeys

A journey needs four films of one theme, told by their tags, and the made-up library has no tags. `python3 docs-site/shots/journeys.py <work>` gives eighteen of its films invented ones, which makes five journeys. The tags stay on the server afterwards: nothing else in the app shows them, and none is a word a mood or a holiday goes by. With the older films of `eras.py` there are seven journeys, and Leaving Earth runs from 1996 to 2025: run `eras.py`, then `journeys.py` again, since those films are new to the server each time.

The sidebar's Journeys row is under Time Machine. Select opens the page of journeys with its first card in focus (`journeys.webp`), and Select again opens that journey (`journey.webp`). For the Search page's row, switch off Journeys in Sidebar in Settings, Appearance. On Search, Down from the keys lands on Play, Down again on Moods, and a third on the Journeys row (`search-journeys.webp`). Switch it on again afterwards, or the sidebar has no Journeys row on the later pictures.

## Time Machine

The library's own films are all from the 2020s, so its Time Machine has one decade and Blu-ray cases only. `python3 docs-site/shots/eras.py <work>` adds seventeen older films: reels before 1977, tapes through 1996, DVD cases through 2005. One of them is dated on today's month and day, so the screen has its On this day line: run the script on the day the pictures are taken.

Menu on a library's page opens the sidebar on that library's row, with Collections, Time Machine and Journeys under Movies (`sidebar.webp`). Select on Time Machine opens it on the 1990s with the dial in focus (`time-machine.webp`). Up moves to a case. The amber line holds a film's name for a second and a half and then runs it across, so take a picture of a case in focus right after the press. The fourth case of the 1990s is a DVD case (`time-machine-case.webp`). Left three times on the dial reaches the 1960s and its reels (`time-machine-reels.webp`). Select on the dial asks for a year, on tvOS's own number keys: Right and Left move, Select types, and 1999 gives `time-machine-year.webp`.

Afterwards `eras.py <work> --remove` takes the films out again, or they are in the library's lists on every later picture.

## Profiles

Remedia adds a user by a code that the user enters in Jellyfin. `python3 docs-site/shots/people.py <work>` makes sam and mia on the throwaway server. In the app, Settings, Jellyfin Server, Add User shows a code: read it off a screenshot, and `python3 docs-site/shots/people.py <work> mia <code>` enters it as mia. Choose a Picture then opens. A PIN is set from the user's row, on tvOS's own number keys: Right and Left move, Select types.

The pictures show three people. alex, the first user, has no picture, so its initial is what the closed sidebar shows on every other picture of a page. mia was added and given the red panda, and sam the violet dragon and a PIN. A Play/Pause held for a second opens Who's Watching from any page (`XCUIRemote.shared.press(.playPause, forDuration: 1)`), and a held Select on a face there offers Change Picture. Focus starts on whoever watched last. Right moves to mia, and a moment later the screen behind her takes the colour of her picture (`whos-watching.webp`).

A picture chosen right after a user is added is also sent to the server. A user who already has a picture there that was not chosen in the app is asked first, on a card: `python3 docs-site/shots/people.py <work> sam --picture` gives sam such a picture before sam is added, and the card then comes when a picture is selected. The card opens on Replace on Jellyfin (`profile-picture-replace.webp`): answer it with This Apple TV Only, Left and then Select, so sam's picture on the server stays for the next time. mia has a picture on the server from an earlier run, the red panda, and it is the first place of her Choose a Picture: select it there and no card comes.

With two users saved the app asks who is watching at every start, so when the pictures are taken, take the extra users off again (the user's row, Remove from This Apple TV). If the first user was given a picture, put it back to none first: Who's Watching, where a picture is changed, only opens with two users.

## A new title's card

The card comes only for a title added while the app is open. With the app on Home, `python3 docs-site/shots/arrive.py <work>` writes one more made-up film into the library and asks the server to scan. The app looks once a minute, and gives a film with no id from a film database time to be read, so the card came a minute or two after the scan and stayed six seconds. One `simctl` screenshot as a PNG takes about four seconds, which can miss it: take JPEGs one after the other for three minutes (`xcrun simctl io <simulator> screenshot --type=jpeg`) and keep the one that has the card. Afterwards `arrive.py <work> --remove` takes the film out again, or it is in Recently Added on every later picture.

## Live TV

`python3 docs-site/shots/livetv.py 18497 <work>` serves the made-up source. A throwaway unit test gives it to the simulator's app: `await LiveTVDataStore.shared.addM3USource(m3uURL:epgURL:name:)` with `http://127.0.0.1:18497/list.m3u` and `/guide.xml`, then `loadChannels()`. The sidebar then has Live TV. Selecting a programme that is on now plays the channel, and Menu from it goes back to the guide with the channel in its corner. The guide opens with focus on its row of buttons: Down goes to the first row's first programme, which can be one that is just ending, and Right from it to the one that is on now. From the guide, Up twice puts focus on the corner picture. For the picture of the controls, Select on the playing channel brings them up with focus on the bar, and Up moves focus to Multiview, where the bar is at rest and shows its start, the time now and its end. Take the page's three pictures in one go, so they show one programme and one time of day. A day's first half hour says its weekday on the ruler, so take them in the evening, when 12:00 AM is on the first screen. For the picture of the next day (`live-guide-day.webp`), move Right along the first channel until the box over the channel column says the weekday, four presses at eleven in the evening, then press Down: the tick under the ruler stays about a second, so take the picture within half a second of the press (`GAP=0.25`). Afterwards remove the source in Settings, Live TV, Live TV Sources, so the sidebar is as the other pictures show it.

Run that test with `-parallel-testing-enabled NO`: without it xcodebuild runs the test in a clone of the simulator, and the app on the simulator itself gets no source. A test run shuts the simulator down when it ends, so boot it again before the app is started.

For the picture of the guide's note, add a second source in the same test: `http://127.0.0.1:18497/loft.m3u`, named Loft Box, with the guide link `/loft-guide.xml`. `livetv.py` does not serve that link, so it answers 404, and the guide says Guide data unavailable with the source's name and the reason. The page of a source (Settings, Live TV, Live TV Sources, the source) is pictured with Edit Source in focus. The form behind Edit Source shows the playlist's link, so it is not pictured.

The channels' logos are bright on purpose: through build 32 the guide turned a dark logo with a clear edge white, which showed as a blank tile. Since build 33 the guide's channel column shows a logo as it came, on a light or dark tile chosen from the logo itself, and a logo that fills its whole picture has no tile. The player's Channels pane still turns a dark logo white.

## Skip Intro and Up Next

A plain Jellyfin server marks no intro and no credits: a plugin does. `python3 docs-site/shots/marks.py <work>` stands in. Write `<work>/segments.json` for one episode (its item id, an `Intro` from 0 to 70 seconds, an `Outro` for its last 90 seconds), and sign the simulator's app in to `http://127.0.0.1:18498`, which is the server through the pass-through. Then:

- `xcrun simctl openurl <simulator> "remedia://play?ratingKey=<item id>&server=jellyfin:<server id>"` plays the episode from its start, where Skip Intro stands alone. The first link after a start makes tvOS ask whether to open it in Remedia: press Select once.
- Adding `&offset=<milliseconds>` starts it there.
- The pause screen comes ten seconds into a pause.

Afterwards sign the app in to `http://127.0.0.1:18496` again.

The Up Next card needs no pass-through. Where no credits are marked, the card opens one countdown, five seconds, before the episode's end. Start the episode half a minute before its end with `&offset=`: the card came about ten seconds after the first frame, sooner than the offset says, counted down five seconds, and the next episode started. That is too short for `simctl` screenshots, which stalled for eleven seconds at that moment. Have the throwaway UI test take the pictures itself, forty-five of them a third of a second apart (`XCUIScreen.main.screenshot()`, which takes well under a second), open the link fourteen seconds after starting the test, and keep a picture with the ring.

You May Also Like comes the same way, after a film that no film of a collection follows: start such a film half a minute before its end. The card came five seconds before the end, with no countdown, and stays over the last frame, so one picture taken after the end has it (`player-also-like.webp`). The play marks the film watched: put its watch state back too.

After either, put the episodes' watch state on the server back (`DELETE /UserPlayedItems/<id>`, and `POST /UserItems/<id>/UserData` with a position of 0), or Home's rows change under the other pictures. Both the episode that ended and the one that started have changed.

## What the pictures cannot show

- **Seerr.** Its rows are real titles with real posters, so nothing with a plus on it is pictured.
- **The Networks row.** The app's list of networks is real names (Netflix, HBO and the rest). The made-up library names no studio, so the row is not there.
- **HDR and Dolby Vision.** The library's videos are plain 1080p and 720p.

When the app changes what a pictured screen looks like, take the picture again: a picture that shows an older build is a page that says something untrue.

## Setting up from a phone

These four pictures are of an app that is signed in to nothing, and of the pairing page in a browser. Nothing in them is real: the code leads to this Mac's loopback, and the server and the user are made up.

1. Start the pairing service on loopback: `(cd pair-site && sh wrangler.sh dev --ip 127.0.0.1 --port <port>)`.
2. On a simulator with no sign-in, start a debug build as a test run that names that service: `SIMCTL_CHILD_XCTestConfigurationFilePath=/dev/null SIMCTL_CHILD_REMEDIA_LAUNCH_CLIP=off SIMCTL_CHILD_REMEDIA_PAIRING_SITE=http://127.0.0.1:<port> xcrun simctl launch <simulator> com.smidley.remedia`. Started so, the app asks no other pairing service, and the search for a server refuses. The first screen is `welcome.webp`.
3. Right, then Select on the QR Code card, opens the code's screen (`phone-code.webp`). Leave the Jellyfin card and Set Up Here Instead alone: both open the screen that finds a server.
4. Read the link from that screenshot's QR code, and open it in headless Chrome at a phone's size (390 by 844, three device pixels to one, with a scratch profile). Fill in `https://jellyfin.example.com`, `Pat` and any password, open Also set up Seerr or Live TV and fill in `https://requests.example.com`, `https://tv.example.com`, `pat` and any password, and take the picture: `web.py <shot.png> phone-page 780` makes `phone-page.webp`, which its page shows in a `<figure class="shot phone">`. Then send.
5. Within fifteen seconds the Apple TV asks (`phone-question.webp`). Choose Don't Connect: Connect would ask the made-up addresses.
