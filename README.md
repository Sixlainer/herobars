# Hero Bars

A character card for World of Warcraft on the [BUSY Bar](https://busy.app): faction, class and level,
XP to the next level and the money in your bags, on the 72×16 LED display on your desk.

[![Hero Bars on a BUSY Bar next to the game](media/demo.gif)](media/demo.mp4)

The same clip [as a video](media/demo.mp4).

| | |
|---|---|
| <img src="media/card.png" width="360" alt="Character card"> | Class, level, XP and money |
| <img src="media/xp-gain.gif" width="360" alt="XP gain"> | An XP gain grows the bar |
| <img src="media/money.gif" width="360" alt="Money"> | Money rolls to its new value |
| <img src="media/level-up.gif" width="360" alt="Level up"> | A new level takes the whole display |
| <img src="media/dead.gif" width="360" alt="Dead"> | Dead |
| <img src="media/ghost.gif" width="360" alt="Ghost"> | Released |
| <img src="media/waiting.gif" width="360" alt="Waiting"> | No game running |

The screens above were recorded from the display of a real BUSY Bar.

Hero Bars is a fan project. It is not affiliated with or endorsed by Blizzard Entertainment.
World of Warcraft is a trademark of Blizzard Entertainment, Inc. All artwork in this repository is original.

## Use at your own risk

The data leaves the game in an unusual way (see below), and nobody at Blizzard has said whether that is allowed.
The question was asked on the official forum and has no official answer:
[Question about using addon data on a second monitor](https://eu.forums.blizzard.com/en/wow/t/question-about-using-addon-data-on-a-second-monitor/642429).

Blizzard may act against an account for any reason. If you install the addon and the companion, you do so at your own risk.
The authors accept no responsibility for what happens to your account.

What the project does and does not do:

- The addon uses only the public addon API and only values the game gives addons openly.
  Health and resource are hidden from addons in combat, so they are deliberately not shown.
- The companion reads pixels from a screenshot of the game window. It does not read the game's memory,
  does not inject anything into the game and does not send it any input.
- Nothing is automated, and nothing about other players is collected.
- The data stays on your local network.

## How it works

An addon cannot open a network connection or write a file while the game runs, so there are three parts:

1. **`addon/BusyBeacon`**, a World of Warcraft addon. It draws a thin strip of coloured blocks at the bottom right corner
   of the game window. The blocks encode level, XP, rested XP, money, class, faction and whether the character is dead,
   a ghost or resting.
2. **`helper-macos`**, a companion for macOS: the Hero Bars menu bar app. It finds the strip in a screenshot of the game
   window, decodes it and serves the result as JSON over HTTP on your local network.
3. **`app`**, the BUSY Bar app. It asks the companion a few times a second and draws the card.

The BUSY Bar cannot accept incoming connections, which is why the app polls the companion rather than the other way round.

### The strip

This is what the addon draws, enlarged, for a level 23 Horde hunter with 12 gold in the bags:

![The strip of coloured blocks, enlarged, with its parts marked](media/strip.png)

Every block is one of eight colours, so it carries three bits. The first eight blocks are a fixed pattern by which
the companion finds the strip and measures the size of a block. The next 56 carry 21 bytes of data, ending in a checksum.
The last one marks the end. In the game the strip is four pixels high and sits in the bottom right corner, where it
covers nothing you need. `/busybeacon` hides it.

Why it has to be there: the game keeps addons in a sandbox. An addon cannot open a network connection, cannot start
or talk to another program, and cannot write a file when it wants to; what it saves is written out only when the
interface reloads or the character logs out. That leaves nothing to read a live XP bar from. The one thing an addon is
free to do at any moment is draw on the screen, so the screen is the channel: the addon draws the numbers, and the
companion reads them back from a screenshot. Remove the strip and the BUSY Bar has no way to learn what happens in the game.

## Hero Bars for macOS

The companion is a small app that sits in the menu bar of the Mac the game runs on. It does three jobs:

- **Reads the game.** Four times a second it takes a screenshot of the game window, finds the strip and decodes it.
- **Feeds the BUSY Bar.** It finds the BUSY Bar on your network, tells the app on it where to ask,
  and answers its requests with the character data.
- **Sets things up.** It installs the addon into the game with one button and shows, row by row, what works
  and what is still missing.

Why an app at all: the game gives an addon no way to hand live data to anything outside it. An addon cannot talk to the
network, and what it saves reaches the disk only when the interface reloads or the character logs out. What an addon can
always do is draw. So the addon draws the numbers as coloured blocks, and something outside the game has to look at them.
That something is this app.

### Why it asks for Screen Recording

Looking at the game window means taking a screenshot of it, and macOS allows that only to apps that hold the
**Screen & System Audio Recording** permission. Without it the app runs but reads nothing, and the BUSY Bar shows
its waiting screen.

The permission is much broader than what the app uses:

- It captures the game window only, never the whole screen or another app's window.
- Once it has found the strip, it captures just a narrow area around it.
- A screenshot is decoded in memory and dropped. Nothing is written to disk.
- It records no audio. The word is in the permission's name because macOS has one permission for both.
- It makes no connections to the internet. The only thing that leaves the Mac is the JSON described under
  [Companion protocol](#companion-protocol), and only to whoever asks for it on your local network.

### Why it asks for the local network

macOS also asks whether Hero Bars may find devices on your local network. The app uses that for one thing:
it looks for the BUSY Bar, which announces itself on the network, and writes this Mac's address into the settings of
the Hero Bars app on it. That is what saves you from typing the address by hand, and from typing it again when your
router gives the Mac a new one. If you say no, everything else works, and you enter the address yourself.

Keep in mind that the address is open to the local network: any device on it can read the character's level, XP and money.

You do not have to take any of this on trust. The whole app is a few hundred lines of Swift in `helper-macos/Sources`,
and you can [build it yourself](#building-the-companion) instead of downloading it.

## Setup

You need a BUSY Bar on the same Wi-Fi network as the Mac that runs the game.

Hero Bars has been tested only with WoW Forever. It has not been tried with other editions of the game.

### 1. Hero Bars for macOS

Download `HeroBars-macos.zip` from the [latest release](https://github.com/Sixlainer/herobars/releases/latest),
unpack it and move **Hero Bars** to the Applications folder. The app is signed and notarized by Apple, so it opens
without a warning. It needs macOS 14 or later and runs on both Apple silicon and Intel.

Open it. There is no window and no Dock icon: Hero Bars lives in the menu bar, as an icon of three bars.
The first time, its panel opens by itself; later, click the icon.

1. Press **Allow…** in the **Screen Recording** row and switch Hero Bars on in the settings pane that opens.
   Then press **Reopen**: macOS gives the permission only to a freshly started app.
2. Allow the app to find devices on the local network when macOS asks.
3. Install the addon and the BUSY Bar app, as described in the next two steps.
4. Tick **Open at login** if you want the app to start with the Mac.

Every row should end up green:

| Row | What it tells you |
|---|---|
| **Screen Recording** | Whether macOS lets the app take a screenshot of the game window. **Allow…** opens the setting; after allowing it, press **Reopen**. |
| **Addon** | Whether BusyBeacon is in the game's `AddOns` folder. **Install** copies it there. |
| **Game** | Whether World of Warcraft is running. |
| **Character** | The character being read from the strip, or what is in the way. |
| **BUSY Bar** | Whether the BUSY Bar was found, and whether the app on it is asking for the data. |

Below the rows is this Mac's address, with a **Copy** button, for the case where it has to be entered by hand.
The icon in the menu bar is dimmed while there is no character to show.

### 2. Addon

Press **Install** in the Hero Bars panel. If the game is not in `/Applications/World of Warcraft`, the app asks where it is.
Then enable BusyBeacon in the game's addon list; if the game was running, type `/reload` in its chat.

A strip of coloured blocks, four pixels high, appears at the bottom right of the game window. `/busybeacon` hides and shows it.
Keep that corner of the window uncovered.

To install by hand, copy `addon/BusyBeacon` into the game's `Interface/AddOns` folder.

### 3. BUSY Bar app

Install Hero Bars from the BUSY Bar Apps Catalog and open it on the BUSY Bar. That is all: Hero Bars on the Mac finds
the BUSY Bar and sets the address for you, and the **BUSY Bar** row turns green within a few seconds.

The address has to be entered by hand in two cases: the BUSY Bar's HTTP API is protected by a password, or you did not
let the Mac app use the local network. Then open the Hero Bars settings in the BUSY app and enter the address from the
panel, for example `http://192.168.1.10:8787/`.

If the BUSY Bar is set to another companion's address, Hero Bars leaves it alone and offers **Use This Mac**.

Without an address, or while the game is not running, the app shows a waiting screen.
Press the wheel or Start there to watch a demo.

## Companion protocol

The app sends `GET` to the address from its settings and expects JSON:

```json
{
  "ok": true,
  "level": 23,
  "xp": 17500, "xpMax": 21300, "xpRested": 1500,
  "money": 123456,
  "dead": false, "ghost": false, "resting": false,
  "class": "HUNTER",
  "faction": "Horde"
}
```

- `money` is in copper.
- `class` is the game's class token: `WARRIOR`, `PALADIN`, `HUNTER`, `ROGUE`, `PRIEST`, `DEATHKNIGHT`, `SHAMAN`, `MAGE`,
  `WARLOCK`, `MONK`, `DRUID`, `DEMONHUNTER`, `EVOKER`.
- `faction` is `Alliance` or `Horde`.
- `"ok": false` means the companion runs but cannot see the game.
- `xpMax` of `0` means the character is at the level cap.

Anything that answers like this works as a companion, so one for another operating system only has to speak this protocol.

The app reads the address from its `source_url` setting, again and again while it has no game to show.
A companion can set it over the BUSY Bar's HTTP API: `PUT /api/apps/settings?app_id=io.github.sixlainer.herobars`
with `{"version": 1, "values": {"source_url": "http://192.168.1.10:8787/"}}`. The BUSY Bar announces itself on the
network as an `_http._tcp` service whose name starts with `busybar`.

## Building the companion

The downloaded app is built from the sources in this repository, with nothing added. To build it yourself you need
a Mac with the Xcode command-line tools (`xcode-select --install`); there is no Xcode project and nothing to install
besides.

```sh
cd helper-macos
SIGN_IDENTITY=- ./build-release.sh
open "dist/Hero Bars.app"
```

`SIGN_IDENTITY=-` signs the app ad hoc, which is enough to run it on the Mac that built it.
macOS ties the Screen Recording permission to the signature, so after every rebuild of an ad hoc build it has to be
allowed again.

| File | What it is |
|---|---|
| `Sources/Beacon.swift` | Finds and decodes the strip, captures the game window, serves the JSON |
| `Sources/App.swift` | The menu bar app: the panel and its rows |
| `Sources/Addon.swift` | Finds the game and installs the addon |
| `Sources/Bar.swift` | Finds the BUSY Bar and sets the address on it |
| `Sources/CommandLine.swift` | The same companion as a command-line program |
| `Resources/Info.plist` | The app's bundle description |
| `tools/make-icon.swift` | Draws the app icon |
| `build-release.sh` | Builds, signs and packs both programs |

For a release, run the script without `SIGN_IDENTITY`: it signs with a Developer ID certificate, and with
`NOTARY_PROFILE` set to a `notarytool` keychain profile it has Apple notarize the result.

The command-line program is built alongside as `dist/busy-beacon-helper`. It does the reading and the serving without
the panel, and asks for the same permission, which macOS then gives to the terminal it runs in:

```sh
./dist/busy-beacon-helper
```

Options: `--port 8787`, `--app Wow` (the name of the game's process), `--hz 4` (screenshots per second).
`--selftest` checks the decoder without the game.
`--dump-misses <folder>` saves the screenshots on which the strip was not found (at most 12), to see what covered it.

The app reads the same port and process name from its defaults:
`defaults write io.github.sixlainer.herobars.mac port 8788`.

## Building the BUSY Bar app

```sh
cd app
npm ci
npm run typecheck
npm run build      # dist/io.github.sixlainer.herobars.tgz
```

## License

[MIT](LICENSE)
