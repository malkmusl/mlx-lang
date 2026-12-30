# Mlx Wayland compositor

A Wayland compositor written in Mlx with `std.wayland`. It runs either

- **freestanding**: it drives the monitor itself (DRM/KMS) and reads the
  keyboard, mouse and touchpad (evdev), as the desktop session a display
  manager (GDM, SDDM) starts, or from a text console; or
- **nested**: as a window inside your desktop session (any Wayland
  compositor).

Either way it is a compositor in its own right: programs started with its
`WAYLAND_DISPLAY` appear as windows inside it. It picks nested when it is
started inside a Wayland session, freestanding otherwise (`--backend
nested|drm` decides). Freestanding, it first tells the boot splash
(ignition or plymouthd) to quit leaving its last frame, so the monitor
goes from the splash to the desktop with no text console in between.

- Keyboard and pointer go to the clients: the pointer to the window under
  it, a click focuses and raises a window, and keys go to the focused
  window. Clients receive the xkb keymap (nested: the session's;
  freestanding: compiled by std.xkb for the system's layout) and the key
  repeat settings.
- Windows move by dragging their title bar (`xdg_toplevel.move`) or with
  Alt+drag anywhere; dragged to an edge of the screen they snap to it
  (Aero snap, see Snapping, workspaces and tiling).
- Nine workspaces, and per workspace floating windows or scrollable
  tiling as niri does it (columns on a strip wider than the screen); the
  top bar shows both and switches them. The wheel walks the columns and
  the workspaces, fingers on a touchpad drag the strip, three-finger
  swipes go through columns and workspaces as in niri.
- Animated: windows glide where the compositor puts them, workspaces
  slide, new windows grow open, the snap preview grows out of the window
  (see Animations).
- The desktop takes its colours from its background, as Material You
  does (background.mlx, std.ui.scheme): the wallpaper (`wallpaper`, a PNG
  or JPEG covering the screen) gives an accent, three "prism" colours (its
  most colourful hues) and a tint; `accent-color = #rrggbb` makes them
  from the user's own colour instead (`auto`: from the wallpaper).
  Without a wallpaper the background is made of them (an aurora: the
  prism's colours glowing over the tint). They go to
  ~/.config/mlx/appearance.conf, which every app follows (std.ui.theme's
  accent and surfaces, the top bar, the dock, notifications); control's
  Appearance page chooses the wallpaper and the colour. The first
  background is made before the first frame. Every later one (another
  wallpaper or colour, another size of the output) is made beside the
  loop when the processor composes: reading, decoding and scaling a
  wallpaper took the loop 270 to 320 ms in which nothing was read and
  nothing drawn (a PNG of 1180 by 760 to 1920 by 1080), and its longest
  turn is 2 ms now (20 ms on a loaded machine: the copy of the picture
  that came). Until the new one is there the frames show the one they
  have, stretched when the output's size changed; a change that follows
  before it came gives the unfinished one up. It is a task of std.task
  whose picture owns its pixels (`shared/picture.mlx`, which the locker
  and the greeter can use for their backdrop), and the loop waits on its
  wake beside its clients (`background` in the loop's counts).
  `tests/1021_compositor_background_beside_runtime.mlx` holds it. With
  the card's renderer backgrounds are made in place, as before.
- Title bars are tinted glass: translucent (`title-opacity`, 84% by
  default) over what is behind them, blurred (`title-blur`), in the
  desktop's colours unless `border-color` names one; the focused window's
  bar carries the prism's gradient along its top (running across the
  whole screen, so windows side by side light up as one). Its buttons are
  chips with thin symbols (minimize, maximize or restore, close) that
  light up under the pointer (the prism's colours, close in red) and act
  when let go over. Which buttons and where is `title-buttons`
  (`minimize,maximize,close` on the right by default; names before a `:`
  go on the left, `none` drops them); control's Windows page arranges
  them with arrows and previews the bar.
- The keyboard layout is `keyboard-layout` and `keyboard-variant` in
  compositor.conf (control's Language page offers US, Colemak,
  Colemak-DH, Dvorak, German, Neo 2, UK, French and Swiss German):
  freestanding, the keymap is made again at once and handed to every
  client; unset, XKB_DEFAULT_LAYOUT decides as before. brixOS has a
  keymap file for each of them in /system/settings/keyboard
  (LAYOUT-VARIANT.xkb).
- Windows resize by dragging their border (the cursor shows the
  direction; near a corner, the corner), with Alt+right-drag from the
  nearest corner, or from the client's own edges (`xdg_toplevel.resize`,
  GTK). The opposite edges stay where they are.
- Right-click menus and other `xdg_popup` windows are placed with
  `xdg_positioner` and dismissed by clicking elsewhere.
- A dock and an app launcher, both Wayland clients of it (see Dock and
  launcher): Super opens the launcher in the middle of the screen.

![Two Mlx terminals, the second moved with Alt+drag](screenshots/mlx-terminals.png)

![weston-terminal with its right-click menu (an xdg_popup)](screenshots/weston-terminal.png)

The screenshots are frames the scripted test host received, taken during
`tools/check_wayland_compositor.sh`-style runs.

| Shortcut | Action |
| --- | --- |
| Super | open or close the app launcher (`--launcher`, default `launch`) |
| Alt+Enter | open a terminal (`--terminal`, default `vector`) |
| Alt+drag | move the window under the pointer |
| Alt+right-drag | resize the window under the pointer from its nearest corner |
| Alt+Tab | switch windows (of the workspace shown) |
| Alt+F4 | close the focused window |
| Super+Left, Super+Right | snap the window to that half; with tiling: focus the column on that side |
| Super+Shift+Left, Super+Shift+Right | with tiling: move the column |
| Super+R | with tiling: the column a third, half or two thirds wide |
| Super+T | tiling on or off for the workspace shown |
| Super+1 .. 9 | show that workspace |
| Super+Shift+1 .. 9 | move the focused window to that workspace |
| Super+wheel | with tiling: the column before or after (the strip glides along); floating: the workspace before or after |
| Super+Shift+wheel | with tiling: move the column |
| Super+Ctrl+wheel | the workspace before or after |
| Super+two fingers | with tiling: drag the strip; it settles on a column when they lift |
| three fingers sideways | with tiling: drag the strip (it settles, further on after a flick); floating: the workspace before or after |
| three fingers up or down | the workspace after or before, pulled in as the fingers go |
| Alt+Shift+Q | quit |
| Ctrl+Alt+F1 .. F12 | switch to that VT (freestanding) |
| Ctrl+Alt+Backspace | quit (freestanding) |

## Run it

From the repository root, with the self-hosted compiler built (see
`docs/internals/selfhost-compiler.md`):

```sh
mlx-out/bin/compiler/mlx4 projects/desktop/compositor/main.mlx -o kepler
mlx-out/bin/compiler/mlx4 projects/desktop/terminal/main.mlx -o vector
./kepler --run ./vector
```

Press Alt+Enter for more terminals. Any Wayland program works as well, for
example `WAYLAND_DISPLAY=wayland-mlx weston-terminal` or `--run foot`. The
compositor needs a Wayland session (GNOME, KDE Plasma, sway, ...). On X11,
start `weston` first and run it inside weston.

GTK 3 and GTK 4 applications run too, Nautilus for example:

![Nautilus (GTK 4) in the compositor](screenshots/nautilus.png)

Programs that run as a single D-Bus application (Nautilus, gnome-text-editor,
most GNOME apps) hand a new window to the copy already running in your
session, which opens it on your desktop instead. Start them on a D-Bus bus
of their own to get a new copy inside the compositor:

```sh
WAYLAND_DISPLAY=wayland-mlx dbus-run-session nautilus
```

Options: `--socket NAME`, `--size WxH`, `--fullscreen` (a fullscreen
window at the monitor's resolution), `--renderer auto|vulkan|cpu` (default
`auto`: Vulkan when a driver works, else the CPU), `--font PATH|none`,
`--terminal PROGRAM`, `--greeter PROGRAM` (the restricted login-screen
mode described below), `--launcher PROGRAM|none` (what Super starts),
`--dock PROGRAM|none` (the dock, kept running), `--topbar PROGRAM|none`
(the top bar, kept running), `--xwayland PROGRAM|none` (X programs, see
X programs), `--run PROGRAM`
(repeatable), `--screenshot FILE`, `--timeout SECONDS`, `--no-fps` (no
frames-per-second counters in the title bars), `--verbose` (which also
logs, once a second while frames are shown, a `perf:` line).

The `perf:` line says the frames shown since the last one, how long a
frame took on average and at most, and of that the composing and the
frame's way into the output's memory:

```
perf: 60 fps (60 frames in 1003 ms), a frame takes 6337 us on average: composing 4379 us (uploading 0, GPU 0, copying out 0), to the screen 1958 us; 7027 us at most
```

`composing` is the renderer's work (in brackets its parts with Vulkan;
on brixOS `waiting` is how long a frame's submit stood before the card
began it, and `composed N of 1000 pixels`, last in the brackets, how much
of the output the frames composed: what changed, 1000 when every frame
was all of it, and after it `blurs N made M kept`: the blurs behind
surfaces the frames made anew and those they took from what the card
keeps of them, and `bars N drawn M kept`: the same of the windows' title
bars, and `blurs in part N`: the kept blurs of which a frame blurred a
part again, because something changed below the surface there; while a
window wobbles, opens or is previewed `flat pictures N drawn M kept`: the
windows drawn flat to be bent or scaled, and those taken as the frame
before left them; `frames in parts N of M parts`: the frames composed in
more than one part of the output, and the parts they had together; and, last
in the brackets with any renderer, `stall N`: the loop's longest time
between two waits in the period, microseconds, in which no input and no
client was served. With the card's frames handed in and shown at their
end, `GPU` is the time from a frame's handing in to its end, which the
loop does not wait: the stall stays below it; with `frames = wait` the
stall has every frame's card time in it),
`to the screen` the copy of the composed rows into a dumb buffer or, on
brixOS, into the framebuffer; what is left of a frame's time is the
bookkeeping around the two. The line comes with the first frame a second
or more after the last line's, so it can span a rest; past five seconds
it gives no rate (`perf: 3 frames in 12034 ms with a rest, a frame takes
...`).

The line ends with what the compositor's loop did in the period and who
asked for its frames (`loop_count.mlx`). The freestanding loop, which is
the one brixOS runs, counts its turns; nested in another compositor the
turns are not counted and the line's end begins at `dispatches`:

```
...; 7027 us at most; turns 131 (0 for nothing, 0 waits failed; ready: mouse 60, frame end 30, clients 41), processor 12 ms of 1003 ms, dispatches 52 a frame, buffers imported 0 uploaded 3, asked by: commits 40, pointer 12, animation 0, counter 1, other 0
```

- `turns N`: how often the loop came back from its wait. `M for
  nothing`: the turns whose wait came back before its time and that then
  served nothing: no request of a client, no message of the dock, the top
  bar or X, no byte of the keyboard or the mouse, no frame landed or
  begun. At rest the loop turns a few times a second and none of them is
  for nothing. `K waits failed`: the waits that answered an error.
  `ready:` what woke the loop, by kind, each as often as it was ready
  (`keyboard`, `mouse`, `frame end`, `mode asker`, `clients`, `dock`,
  `top bar`, `X`, `clipboard`; on Linux also `input`, `session`,
  `devices`).
- `processor A ms of B ms`: the compositor's own processor time in the
  period, all its threads (on brixOS the kernel's record of the process,
  on Linux the process's clock).
- `dispatches N a frame`: what the card's renderer asks the card for, a
  frame on average. `buffers imported N uploaded M`: clients' memory the
  card took in to show as it is (once for a client's memory; one a frame
  is a client that makes its memory anew every frame) and clients'
  buffers copied for the card.
- `asked by:` who raised the damage the period's frames took: `commits`
  (a client's commit), `animation` (the compositor's own: wobbling and
  opening windows, the dock's steps, the opening fade) and `counter` (the
  frames-per-second counter in the title bars showing another number)
  count every frame they took part in; `pointer` the frames the pointer alone asked for (a
  moved cursor, a dragged window); `other` the rest (keys, the helpers'
  messages, the settings).

Read together: thousands of turns for nothing are a spin, and the kind
that was ready names what the loop does not take; few turns with a
processor time near the period's are long calls inside a turn (`stall`
says the longest); a low processor time while the machine is busy means
the load is not the compositor's own.

Two more lines come from the loop itself, `--verbose` or not (they are
rare). A spin that draws no frame has no `perf:` line to show in, so
when five seconds held more than a thousand turns for nothing the loop
says (the first ten such periods each, then every twelfth):

```
loop: 48211 turns in 5003 ms, 48200 of them for nothing (the wait came back before its time and nothing was served); ready most in those: dock, 48200 times; 0 had a wait of no time, 0 a wait that failed, 0 a wait that said its time had passed before it had
```

And a wait that fails is said once for each different answer, with the
kinds that cannot be waited on alone either; the loop then rests as long
as the wait was to last, 10 ms at most, and asks everything it watches
as if all were ready, instead of coming straight back to a wait that
fails again:

```
loop: the wait on 9 things answered -9 (a handle the system does not know or does not let be waited on); alone, dock answers -9; the loop rests up to 10 ms a turn while the wait fails (said once for each answer)
```

### The card's renderer, part by part

On brixOS the card's renderer is built of parts, each of which can be
turned off by itself: a line in `/system/settings/desktop.conf` (for
every session, the greeter's too) or in the user's
`~/.config/mlx/compositor.conf` (which decides where both name a
setting). Off, that part alone works as before it was built, and the
picture is the same; the file is read again while the compositor runs
(twice a second), and everything is drawn anew after a change.

| Setting | Off, the renderer ... | In the `perf:` line |
| --- | --- | --- |
| `card-kept-blurs = off` | makes every blur behind a surface anew out of each frame that draws it, and every damage near a blurred surface takes in all the blur reads | `blurs N made 0 kept` |
| `card-kept-bars = off` | draws every title bar piece by piece (its blur, frame, buttons) in each frame that draws it; on, those come from what the card keeps, and the title's text is drawn over them | `bars 0 drawn 0 kept` (bars are counted only while they are kept) |
| `card-static-copies = off` | reads the background, the palette and the cursors from the memory the processor filled, not from copies in the card's own (off at the start: the copies are not made, and `on` later waits for the next start) | - |
| `card-part-frames = off` | composes all of the output in every frame, whatever changed | `composed 1000 of 1000 pixels` |
| `card-damage-list = off` | composes the one rectangle around everything that changed; on, each part of the output that changed is composed and written into the display's picture for itself, up to eight of them, two made one where the rectangle around both is not much more than the two or a blur or a title bar to be drawn whole reaches into both | no `frames in parts` |
| `card-part-blurs = off` | makes a kept blur anew, all of it, when anything changed below its surface within the blur's reach; on, only the part within reach of the change is blurred again into what the card keeps, and the damage takes in what that part reads, not all the blur reads | `blurs in part 0` |
| `card-hidden-surfaces = off` | draws a surface that lies wholly under an opaque one all the same (uploads it, makes its blur, draws its bar), unless the opaque one covers all the frame draws | - |
| `card-kept-flat = off` | draws a wobbling window flat into its buffer anew in every frame before it is bent; on, the flat picture stays there and is drawn again only when the window is another (a commit in it, its title or the numbers in it, the focus, a lit button, its size, the look) or something else drew into the buffer (a second window that wobbles, one that opens, a preview); a window moved sideways has the prism line on its bar drawn again, which goes by where on the output it lies | `flat pictures N drawn 0 kept` (while a window wobbles) |
| `card-opaque-rows = off` | draws an opaque window inside its rounded corners as one dispatch, not its plain rows apart from the rows the corners touch | - |
| `frames = wait` | waits for every frame where it hands it to the card, as before frames were shown at their end: input and the clients' requests wait the card's time of every frame. Without the line (or `frames = ahead`) a frame is handed in, the loop goes on, and the frame is shown and its frame callbacks go out when the card is done with it; at most one frame is with the card, and what is damaged meanwhile gathers for the next | `stall N` (the loop's longest time between two waits in the period, microseconds), last in the bracket group; `card: every frame is waited for ...` or `card: frames are handed in ...` in the log at the card's first frame |
| `renderer = cpu` | is not started: the card is not looked for and the processor composes (read at the start; `--renderer cpu` says the same for one start) | `renderer: the processor, as the settings ask (renderer = cpu); ...` in the log |

The compositor's log says what is off, at its start and whenever the
settings are read again:

```
card: off by the settings: kept blurs, part frames
```

To find which part a wrong picture or a slow frame comes from, turn them
off one at a time, blurs in part, kept blurs, kept title bars and kept
flat pictures first (they are the ones that can show something stale), then the damage as a list and part frames; `renderer = cpu`
takes the card out of the compositor altogether (programs have their own
switch, `canvas = cpu` in the same file).

Each title bar shows the window's frames per second (the buffers it
committed) and the desktop's (frames shown). Shown frames follow the
monitor: at 60 Hz the desktop shows at most 60. The numbers are worked
out once a second, and only a title that shows another number is drawn
again: its text, not its bar, and no frame at all where nothing changed.
Such a frame of the counter's own is not counted in the numbers (it is in
the `perf:` line's count of frames, and under `counter`), so a desktop on
which one program draws once a second says `1 fps` and makes one frame a
second.

## Greeter mode

`--greeter PROGRAM` makes one compositor instance a login screen instead
of a desktop session. It starts `PROGRAM` over a private `WAYLAND_SOCKET`
connection adopted directly by the server. That connection, rather than a
forgeable title or app id, identifies the trusted greeter client. Other
clients may connect to the public display socket, but none of their
surfaces are drawn, focused or hit-tested; keyboard and pointer input stay
with the greeter and its popups.

Greeter mode ignores `--run` programs and disables the terminal shortcut,
launcher, dock, top bar, Xwayland, workspace hotkeys and touchpad
workspace gestures. The only compositor shortcut left is
Ctrl+Alt+F1..F12 on the freestanding backend, so recovery through another
VT remains possible. When the greeter process exits, the compositor exits
too and relinquishes DRM; the login service owns the larger lifecycle and
starts a new greeter after a user session ends.

## Dock and launcher

![The launcher over two terminals, the dock below](screenshots/dock-and-launcher.png)

Both are ordinary Wayland clients in [`projects/desktop/dock`](../dock/main.mlx)
and [`projects/desktop/launcher`](../launcher/main.mlx) (like
[`projects/desktop/settings`](../settings/main.mlx)), sharing
[`projects/desktop/shared`](../shared): the layer surface or window
and its input (`panel.mlx`, with `panel_input.mlx`, `panel_frames.mlx`,
popup menus in `panel_menu.mlx` and drag and drop in `panel_drag.mlx`), the keymap (`keyboard.mlx`),
desktop entries and their PNG icons (`apps.mlx`, with `std.png`) and the
per-turn value release (`turns.mlx`). They draw with Vulkan, the
desktop's standard for every app, which each asks for
(`panel.offerGpu`, `std.ui.host.offerGpu`; a program that does not, such
as Nebula, draws on the CPU and links no Vulkan driver path, and on Linux
not the system's dynamic linker that loads Mesa's drivers, so it stays
static): `std.ui.canvas` records what it is
asked to draw and `std.ui.gpu_canvas` has the `paint` compute shader draw it all in
one pass, into buffers handed to the compositor as dma-bufs
(linux-dmabuf, ARGB8888, in device memory the compositor can map), or,
where the driver cannot export them (lavapipe), straight into the shared
memory it imports. Each app logs how (`orbit: drawing on the gpu, into
dma-bufs (DEVICE)`). Without Vulkan, or with `MLX_CANVAS=cpu`, they draw
the same pixels on the CPU. The compositor offers them three protocols:

- `zwlr_layer_shell_v1` (wlr-layer-shell): surfaces in four layers
  (background, bottom, top, overlay; windows sit between bottom and top),
  anchored to edges or centred, with margins. A surface with an exclusive
  zone keeps its strip free: new windows are placed beside it and a
  window's bounds leave it out. A surface that asks for the keyboard
  exclusively in the top or overlay layer keeps it until it goes.
- `zwlr_foreign_toplevel_manager_v1` (wlr-foreign-toplevel-management):
  every window with its title, app id and whether it is active; a client
  can activate (focus and raise) or close one.
- `ext_background_effect_manager_v1`: a surface names a region where what
  is behind it is blurred (three box blurs, radius 6) before the surface
  is drawn over it. The CPU and the Vulkan renderer blur alike, pixel for
  pixel.

Super, pressed and released on its own, shows the launcher, or closes it
when it is open (a Super shortcut with another key does neither). The
compositor starts the launcher with itself and keeps it running hidden,
with everything loaded (apps, fonts, icons): it hands it one end of a
socket pair (`MLX_LAUNCHER_FD`), and Super sends it one byte, so it shows
within a frame. Closing it only hides it; when it went away, the next
Super starts it again. The
launcher is a surface in the overlay layer, centred, that takes the
keyboard: typing narrows the apps (by name, id and command; names that
start with the text first), the arrow keys, Page Up/Down, Home and End
choose, Enter or a click starts the app (in `$MLX_TERMINAL` when its entry
says `Terminal=true`), Escape, Super or a click outside close it.

The dock sits in the top layer along the bottom edge with an exclusive
zone. Like the launcher it is a helper the compositor starts with itself
(`--dock PROGRAM|none`, default `orbit` next to the compositor) and
keeps running: when it ends it is started again (three times at most when
it keeps ending within five seconds). Its apps button asks the compositor
for the launcher on its own socket pair (`MLX_DOCK_FD`), so the launcher
that stays shows at once (a second click closes it). Both look every few
seconds (the launcher also whenever it is shown) whether apps were
installed or removed (the application directories' modification times)
and the dock whether `~/.config/mlx/dock` changed, and take the changes in.
Which app a window's app id or a pin stands for, the launcher, the dock
and the top bar ask in one place (projects/desktop/shared/apps.mlx,
`find`: an entry's `Id=` or file name, its StartupWMClass), so its name
and its icon are the same in all three (the top bar reads the apps again
when they change, as the two do); with `--verbose` the helpers say
in the log what they show for each app (the compositor hands that on as
`MLX_DESKTOP_VERBOSE=1`).
It shows an apps button, the pinned apps,
and after a separator the apps that have windows but are not pinned; a dot
marks an app that runs. Icons grow under the pointer, which shows the
app's name. A click brings the app's window forward or starts it. When the
app has several windows the dock asks the compositor for their previews
(over the same socket pair: the handles' object ids): a panel above the
dock with each window scaled down, whole with its frame and title bar on
the Vulkan renderer (drawn flat into the scratch buffer, then shrunk by
the `shrink` kernel, 4x4 samples a pixel), its contents on the CPU, and
the titles below. The thumbnail under the pointer is highlighted; a
click on one brings its window forward (a minimized one comes back), a
click anywhere else, Escape or a second click on the icon closes them.
The thumbnails follow their windows as they draw.

Resting the pointer on the icon of an app that runs (600 ms) brings the
same panel up over that icon, one window or several (the dock's
`hover.mlx`; message `h`: the handles' object ids and the icon's middle
on the dock). The panel sits 20 pixels higher than the clicked one so the
grown icon stays clear. While it shows, the pointer on another icon swaps
in that app's windows at once and an icon without windows takes it away.
It stays while the pointer is on it, on the dock's bar or in between, and
closes when the pointer leaves all three; then the compositor tells the
dock (message `v`), which waits on another icon before asking again. A
click on the icon brings the app's next window forward and closes the
panel (the compositor leaves that click to the dock), a right click opens
the menu in its place. `dock_hover` in `tools/check_desktop_clients.sh`
plays this through.

A right click on a dock icon opens its menu (an xdg_popup on the dock's
layer surface): the app's own actions from its desktop entry (Firefox's
"New Window" and "New Private Window"; an app without any gets "New
Window"), "Pin to Dock" or "Unpin from Dock", and "Close Window" or
"Close All Windows" while it runs. In the launcher a right click on an
app offers its actions and pinning too, and an app dragged from the
launcher onto the dock is pinned where it is dropped (dropped again, it
moves there); the dock takes `text/uri-list` drops of desktop entry
files, so one dragged from a file manager works as well. Both write
`~/.config/mlx/dock`, which the dock takes in within a second (it writes
its defaults there when the file is missing).

After a second separator come folders and the trash, as on macOS. The
folders are listed in `~/.config/mlx/dock-folders` (`~/Downloads` when
the file is missing); a click on one shows it as a stack: a popup grid of
its files and folders, newest first, with icons by type (pictures from
the freedesktop thumbnail cache, `~/.cache/thumbnails`, which Dolphin and
Nautilus fill too; a PNG without one gets it from a worker process,
`desktop-shared/thumbs.mlx`, so a folder of big screenshots opens at once
and its pictures come in as they are made), scrolled with the wheel, and "Open" above (a click on an entry
opens it). A right click offers "Open" and "Remove from Dock", and a
folder dragged onto the dock from a file manager joins them. The trash
(`$XDG_DATA_HOME/Trash`) shows whether it holds anything; a click opens
it in the file manager (asked over D-Bus, `org.freedesktop.FileManager1`,
else its directory with `xdg-open`: `xdg-open trash:///` would reach the
browser), its menu empties it, and files dropped on it go into it (`gio
trash`; an app dragged from the launcher does not). A folder opened from
the stack (its Open button, or a folder in it) opens in the file manager
out of the stack, as on macOS: the dock keeps the stack up and tells the
compositor a window is coming (`z` on its socket pair); the next window
to map within three seconds starts at the stack's size and place, the
stack goes in that same frame, and the window grows to where it rests in
a third of a second, easing out and fading in (`zoom:` in the log). On
the Vulkan renderer the window is drawn flat into the scratch buffer and
scaled by the previews' `shrink` kernel (with an opacity); the CPU
renderer scales its buffer (nearest pixel) inside the frame's colour. The
trash and a folder's "Open" grow their window out of the icon (`Z` and
the icon's rectangle). Should the dock
crash, it says where first (`orbit: crashed: ...` and the functions,
in the compositor's log), as the compositor does, and keeps the crash
for MLX Observatory.

With `dock-autohide = on` (control: "Always hide") the dock
reserves no space, so maximized windows reach the bottom edge. It slides
out of sight once the pointer has been away from it for 0.6 seconds and
back up when the pointer touches the output's bottom edge (a drag too,
so files can be dropped on it); it stays while its previews show, its
menu or a folder's stack is open, or a button is held. With
`dock-autohide = smart`
("Hide when a window is in the way") it does the same, but only goes
while a window of the workspace shown (its frame and title bar) overlaps
the dock's bar, and comes back by itself once no window does (`dock:
nothing in its way` in the log).

With `dock-workspaces = on` (control: General, Dock, "Group by
workspace"; off by default) the dock groups the apps that run by the
workspace their windows are on: after the pinned apps, which stay as
they are, comes a group per workspace with windows, the first workspace
first, each behind a separator that carries the workspace's number like
the top bar's buttons (the one shown lit). An app with windows on two
workspaces is in both groups; a click on it brings its window on that
workspace (and so that workspace), its previews and "Close" take only
those windows. The foreign-toplevel protocol says nothing of
workspaces, so the compositor tells the dock on its socket pair: `w`,
whether to group, the workspace shown, a count and per window the
dock's handle object id (u32) and its workspace (u8), sent whenever any
of it changed.

The top bar (`horizon`, `--topbar PROGRAM|none`, started and kept
running like the dock over `MLX_TOPBAR_FD`) sits in the top layer along
the top edge, 30 pixels high with an exclusive zone, as the menu bar of
macOS: maximized windows start below it and windows placed under it are
moved down. It is translucent over a blur and shows a mark and the name
of the active window's app on the left (its desktop entry's name, else
its app id or title; a click on the mark opens the session menu: the
settings, Lock Screen, Log Out, Restart and Shut Down, the last three
asking first; see Locking and logging out; a restart or a shut down is a
log out after which the compositor asks the login service to end the
system, which it does for the user who holds the seat:
[`../login/README.md`](../login/README.md)), the workspaces in the middle
(see Snapping,
workspaces and tiling), and the date and time on the right ("So. 27. Sep.
16:05" when `LC_ALL`, `LC_TIME` or `LANG` is German, else "Sun 27 Sep
16:05"). The time zone comes from `$TZ` (a zone name looked up in
`/usr/share/zoneinfo`, a file, or a POSIX rule such as
`CET-1CEST,M3.5.0,M10.5.0/3`), else `/etc/localtime`; the TZif files
and their rules for the years after the table are read by
`desktop-shared/clock.mlx`. `MLX_SESSION_TOPBAR=no` starts the session
without it.

Left of the time, from the right, the bar shows what it finds
([`projects/desktop/topbar`](../topbar/main.mlx)); each opens a popup
under it on a click (a click on it again or anywhere else closes it).
The popups look like the dock's folder stacks (a header with a title and
a button over a line, then their content) and come in sliding down and
fading in. Everything on the bar moves rather than jumps: a widget that
comes or goes fades while the others glide to their places, the light
under the pointer fades in and out, the time slides to the next minute,
a new track's title slides in over the old one, the volume and the
charge glide to their new values, and the calendar's months slide past
each other. The symbols are drawn smooth at their size by
`std.ui.vector` (`desktop-shared/symbols.mlx`), alike on the CPU and the
GPU.

| Widget | Shows | Does |
| --- | --- | --- |
| Clock | the date and time | a calendar: today in its header (its button goes back to today's month), the month with ISO week numbers and today lit; the arrows or the wheel turn the month |
| Control centre | toggles; a dot while notifications are unread, a moon while Do Not Disturb is on | the control centre: tiles for the network (what is connected, from nexus on the system bus, else `/sys/class/net`; with a Wi-Fi card it opens the networks in sight, a click joins one or opens control' Network page), Do Not Disturb, night light, dark mode, locking the screen and a screenshot; the volume; what plays (previous, play or pause, next); the notifications, newest first, each with its close button, and Clear all. Its button opens control |
| Battery | the charge of the batteries in `/sys/class/power_supply` (not a mouse's or a headset's), red under 15 %, a bolt while it charges | a popup: charging, full or on battery, and the time to full or to empty |
| Volume | MLX Audio's output: a speaker with one to three waves, crossed out when muted | the wheel turns it by 5 %, a middle click mutes; the popup has the output's volume (the speaker mutes), the outputs to choose (automatic or a sound card), and the apps MLX Audio knows as a grid of their icons, each with its own slider (a click on the icon mutes the app, the wheel turns it; a dot over the ones playing); its button opens control' Sound page |
| Tray | the StatusNotifierItems (the icons Qt, GTK's libappindicator, Electron and others show): `IconPixmap`, else `IconName` from the icon themes, else the title's first letter; a red dot when one needs attention | a left click is `Activate`, a middle click `SecondaryActivate`, a right click the item's menu (`com.canonical.dbusmenu`, as the bar's own popup) or `ContextMenu` |
| Media | the MPRIS player that played last (`org.mpris.MediaPlayer2.*`; Voyager is one on this bus, `projects/webkit/PORT.md` "Media"): a play/pause button and "Title – Artist" | the button plays or pauses; the text opens the player's name (its button and a click on the cover raise the player), the cover (a `file://` PNG), title, artist and album, where the track is (a click on the line goes there), and previous, play/pause and next |

The order of these widgets and which are shown is the user's:
control' Top bar page (`control topbar`) has a preview of the
bar and a row per widget with a switch and arrows to move it a place
left or right, and writes `~/.config/mlx/topbar.conf`
(`$XDG_CONFIG_HOME/mlx/topbar.conf`, a line a widget from left to right:
`clock = on`, `media = off`; `desktop-shared/topbar_items.mlx`). The bar
takes a change within a second, the widgets gliding to their new places
and a hidden one fading out; what plays always gets the room the others
leave.

The tiles glow in the accent colour as they turn on. Do Not Disturb keeps
the bubbles away (critical ones still come); night light is
`night-light` in `compositor.conf`; dark mode is the look of the whole
desktop (see Light and dark); the screenshot waits for the popup to go,
saves the screen with `mlx-capture` into `~/Bilder` (`~/Pictures` on a
system that is not German) and says so in a notification with the
picture as its icon. A dismissed notification's neighbours glide up into
its place before the popup shrinks; cleared ones fade out. The popups
change their size in place (`xdg_popup.reposition`), not by opening
anew.

### Notifications

`beacon` ([`projects/desktop/notifications`](../notifications/main.mlx))
is the desktop's notification server (`org.freedesktop.Notifications`,
the Desktop Notifications Specification 1.2, on MLXIPC; its service file
starts it on the first notification). Notifications show as bubbles at
the top right under the bar: the app's icon (`app_icon` as a name or a
path, the `image-data` hint, else its desktop entry's), its name, the
summary and up to three lines of the body, the actions as buttons. A
bubble slides in from the right while the others glide down; it goes
after its timeout (five seconds; never for critical ones or a timeout of
0; not while the pointer is on it), on its close button or on a click
(the `default` action). `mlx-notify` sends one from the shell, as
`notify-send` does (`-a APP`, `-i ICON`, `-u low|normal|critical`,
`-t MS`, `-A KEY=LABEL`, `-r ID`, `-p` prints the id, `-w` waits and
prints the action chosen).

The session's bus (synapse, which mlx-session starts before the
compositor) starts `beacon`, the portal and the permission agent
with its own environment. Once the compositor listens it tells the bus
its `WAYLAND_DISPLAY` (and `DISPLAY`) for them
(`UpdateActivationEnvironment`, as sway's
`dbus-update-activation-environment` does): freestanding always, nested
with `--session` (mlx-session inside cage or weston), never otherwise,
so a compositor nested in another desktop leaves that desktop's
services alone. Without it a service started on demand found no
compositor and no bubble showed.

What came is kept in `beacon` for the control centre, which asks
for it on MLXIPC as well: `org.mlx.Notifications` on the same object has
`List()` (Do Not Disturb, how many are unread, the notifications newest
first) and says `Changed()` whenever that changes; the bar calls
`SetDoNotDisturb(b)`, `Dismiss(u)`, `ClearHistory()` and `MarkRead()`
(the list was looked at).

### Light and dark

The desktop is dark or light as one, every app of it: the top bar, its
popups and the notification bubbles, the dock, the launcher and their
menus take their colours from
[`desktop-shared/palette.mlx`](../shared/palette.mlx); control,
polaris, vector, MLX Observatory (its map stays dark space), the
permission dialog and the screen-sharing picker from `std.ui.theme.at`.
All of them glide from one look to the other in 300 ms when it is
switched (std.ui.appearance follows `appearance.conf` through inotify in
every window and panel of std.ui.wayland.panel; `std.ui.host.lightness`
gives an app how light to draw). The look is `color-scheme` of
`org.freedesktop.appearance`, kept by the portal (`mlx-capture --portal`,
[`appearance.mlx`](../capture/appearance.mlx)) on MLXIPC as
`org.freedesktop.portal.Settings` (version 2: `ReadAll`, `ReadOne`,
`Read`, `SettingChanged`), which GTK (libadwaita), Qt and Firefox follow
as on any desktop. The control centre's tile changes it with
`org.mlx.Appearance.SetColorScheme(u)` (0 no preference, 1 dark, 2
light) on the same object; the portal keeps it in
`~/.config/mlx/appearance.conf` (`color-scheme = dark`, `light` or
`default`; dark without it) and tells everyone with `SettingChanged`.
control' Appearance page switches it too (Dark, Light). Without the
portal the page writes the file itself; `MLX_COLOR_SCHEME=light` (or
`dark`) in an app's environment fixes its look.

The bar finds these on the session bus (`DBUS_SESSION_BUS_ADDRESS`, as
MLXIPC gives the session) without waiting on it: it is the
`org.kde.StatusNotifierWatcher` the apps register their items with, or a
host of another program's watcher; the players, MLX Audio
(`org.mlx.Audio`) and the items come and go with `NameOwnerChanged`, and
their properties with `PropertiesChanged` and the items' `New*` signals.
With no bus it tries again every ten seconds. MLXIPC lets sandboxed apps
own a player's and a tray item's name and talk to the watcher by
default.

The file manager, [`projects/desktop/files`](../files/main.mlx) (Files in
the launcher, pinned in the dock by default), is laid out like the Finder:
a translucent sidebar with the home folder, the user's folders
(`~/.config/user-dirs.dirs`: Dokumente, Bilder on a German system), the
computer and the trash; a toolbar with back and forward, the folder's
name, icons or list and a search field; the files as icons (pictures from the
thumbnail cache, as in the dock's stacks) or as a list with the date modified, the size and the kind (a
click on a column sorts by it); and a status bar with the path to click
on and how many items there are. Folders come first and names sort as
people count ("Project 2" before "Project 10"). A click selects (Ctrl
adds, Shift a range, a rectangle dragged over empty space selects what it
touches), a double click or Enter opens (a file with `xdg-open`). F2
renames (the name before its extension selected), Ctrl+Shift+N makes a
folder, Delete moves to the trash (its own, in the freedesktop layout), Ctrl+C, Ctrl+X and
Ctrl+V copy, cut and paste within it, Ctrl+F searches, Ctrl+H shows hidden
files, Backspace or Alt+Left goes back, Alt+Up to the parent; typing jumps
to a name. The right-click menu offers these, "Add to Dock" for a folder,
"Open in Terminal", and in the trash "Put Back" and "Delete Immediately".
Files dragged out go as `text/uri-list` (onto the dock's trash, into
another folder); files dropped in are copied, its own moved: onto a
folder, a place in the sidebar or a part of the path in the status bar
they go into it (outlined while the drag is over it), onto the sidebar's
Trash into the trash. A folder is never copied into itself or a folder
inside it (that copy would never end; the status bar says so). It reads a
folder again within a second when it changes, and its labels and dates
follow the locale. `polaris PATH`, `file://` URIs and `trash:///` open
it where asked; the dock opens its folders and the trash in it when it is
installed.

MLX Observatory, [`projects/observatory`](../../observatory/README.md), flies
through the code of this repository in 3D, laid out like the file manager.
Folders are groups, with their files and those files' declarations around
them. Lines show what is in what and what imports what; a selection shows
what it calls, uses and imports, and what calls, uses and imports it, with
its signature and doc comment. It draws with a compute shader under the
canvas (the panel's `scene` hook), or on the CPU.

control lists the hotkeys: a click on one records the next key
combination (Escape keeps the old one, Backspace unbinds it, a right click
restores the default). Meanwhile the compositor passes every key to it,
Super and its own hotkeys too (keyboard-shortcuts-inhibit-unstable-v1,
which any client may use while it has the keyboard); Alt+Shift+Q and the
VT switch stay the compositor's. `~/.config/mlx/dock` lists the pinned apps, one
desktop entry id per line (`org.gnome.Nautilus`, `firefox`), `terminal` for
the Mlx terminal; without it the dock pins the terminal and the first file
manager (polaris first), browser and editor it finds. Icons are PNGs (the hicolor theme or
`/usr/share/pixmaps`); an app with only an SVG icon gets a tile with its
initial.

The compositor passes `MLX_TERMINAL` (its `--terminal`) and `MLX_LAUNCHER`
(its `--launcher`) to its clients. The session starts the dock
(`MLX_SESSION_DOCK=no` does not). `tools/check_desktop_clients.sh`
checks both clients with scripted input on the CPU and the Vulkan
renderer: where their surfaces are, Super, typing, starting apps from both,
switching windows from the dock's previews, the blur, and that both
renderers draw the same pixels; and the file manager making, renaming,
moving and trashing files.

## Freestanding (DRM/KMS)

![The freestanding compositor's frame on an emulated 1000x700 monitor (tools/check_compositor_drm.sh)](screenshots/freestanding.png)

Without a Wayland session around it (or with `--backend drm`) the
compositor is the display server itself:

- **Session**: it becomes the controller of its systemd-logind session
  (`TakeControl`), over a small D-Bus client of its own
  ([`dbus.mlx`](dbus.mlx), [`logind.mlx`](logind.mlx)). logind puts the VT
  into graphics mode and hands out the DRM card and the input devices
  (`TakeDevice`), so no root is needed. Without logind (no system bus) the
  devices are opened directly, which needs the rights to them, and there is
  no VT switching.
- **Monitor** ([`kms.mlx`](kms.mlx)): one card (`/dev/dri/cardN`) with a
  connected connector, at the monitor's native resolution (that of its
  preferred mode) with the highest refresh rate it offers there (monitors
  mark a 60 Hz mode preferred even when they do 144 Hz;
  `MLX_DRM_REFRESH=HZ` sets an upper limit), or at the settings'
  `display-mode` when the monitor offers it (see [Display and night
  light](#display-and-night-light)), on a CRTC one of the
  connector's encoders can drive. With several cards each is looked
  at and logged (`drm: /dev/dri/card1: VGA-1 1024x768 at 60 Hz (the boot
  card)`, `drm: /dev/dri/card2: DP-1 3840x1080 at 60 Hz`), and the one
  with the largest monitor is driven (a server's BMC graphics, ASPEED for
  one, reports a small VGA "monitor" and is often the boot card), then the
  boot card, then the first; `MLX_DRM_CARD=/dev/dri/cardN` (or just `N`)
  in the environment picks another. Only that card's monitor is driven;
  the others stay dark. Two XRGB8888 dumb buffers are drawn into
  in turn and shown with page flips; the flip-complete events pace the
  frame callbacks, so clients draw at the monitor's refresh rate. On exit
  the CRTC gets back what it showed before, its gamma table too.
- **Input** ([`evdev.mlx`](evdev.mlx)): every keyboard, mouse and touchpad
  under `/dev/input`, and those plugged in later (inotify). Mice move with
  a little acceleration and scroll 15 pixels a notch; touchpads move the
  pointer about 4 pixels per millimetre, scroll with two fingers up and
  down and sideways (the content follows the fingers; lifting them ends
  the scroll, as `wl_pointer.axis_stop` tells clients), swipe with three
  (the compositor's own: strips and workspaces), click (two fingers: right
  click) and tap to click.
- **Keyboard** ([`xkb.mlx`](xkb.mlx)): `std.xkb` compiles the keymap from
  the XKB data (`/usr/share/X11/xkb`) for `XKB_DEFAULT_LAYOUT` (and
  `_VARIANT`, `_MODEL`, `_OPTIONS`; the session launcher sets them from the
  system settings) as libxkbcommon would, without it, and follows the
  modifiers through every key's action. A keymap file can be given instead
  with `MLX_XKB_KEYMAP`.
- **VT switching**: Ctrl+Alt+F1..F12 asks logind to switch; while another
  VT is in front logind pauses the card and the input devices (keys and
  buttons still held are released), and coming back sets the CRTC up
  again. The pause itself never stops the compositor from drawing: it
  keeps presenting, and the kernel refuses the frames while the card is
  not ours (`drm: page flip failed (errno 13; the card is paused); trying
  again`, once), so a pause whose resume never arrives, as seen during
  SDDM's hand-over from its greeter, cannot leave the screen black. The
  log names each pause's kind and the VT in front (`session: the card is
  paused (asked, tty2 in front, ours is tty1)`).

Frames are composed by the GPU straight into the dumb buffer when a Vulkan
driver works (the default, `--renderer auto`): each dumb buffer is exported
as a dma-buf (`DRM_IOCTL_PRIME_HANDLE_TO_FD`) and imported into Vulkan,
and the blit shader writes rows the buffer's pitch apart (see
[Vulkan](#vulkan)). Otherwise, or with `--renderer cpu`, they are composed
on the CPU into memory of the compositor's own and copied into the dumb
buffer row by row (the buffer's pitch may be wider than a row). At a
monitor's resolution the GPU is what keeps the compositor responsive: CPU
composition of a 1920x1080 frame takes a good part of a 60 Hz frame time,
the GPU a fraction of it.

The screen never stays black for the renderer's sake: after the first
frame rendered into a dumb buffer the compositor looks at the buffer
through its own mapping, and when the GPU's pixels are not there (a driver
that imports the buffer but writes where the monitor does not scan out)
it renders into a buffer of its own and copies frames in from then on
(`renderer: the GPU's frame did not reach the dumb buffer; copying each
frame instead` in the log); a frame Vulkan cannot compose at all hands the
output to the CPU renderer for good.

`tools/check_compositor_drm.sh` runs all of this without hardware:
[`tools/fake_drm_session.py`](../../../tools/fake_drm_session.py) plays the
kernel and logind at the lowest level the compositor uses (real device
nodes; a private dbus-daemon with an emulated logind; device descriptors
that are sockets speaking [`device.mlx`](device.mlx)'s frame protocol, so
every ioctl arrives with its number and argument bytes, is checked against
the kernel's structure layouts, and has the pointers inside it followed in
the compositor's memory; dumb buffers that are memfds, read back as frames).
Real clients connect: typing reaches the Mlx terminal and, through the
compositor's keymap, weston-terminal; the mouse, the touchpad and a mouse
plugged in later move the cursor; Ctrl+Alt+F2 pauses and resumes
everything; Alt+Shift+Q restores the console's CRTC and gives every
device back. The settings file asks for the monitor's size at 50 Hz
instead of its preferred 60 and for night light: the CRTC must be set to
that mode, `wayland-drm.display` must list the connector's modes, and
the gamma table must be warmed from the console's (3000 K, then 2000 K
when the file changes), set again after the VT switch (the other session
put its own) and put back at the end. `tools/check_compositor_drm.sh vulkan` runs the same with the
Vulkan renderer on lavapipe, which must export both dumb buffers as
dma-bufs and render into them (the harness answers PRIME with the buffer's
memfd), once more copying each frame in, as on drivers that cannot import
them, and once more with the first frame made to look missing from the
buffer, after which the renderer must copy.

Every device descriptor is made nonblocking when the compositor takes it
([`device.mlx`](device.mlx)), whoever opened it: the event loop reads the
card and the input devices until EAGAIN, systemd-logind hands them over
nonblocking, and a session manager that does not would leave the
compositor waiting in read(2) for a page flip after its first frame,
deaf to clients and keys. `tools/check_compositor_device.sh` checks it
with a blocking pipe in place of the card.

### brixOS

Built for brixOS (`--target=x86_64-brixos`, mlx-out/bin/brix/kepler,
in the boot image as its screen service; projects/brix/README.md, "The
desktop") the compositor is the same program on the system's own
interface, with [`drm.brixos.mlx`](drm.brixos.mlx) as its backend in
place of DRM/KMS: the framebuffer (/devices/framebuffer, mapped) is the
one output, composed on the CPU (`--renderer cpu`, `--backend drm` are
the defaults there) and copied in with the damage (a machine's further
displays, /devices/framebuffer1 and on, show the same picture fitted to
their size: each frame's damage is named to std.displays, which brings
it for 2 ms of a frame's time at most and the rest while the desktop is
at rest; tools/check_brix_displays.sh); the keyboard
(/devices/keyboard) gives the scancodes of every keyboard, PS/2 and USB,
as one, mapped to evdev codes by [`scancodes.mlx`](scancodes.mlx) (Pause
as KEY_PAUSE), the modifiers followed from the keys (no keymap is sent
to clients: they type by their own US fallback); the mouse
(/devices/mouse) gives the kernel's records of every pointing device,
PS/2 and USB, as one stream (std.os.brix's `PointerRecord`: the buttons
held, the movement, the wheel and the wheel sideways in 120ths of a
notch), all that wait read in a turn of the loop, those from before the
compositor opened it (a click during the boot) dropped, raised through the entries the Linux backend's evdev events
take: the five buttons as BTN_LEFT, BTN_RIGHT, BTN_MIDDLE, BTN_SIDE
(back) and BTN_EXTRA (forward), the movement as relative motion, the
wheel as `wl_pointer.axis` of a wheel to the window under the pointer
(as one sees it: a window that opened under a pointer that rests gets
the enter then, before the wheel or the press),
15 pixels a notch as a mouse's wheel has on Linux (`--verbose` says each:
`axis: wheel -3840 to Mlx Terminal`, a notch away from the hand in the
axis's 256ths of a pixel; `axis: wheel sideways ...` for the other
axis). Clients connect over std.wayland's
brixOS transport (a listener node, /temporary/wayland-mlx, and channels;
docs/reference/wayland.md); the keymap comes from
/system/settings/keyboard/LAYOUT.xkb (compiled on the host by
brix-keymap into the boot image). Programs and the helpers start with
process_spawn ([`children.brixos.mlx`](children.brixos.mlx), the
helper's channel end as its own role; [`children.mlx`](children.mlx) is
the Linux side of the same interface, fork, execve and socket pairs).
Its first frames fade in from the picture the program before left on the
screen (the splash, the greeter's compositor, a session's). That picture
is never read back from the framebuffer (video memory, mapped
write-combining: fast to write, seconds to read): the program that
leaves the screen hands its last frame on in a file,
/temporary/screen/picture ([`../splash/picture.mlx`](../splash/picture.mlx):
the width, the height and the pixels' order, then the pixels; in memory
when the system runs from its boot archive, on the disk's /temporary when
it runs from a disk), which the next one reads and removes; without one, or with one of another size,
the first frame is simply drawn. The compositor leaves its own when it
ends, also when it is told to (the terminate event, which sentinel sends
the greeter's before the session starts and the init a service it
stops); one that is killed or crashes leaves none, and the next starts
without a fade.
Every pixel there is made on the CPU (a large part of a frame on all the
processors, see [The frame's loops](#the-frames-loops)), so the frame's
way to the screen ([`framebuffer.mlx`](framebuffer.mlx)) is kept short:
the changed rows are copied whole (`state.copyPixels`; red and blue
swapped two pixels to a 64-bit word for a red-first framebuffer), and
nothing is read from the device. While the fade runs the frame is still
composed only in what changed, and the whole of it is blended over the
previous picture on its way out, four channels to a word (the same
pixels as a blend a pixel at a time:
`tests/446_compositor_framebuffer_runtime.mlx` compares them over every
value); the fade's last frame is the whole screen at full weight.
There is no vertical blank to wait for, so the backend paces its frames
by a clock of its own: a frame, and with it the clients' frame
callbacks, goes out no sooner than a frame's time (16.7 ms at 60 a
second) after the one before was due, the loop sleeps until then, and
what is damaged meanwhile is composed as one frame. A client that draws as
fast as it is allowed thus gets 60 frames a second, not as many as the
processor can compose; on a desktop at rest nothing is held back, and a
pointer move is on the screen at once. On the machine the `perf:` lines
of `--verbose` tell where a frame's time goes: `composing` is our own
memory, `to the screen` the copy (or the fade's blend) into the
framebuffer.
No logind, VT, D-Bus, Vulkan or Xwayland there; the login is sentinel's,
with aurora as the greeter on a compositor of its own
(tools/check_brix_login.sh). tools/check_brix_desktop.sh runs the desktop
in QEMU.

## Desktop session (GDM, SDDM)

For the complete Linux suite, use [`./install_mlx`](../../../install_mlx)
at the repository root. It installs or updates the desktop applications and
tools, Voyager (including its incremental WebKit build), network, login and
splash components together. Aurora login (managed by sentinel) is activated by
default for the next boot; `--no-enable-login` keeps the existing display-manager selection.
Network and splash selections stay unchanged unless `--enable-network` or
`--enable-splash` is supplied.
`--without-voyager` leaves the browser unchanged. The separate scripts below
remain available for a desktop-only install and diagnostics.

`install_compositor.sh` at the repository root builds the compositor and
the terminal, installs them into `/usr/bin` as a session that GDM and SDDM
offer at login, and then checks the installation and the machine:

```sh
./install_compositor.sh                # build, install (asks for sudo), check
./install_compositor.sh --check        # check an installation and the machine
./install_compositor.sh --log          # the last session log
./install_compositor.sh --uninstall
```

The checks cover the three programs and the session entry (whose `Exec`
and `TryExec` must resolve, or the login screen hides the session), the
display manager, the system bus for logind, the DRM cards and their
connected connectors, the `video` and `input` groups (needed only without
logind), the Vulkan drivers, the XKB data, and the last session log,
whose `modeset failed`, `crashed:` or `killed by signal` lines it points
out. It wraps `tools/install_compositor_session.sh`, which does the
building and copying (`--prefix`, default `/usr` there too; `--destdir`
stages for packaging; `--build-only` builds into `mlx-out/session`). The
programs come from `./mlx build desktop client-libraries`
([`build.mlx`](../../../build.mlx)), which builds a program only when a
module it reads changed, the jobs side by side: a reinstall with nothing
changed builds nothing. It uses the canonical compiler,
`mlx-out/bin/compiler/mlx4`, made first from the bootstrap-built
`zig-out/bin/mlx1` when it is missing (`mlx1 -> mlx2 -> mlx3`, the
self-hosted compiler's fixed point): that compiler builds the same binary
from the same sources on every machine, so the checksum `--check` prints
matches a build elsewhere, and a crash address from one machine finds its
place in another's disassembly. `--compiler PATH` compiles everything with
another compiler instead.

It puts `kepler`, `vector`, `mlx-session` and the other
programs into `/usr/bin/mlx` (`PREFIX/bin/mlx`, `--prefix`, default
`/usr`), a directory of their own that the installation puts on PATH
after the system's directories wherever a PATH comes from: login shells,
the user session, the system services, sudo, su and the console login,
PAM sessions and fish (the files are listed in
[`tools/lib/mlx_layout.sh`](../../../tools/lib/mlx_layout.sh)), and
`kepler.desktop` into `/usr/share/wayland-sessions`
(`--sessions`), where both display managers look; programs from installs
before that layout (in `/usr/local/bin` or `/usr/bin`), and those under
their names from before the rename (`mlx-compositor`, `mlx-settings`,
their desktop and session entries beside `kepler.desktop` and
`control.desktop`), are listed by `tools/remove_old_mlx_layout.sh` and
removed with `--remove`, except what a unit, an impulse service, a
mkinitcpio hook or a boot entry still starts; `--destdir` stages everything for packaging, `--build-only` only
builds (into `mlx-out/session`). Then log out and pick "Mlx Compositor":
in GDM with the gear button once your user is chosen, in SDDM in the
session menu.

The session ([`session/mlx-session`](session/mlx-session)) runs the
compositor freestanding (above), at the monitor's preferred resolution,
with the system's keyboard layout (`localectl`, `/etc/default/keyboard` or
`/etc/vconsole.conf`; `XKB_DEFAULT_LAYOUT` wins), composed by the GPU when
a Vulkan driver works, else on the CPU (the log says which). Alt+Enter
opens a terminal, Ctrl+Alt+F1..F12 switch VTs, Alt+Shift+Q ends the
session. `MLX_SESSION_RENDERER` picks the renderer: `auto` (the default:
Vulkan when a driver works, else the CPU), `vulkan` (Vulkan or nothing)
or `cpu`; `MLX_COMPOSITOR_ARGS` adds other options. (`--backend drm` in
the log is the other, independent choice: the compositor drives the
monitor itself, which is what makes it a session of its own.)

The session log is `~/.config/mlx/compositor.log` (`MLX_SESSION_LOG`
names another file; the previous run's log is kept as
`compositor.log.old`). It is the place to look when the session does not
come up. It starts with the environment the display manager gave the
session (user, `XDG_SESSION_ID`, seat and VT, the logind session's type
and activity, the system bus, the DRM devices, the Vulkan drivers
installed, a checksum of the compositor binary), then holds everything
the compositor prints with `--verbose`: the card and mode it took
(`drm: /dev/dri/card1 3840x1080 at 60 Hz`), the renderer, `drm: first
frame on screen` once the monitor shows a frame, or `drm: modeset failed
(errno N); nothing shown yet, trying again` when the kernel refuses the
mode (13 is EACCES: the card is not ours, 22 EINVAL: the mode or buffer),
every window, and how it all ended (`kepler exited with status N`
or `was killed by signal N`, with the crash line below when there was
one). A compositor that crashes within its first 20 seconds, or gives up
that early while composing with Vulkan, is started once more with
`--renderer cpu`, so a Vulkan-only failure still leaves a working
session, and the log shows both attempts.

When even that log does not appear, `/tmp/mlx-session-UID.log` says
whether the launcher was started at all (its first line is written before
anything else), and `./install_compositor.sh --log` shows both files and
the display manager's journal lines about the session.

A compositor started by hand, `kepler --backend drm` from a text
console, writes the same log itself (the console it was started from is
the monitor it draws on): `MLX_COMPOSITOR_LOG` names the file, `-` keeps
stdout, the default is `~/.config/mlx/compositor.log`, and `--verbose` is
implied. Starting the session from a text console works too: log in on
one (Ctrl+Alt+F3) and run `mlx-session`.

`MLX_SESSION_HOST=cage` or `weston` in the session's environment runs the
compositor nested instead, fullscreen in a minimal host that drives the
monitor: [cage](https://github.com/cage-kiosk/cage), or weston's kiosk
shell (weston 10 or newer). With `--fullscreen` the compositor binds the
host's `wl_output`, asks for a fullscreen window and takes the size the
host configures (the monitor's resolution; the mode divided by the scale
when the host only has a mode) before making its buffers; the host's
keymap is handed on to the clients.

Other programs started from the session's terminal share the session's
D-Bus bus, so a single-instance application already running elsewhere for
your user (Nautilus in another session) still opens its window there;
`dbus-run-session` gives it a bus of its own, as above.

`tools/check_compositor_session.sh` stages an install and starts the
nested variants of the session as a display manager would, with cage and
with weston on their headless backends: the compositor must come up at the
host monitor's resolution with the session's keyboard layout.

## Settings

`~/.config/mlx/compositor.conf` (`$XDG_CONFIG_HOME/mlx/compositor.conf`)
changes the running compositor: it reads the file at start and again
within half a second whenever it changes ([`settings.mlx`](settings.mlx)).
One setting per line, lines starting with `#` are comments:

```
# The focused window's frame and title bar, and the other windows'.
border-color = #5aa0ff
inactive-border-color = #505060
# off: windows have only their frame.
title-bars = on
# Frames per second in the title bars.
fps-counter = on
# on: programs draw their own title bars and frames.
client-decorations = off
# Windows' rounded corners in pixels (0 to 20; 0: square).
corner-radius = 12
# Moved windows wobble (with the Vulkan renderer).
wobbly-windows = on
# Windows glide into place and grow open, workspaces slide (on, off, or
# slow: eight times slower, to watch).
animations = on
# on: workspaces start with their windows tiled (scrolling columns); the
# top bar and Super+T switch each workspace.
tiling = off
# The apps' language (de, en, or system: LC_ALL, LC_TIME, LANG); the
# compositor leaves it to them.
language = system
# The monitor's mode at the next start: WxH@HZ, WxH (the fastest of that
# size) or auto (the native one at its fastest rate).
display-mode = auto
# Night light: warmer colours, at once (Kelvin, 1000 to 6500).
night-light = off
night-light-temperature = 4000
# The screen locker the lock hotkey and the top bar's session menu run.
lock-command = umbra
```

[`projects/desktop/settings`](../settings/main.mlx) changes them, in a
window with a sidebar of categories (std.ui.host, drawn at the screen's
density): General (the dock hiding, the terminal's and the lock's
hotkeys, where the file is), Display (the monitor, its mode and night light; see below), Sound
(MLX Audio's outputs, inputs, volumes and apps, and which apps may use
the microphone; [`projects/desktop/audio`](../audio/README.md)), Apps
(every app that asked for a permission, with Allow, Ask, Deny or the
default for each; MLXIPC's ListPermissions and SetPermission,
[`projects/desktop/ipc`](../ipc/README.md)), Window
management (title bars, the counter, app decorations, wobbly windows, the
window hotkeys), Top bar (its items' order and which show; see the top
bar), Appearance (colours for the focused and the other
windows' borders, square, small, medium or large corners) and Language
(German, English or the system's; the settings app follows at once, the
other apps when they start). It writes the file whole and
renames it into place, so the compositor never reads half of it. The
launcher lists it as Settings.
Without title bars, windows move with Alt+drag.

### Display and night light

The compositor tells what it drives in
`$XDG_RUNTIME_DIR/<socket>.display` ([`display.mlx`](display.mlx);
removed when it ends), for control' Display page:

```
backend = drm
output = DP-2
mode = 2560x1440@144
millihertz = 143912
available = 2560x1440@144
available = 2560x1440@120
available = 1920x1080@60
gamma = 256
```

`available` lists the connector's progressive modes; `gamma` is the size
of the CRTC's gamma table (0: none). Nested, the backend is `nested` and
the mode the window's size at the host monitor's rate. wl_output tells
clients the same name and refresh rate.

`display-mode` is read when the compositor starts: it takes the mode of
that size (and rate) when the monitor has it, else its native one and
says so (`drm: the monitor has no such display-mode; its native one
instead`). The Display page lists the modes and writes the choice, which
applies at the next start.

On brixOS the mode changes at once instead, and the kernel keeps it
([`mode_change.mlx`](mode_change.mlx),
[`mode_question.mlx`](mode_question.mlx),
[`output_size.mlx`](output_size.mlx)). The file says more there: who
sets the display's modes, where to ask for one, and each mode the kernel
lists, with its rate in millihertz, whether it is the monitor's own, the
one that runs, the one the next boots set, or why it cannot be set:

```
driver = QEMU's adapter
ask = /temporary/wayland-mlx.modes
available = 1280x800@75 74993 own
available = 1024x768@60 60003 runs
unavailable = 3840x2160@60 60000: more than the adapter's memory holds
pending = 12
```

What you do and see:

1. Open Settings, Display. The page lists every mode the display can
   run, the largest first, the one that runs chosen and the monitor's
   own marked; under "Not available" the ones it cannot, each with the
   kernel's reason.
2. Click a mode. The page asks the compositor (`org.mlx.Display.Ask`,
   MLXIPC's native format on a channel of the listener at `ask`), the
   compositor asks the kernel (std.displaymodes), and the screen takes
   the new mode at once: the top bar and the dock are laid out for it,
   maximized and tiled windows take the new work area, fullscreen ones
   (the greeter's among them) and the lock the whole screen, every other
   window stays where it was in proportion to the screen and inside it,
   and every client is told the new size (wl_output, xdg_output, layer
   and toplevel configures).
3. In the middle of the new picture the compositor asks "Keep this
   display mode?" with the seconds left ("1920 × 1080 at 60 Hz. It goes
   back in 12 s."), the rest of the screen dimmed. Enter or Keep keeps
   it: the kernel remembers it and sets it at the next boots too. Escape
   or Go back brings the mode before back at once. While the question is
   up the keys and clicks go to it alone; a key or button already held
   when it came up is let go to whoever had it (a window being dragged
   is let go, a terminal stops repeating the key).
4. No answer, or a picture you cannot see: after fifteen seconds the
   kernel brings the mode before back by itself, and the desktop follows
   that like any change. The question is the compositor's own, drawn on
   the screen, so it needs no other program to be alive; the time is the
   kernel's, so it needs not even the compositor.

The compositor follows any change of the display, whoever made it (a
mode asked for by root's `display` tool, the kernel taking one back):
the display's node says it changed (its handle's CHANGED, looked at every
turn of the loop, which wakes at least once a second and five times a
second while a mode waits to be kept; a mode kept by another program
changes no picture, so while the question is up the kernel is asked
whether the mode still waits, and the question goes when it does not);
the picture is mapped anew, the
frame made for the new size, the further displays fitted anew, and
everything drawn. A frame where nothing about the display changes costs
what it did before: what is added is a test in the composing and, at
each turn of the loop, two calls of the kernel's (the display's handle
looked at, the listener asked for an asker). Measured on QEMU with its
clock counting instructions (so the host's load is not in it), the same
input before and after this was built: 48.4 and 49.6 ms a frame before,
50.0 and 49.1 ms after, within what the runs of either differ by.
`--verbose` says each step (`output: 1024x768 is 1920x1080 now`,
`layer: horizon configured 1920x30`, `output: Settings kept at ...`,
`display: asks whether to keep 1920x1080`, `display: kept`).
tests/491 holds the layout and the question on the host, tests/492 the
page and the wire; tools/check_brix_modes_desktop.sh runs all of it on
QEMU, with screenshots.

Night light warms the colours the monitor shows through the CRTC's gamma
table ([`kms.mlx`](kms.mlx), `setTemperature`): the table the CRTC had
(read once, `DRM_IOCTL_MODE_GETGAMMA`) with its green and blue scaled to
a black body's white at that temperature (Tanner Helland's fit, every
500 K, 6500 K being white). It applies as soon as the file changes, costs
nothing per frame and leaves frames and screenshots as composed; after a
VT switch it is set again, and on exit the old table goes back. Nested
there is no gamma table of the compositor's own, so night light is left
to the session around it.

### Rounded corners

Windows have rounded corners like GTK's: 12 pixels by default, the
radius of libadwaita's windows (GNOME's GTK 4 programs; plain GTK 4 and
GTK 3 round only their top corners, by 8). A window's content, its
subsurfaces included, is cut to its window rectangle with rounded
corners (under a title bar only the bottom ones); what a client draws
outside that rectangle, such as GTK's shadows, is left as it is. The
frame and the title bar around it follow with a radius 2 pixels larger,
so both curves share their centres. Coverage is sampled 4x4 per corner
pixel with integers only, as the desktop canvas does, so the CPU and the
Vulkan renderer (the blit shader's FLAG_CLIP_CORNERS and FLAG_RING masks)
give the same pixels; `tools/check_vulkan_wayland.sh` compares them.

### Decorations

Programs that speak xdg-decoration (`zxdg_decoration_manager_v1`: GLFW and
libdecor programs such as Minecraft, SDL, Qt, RetroArch, mpv) ask whether
they should draw their own title bar and frame. With
`client-decorations = off`, the default, the compositor answers that it
draws them, so these programs leave theirs out and only the compositor's
title bar shows. With `on` a program gets what it asks for (its own
decorations when it does not say). A change reaches open windows at once:
they are configured again with the new mode. Programs without
xdg-decoration always draw their own: GTK (client-side decorations by
design) and weston's demo clients such as weston-terminal.

GTK 3 (and with it Firefox, Zen and other GTK 3 programs) knows only
KDE's server decoration (`org_kde_kwin_server_decoration_manager`), not
xdg-decoration: its default mode is server side unless
`client-decorations = on`, so GTK 3 draws no title bar of its own, and
each surface's object reports the mode like xdg-decoration's.

While the compositor draws a window's title bar (its xdg-decoration mode
is server side, or, without xdg-decoration, `client-decorations = off`),
the window's configure also says it is tiled on every edge, as tiling
compositors such as niri do. Clients then leave out what only a floating
window of their own needs: GTK its shadows, rounded corners and resize
margins, Firefox and Zen (which always decorate themselves on Wayland)
the space of their own title bar. Moving and resizing stay the
compositor's (title bar, borders, Alt+drag).

## Drawing only what changed

Every change to the scene reports the area it covers (a window moved,
raised or redrawn, the focus, the cursor, a popup placed), and a frame
draws only that: the CPU renderer composes the changed rectangle, and each
of the two output buffers is brought up to date in what it lacks (the
buffer shown two frames ago lacks two frames' changes; freestanding, the
changed rows of the compositor's own frame are copied into the dumb
buffer). Moving the pointer thus redraws a few hundred pixels rather than
the screen, and the frame after a client's commit only that window. The
Vulkan renderer redraws everything, which costs the GPU little.
`tests/268_compositor_damage_runtime.mlx` checks the bookkeeping against
frames composed from scratch.

The blur behind a surface (the top bar, the dock, a sidebar) is kept from
frame to frame by the CPU renderer: the picture below the surface within
the blur's reach, and that picture blurred. A frame that draws the surface
compares what it drew below it with the kept picture and blurs again only
what lies within reach (18 pixels) of a difference; where nothing below
changed (the pointer moving over the bar, the bar's own commit, a window
under it committing what it showed there, the whole screen drawn again)
the kept blur is copied. So damage near a blurred surface takes in the
blurred pixels within reach of it rather than the whole blur, and the
pointer's takes in nothing. A surface that moved, was raised or is new is
blurred anew, all of it, out of the frame that draws it (`damageSurface`
says so; a commit's new content is reported with `damageContent`, which
leaves the blur as it is). The blur is made a tile at a time, a pixel's
four channels summed in one 64-bit word and divided with a multiplication:
the same pixels as the plain passes give (the test holds them against each
other), in about a sixth of the time. On a 3840x1080 output, composed on
one core of a 2.1 GHz Xeon: the pointer moving in the top bar 0.03 ms a
frame where it took 21, the top bar committing 1.3 ms where it took 22, a
maximized window committing 16 ms where it took 42, the whole screen 6 ms
where it took 32, the bar's blur made anew 4.4 ms where it took 21.

A kept blur reads what is drawn before its surface and nothing else, so
damage that is a surface's own pixels (a terminal's line) takes nothing
of that surface's blur, nor of the blur of a surface drawn before it, and
the part of one blur that is drawn again widens only the blurs drawn
after it. (Two blurred windows one over the other used to take a part
for each other's part, round after round, until the damage was all of
both: a character typed into a maximized terminal with another terminal
behind it composed the whole 1920 by 1080 output, 33 ms a frame and 508
ms of processor time a second in a nested session at 17 characters a
second on a busy machine. It now composes the line and the title bar's
strip above it, 1920 by 62, at 14 to 17 ms a frame and 122 ms a second.
`tests/268_compositor_damage_runtime.mlx` types into such a pair and
holds the damage to the line's surroundings and the frame to the one
composed from scratch.) What is left of that frame is the title bar: a
translucent bar's blur is not kept by the processor's renderer, so damage
within the blur's reach of a bar takes the whole bar and blurs it anew,
and a terminal's first lines are within that reach.

A client says what its commit changed (`wl_surface.damage`,
`damage_buffer`), and the CPU renderer takes it at its word when the
buffer is the size of the one before and no viewport scales it: only that
part of the buffer is copied into the surface's own pixels
(`buffers.mlx`, `takePixels`), and only that part of the scene is damaged,
where the surface is (`windows.mlx`, `applyCommit`; `scene.damagePart`),
not the window with its frame. A terminal that printed a line has that
line copied and composed: on a 3840x1080 screen a maximized window's
commit of one text line moves about 1 MiB (copied in, composed, copied
out) in under 0.2 ms where the whole window moved 68 MiB in 15 ms. The
rest of the copy stays as it is and the buffer is not read there, so a
client may name less than it drew but never less than it changed. A
whole buffer is copied two pixels to a 64-bit word, their alpha bytes
ANDed on the way (15 MiB in about 3 ms where a pixel at a time took 5.6).
Whether the surface is opaque (its rows are then copied, not blended) is
read from the copy: all of it on a whole commit, the part replaced on one
in part, and the rest only when the row known to be translucent was
replaced by opaque pixels. A commit that names no damage or all of the
buffer, a buffer of another size, a viewport, a client that set a buffer
scale or transform (neither is applied, so what it calls surface
coordinates are not buffer pixels): all of the buffer is copied and the
window damaged, as before. The window is damaged whole, though only the
part is copied, while it grows open or slides with its workspace (its
buffer is not drawn pixel for pixel in its place then), and when the
damage lies off the output, so that a frame comes and with it the
client's frame callback. The copy is kept rather than the client's buffer
shown in place, as the Vulkan renderer does it: the buffer is released
with the commit, so a std.ui client draws every frame into the same one,
which holds the frame before (what makes drawing and naming a part
possible), and what the compositor composes from is never memory a client
is writing. `tests/290_compositor_commit_damage_runtime.mlx` holds
commits in part against whole ones (pixels and opacity), and
`tools/check_compositor_commit.sh` the screen of the nested compositor
with a client that fills its buffer with other pixels around its damage.

The desktop's own clients name their parts (std.ui's panel,
`std/src/ui/wayland/panel_damage.mlx`): the terminal draws the cells
that changed and names their rectangle; the top bar and the dock draw
whole, and the panel names the rectangle in which the frame differs from
the one before. With `MLX_FRAMES_SAY=1` in the environment each client
says its frames on its errors and the compositor, for every frame it
composes on the CPU, the part of the output it composed:

```
frame: org.mlx.terminal 652x396 drawn in 153 us, changed 16x16 at 110,6
composed 16x16 at 142,58 of 1280x960
frame: horizon 1280x30 drawn in 310 us, changed 114x19 at 1149,0
composed 149x30 at 1131,0 of 1280x960
```

(A character typed is its cell and the cursor's; a minute's turn is the
clock's digits and what blurs behind them.) `tools/check_brix_draw.sh`
reads these lines on brixOS and compares the screen frames of parts left
with the screen drawn whole; before that it plays the panel's part on the
host against a model of a compositor that takes only the damage
(`tests/support/panel_damage_model.mlx`: a rectangle a pixel short would
leave old pixels in the model's copy).

Composition itself works on whole pixels
and 64-bit words (`state.copyPixels`, `fillPixels`), copies opaque
windows' rows outright and blends the three channels of a translucent
pixel at once; a full 1920x1080 frame with an opaque window takes about 6
ms on the CPU where it took 88.

### The frame's loops

The processor's renderer makes a frame out of loops over rows and tiles:
the background's rows, a surface's rows, the ring of a window's frame,
the copy under a blurred title bar, a blur's tiles (512 by 128 pixels
each) and, on brixOS, the rows on their way into the framebuffer. Where a
frame has enough to do these run as parallel loops of `std.task`
([`scene.mlx`](scene.mlx), "The frame's loops"): bands of 16 rows or
single tiles, the frame's own thread working in every loop, each loop
joined before the next thing is drawn. The frame is made in the order it
always was and every pixel by the same steps, so it is the same bytes:
`tests/1020_compositor_frame_tasks_runtime.mlx` holds every frame of a
desktop composed in tasks against the same desktop composed on one
thread, with plain windows and with a session's decorations.

- A loop below its size (32768 pixels that are worked on, 262144 that are
  only copied) stays on the frame's thread, and a frame below the
  smaller has no loop in tasks at all: a terminal's cell and the pointer
  cost what they did.
- The pool carries the frame's loops and nothing else, and its threads
  stay parked between frames (`task.configure`'s `retireMs`): a frame
  after a rest wakes them rather than starting them, and a desktop at
  rest, which composes nothing, pays nothing for them (the `perf:` line's
  `processor` over a minute of rest was 22 ms before and 24 ms with the
  parked threads, in sessions that showed 17 and 10 small frames).
- Whether tasks are the faster way is measured while it runs. A thread
  the system takes off its processor in the middle of a band holds the
  frame until it runs again, which on a machine whose processors are all
  busy with other programs makes a frame in tasks the slower one. So
  each frame that could use tasks is timed by its way, the faster way is
  the next frame's, and every sixteenth such frame goes the other way to
  keep both figures true.
- With the card's renderer, and with a render module loaded (which has
  its own copy of the pool), every frame stays on one thread.

On four processors that ten other programs kept busy (load 5.4), a
benchmark of the scene of a session (two translucent terminals with
blurred title bars, the bar and the dock, 1920 by 1080; three rounds,
the least of 30 frames each) composed a whole frame with one terminal
maximized in 25.1 to 25.9 ms before and in 16.9 to 25.6 ms in tasks, and
the frame of two windows in 9.6 to 10.4 ms before and 7.9 to 10.3 ms in
tasks; on one thread the new code took what the old did. The gain is
what the other programs left of the processors; on an idle machine it
has yet to be measured.

## Title bars

Every window gets a title bar above its frame (the focus color when it has
the keyboard) showing its `xdg_toplevel` title, drawn with
[`std.truetype`](../../../docs/reference/truetype.md) from `--font` (default:
DejaVu Sans or Liberation Sans wherever the distribution keeps them,
`/usr/share/fonts/truetype/dejavu`, `/usr/share/fonts/TTF`, ...; titles
are left out when none reads). Dragging a title
bar moves the window. Both renderers draw titles identically: the CPU with
`std.truetype.drawRun`, Vulkan with the `text` compute shader.

## Resizing

During a resize the window gets its new size in `xdg_toplevel.configure`
with the `resizing` state, one size at a time: the next goes out once the
client has acknowledged the last one and committed a buffer for it, so a
slow client is never flooded. Clients may snap to their own steps (the
terminals to whole cells); when a window grows from its left or top edge,
it is moved as its size arrives so that its right and bottom edges stay
put. Releasing the button sends the final size without `resizing`. Sizes
stay within the client's `set_min_size`/`set_max_size` and never go below
64 x 32. With `--verbose` the log shows each new window size.

![gtk4-demo shrunk by its border, then with Alt+right-drag](screenshots/gtk4-resized.png)

## Vulkan

By default (`--renderer auto`, or `vulkan` to insist) the output is
composed on the GPU by the blit compute shader of `std.gpu`,
through `std.vulkan` (no C loader; `VK_DRIVER_FILES` picks a driver),
nested and freestanding alike.
Client buffers are read where they are: `wl_shm` pools are imported as
host memory (`VK_EXT_external_memory_host`), linux-dmabuf buffers as
dma-bufs. The frame is written straight into the output: nested, the
buffer shown in the host window (its `wl_shm` pool imported as host
memory); freestanding, the DRM dumb buffer the monitor scans out (exported
as a dma-buf and imported with `VK_EXT_external_memory_dma_buf`, the
shader stepping rows by the buffer's pitch). A client buffer is therefore
kept until the client commits the next one, then released. The result is
pixel-identical to the CPU renderer.

A frame is composed in the part of the output that changed (the scene's
damage for the frame's buffer, see "Drawing only what changed") and
nowhere else: the buffer keeps the frame before, every dispatch is cut to
that part before it is recorded, and one with nothing in it is not
recorded at all. A blur made out of the frame has all it reads in that
part (the damage takes a touched blur in whole while this renderer
composes, which keeps none). Where an XRGB surface covers the part,
nothing under it is drawn. What changed is a short list of rectangles that
do not touch (`scene.mlx`, "Damage as a list, for the card's renderer"):
each is composed as a frame of its own, one after the other in the one
command buffer, and written into the display's picture for itself, so two
windows that draw at the two ends of a wide output do not have the card
draw what lies between them. What is copied out of the card's memory, a
capture, the further displays and the CPU renderer take the one rectangle
around them. A frame with nothing to compose, write or copy
out asks the card nothing. Frames that draw a window scaled (growing open,
the previews) and the first frame into a buffer are composed whole.

Drivers that cannot import the output or that shared memory (RADV and the
other amdgpu drivers import only anonymous host memory, not the memfd
behind a `wl_shm` pool) use copies instead. Freestanding, the renderer
first tries zero copy: it renders into two buffers of the GPU's own memory,
exported as dma-bufs and made the monitor's framebuffers
(`PRIME_FD_TO_HANDLE`, then a framebuffer on the handle), so the monitor
scans out what the GPU drew and nothing is copied (`renderer: zero copy`
in the log; `MLX_VULKAN_NO_SCANOUT=1` turns it off). Otherwise the frame is
rendered into the dumb buffers when the driver can import them, or else in
device memory, the part the output buffer lacks is copied by the GPU into
host-cached memory and from there into the output, and a `wl_shm` client
buffer is uploaded into a per-window buffer (device memory the CPU can
write, where there is room) when the client commits new content: only
what its damage says changed. On discrete GPUs this keeps the GPU's
reads and writes in its own memory instead of across PCIe. dma-bufs, the dumb buffers included,
are still imported where the driver can. `--verbose` says when this
happens (`renderer: ... copying each frame`); `MLX_VULKAN_NO_HOST_IMPORT=1`
takes this path on any driver.

`--renderer auto` (the default) falls back to the CPU renderer when no
driver works (`kepler: no usable Vulkan driver; composing on the
CPU`). With several drivers installed it takes the first whose device is
a GPU, and a CPU device (lavapipe, whose manifest sorts before RADV's)
only when no GPU works; `--verbose` notes the ones passed over. So does a
running compositor whose driver fails to compose a frame (`Vulkan could not compose a frame; composing on the CPU from now
on`): the buffers its windows show are copied and the CPU carries on.
`--renderer cpu` never opens a driver.

## Changing it while it runs

The shell (the Wayland protocol and window management: `shell.mlx` with
its parts `protocols.mlx`, `windows.mlx` and `launching.mlx`, `data.mlx`,
`dmabuf.mlx`, `pointer.mlx`, `capture.mlx`, `xwayland.mlx` and `xwm.mlx`,
with `scene.mlx`'s bookkeeping) and the renderer
(`scene.mlx`'s drawing and `vulkan.mlx`) can be built as shared objects,
`libmlx-shell.so` and `libmlx-render.so`, which the compositor loads at
start-up and loads again whenever they change, without a restart:

```sh
tools/build_compositor_modules.sh          # both, into ~/.local/lib/kepler
tools/build_compositor_modules.sh shell    # one
tools/build_compositor_modules.sh --watch  # again on every saved change
```

The desktop session watches `~/.local/lib/kepler`
(`MLX_COMPOSITOR_MODULES` names another directory; `install_compositor.sh`
builds both there); a compositor started by hand takes `--modules DIR`.
Without the files it runs its built-in copies. The log says what happened:

```
modules: loaded /home/you/.local/lib/kepler/libmlx-shell.so (version 2, 214 handler uses moved over)
```

What lives across a reload stays: clients, windows, surfaces, buffers, the
GPU state. The program keeps the event loop, the monitor, the input
devices and the session, and calls the shell and the renderer through a
table (`entries.mlx`) that a load replaces. Every handler the shell
registered with the Wayland server is replaced by the new build's function
of the same name (each of `shell.mlx`, `protocols.mlx`, `data.mlx`,
`dmabuf.mlx`, `pointer.mlx`, `capture.mlx` and `xwayland.mlx` lists its handlers at its end, and
`shell_table.mlx` joins the lists; `tools/check_compositor_modules.py` checks the
lists are complete), and a new renderer fills its fixed pixels (background,
frame colours, cursors) again. A build whose shared records differ (a field
added to `state.mlx`, or to a record the renderer keeps) is refused, since
the running data has the old layout: that needs a restart (`LAYOUT_VERSION`
in `state.mlx` marks changes sizes do not show). A build that does not
compile leaves the running version alone. Old versions stay loaded, so
nothing that still points into one breaks.

The shared objects come from `mlx4 --shared --no-libc` (see
[Formats](../../../docs/reference/formats.md#shared-objects)) and are
loaded by the compositor itself with `std.library`, not by the system's
dynamic linker: every version is a copy of its own, and a module that
needs the C library (or is anything else `mlx4 --shared` does not write)
is refused with the loader's reason (`modules: ...: the loader refused it
(needs the C library (DT_NEEDED libc.so.6)); what runs stays`). The
renderer opens its Vulkan driver and device through the program
(`compositor.openDevice`, `vulkan.openDevice`), so `libmlx-render.so`
holds no driver path and imports nothing; brixOS loads no shared object
into a program, and there the built-in shell and renderer run. The
modules run on the compositor's value arena, which is released every
turn of the event loop as before. `tools/check_compositor_modules.sh [compiler] [cpu|vulkan]` runs
the compositor with modules and, while a terminal is open, replaces both
with builds of changed sources (a red background, new window placement):
both must load, the terminal must keep taking keys, the changes must show,
and a shell built for a changed record must be refused.

## Memory

This compiler keeps every value that is not a field of something else
(locals, literals, values functions return) in one 1 GiB arena that is
only ever bumped: nothing in it is released when a function returns. A
program that runs for long allocates it up (a pointer motion costs a few
hundred bytes for its decoded event and some rectangles, so a mouse at
1000 Hz filled it within a minute or two) and dies with an illegal
instruction when it is full. Two things keep the compositor within it:

- `std.wayland` builds every message in storage that belongs to the
  connection and handles every request and event from a fixed slot, not
  from a message-sized local per message
  (`tests/269_wayland_message_storage_runtime.mlx`);
- the event loop is a fixed point (`arena.mlx`): everything that outlives a
  turn of the loop is memory from the allocator or was allocated before the
  loop started, so the loop notes the arena's fill before its first turn and
  restores it at the start of every turn. `--verbose` reports the fill
  kept at the start (`memory: 24 KiB of values kept; each turn of the loop
  releases its own`) and, at the end, the most a turn allocated.
  `MLX_ARENA_RELEASE=0` keeps the arena growing (as before), and
  `MLX_ARENA_POISON=1` overwrites the released bytes so that a value
  wrongly kept across turns is noticed rather than read back intact; the
  check scripts run the compositor that way.

## When it crashes

A failed runtime check (an index out of range, an unsigned subtraction
below zero, an overflow) is compiled to an illegal instruction. The
compositor catches that, and the other fatal signals, and says so before
it dies, with the function it stopped in and the functions that called
it:

```
kepler: crashed: illegal instruction (a failed runtime check: ...)
  at projects/desktop/compositor/shell.mlx:812:placeWindow+0x1a3 at projects/desktop/compositor/shell.mlx:830
  from projects/desktop/compositor/shell.mlx:640:mapWindow+0x88 at projects/desktop/compositor/shell.mlx:671
  from projects/desktop/compositor/main.mlx:902:run+0x2f1 at projects/desktop/compositor/main.mlx:988
```

The compiler writes a symbol table that names every function
`path:line:name` (where it is declared), and a line table: `at path:line`
is the line the address is on; the handler (`crash.mlx`) reads it from the file each
address is in (the compositor, one of its modules, a C library:
`/proc/self/maps` says which) and follows the frame pointers to the
callers. A recursion is said once (`(22 more times)`). An abort (a C
library giving up: an assertion in a driver, memory freed twice) and a
trap are reported the same way. The dock, the top bar, the launcher,
the settings, the file manager and the Observatory install the same
handler.

A desktop program whose connection fails is reported the same way, as
`NAME: failed: ...` with the functions it was in: when the compositor
ends it over a protocol error (`the compositor ended the connection:
protocol error 0 on wl_data_offer 45: ...`, for example a drop finished
without an action chosen, which GNOME and Weston refuse, and so does
this compositor), or when the program made a request on an object that
is gone. Before, its window just went away.

Each crash is also kept, as a line in `$XDG_STATE_HOME/mlx/crashes.log`
(`~/.local/state/mlx/crashes.log`). MLX Observatory
([`projects/observatory`](../../observatory/README.md)) reads it and puts a
red flag on the functions the crashes went through; `mlx-codemap crashes`
lists them. Please include the lines in a bug report, with the commit the
program was built from.

When the compositor stops on its own it says why: for example
`kepler: lost the session compositor: the server reported a
protocol error (object 12, code 3): ...`, or that the Wayland socket is
taken (`--socket NAME` picks another). When it disconnects a client, the
log (`--verbose`, and so the session's) says why: `client disconnected: it
broke the protocol, buffer does not fit the pool (error 1 on request 0 of
wl_shm_pool 7)`, `it stopped reading its events`, or `a file descriptor
for it could not be duplicated`; a client that left on its own gets a
plain `client disconnected`.

![The Vulkan client (examples/vulkan-wayland-client) in the Vulkan renderer](screenshots/vulkan-client.png)

```sh
mlx4 examples/vulkan-wayland-client/main.mlx -o vulkan-wayland-client
./kepler --renderer vulkan --run ./vulkan-wayland-client
```

## Supported protocol

`wl_compositor` (surfaces, and regions as input regions: a surface with
one takes the pointer only inside it), `wl_shm` (ARGB8888 and XRGB8888),
`zwp_linux_dmabuf_v1` version 4 (ARGB8888 and XRGB8888, one plane, linear
or in the driver's own layout; see GPU clients below),
`wl_output`, `wl_seat` with pointer and keyboard, `wl_data_device_manager`
version 3, `wl_subcompositor`, `xdg_wm_base` with toplevels (with
`configure_bounds`: the output's size), popups and positioners,
`zwlr_layer_shell_v1` version 5, `zwlr_foreign_toplevel_manager_v1`
version 3, `ext_background_effect_manager_v1` version 1 (see Dock and
launcher), `zxdg_decoration_manager_v1` version 2 (see Decorations),
`org_kde_kwin_server_decoration_manager` version 1 (KDE's, for GTK 3),
`zwp_relative_pointer_manager_v1` and `zwp_pointer_constraints_v1`
version 1 (see Pointer lock), `ext_foreign_toplevel_list_v1`,
`ext_output_image_capture_source_manager_v1`,
`ext_foreign_toplevel_image_capture_source_manager_v1` and
`ext_image_copy_capture_manager_v1` version 1 (see Screen capture),
`xwayland_shell_v1` version 1 (to Xwayland alone; see X programs),
`ext_session_lock_manager_v1` version 1 (see Locking and logging out),
`zwp_primary_selection_device_manager_v1` version 1 (see Copy and paste),
`zxdg_output_manager_v1` version 3 (the output's logical position, size
and name), `zwp_idle_inhibit_manager_v1` version 1 (a surface keeps the
screen on while it is mapped: `idle inhibit: on` and `off` in the log)
and `xdg_activation_v1` version 1 ([`extras.mlx`](extras.mlx)). An
activation token is good only when the program asking for it had the
keyboard (or is a part of the desktop in a layer: the dock, the
launcher), for ten seconds and once, so a program cannot take the focus
by itself; a window it names comes forward (to its workspace,
`activation: TITLE`), any other use is `activation: refused`.
`wp_viewporter`, `wp_fractional_scale_manager_v1` and
`wp_single_pixel_buffer_manager_v1` version 1
([`viewport.mlx`](viewport.mlx)) size surfaces apart from their buffers:
a viewport crops a surface's buffer (`viewport: crop WxH at X,Y`) and
scales it to a size (`viewport: size WxH`), applied with the next commit
([`buffers.mlx`](buffers.mlx)), also without a new buffer; the preferred
scale is always 120 (the output's scale is 1), so GTK 4, Qt and Firefox
draw at 1 and size their surfaces through a viewport; a one-pixel buffer
is an shm buffer in the compositor's own memory, for a viewport to
stretch. Both renderers scale alike, each pixel the mean of 4x4 samples
over the part of the crop it covers (on the CPU into the surface's
pixels when it commits, on the GPU by the shrink shader into a copy of
the surface's), so a scaled video or a game drawn at a lower resolution
looks the same on either. A crop reaching outside the buffer, one of a
fraction of a pixel without a size and a second viewport for a surface
end the client, as the protocol says. `wp_cursor_shape_manager_v1`
version 2 ([`pointer.mlx`](pointer.mlx)) lets a client name its cursor
instead of drawing one: while it has the pointer the compositor draws the
closest of its own ([`cursors.mlx`](cursors.mlx): the arrow, an I-beam,
a pointing hand, the resize and move arrows, a crosshair, a no-entry sign
and an hourglass, the same pixels on either renderer), for the latest
enter as with `wl_pointer.set_cursor` (`cursor shape: N`); a shape there
is not ends the client. `wp_presentation` version 1
([`presentation.mlx`](presentation.mlx)) tells a client when a commit's
content reached the screen: presented with the time on the monotonic
clock, the output's refresh period and the frame's number (vsync when
the frame came from a DRM page flip), or discarded when another commit
replaced it before a frame showed it or the surface showed nothing.

A window may belong to another (`xdg_toplevel.set_parent`,
[`dialogs.mlx`](dialogs.mlx)): such a dialog opens centred over its
parent, on the parent's workspace and outside the tiling, and comes up
with it whenever the parent is focused. `xdg_wm_dialog_v1` version 1
(xdg-dialog) makes one modal (`dialog: modal TITLE`): focusing the parent,
by a click, the dock or a hotkey, gives the keyboard to the dialog, as
GNOME does. A window cannot be its own parent or its dialog's
(`invalid_parent`); when a parent goes, its dialogs belong to its own
parent. `zxdg_exporter_v2` and `zxdg_importer_v2` version 1
([`foreign.mlx`](foreign.mlx), xdg-foreign) do the same across programs:
one exports its window and gets a handle (32 random hex digits), another
given it (a portal's file chooser, a sandboxed program's dialog) imports
it and makes a window of its own that window's dialog (`foreign: TITLE
over TITLE`); a handle there is not is destroyed at once, and when the
exported window goes, so do its imports.
`wp_tearing_control_manager_v1` and `wp_content_type_manager_v1`
version 1 ([`hints.mlx`](hints.mlx)) take what a client says of its
surface: that a game's frames may tear (`tearing: async TITLE`; frames
are still shown at the vertical blank, which the protocol allows) and
whether it shows a photo, a video or a game (`content: video TITLE`).
`ext_idle_notifier_v1` version 2 ([`idle.mlx`](idle.mlx), ext-idle-notify)
tells swayidle and screen lockers when the seat has had no input for the
time they asked (`idle: idled`) and when input comes again (`idle:
resumed`); a notification made with `get_idle_notification` waits while
a mapped surface inhibits idling, one made with
`get_input_idle_notification` looks at input alone. A greeter compositor
offers none of these.
Composition is done in software, or with Vulkan (`--renderer vulkan`).

### Rights

A program of the user's has its own windows, the clipboard while it has
the keyboard, and nothing of another program's. What goes beyond that
is a right (rights.mlx), had by the system's own programs alone and
decided once per connection from what the kernel says about its other
end, never from what the client says (a name, an app id, a layer
surface's namespace):

| right | what it gives | who has it |
|---|---|---|
| layers | a layer surface with the keyboard for itself, in the overlay layer, or covering the screen above the windows; focus handed on from a layer surface (xdg-activation); being the dock or the launcher | `orbit`, `horizon`, `launch`, `beacon` |
| windows | the other programs' windows: titles and app ids, activate, minimise, maximise, close | `orbit`, `horizon` |
| lock | locking the session | `umbra` |
| capture | the pixels of outputs and of other programs' windows | nobody by name (below) |
| clipboard | the clipboard and the primary selection without the keyboard | nobody |

**Who is a system program (brixOS, the native way).** The kernel says
it: `channel_peer_info` (call 111, spec/04-stdlib/os/brix.xml) gives,
for the other end of the Wayland connection, the process that opened
it, its user, its program's name and the mark `PEER_SYSTEM`. The mark
is on a process whose program is a file of user 0 in `/system/programs`
that nobody else may write, started from there, loaded by the kernel
itself (never through an interpreter). A client has the rights the
table gives its name when the mark is set. The compositor asks the same
of itself first: a compositor the kernel does not mark (one run from
somewhere else) cannot ask it of others, says so in its log and refuses
nothing. One fallback, said in the log when it is used: a client with a
helper's name that the kernel names so without the mark has the
helper's rights when the kernel's list of processes has it as the
compositor's own child of the compositor's user.

**Linux (the host build, the fallback).** Linux names no system
programs. A client has a helper's rights when the socket's credentials
(`SO_PEERCRED`) name the process the compositor started as its dock,
top bar, launcher or default locker (a process not yet reaped: its
number is not given out again), and the greeter has them on the private
connection the compositor made for it. Otherwise: the client is of the
compositor's user and the file its process runs (`/proc/PID/exe`) is
the table's program in the directory of the compositor's own file. This
is as strong as Linux lets it be and no more: a program of the same
user can connect, keep the connection in a branch of itself and then
become one of ours, and it can trace one of ours. It keeps honest
programs apart, not hostile ones of the same user.

**The ways round, and what was decided.**

- *A trusted program started by somebody else with their arguments (a
  confused deputy).* The rights of the table only put something on the
  screen (a dock, a bar, a launcher, a lock): whoever starts `orbit`
  gets a dock on the screen and nothing back, so these hold however the
  program was started (the session, the dock, a hotkey, again after a
  crash, a terminal). Capture is different: the picture goes to the
  file or the pipe the arguments name. So no program has capture by
  its name. `mlx-capture` from a terminal, the portal the session bus
  starts and OBS's plugin are refused (the globals are not there for
  them; `mlx-capture` says why, the log has "rights: mlx-capture ... gets
  no screen capture"). A question on the screen that the compositor
  itself draws and the user answers is the way to open it again; it is
  not built yet (mode_question.mlx is on brixOS's processor path only).
- *A connection handed to or taken from another process.* The kernel's
  record is of the process that opened the end; an end sent on in a
  message or inherited keeps it, but the mark is gone from an end the
  moment a program that is not the system's holds it too (started with
  it, kept through a branch and a replace, or sent it in a message). A
  thief's connection handed to a system program stays a thief's, and a
  system program's handed to a thief is no system program's any more.
- *A branch of a trusted process* runs the same program and has the
  same mark.
- *A program replaced on the disk or started from elsewhere.* The mark
  needs the file to be in `/system/programs`, of user 0 and not
  writable by others, looked at when the process starts: a copy in
  `/temporary` or a home is not marked. A process that replaces its
  program (process_replace, execve) is judged again, and the ends it
  already holds lose the mark when the new program has none.
- *A process number used again.* Nothing is kept by number across a
  process's end: the record is taken when the connection is made, and
  the Linux fallback compares only with children it has not reaped.
- *Events sent to a trusted process, or writing into it.* A process of
  the same user may be ended or stopped by another; its memory cannot
  be written and the kernel has no call to trace a process. A helper
  ended that way is started again by the compositor.
- *Environment variables and settings files a user's program may
  write.* None gives a right. `lock-command` in compositor.conf names a
  program that then has to have the lock right by itself; the rights
  switch and `--grant` are on the compositor's command line only (the
  session's service file, which is root's).
- *The layer surface's namespace.* The dock and the launcher used to be
  known by the names "orbit" and "launch" of their layer surfaces; a
  surface with that name of a program without the layers right is not
  taken for them.

**What a program without a right gets.** The globals of a right it has
not are not announced to it, and binding one by its number is the error
an unknown name gets. Layer surfaces stay (panels and notifications of
other desktops' programs work), restricted: the keyboard on a click
instead of for itself alone, the top layer instead of the overlay, and
below the windows when what the program shows above them (its layer
surfaces of the top layer together, with their subsurfaces and popups)
would cover more than half the screen. Each refusal is said once per program in the compositor's log
("rights: NAME (process N) ..."); `--verbose` says every client's
rights.

**Every global, and who may bind it.**

| global | who | why |
|---|---|---|
| `wl_compositor`, `wl_subcompositor`, `wl_shm`, `zwp_linux_dmabuf_v1`, `wl_output`, `zxdg_output_manager_v1`, `xdg_wm_base`, `xdg_wm_dialog_v1`, `wp_viewporter`, `wp_fractional_scale_manager_v1`, `wp_single_pixel_buffer_manager_v1`, `wp_presentation`, `wp_tearing_control_manager_v1`, `wp_content_type_manager_v1`, `zxdg_decoration_manager_v1`, `org_kde_kwin_server_decoration_manager`, `ext_background_effect_manager_v1`, `wp_cursor_shape_manager_v1` | everybody | a program's own surfaces and how they are shown |
| `wl_seat` | everybody | input goes to the surface that has the focus or the pointer |
| `wl_data_device_manager`, `zwp_primary_selection_device_manager_v1` | everybody | copy and paste: offers go to the client with the keyboard, and only it sets the selection (a program with the layers or the clipboard right sets the clipboard without the keyboard: a panel's button) |
| `zwp_relative_pointer_manager_v1`, `zwp_pointer_constraints_v1`, `zwp_keyboard_shortcuts_inhibit_manager_v1` | everybody | they act while the client's own surface has the focus |
| `zwp_idle_inhibit_manager_v1`, `ext_idle_notifier_v1` | everybody | a program may keep the screen on while it shows, and hear that the user is idle (no more than that) |
| `xdg_activation_v1` | everybody | a token is good only from the client with the keyboard, or from a layer surface of a program with the layers right |
| `zxdg_exporter_v2`, `zxdg_importer_v2` | everybody | a program's own window named to another by a handle it gives out itself |
| `zwlr_layer_shell_v1` | everybody, restricted without the layers right | above |
| `zwlr_foreign_toplevel_manager_v1` | windows | names and controls every program's windows |
| `ext_foreign_toplevel_list_v1` | windows or capture | names every program's windows |
| `ext_output_image_capture_source_manager_v1`, `ext_foreign_toplevel_image_capture_source_manager_v1`, `ext_image_copy_capture_manager_v1` | capture | the pixels of the screen and of other windows |
| `ext_session_lock_manager_v1` | lock | whoever locks has the screen and every key, the password among them |
| `ext_data_control_manager_v1`, `zwlr_data_control_manager_v1` | clipboard | reads and sets the clipboard without the user doing anything |
| `xwayland_shell_v1` | Xwayland's own connection | ties surfaces to X windows |

**Past Wayland.** The display's mode is asked for on a listener of the
compositor's own (brixOS: mode_change.mlx, `org.mlx.Display.Ask`). It
is the whole session's, so only the system's settings program
(`control`) is heard there, by the same question (the kernel's mark on
the channel's other end, the name with it); another program's channel
is closed and the log says "rights: a program that is not the system's
settings program (control) asked for another mode of the display". The
dock, the launcher and the top bar talk to the compositor on channels
it made for them itself (a pair each, handed over when it starts them):
locking, logging out, restarting and shutting down come from the top
bar's channel alone. What the desktop's services give on the bus is in
[`../ipc/README.md`](../ipc/README.md), "The system's own", with a
table of every service.

(X programs under Xwayland share one connection and X's own rules among
themselves: an X program can read another X program's window and the X
selections. That is Xwayland's, not gated here.)

**The way out.** `--rights off` on the compositor's command line turns
all of it off (the log says so): for a desktop whose top bar, dock,
launcher or locker is refused what it needs. Nothing a refused helper
does not do locks anybody out: Alt+Enter opens a terminal whatever the
rights are (the compositor starts it itself), and a locker that may not
lock leaves the session unlocked. On brixOS the command line is the
`Exec=` line of `/system/share/wayland-sessions/brix.desktop` (the
session the login starts; `Exec=/system/programs/kepler --rights off`)
or the `exec` line of `desktop.service`, changed with `priv` from that
terminal or from the serial shell, then log out and in. The log's
"rights:" lines say who was refused what and why. `--grant FILE` (Linux)
gives the program that runs FILE every right: the checks start their
own compositor with it for their stand-in locker and for `mlx-capture`.
tests/784_compositor_rights_runtime.mlx holds the rule and the gate,
tests/783_kernel_system_program_runtime.mlx the kernel's mark.

### Locking and logging out

The session lock is ext-session-lock-v1 ([`lock.mlx`](lock.mlx)), the
protocol swaylock and other screen lockers speak. Once a locker locks,
nothing but its lock surface (over the whole output) is drawn or gets
the pointer and the keyboard: windows, the dock, the top bar and the
launcher are hidden, the hotkeys, Super and the swipes rest (Ctrl+Alt+F<n>
still switches terminals when freestanding). The locker unlocks once its
user has authenticated; the compositor itself knows nothing of
passwords. A locker that goes without unlocking (it crashed, it was
killed) leaves the session locked and the screen blank until a new
locker locks and unlocks it: the lock hotkey, the one hotkey that works
then, starts `lock-command` again. A second locker while one lives is
refused (`finished`).

The lock hotkey is the compositor's alone: a window that took the
hotkeys (keyboard-shortcuts-inhibit: a remote desktop, a machine in a
window) gets Super and every other hotkey, not this one
(tests/786_compositor_lock_hotkey_runtime.mlx). Any program can show a
window over the whole screen that looks like the lock screen; none can
be the lock screen or keep the real one from coming. Whoever is not
sure what is asking for the password presses the lock hotkey: what is
on the screen then is the locker. (As far as the settings file goes:
which key locks and which program is started for it are read from
compositor.conf, the user's own file, which a program of the user's can
write. A changed `lock-command` cannot lock, only the system's locker
has that right, but it is what the hotkey then starts. Keeping these
two out of a file the user's programs can write is not done yet.)

The lock hotkey (`key-lock`, Super+L) and the top bar's session menu run
the program `lock-command` names in the settings file (`umbra` by
default; a name on `PATH` or a path). The session menu's Log Out asks the
compositor (on the bar's channel) to close every window; it ends once
they have, or after four seconds, and the session with it.
`std.ui.wayland.panel` has the client side (`openLock`, `unlock`) for a
locker written in Mlx; [`tools/session-lock-test`](../../../tools/session-lock-test/main.mlx)
is the stand-in the checks use (Enter unlocks: never one to use).

### GPU clients (OpenGL, Vulkan)

Mesa finds the GPU a Wayland client should render on in linux-dmabuf's
feedback (version 4, `main_device`); the old `wl_drm` is not offered.
The compositor names the card it drives, or nested the first render node
(`/dev/dri/renderD128` on), and logs it once with `--verbose`:

    dmabuf: clients are told to render on GPU 226:1 (linear, else its own layout)

The feedback has two tranches. The first offers LINEAR buffers, which
the Vulkan renderer reads where they are. The second offers the implicit
modifier (the layout the client's driver picks, usually tiled) for
scanout: radeonsi before GFX9 (Polaris such as the RX 580, and older)
supports no explicit modifier, not even LINEAR, so Mesa allocates from
this tranche (scanout keeps DCC compression off). Such a buffer lives in
video memory the CPU may not map: it is not mapped, and the Vulkan
renderer imports it as an image with a dedicated allocation (RADV takes
the tiling from the buffer's metadata) and copies it into rows on the
GPU each frame before composing it. The log says so once:

    renderer: reading client buffers in the GPU's own layout (imported as images)

Only a renderer that reads tiled buffers (Vulkan on a GPU) names a
device: offered only LINEAR, a Polaris card cannot allocate a buffer and
Mesa 26 crashes (a NULL image in `dri2_query_image`), so with the CPU
renderer (or lavapipe) clients render with llvmpipe as with version 3.
F3 in Minecraft shows which: the graphics card or `llvmpipe`.

When the renderer cannot import a client's dma-buf, the log says which
step failed (for example `vkGetMemoryFdPropertiesKHR refused the
dma-buf`): a linear buffer is then copied by the CPU, a tiled one is not
shown.

### Window states and hotkeys

Windows can be maximized (the work area, square corners), fullscreen (the
whole output, no frame or title bar, above docks and panels, below the
launcher) and minimized (hidden until focused again, for example from the
dock). Clients ask through xdg_toplevel (Firefox's F11, a video player),
docks through foreign-toplevel handles; double-clicking a title bar
toggles maximize, and dragging a maximized window's title bar restores it
under the pointer. Toplevels are told they may do all three
(wm_capabilities).

Hotkeys come from the settings file (`key-*`, names as in
[`keys.mlx`](../shared/keys.mlx); `none` unbinds):

```
key-maximize = Super+Up
key-minimize = Super+Down
key-fullscreen = Super+F
key-close = Alt+F4
key-terminal = Alt+Return
key-switch = Alt+Tab
key-left = Super+Left
key-right = Super+Right
key-move-left = Super+Shift+Left
key-move-right = Super+Shift+Right
key-column-width = Super+R
key-tiling = Super+T
key-lock = Super+L
```

Alt+Shift+Q (quit), Super+1..9 and Super+Shift+1..9 (workspaces) and
Ctrl+Alt+F<n> (switch VT, freestanding) stay fixed.

### Snapping, workspaces and tiling

**Aero snap.** A floating window dragged by its title bar (or with
Alt+drag) to the left or right edge of the work area shows where it would
go, the focus colour over that half of the screen, and takes that half
when it is let go; dragged into a corner (within 48 pixels of it along an
edge) it takes that quarter, dragged to the top edge it is maximized.
Super+Left and Super+Right snap the focused window to a half. Dragging a
snapped window away gives it back its size, under the pointer, as
dragging a maximized one does. Both renderers draw the preview alike
([`scene.mlx`](scene.mlx), [`vulkan.mlx`](vulkan.mlx)).

**Workspaces** ([`workspaces.mlx`](workspaces.mlx)). Nine of them; a new
window opens on the one shown, and only that one's windows are drawn and
take the pointer. Super+1..9 shows a workspace, Super+Shift+1..9 moves
the focused window there, and activating a window on another workspace
(the dock, a foreign-toplevel client) shows its workspace. Alt+Tab goes
through the windows of the workspace shown.

**Scrollable tiling** ([`tiling.mlx`](tiling.mlx)), per workspace, as niri
lays windows out: every window is a column on a strip that may be wider
than the screen, the columns side by side with 8 pixel gaps, each as tall
as the work area and half its width to begin with. A new window opens as
the column after the focused one; the strip scrolls so that the focused
column is in sight. Super+Left and Super+Right focus the neighbouring
column, Super+Shift+Left and Super+Shift+Right move the focused column,
Super+R makes it a third, half or two thirds of the width, maximize makes
it as wide as the screen (and back), dragging its border sets its width,
dragging its title bar past the middle of a neighbour swaps the two. The
wheel with Super held (or over the desktop between the columns) walks the
columns, a notch a column, and the strip glides along; fingers on a
touchpad with Super (or over the desktop) drag the strip as they go, and
when they lift it settles with the column nearest its left edge there,
which takes the focus. Super+Shift+wheel moves the focused column, and
Super+Ctrl+wheel goes to the workspace before or after (as Super+wheel
does on a floating workspace; one switch per 150 ms, so a fast wheel does
not race through all nine).

**Three-finger swipes** ([`gestures.mlx`](gestures.mlx)), as niri has
them, the content following the fingers: sideways on a tiling workspace
the strip moves with them and settles on a column when they lift (further
on when they flick it); up and down, and sideways on a floating
workspace, the next or the previous workspace is pulled in as far as the
fingers went, up and down from below or above, and when they lift it
comes all the way (past a third of the screen, or flicked that way) or
springs back. The first 16 pixels decide which way a swipe goes. Swipes
come from the touchpad freestanding (three fingers on the pad) and, nested,
from the host's `zwp_pointer_gestures_v1` (when it passes them on).

Turning
tiling off puts every window back where it floated before; a minimized
column leaves the strip until it comes back. `tiling = on` in the
settings makes workspaces without windows start tiled.

**The top bar** shows the workspaces in use as numbered buttons (up to
the last with windows or the one shown, and one more; a dot under one
with windows, the one shown lit; a click shows it) and, beside them, a
two-part button for the workspace shown: floating (two overlapping
windows) or tiling (two columns), the one in force lit, a click on the
other switches. It hears the workspaces and sends its clicks over its
channel (`MLX_TOPBAR_FD`, a socket pair): the compositor sends `W`, the
workspace shown, the tiling workspaces as a 16-bit mask and the nine
window counts whenever one of them changes; the bar sends `w` and a
workspace to show one, or `t`, a workspace and 1 or 0 to turn its tiling
on or off. The lit button glides to the workspace shown and the lit part
to the mode in force; the wheel over the bar goes to the workspace before
or after.

### Animations

The compositor shows what it does to windows moving instead of jumping
([`animation.mlx`](animation.mlx)), easing out (fast, then settling):

- A window the compositor puts somewhere glides there in 220 ms: a
  tiling column laid out, moved or scrolled to, a window snapped,
  maximized or restored, tiling turned on or off. Input, both renderers
  and Xwayland see it where it is drawn. A window the user drags goes
  with the pointer, and while fingers drag a strip it follows them.
- Switching workspaces slides the old one out and the new one in from
  the side its number lies on (300 ms). Both renderers draw the two
  workspaces' windows moved by their offset while they compose
  (`scene.shiftWindows`); input and focus are on the new one at once. A
  window moved to another workspace slides off towards it.
- The snap preview grows out of the dragged window (or the last zone)
  and fades in, eight steps of opacity (a Vulkan palette row each).
- A new window grows open out of a slightly smaller rectangle and fades
  in, as a folder opened from the dock's stack grows out of the stack.

The shell steps them after every frame and damages what they cover, so
frames come until they rest. `animations = off` makes it all instant;
`animations = slow` makes it eight times slower, to watch (the checks use
it to catch frames in the middle).

### Wobbly windows

A window being moved bends like jelly and swings back when let go, as
Compiz's did ([`wobble.mlx`](wobble.mlx)). Its outline is a Bezier
surface with 4x4 control points over everything it draws (frame, title
bar, buffers). Neighbouring points pull on each other, every point back
to its rest, friction settles them; the point nearest the grab stays
under the pointer while the others lag behind. The springs step in fixed
4 ms steps after every frame, in fixed point, and damage what the window
covers until it is still (about a second).

The Vulkan renderer draws a wobbling window flat into a scratch buffer
and bends it onto the frame with the warp kernel
(`std/src/gpu/shaders.mlx`): each pixel finds the point of the
window the surface carries onto it (three fixed-point iterations) and
samples it bilinearly. The flat picture stays in the buffer for the next
frame while nothing in the window changes (`card-kept-flat`). The CPU renderer draws windows flat. The setting
is `wobbly-windows` (on by default).

### Pointer lock

Games and 3D programs turn the camera with the mouse through relative
motion and pointer constraints ([`pointer.mlx`](pointer.mlx)); SDL3, and
with it Minecraft, refuses its relative mouse mode without both.

- Relative motion goes to the client under the pointer: the mouse's own
  movement and the accelerated one, also where the pointer cannot move
  (the output's edge, a lock). Nested, the host's pointer movement stands
  in for it.
- A lock or confinement holds while its window has the pointer and the
  keyboard. Super (the launcher) or a click on another window always
  frees the pointer; a oneshot constraint then ends, a persistent one
  comes back when the window has both again.
- Locked, the pointer stays put and the client gets no `wl_pointer.motion`;
  when the lock ends the pointer goes to the client's cursor position
  hint. Confined, it stays within the surface and the bounds of the
  region. Regions and hints apply at once, not on the next commit.

`--verbose` logs `pointer: locked` and `pointer: unlocked`.

## Screen capture

Programs capture the screen or a single window through
`ext-image-copy-capture-v1` ([`capture.mlx`](capture.mlx)): a source is
the output (`ext-image-capture-source-v1`, any `wl_output`) or a window,
named by its handle in `ext-foreign-toplevel-list-v1` (every window, with
an identifier that is never reused). A capture session tells the client
the buffer size and the formats (ARGB8888 and XRGB8888 shared memory; no
dma-bufs yet). The first frame is copied once a frame was presented
after the session began, with full damage; each
later one waits until the source changed and carries only what changed
as damage, so a recorder gets a frame per change, not per request.

Only a program with the capture right is told of these protocols (see
Rights): today that is none by its name, so `mlx-capture` from a
terminal, the screen-sharing portal and OBS's plugin get no picture
until the compositor asks the user on the screen itself; a check's own
compositor allows its `mlx-capture` with `--grant`.

- The output's frames are the frames the compositor presents, pointer and
  all (the `paint_cursors` option changes nothing).
- A window's frames are its own pixels and its subsurfaces' (at its
  buffer's size, translucent where it is), without the compositor's title
  bar and frame or anything over it, also while it is minimized or covered.
  When the window goes, the session stops.
- A pointer cursor session never sees the pointer: its capture sessions
  stop at once.

The compositor maps client memory read-only; it copies a frame through a
writable mapping of its own for the moment of the copy, a row at a time.

With the Vulkan renderer the frame is in GPU memory; freestanding it is
the dumb buffer the monitor scans out, in video memory, which the CPU
reads only very slowly (uncached, across the bus): the compositor stood
still while it read whole frames, and the desktop all but froze while
OBS or a screen share ran. While a session captures
the output, the renderer therefore copies what each frame changed into a
host-cached buffer on the GPU as well (all of it the first time;
`renderer: the output is captured: what frames change is copied into
host memory` with `--verbose`), and capture reads from there. A new
session's first frame waits for one frame composed that way.

[`projects/desktop/capture`](../capture) is `mlx-capture` (installed with the
session), its client: `client.mlx` holds the connection, the window list
and a capture session, `main.mlx` writes PNGs (`std.png.saveFile`):

```sh
mlx-capture screen.png                         # the screen
mlx-capture --list                             # identifier, app id, title
mlx-capture --window org.mlx.settings win.png  # a window by app id or title
mlx-capture --frames 3 last.png                # three frames, each after a change
```

`mlx-capture --record FILE.mkv` records a video
([`record.mlx`](../capture/record.mlx)): the screen (or `--window NAME`)
as Motion JPEG (`std.jpeg`) and its sound as 16-bit PCM at 48000 Hz, in a
Matroska file (`std.matroska`) that mpv, VLC and ffmpeg play and seek.
Frames come when the screen changed, at most `--fps` (30) a second, each
timed from the start, and only the rows of blocks a frame's damage covers
are coded again (the JPEG's rows are restart intervals, kept between
frames), so a desktop that mostly stands still costs little. The sound
comes from MLX Audio in tracks of their own: the desktop's (the default
sink's monitor: what plays, before the speakers' volume; MLXIPC's
`audio.monitor`) and the microphone (the input: `audio.record`); `--mix`
puts both in one track, `--audio desktop|microphone|none` picks, and
`--desktop monitor:SINK` records one virtual sink's sound only (an app
routed there alone). A track the app may not have is left out, and it
says why. It ends after `--duration SECONDS` or on Ctrl+C.

```sh
mlx-capture --record talk.mkv                        # screen, desktop sound, microphone
mlx-capture --record game.mkv --window Minecraft --audio desktop --fps 60
```

`tools/check_capture_record.sh` records a nested compositor while the
pointer moves and MLX Audio plays a 440 Hz tone with an 880 Hz tone as
its input, and reads the file back with
[`tools/check_mkv.py`](../../../tools/check_mkv.py): the Matroska
structure, frames PIL decodes at the screen's size, 440 Hz in the
desktop's track only and 880 Hz in the microphone's only (both with
`--mix`).

### OBS

`obs.mlx` is an OBS Studio plugin with the source **MLX Capture**: the
screen, or a window chosen in its properties (by app id, so the choice
outlives the window), through the same client. It is built with `mlx4
--plugin` (see [Formats](../../../docs/reference/formats.md#shared-objects)):
a shared object OBS loads whose exported functions each run on an arena of
their own, on whichever of OBS's threads calls them. It calls libobs
(`obs_register_source_s`, `obs_source_output_video`, ...) as `extern("c")`
functions. The source is asynchronous: its connection lives on OBS's video
thread, polled every frame without waiting, and each frame the compositor
hands over (only when something changed) goes to OBS, which copies it, at
the size of the buffer it was copied into. Choosing another target starts
over (OBS's log says `[mlx-capture] capturing the window APP_ID` or
`capturing the screen`); a frame of the old target that came meanwhile
goes with its buffers, so OBS is never handed one from freed memory or an
empty one (OBS 30 warns "Allocating 0 bytes", newer versions end on it:
picking a window in the properties crashed OBS). The
installer puts it in `~/.config/obs-studio/plugins/mlx-capture/bin/64bit/`;
by hand:

```sh
mlx4 --plugin projects/desktop/capture/obs.mlx -o mlx-capture.so
mkdir -p ~/.config/obs-studio/plugins/mlx-capture/bin/64bit
cp mlx-capture.so ~/.config/obs-studio/plugins/mlx-capture/bin/64bit/
```

`tools/check_obs_plugin.sh` runs OBS (as a Wayland client of the nested
compositor) with a scene of only that source, records, switches the
source to a window and back twice while it records (obs-websocket,
`tools/obs-test/control.py`), and checks the log, the recording and OBS's
preview.

### Screen sharing (browsers, Discord, OBS)

Browsers and the apps built on them (Firefox, Chromium, Discord, Meet in a
tab) share the screen on Wayland through the ScreenCast portal and take
the frames over PipeWire with the libpipewire they carry. In the MLX
session `mlx-capture --portal` ([`serve.mlx`](../capture/serve.mlx)) is
both, without xdg-desktop-portal and without a PipeWire daemon:

- It owns `org.freedesktop.portal.Desktop` on MLXIPC
  ([`portal.mlx`](../capture/portal.mlx)), started from its service file
  (`PREFIX/share/mlx/dbus-1/services`, which MLXIPC searches before the
  system's) when an app first asks: `CreateSession`, `SelectSources`
  (the screen, windows), `Start` and `OpenPipeWireRemote`, each answered
  with a request object's `Response` as xdg-desktop-portal does. Besides
  ScreenCast it serves Settings, the desktop's light or dark look (see
  Light and dark); the portal's other interfaces (FileChooser, ...) are
  refused, and apps fall back.
- `Start` shows a picker ([`picker.mlx`](../capture/picker.mlx),
  `mlx-capture --pick`, in the permission agent's style): the whole
  screen or one of the windows the compositor lists, Share or Cancel (a
  no after two minutes). The app is named from its process (`std.appid`).
- `OpenPipeWireRemote` hands the app one end of a socket pair; the other
  end speaks PipeWire's native protocol, version 3
  ([`pipewire.mlx`](../capture/pipewire.mlx), on the numbers and SPA pods
  of [`std.pipewire`](../../../std/src/pipewire.mlx)): the core, the
  client, a registry with the session's nodes, and the client nodes apps create for their
  streams. A connection sees its session's screens and windows only.
- Each stream ([`stream.mlx`](../capture/stream.mlx)) is linked as
  PipeWire's session manager would: the format (BGRx, or BGRA when the
  app asks only for that, at the source's size, frames as they come at
  most 30 a second), then buffers in shared memory as the app's Buffers
  and Meta params ask (the header, crop and damage metas filled; the
  pixels page-aligned, since Firefox maps them itself), the activation
  records and the io area. mlx-capture drives the graph: a frame goes into
  a free buffer, the client is woken through its activation's counter,
  and counts the driver's activation down when it is done, giving a
  buffer back. The records are the same from PipeWire 0.3 to 1.4.
- The frames come from the compositor's capture
  ([`sources.mlx`](../capture/sources.mlx)): a connection per shared
  screen or window, double-buffered so a stream that joins later gets the
  last frame at once.

`mlx-capture --share -- COMMAND` ([`share.mlx`](../capture/share.mlx)) asks
the portal as a browser does and runs COMMAND with the PipeWire
connection as descriptor 3 (`%n` in its arguments is the node):

```sh
mlx-capture --share -- gst-launch-1.0 pipewiresrc fd=3 path=%n ! videoconvert ! autovideosink
```

`tools/check_screencast.sh` runs the portal under MLXIPC with a nested
compositor and takes the streams with GStreamer's pipewiresrc (the
system's libpipewire): the screen's frames follow the pointer, a window's
have its size, a no shares nothing, Share in the picker shares, and with
Firefox (`FIREFOX=PATH`) a page's `getDisplayMedia` shows the screen.

The library the apps take the frames with has an Mlx stand-in too:
[`compiler/libc/pipewire`](../../../compiler/libc/pipewire/README.md) builds
`libpipewire-0.3.so.0` (every function of libpipewire 1.0.5, PipeWire's
protocol on the portal's socket), so PipeWire's `libpipewire-0.3-0` is not
needed for sharing either; `tools/install_compositor_session.sh
--replace-libpipewire` puts it in that package's place.
`tools/check_libpipewire.sh` shares the screen through it.

## X programs (Xwayland)

X11 programs run as windows of the compositor through Xwayland, rootless,
with a window manager of the compositor's own written in Mlx
([`xwm.mlx`](xwm.mlx) on [`std.x11`](../../../std/src/x11.mlx), the X11
wire protocol without libc or libxcb):

- At start ([`xserver.mlx`](xserver.mlx)) the compositor takes a free X
  display (its `/tmp/.X<n>-lock` and both listening sockets,
  `/tmp/.X11-unix/X<n>` and the abstract one) and gives every program
  `DISPLAY=:<n>`. X programs started with it connect at once; they wait in
  the sockets' backlog until Xwayland takes them.
- It starts Xwayland ([`xwayland.mlx`](xwayland.mlx)) on those sockets
  (`-listenfd`), as a Wayland client of its own (`WAYLAND_SOCKET`), with a
  connection for the window manager (`-wm`). Without a GPU named in
  linux-dmabuf's feedback (the CPU renderer, lavapipe) it adds `-shm`:
  Xwayland's glamor needs one.
- The window manager redirects the root's children (Composite), so each
  top-level X window gets a wl_surface, and owns `WM_S0` (only then does
  Xwayland take X clients). `xwayland_shell_v1`, offered to Xwayland alone,
  names each surface's serial; the window's `WL_SURFACE_SERIAL` message
  names the same, and the two are paired (or `WL_SURFACE_ID`, from an
  older Xwayland).
- A paired window that X maps becomes a window like any other: placed,
  framed and titled by the compositor unless `_MOTIF_WM_HINTS` asks for no
  decorations (GTK and most toolkits that draw their own), focused
  (`SetInputFocus`, `WM_TAKE_FOCUS`, `_NET_ACTIVE_WINDOW`), in the dock and
  the window lists with its title (`_NET_WM_NAME`, else `WM_NAME`) and app
  id (`WM_CLASS`'s class), within its `WM_NORMAL_HINTS` limits. Moves and
  resizes go to X (`ConfigureWindow`); a client's own `ConfigureRequest`
  gets its size and keeps the compositor's position. Closing sends
  `WM_DELETE_WINDOW`, or ends a client that does not take it.
  `_NET_WM_STATE` (fullscreen, maximized) and `_NET_WM_MOVERESIZE` (moving
  and resizing from the client's own title bar) work as for Wayland
  windows.
- Override-redirect windows (menus, drop-downs, tooltips) show where X puts
  them, above the windows, without a frame or the keyboard.
- The clipboard is one for both ([`xwm_selection.mlx`](xwm_selection.mlx)).
  When a Wayland client sets the selection, a window of the window
  manager's owns `CLIPBOARD` and answers X programs: `TARGETS` from the
  selection's types (interned as atoms; `UTF8_STRING`, `TEXT` and `STRING`
  stand for `text/plain`), any other target read from the Wayland source
  through a pipe the event loop watches and put on the requestor's
  property (appended in parts past a request's size). When an X program
  takes `CLIPBOARD` (XFixes tells), its `TARGETS` and their names are
  read and an X source with the types Wayland clients know (text as
  `text/plain;charset=utf-8` and `text/plain`, and the MIME types)
  becomes the selection; a Wayland client reading it gets the conversion
  written into its pipe, the property read in parts, or `INCR` part by
  part. Copied files cross as `text/uri-list` and
  `x-special/gnome-copied-files` like any type. The primary selection and
  X's `PRIMARY` are kept one the same way (a middle click pastes what was
  last selected in either), apart from the clipboard.
- Drag and drop from Wayland to X goes by XDND version 5
  ([`xwm_dnd.mlx`](xwm_dnd.mlx)): a Wayland drag over an X window is not
  offered as data, the compositor is its XDND source instead. The
  clipboard's window owns `XdndSelection` with the drag's types (served
  like `CLIPBOARD`), the window under the pointer is asked for
  `XdndAware` and, from version 3, gets `XdndEnter` (the types, more than
  three in `XdndTypeList`), `XdndPosition` for each motion (the next once
  its `XdndStatus` came), `XdndLeave` when the pointer goes and
  `XdndDrop` on release when its last status took a type. Its status is
  the Wayland source's (a type taken, copy or move), and its
  `XdndFinished` ends the Wayland drag. A window without `XdndAware`
  takes no drops; released there, the drag is cancelled.
  `tools/x11-dnd-test target` is such an X window for the checks (`xdnd`
  in `tools/check_desktop_clients.sh`).
- From X to Wayland: an X program taking `XdndSelection` (XFixes tells)
  begins a drag; its types are read (`XdndTypeList`, else those its
  `XdndEnter` names). While its button is held the X window keeps the
  pointer, as an X server's implicit grab would: motion goes on to
  Xwayland outside the window, so the program keeps dragging. Off X
  windows the window manager maps a proxy over the whole screen (input
  only, `XdndAware`, on top), the program sends it XDND, and the
  compositor drags an X source over the Wayland surfaces (`drag: started
  from an X program`). Each `XdndPosition` is answered with the Wayland
  target's acceptance; `XdndDrop` drops there, the target reads
  `XdndSelection` like an X `CLIPBOARD` (in parts, or `INCR`), and its
  finish is the program's `XdndFinished`. Over X windows again the proxy
  is unmapped and X windows take the drag among themselves; let go there,
  or where nothing takes it, the Wayland drag ends (`drag: ended by the X
  program`). `tools/x11-dnd-test source URI` drags like this
  (`xdnd_from_x` in the checks).

`--xwayland PROGRAM` names another X server, `--xwayland none` runs none.
The log (`--verbose`) says what happens:

```
xwayland: display :0
launch: Xwayland (rootless, display :0)
xwm: ready
xwm: map 0x00600001
xwm: paired 0x00600001
map: Event Tester
```

Not yet: copy and paste and drag and drop between X and Wayland programs,
X windows' own scale on HiDPI outputs.

## Copy and paste, drag and drop

`wl_data_device_manager` carries the clipboard between clients (GTK 4
refuses a display without it): the selection is the data source a client
set last, the focused client receives it as a data offer (when it gains
focus and when the selection changes), and reading an offer passes the
reader's pipe to the source's client, which writes the data into it.
The primary selection (`zwp_primary_selection_device_manager_v1`,
[`primary.mlx`](primary.mlx)), the text last selected that a middle click
pastes, goes the same way beside it; only the client with the keyboard
can set it (`--verbose`: `primary selection: set`). A greeter compositor
does not offer it.

Clipboard tools without a window (wl-copy and wl-paste, clipboard
managers) read and set both through `ext_data_control_manager_v1`
version 1 and its forerunner `zwlr_data_control_manager_v1` version 2
([`data_control.mlx`](data_control.mlx); wl-clipboard 2.2 speaks the
latter): a tool's device hears every change of either selection, with an
offer it reads like a client's, and its source set as a selection is read
by windows and X programs alike (`data control: selection set`). A
source is set once. A greeter compositor does not offer it.

Drag and drop goes the same way. A client starts a drag while a button is
held; until the buttons are up the pointer is the drag's (clients get no
pointer events), the drag's icon surface follows the pointer, and the
surface under it is offered the source's MIME types (enter, motion,
leave). The target accepts a type and, from version 3, agrees on an
action with the source (copy, move, ask); released over it, it gets drop,
reads the data and says finish, else the source is cancelled. A drag
without a source stays within its client. `--verbose` logs `drag:
started`, `drag: dropped on NAME` or `drag: cancelled`, and `drag:
finished`.

## Files

- `main.mlx`: options, the backend choice, the child environment and the
  event loops (nested: the host connection and the server; freestanding:
  the server and the devices).
- `arena.mlx`: releases what each turn of the event loop allocated (see
  Memory).
- `modules.mlx`, `entries.mlx`: loading the shell and the renderer as
  shared objects (with `std.library`, the program's own loader) and
  calling them (see Changing it while it runs), with
  their tables `shell_table.mlx` and `render_table.mlx` and the shared
  objects' roots `shell_module.mlx` and `render_module.mlx`.
- `host.mlx`: the nested backend, a window on the session compositor
  (fullscreen at the monitor's resolution with `--fullscreen`) and its seat
  input.
- `drm.mlx`: the freestanding backend: session, monitor, input devices,
  frames and VT switching, with `kms.mlx` (DRM/KMS, modes, the gamma
  table), `evdev.mlx` (input
  devices), `xkb.mlx` (keymap and modifiers), `logind.mlx` (the login
  session), `dbus.mlx` (a small D-Bus client) and `device.mlx` (device
  syscalls, and the emulated devices of the test harness).
- `shell.mlx`: the server side, with globals, surfaces, shared memory and
  xdg-shell. Its parts: `protocols.mlx` (layer shell, the window list for
  docks, decorations, blur regions), `windows.mlx` (focus, window states,
  resizing, input delivery, mapping), `buffers.mlx` (what a commit does
  with the buffer: copied, where the client says it changed, or held;
  cropped and scaled by a viewport),
  `viewport.mlx` (viewporter, fractional-scale, single-pixel-buffer),
  `presentation.mlx` (presentation feedback), `data_control.mlx`
  (clipboard tools), `dialogs.mlx` (windows of windows, modal dialogs),
  `hints.mlx` (tearing and content-type hints), `idle.mlx` (idle
  notifications), `foreign.mlx` (windows parented across programs),
  `launching.mlx` (launching programs) and `lock.mlx` (the session lock,
  logging out).
- `dmabuf.mlx`: linux-dmabuf; each dma-buf becomes a one-buffer pool.
- `data.mlx`: `wl_data_device_manager`, copy and paste and drag and drop
  between clients.
- `session/`: the desktop session's launcher and entry
  (`tools/install_compositor_session.sh` installs them).
- `vulkan.mlx`: the Vulkan renderer.
- `scene.mlx`: stacking (layers and windows), hit-testing, title bars,
  damage tracking, blur and software composition.
- `cursors.mlx`: the cursors the compositor draws itself.
- `state.mlx`: shared records and list helpers.
- `settings.mlx`: the settings file; `display.mlx`: the output told for
  control, and night light.

`tools/check_wayland_compositor.sh [compiler] [cpu|vulkan]` exercises all
of this with scripted input (`tools/wayland-test-host`) on either renderer,
including an untrusted second client beside the private greeter. Set
`MLX_WAYLAND_GREETER_ONLY=1` for just that focused scenario. The full check
continues
with copy and paste between two clients (`wl-copy`, `wl-paste`) and a GTK 4
window (`gtk4-widget-factory`) when those are installed;
`tools/check_vulkan_wayland.sh` checks the Vulkan client in both renderers
over `wl_shm` and linux-dmabuf, pixel by pixel.
`tools/check_wayland_protocols.sh [compiler]` runs one client each against
the smaller protocols (viewports, cursor shapes, presentation feedback,
dialogs and xdg-foreign, the tearing and content-type hints, idle
notifications, data-control), on both renderers where pixels are
compared.
