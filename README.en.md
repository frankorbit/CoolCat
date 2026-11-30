<p align="center">
  <img src="assets/coolcat/hero.png" alt="CoolCat" />
</p>

<p align="center">
  <a href="README.md">简体中文</a> | <b>English</b>
</p>

# 🐱 CoolCat

A little cat that lives in the corner of your Mac desktop. It types along with you, puts on headphones and dances to the beat of your music, keeps an eye on every Claude Code session, stalks your cursor, munches fish treats — and every now and then pushes a small gift onto your desk.

> 🙏 **Credits**: CoolCat is a heavily modified fork of **[chanke17/KuroCat](https://github.com/chanke17/KuroCat)**.
> The full-state keyboard/mouse capture, 2.5D head tracking, four coat skins and the whole procedural CoreGraphics renderer come from the original project — huge thanks to [@chanke17](https://github.com/chanke17)!
> The original is MIT licensed; this repository stays MIT and keeps the original copyright notice in [LICENSE](LICENSE).
> The chibi redesign of the roaming cat (3/4 view, bouncy sprint, skid stops and 2.5D turns), visit replies and all the ways guest cats join in, and the command line with custom JSON cats are by [LuoYangcan](https://github.com/LuoYangcan) — thank you!

## ✨ Features

<p align="center">
  <img src="assets/coolcat/features.png" alt="CoolCat features" />
</p>

- 🎧 **Dances to your music** — headphones on when a music player is playing, a vertical LED spectrum wall behind the cat, real beat tracking via a system audio tap (macOS 14.2+) aligned to your output latency, with tap-along calibration. Moves hit the beat and accent the downbeat ([more](#-hitting-the-beat)). Strong beats get head-bobs, calm songs get slow sways. While music plays it stays at the keyboard instead of wandering off.
- 🐾 **Roams your whole screen** — when you're idle it hops off the keyboard, sprints around as a bouncy chibi, treats window tops like tables to jump between (climbing the frame when they're too high), chases your cursor, knocks your pen off a window, peeks from screen edges, curls up for naps, and runs back as soon as you type ([more](#-roaming)).
- 🍅 **Pomodoro timer** — start a 25 / 45 / 15-minute pomodoro from the menu: the cat curls up atop your front window with a tomato timer by its nose and a countdown in the menu bar, then wakes and holds up a sign telling you to take a break ([more](#-pomodoro)).
- 👟 **Kick files away** — right-click a file in Finder and pick “CoolCat 小猫踢飞（移到废纸篓）”: the file drops from its spot, the cat runs over (leaping to another display if needed) and kicks it spinning off the screen; select several and it kicks them one by one, nearest first. It only goes to the Trash, so you can always put it back ([more](#-kick-files-away)).
- 🏠 **Visiting** — name your cat: with colleagues on the same network who run CoolCat, your cat decides on its own to walk off your screen and wander around theirs, and their cat hops in on yours with its name above its head, greeting your cat first. You can also send a one-line note along (shown as a full-screen card by default), and your colleague can send a reply back with the cat; guests join in holding signs, keeping you company during a pomodoro and dancing to the music. When a colleague's cat drops by, click it to bop it, tug its tail, feed it a fish snack or tie it up, and cats hold grudges and remember kindness. Nobody has to approve anything ([more](#-visiting)).
- 🤖 **Claude Code integration** — one-click hooks; a bubble shows *project · action · elapsed* per session, the cat waves when a session needs your approval — and if you're looking at another window, [holds up a sign](#-agent-sign) on it — and throws confetti when it is done.
- ⌨️ **Codex integration** — one-click hooks in `~/.codex/hooks.json` (trust them once via `/hooks` in Codex); Codex sessions share the bubble with Claude Code, marked by a blue spinner.
- 🎙 **Meeting mode** — headset when the mic is on, a "shh" when you type too loudly, a quick face wash before the camera turns on.
- 🌙 **Life companion** — nightcap late at night, morning coffee, sleepy on low battery, a water reminder after 50 minutes of work (left to the pomodoro while one is running).
- ❄️ **Winter & Christmas** — a santa hat and Christmas gifts in December, light snow all winter, and [snow piling up on your windows](#-winter--christmas) for the cat to leave paw prints in.
- 🪶 **Cursor play** — move the cursor slowly in front of the cat: it locks on, wiggles, and swats.
- 🐟 **Fish treats** — it holds the treat with both paws, nibbles, drops crumbs and burps (6 per day).
- 💞 **Bond levels** — every interaction builds affection (capped per day, never decays). Level up to unlock a bell collar, knitted scarf, bow and sunglasses; at higher levels it nuzzles your resting cursor and brings you a daily gift.
- 🧩 **Command line & custom cats** — `CoolCat ctl` reads state, renames the cat, changes accessories and switches cats; describe a new cat in JSON and it shows up live, and colleagues see it when it visits ([more](#-command-line--custom-cats)).
- 🐱 **13 cats** — the classic black, Siamese, shorthair and orange-white, plus orange tabby, Dragon Li, tuxedo, calico, British Blue, Scottish Fold, Ragdoll, white and golden.
- ⌨️ **Keyboard habits** and 😺 **idle animations**.

## 🐾 Roaming

<p align="center">
  <img src="assets/coolcat/roam.en.png" alt="Roaming: window hopping, naps and peeking" />
</p>

After 30 seconds without typing the cat leaves its keyboard and wanders around in a separate, fully click-through window:

- **Windows are tables** — it walks along window tops, crouches at the edge to aim and leaps across the gap to the next window. It can jump straight from its seat onto a nearby window and hops window to window on the way home. If a window moves it rides along; if the window closes it falls. A window needs some room above it to stand on (maximized windows pinned to the menu bar don't count).
- **Climbing** — real window tops are usually far higher than the cat can jump, so it walks to the frame and climbs up the side, then keeps hopping from the top (leaping onto the frame first if the window floats). *Settings → Interaction* shows live how many tops and frames are usable, and why there are none.
- **Cursor play** — wiggle the cursor slowly near a roaming cat: it stares, creeps closer, wiggles its butt and pounces, jumping for a cursor in mid-air; flick the cursor and it gallops after it. Catches earn bond points; after three pounces it takes a break.

<p align="center">
  <img src="assets/coolcat/roam-play.en.png" alt="Cursor play and climbing" />
</p>

- **Knocking things off** — now and then it heads out with something from your desk in its mouth (a pen, an eraser, a bottle cap, a paper ball, a hair tie), sets it down by the edge of a window it can reach, stares at it, swats it out bit by bit (pausing to stare again), and leans over to watch it tumble off. It lands on a lower window or the bottom of the screen, bounces, paper balls and caps roll a bit, and it fades out after 25 seconds. Move the window and anything resting on it falls too. Start typing on the way and it drops the item and runs home.

<p align="center">
  <img src="assets/coolcat/knock.en.png" alt="Carrying your pen off and swatting it off a window" />
</p>

- **Peeking** — it hides past the bottom or side edge of the screen with only its head and two paws showing, clipped so it never spills onto another display.
- **Naps** — it curls up into a ball (high window tops are its favourite), breathing slowly with floating Zzz. The longer you're idle, the sleepier it gets.
- **A bouncy chibi on the move** — while roaming it's a 3/4-view chibi with a big head, two big eyes, a pink nose and an ω mouth. It walks with a planted four-beat gait (no foot sliding) and sprints in light leaps two or three times a second, ears pinned back, head steady, an S-shaped tail streaming behind and a little dust and speed lines. Now and then it gets the zoomies, then skids to a crouching stop with squinting eyes and a puff of dust (stopping dead instead when it's about to jump, hold up a sign or set something down). Turns are smooth, it crouches before a jump, squashes on landing, and a soft shadow follows its feet.

<p align="center">
  <img src="assets/coolcat/gallop.en.png" alt="Chibi cat: walk, sprint, skid stop and turn" />
</p>

- **Comes back when needed** — typing sends it running home (a napping cat wakes with a start); it stays home during meetings or snacks, sticks to the keyboard dancing along while music plays (and gallops back if a song starts mid-walk), and comes back to remind you when Claude Code / Codex is waiting for your approval (or, if you're busy in another window, runs over and [holds up a sign](#-agent-sign)). After 10 minutes away from the keyboard it stops wandering and naps at its seat.

Turn roaming (or just the knocking) off under *Settings → Interaction*, where preview buttons trigger a walk, a peek, window hops, a nap or a knock-off on demand.

## 🙋 Agent sign

<p align="center">
  <img src="assets/coolcat/agent-sign.en.png" alt="Agent sign: holds up a sign on your frontmost window, or right below it" />
</p>

When Claude Code or Codex stops to wait for your approval or reply while you're reading docs in another window and haven't typed for 3 seconds, the cat hops off the keyboard, runs to the frontmost window on its screen, sits on top of it and holds up a little sign reading "Claude Code needs approval" with the project name.

- **Getting there** — it jumps if it can, climbs the frame when the window is too tall, and sits on the screen edge right below the window when there's no room on top (a maximized window, say). Switch windows and it moves over to the new one.
- **Knows when to stop** — once you approve (or the agent stops waiting) it puts the sign down and strolls home; start typing on the way and it takes that as "I'm on it" and won't come back for that wait.
- **Stays polite** — it skips this during meetings but still goes while music plays (an agent waiting on you beats dancing). A napping cat wakes with a start first.
- It only reads window positions and sizes, never their contents, and needs no screen-recording permission.

Turn it off under *Settings → Interaction*; the *Sign preview* button pretends an agent is waiting for 20 seconds so you can see it right away.

## 🍅 Pomodoro

<p align="center">
  <img src="assets/coolcat/focus.en.png" alt="Pomodoro: naps on your window while you focus, holds a sign when time is up" />
</p>

Click the menu bar icon or right-click the cat → “🍅 番茄钟” (Pomodoro), then pick 25, 45 or 15 minutes:

- **Keeps you company** — the cat hops off its seat, runs to the top of your frontmost window and curls up to sleep, with a tomato timer by its nose whose red wedge shows the time left. The menu bar icon shows a countdown (with ☕ during the break).
- **Doesn't get in the way** — typing is expected now, so it won't run home, chase the cursor or wander off. Only a meeting sends it back to its seat, and it returns afterwards. If Claude Code needs your approval it wakes up to [hold a sign](#-agent-sign), then goes back to sleep.
- **Stays put** — it doesn't follow you from window to window; if its window closes or gets covered, it drops down and moves to your current front window. Too tall to reach? It sleeps on the screen edge right below.
- **Time's up** — it wakes and holds up a sign on your front window: “🍅 第 N 个番茄完成 / 起来活动 5 分钟吧” (pomodoro N done, stretch for 5 minutes). After a few seconds, typing counts as “seen”; otherwise it holds the sign for up to 45 seconds. Every 4th pomodoro earns a 15-minute break, and a bubble pops up when the break is over.
- **Menu** — end a pomodoro early, skip a break to start the next one, and see how many you finished today.
- It runs on wall-clock time, so it keeps counting while the lid is closed. Each pomodoro adds 3 bond points (up to 12 a day), and the 50-minute water reminder steps aside while a pomodoro is running.

## 👟 Kick files away

<p align="center">
  <img src="assets/coolcat/kick.en.png" alt="Kick files away: right-click in Finder, the cat runs over and kicks the file off the screen" />
</p>

Have the cat kick away files you don't want:

1. In Finder (on the desktop or in a window), right-click the file → *Quick Actions* or *Services* → **“CoolCat 小猫踢飞（移到废纸篓）”** (“kick away, move to Trash”). You can also use the menu bar icon → “👟 小猫踢飞文件（移到废纸篓）…” and pick files.
2. The file disappears from its spot and its icon (the same thumbnail Finder shows) pops out right there, drops onto the window top or screen edge below, and bounces to a stop.
3. The cat runs over, hopping between windows and climbing frames as needed; if the file is on another display, it leaps across. The file trembles as the cat gets close.
4. A quick aim, a wind-up, and a kick with a comic “pow” star. The angle is random: a low kick sends it skimming forward, a high kick sends it up. The icon spins, shrinks into the distance and trails a few ghost images as it flies off the screen.
5. Selected several files? Each drops from its own spot and the cat kicks them one by one, nearest first. Then it watches the last one go and heads back to its seat (leaping back if it came from another display).

- **Trash only** — just like ⌘⌫ in Finder, so *Put Back* works and nothing is deleted permanently. Press Esc before the kick lands to cancel and put the file back.
- **Asks once to control Finder** — Finder moves the file itself, so the original icon vanishes immediately. It still works without that permission, but the original icon lingers for two or three seconds.
- **Won't kick** — system folders, your home folder and its Desktop / Documents / Downloads folders themselves, whole disks, anything already in the Trash, or CoolCat itself.
- You asked for it, so it goes even during meetings or while dancing.
- Up to 20 files at a time. Desktop files drop from their own spots; for files in a Finder window (whose on-screen positions Finder doesn't expose) the icons line up around where you right-clicked.
- Don't see the item in the right-click menu yet? Relaunch Finder or log out and back in once.

## 🏠 Visiting

Cats can visit each other between colleagues. It's on by default — no setup and nobody has to approve anything: CoolCats on the same network find each other.

- **A name** — give your cat a name under *Settings → Appearance* (up to 12 characters). It shows above its head when it visits; without one, its breed is shown (Siamese, orange tabby…). A [custom JSON cat](#-command-line--custom-cats) visits looking exactly like itself, even on a colleague's Mac that doesn't have its file.
- **The cat decides** — when it heads out on an idle stroll, it now and then picks a colleague to visit on its own; to send it right away, use the menu “🏠 串门” → visit a colleague. Your cat hops off its seat and walks off the screen edge; at that moment an identical cat (same coat, breed and accessories) hops in at the edge of your colleague's screen, with its name above its head.
- **At a colleague's** — it first runs over to their cat and sits down to say hi (their cat shows “👋 「name」来串门啦”), then wanders around their screen, hopping windows and chasing the cursor. After a minute or so it hops off the edge, and your cat walks back in on your side and returns to its seat.
- **When in Rome** — the guest joins in with whatever the host cat is doing: it stands next to it holding a sign (“快去看看！”) when an agent there needs approval, keeps it company during a pomodoro, kicks files too, puts on tiny headphones and sways to the music with floating notes, wears the santa hat in December and leaves paw prints in the snow. Rub the cursor back and forth over its head to pet it (little hearts float up), and feeding your cat from the menu gives every guest a fish snack too. Turning around, its body swings through a front-facing pose with the head leading by half a step (a 2.5D turn — your own cat does it too).
- **Notes** — in the menu “🏠 串门”, choose “✉️ 给「name」送信…” to open a small compose box: type a line (up to 24 characters) or tap one of your saved phrases, then “带话出发” (leave it empty for “直接出发”, just visiting). Saved phrases live under *Settings → Interaction → 串门*; turn on “小猫自己串门时随机带一句” and your cat picks one at random when it goes visiting on its own. Your cat walks off the screen with an envelope in its mouth, and a cat carrying a letter hops in on your colleague's screen, sits down at the bottom centre, and a big note card covers their whole screen with your line in large type, plus “💬 回话” (reply) and “知道了” (got it). A click, or typing after 3 seconds, counts as read. Prefer something quieter? Turn off “带话占满屏幕” under *Settings → Interaction → 串门* and the cat instead sits on top of the window they're looking at and holds up a sign: “✉️ 「your cat」的信” plus your note (on the screen edge below if there's no room above the window); once the sign has been up 3 seconds, their next keystroke counts as read. You get “✉️ 「name」看到你的信啦”. If they're away, the cat holds it for up to 90 seconds, then drops it in their mailbox; a bubble reminds them when they're back, and the menu keeps the latest 10 letters (in memory only). No notes during meetings; the option is greyed out for colleagues on older versions.
- **Replies** — any visiting cat, with or without a note, can carry a line back: use “💬 回话” on the note card, “💬 给「name」带句回话…” in the “🏠 串门” menu, or the guest cat's own menu. Once you've written it, a bubble above the guest says “收到回话，正在送回去” and it heads home; it waits while you're still typing. Back home, a “「name」回话” bubble pops up above your colleague's cat, and the reply lands in their mailbox.
- **Playing together** — when a colleague's cat arrives, your cat drops what it's doing (even while sitting at the keyboard as you type) and runs over to play: it stalks and pounces on the guest, walks up to touch noses, or dashes past so the guest chases it, and the guest pounces right back. If you're typing it plays for at least 8 seconds, then heads back to work at its seat; 20–40 seconds later, if the guest is still around, it hops down to play again until the guest leaves. No play during meetings, while an agent needs approval, or during a pomodoro.
- **Messing with guests** — rest the pointer on a visiting cat for a moment, then click (left or right) for a menu. Quick clicks still pass through, so you can drag the window it's sitting on:
  - 👊 bop: it sees stars, then runs home in tears;
  - 😈 tug its tail: it puffs up, jumps, and shakes it off;
  - 🐟 fish snack: it sits down to eat, a little heart pops up, and it stays 30 seconds longer (a minute at most in total);
  - 🪢 tie it up: a little stake goes in next to it and it struggles back and forth around it, with the time left on its name tag (10 minutes at most). You can untie it any time; it's also untied when time runs out or a meeting starts, and it runs home the moment it's free. While tied up, its owner can't call it back from the menu (the menu shows the minutes left); but a meeting, Claude Code / Codex waiting for approval, a file to kick or a pomodoro on their side makes the cat snap the rope and run home, and quitting CoolCat or dropping off the network snaps it too.

  Its owner gets a bubble for each (“👊 你家猫在「name」家挨了一拳 😿”), and another one when the cat gets home, about how the trip went. With a colleague on an older version, bop / tug / feed play only on your screen and tying up is greyed out.
- **Grudges and kindness** — after being bopped, tugged or tied up at someone's place, your cat isn't keen on going back there for an hour and often just stays home; a fish snack makes it fonder of that place (and one fish is enough to forgive). The menu shows “😾” or “🐟×2” next to a colleague's name. All of this is in memory only and forgotten on quit.
- **Comes back when needed** — a meeting, Claude Code / Codex waiting for approval, a file to kick, a pomodoro starting, or turning visiting off brings your cat home at once, and the guest on the other side leaves right away. If either Mac goes to sleep or drops off the network, both cats head home.
- **No guest limit** — several colleagues' cats can come over at once and line up to say hi, and your home still takes guests while your own cat is out. A knock is only turned away while you're in a meeting (you may be sharing your screen) or when four guest cats are already on screen.

Discovery happens over Bonjour on the local network only, with no server involved. The only things exchanged are the cat's card (name, breed, coat, eye color and accessories, plus the look of a custom cat), notes and replies you write, and what you did to a visiting cat (bop, tug, feed, tie up, and for how long) — never your computer name, screen contents or anything else. On first launch macOS asks for *Local Network* access; if it's denied, settings tell you where to allow it. To opt out, turn it off under *Settings → Interaction → 串门 🏠*.

*Settings → Interaction → 串门* lists the colleagues found on your network with a button to visit right away (with an optional note); *客人预览* (guest preview) fakes a visit from a cat called 阿橘 bringing a note, without any network, so you can see it immediately.

## 🧩 Command line & custom cats

CoolCat ships a command line so scripts or AI agents can read its state, change how it looks, and even draw a brand-new cat from a JSON file:

```bash
CAT=/Applications/CoolCat.app/Contents/MacOS/CoolCat
$CAT ctl status                     # current state as JSON (kept live in ~/Library/Application Support/CoolCat/state.json)
$CAT ctl pet schema                 # JSON Schema and field notes for a custom PetSpec cat
$CAT ctl pet list                   # classic, built-in and custom cats, and which one is active
$CAT ctl pet preview my-cat.json /tmp/my-cat.png   # offscreen preview: sitting, head turn, typing, walk, sprint, nap
$CAT ctl pet save my-cat.json --select             # validate, save to pets/<id>.json and switch to it
$CAT ctl appearance --name Ginger --accessory scarf --scale 1.2
```

Custom cats live in `~/Library/Application Support/CoolCat/pets/`, and a running CoolCat reloads them right away; `pet get / select / delete` look one up, switch to it or remove it. The command line only reads and writes local files and never touches the network.

## 🎄 Winter & Christmas

<p align="center">
  <img src="assets/coolcat/snowpack.en.png" alt="Snow on window tops: paw prints, paw shakes, snow sliding off a dragged window, a full-body shake" />
</p>

- **Christmas season (Dec 1–26)** — a santa hat whether sitting, walking, galloping, climbing or napping (no nightcap stacked on top late at night), and daily gifts become red presents with gold ribbon or candy canes. On Christmas Eve and Christmas Day it greets you with confetti the first time it sees you.
- **Light snow (Dec–Feb)** — a few flakes drift behind the cat.
- **Snow on your windows** — window tops the cat can stand on slowly gather a layer of snow (full after about 4 minutes) that drapes over the rounded corners; parts hidden behind other windows aren't drawn. Walking leaves a trail of paw prints that fresh snow fills in; running kicks up powder and landing sends up a puff.
- **Shaking it off** — after a while in the snow it stops, lifts a front paw and flicks the snow off its whitened paws; back on snow-free ground it shakes its whole body from head to tail. No shaking when it's rushing home, delivering a sign or chasing your cursor.
- **Drag a window and the snow slides off** — moving or resizing a window breaks its snow into falling clumps, and it starts piling up again in the new spot. Switch Spaces and come back: the snow is still there.
- It only reads window positions, never contents, and draws in a click-through transparent overlay.

Turn it off under *Settings → Appearance → Holiday*; *Preview 30 s* shows it any time of year (window tops fill up in a few seconds).

## 🎚 Hitting the beat

<p align="center">
  <img src="assets/coolcat/beat-snap.en.png" alt="Hit curves: arrive fast, stop on the beat" />
</p>

- **On the beat** — nods, bounces, head-bangs and raised paws arrive fast and stop dead on the beat, then ease back, instead of a constant sine sway. Measured through the actual dance springs, the peak lands right on the beat.
- **Feels the bar** — the downbeat is found from kick-drum weight per beat position; beat 1 is accented and moves change at bar starts.
- **Soft when unsure** — while the tempo is still being found it only does calm sways; once the tempo is stable it dances rhythmic moves, kept soft until the phase locks and snappy after. Songs in 6/8 or with a triplet feel no longer flip between 140, 93 and 70 BPM readings.
- **Tap-along calibration** — Bluetooth headphones often misreport their latency. In *Settings → Music → Beat calibration*, play a song with a clear kick and tap space on the beat 12 times; the offset is measured, applied and remembered per output device. A slider and a beat light let you fine-tune by eye.

## ⚙️ Settings window

A System Settings–style window (menu bar icon / right-click the cat → *Settings…*, or ⌘,) with a live-rendered preview cat.

<table>
  <tr>
    <td><img src="assets/coolcat/settings-appearance.png" alt="Appearance" /></td>
    <td><img src="assets/coolcat/settings-bond.png" alt="Bond" /></td>
  </tr>
</table>

## 📦 Build

macOS 11+ (real-time beat tracking needs macOS 14.2+).

```bash
./build.sh && open CoolCat.app
```

Requires *Input Monitoring*; *Screen & System Audio Recording* is optional and only used to analyze the music player's audio in memory. Package with `scripts/package-macos.sh`. The UI is in Simplified Chinese.

Debug flags: `--visit-demo` fakes a colleague's cat visiting (no network), `--letter-demo` fakes one bringing a letter, `--send-letter <text>` sends a letter to the first colleague found; `--visit-peer [name]` visits the first colleague found (or the one with that name); `--prank-demo feed,bully,leash,unleash,hit` brings in a demo cat if nobody is visiting, then does one thing to the first guest every 6 seconds; `--render-visitor-looks <out.png>` renders a few frames of each action to one image without opening a window; `--render-note-overlay <out.png>` renders the full-screen note card; `--log-notices` also prints visit bubbles to stdout. `--focus-now --focus-seconds 40` runs a whole pomodoro cycle in a couple of minutes (without counting it or adding bond points); `--kick-file <path> [--kick-at x,y]` (repeat `--kick-file` for several) has the cat kick those files two seconds after launch (it really goes to the Trash), popping out at the given screen point.

For beat diagnostics, launch with `open -a CoolCat --args --beat-log <file>` to log lock stats, tempo candidates and track titles every 5 seconds.

## 🔒 Privacy

- Keyboard and mouse events only drive animations and counters; nothing you type is recorded or uploaded.
- System audio is limited to the music player and analyzed in memory only.
- Agent hooks send only event names, tool names and the project folder name to the local cat — never prompts or code.
- Roaming reads window positions and sizes to find places to stand, never window contents, and needs no screen-recording permission.
- Visiting is on by default (you can turn it off): it only uses Bonjour on the local network to find colleagues running CoolCat, exchanges just the cat's name and looks, notes and replies, and what happened to a visiting cat, and involves no server.
- The `CoolCat ctl` command line only reads and writes the state file and custom cat JSON under `~/Library/Application Support/CoolCat/`.
- Kicking files only happens after you pick files and a menu item, and only moves those files to the Trash (they can be put back). The Finder automation permission is used for nothing else.
- No network access, no update checks.

## 📄 License

[MIT License](LICENSE), keeping the original copyright notice of [chanke17/KuroCat](https://github.com/chanke17/KuroCat).
