# The desktop's tests

The Mlx desktop lies in `projects/desktop`: a Wayland compositor and the
programs around it, one directory each, with what they share in
`projects/desktop/shared`. Its windows and panels are drawn with
[`std.ui`](../reference/ui.md) and speak
[`std.wayland`](../reference/wayland.md), on Linux and on brixOS alike. The
programs this page names:

| Program | Directory | What it is |
|---|---|---|
| `kepler` | [`compositor`](../../projects/desktop/compositor/README.md) | the compositor: windows, input, the display, the rights of its clients |
| `orbit` | `dock` | the dock |
| `horizon` | `topbar` | the top bar |
| `launch` | `launcher` | the launcher |
| `control` | [`settings`](../../projects/desktop/settings/README.md) | the settings |
| `pulsar` | `pulsar` | the task manager |
| `beacon` | `notifications` | the notifications |
| `umbra` | [`lock`](../../projects/desktop/lock/README.md) | the screen locker |
| `synapse` | [`ipc`](../../projects/desktop/ipc/README.md) | the message bus, MLXIPC |

This page says what the desktop's host tests hold: which behaviour each
one pins down, and so what is broken when it fails. None of them needs a
display, a graphics card or a running session. Each compiles the source it
tests, the desktop's or the standard library's, into its own program and
drives it directly. The rest of the machine is played by the test: a clock
that is a number, a framebuffer that is an array, a client at the other end
of a socket pair. The brixOS side is covered the same way where its logic is
kept apart from the native calls (`framebuffer.mlx`, `scancodes.mlx`,
`direct.mlx`, `loop_count.mlx`); the whole desktop on brixOS is the business
of the `tools/check_brix_*.sh` scripts, which boot it in QEMU.

## Drawing

`tests/421_canvas_translucent_fill_runtime.mlx` holds
`std.ui.canvas.fillRect` with a translucent colour to the plain
definition: every pixel is what `over` makes of the colour and the pixel
below. The fill keeps the last pixel it mixed and uses it again over a
run of one colour, so the test lays runs beside pixels of many colours, on
canvases with red and blue swapped and not.

`tests/support/panel_damage_model.mlx` is a program of its own that
`tools/check_brix_draw.sh` runs before it boots anything. It takes the
steps of `std.ui`'s panel (`std/src/ui/wayland/panel_damage.mlx`: which
buffer a frame is drawn into, what of it is brought up to date, which
rectangle is named as changed) against a model of a compositor that keeps
a copy of the surface and takes only the damage. Three kinds of client
draw 200000 frames each: one that keeps its frames and draws only what
changed, one that draws everything and names nothing, one that draws
everything and names the change. After every frame the model's copy must be
the picture the client means to show; a rectangle too small or a buffer not
brought up to date leaves old pixels in it.

`tests/787_appearance_glide_end_runtime.mlx` is about the last frame of
the glide between the dark and the light scheme (`std.ui.appearance`). A
frame that takes longer to draw than what is left of the glide must be
followed by one more, in the final colours. Without that frame, windows,
panels and the lock screen stay in colours short of the scheme's.

`tests/557_dock_drop_glow_accent_runtime.mlx` checks that the dock's
folder glows in the desktop's accent when files are dragged over it. The
dock (`dropGlow`) and the top bar's lit tiles take the colour from the
same place, `accentAt` in `shared/palette.mlx`, so an accent from the
wallpaper or from `appearance.conf` reaches both; the dock used to draw a
fixed blue.

## The compositor's frames

On brixOS a frame composed on the processor is copied into a framebuffer
that is fast to write and very slow to read, and there is no vertical
blank to wait for. `tests/446_compositor_framebuffer_runtime.mlx` holds
that last step (`compositor/framebuffer.mlx`):

- `fadeRows`, the opening crossfade two pixels at a time, gives the same
  pixels as a blend of one pixel at a time, for every weight and every
  pair of channel values, on blue-first and red-first devices;
- `copyRows` copies an area whatever its left edge and width, with red
  and blue swapped or not, and neither function writes outside the area;
- the frame clock lets a frame out at once on a desktop at rest, holds a
  client that draws as fast as it may to the display's rate, and never
  lets two frames follow each other sooner than a frame's time less the
  lateness it forgives.

`tests/540_compositor_direct_runtime.mlx` runs the other way to the
screen, where the graphics card writes the composed frame into the
display's picture itself (`compositor/direct.mlx`). The compositor's
Vulkan renderer works here over the repository's own driver and the
kernel's own GPU code, on a card that is a model in the host's memory
(`tests/support/calls_card.mlx`). After every frame, the picture as the
monitor would show it must be the processor's composition pixel for pixel.
Around that the test holds the rules of the way:

- the frames of the opening fade go by copy; the first direct frame is
  written both ways and compared before the compositor relies on it, and
  after a pixel that differs the frames go by copy again;
- the card writes only the parts that changed, nothing past the rows' ends
  or around the picture, and the processor copies nothing;
- while something reads every frame (a capture, a further display) each
  frame is copied out as well, and what reads once has the frame brought
  back then;
- a picture taken away before a mode change is not written any more, and
  the display's new picture is asked for and checked anew;
- where the direct way is refused (another process has the display, the
  picture is of another size or not on whole pages, the driver does not
  know the extension) frames go by copy, the log says why, and the screen
  is right all the same;
- closing down with the picture still held leaves the kernel's state as it
  was before.

`tests/559_compositor_loop_count_runtime.mlx` holds the bookkeeping that
tells a busy event loop from a spinning one (`compositor/loop_count.mlx`).
A turn is for nothing when its wait came back early and nothing was served
after it; more than a thousand of those in five seconds are said in the
log with the kind of event that was ready most, the first ten such periods
each and then every twelfth. A loop whose every wait fails must rest up to
10 ms a turn instead of spinning. Who asked for a frame (a commit, the
pointer, an animation, the counter) and the text at the end of the `perf:`
line are checked too.

`tests/703_compositor_title_counter_runtime.mlx` makes sure that the
frames-per-second counter in the title bars does not cause the frames it
counts. A client that commits once a second for twenty seconds gets twenty
frames and at most two more; at some sixty commits a second the desktop's
number is that of the commits. Only a title whose number changed is drawn
again, and only its text where nothing is blurred behind the bar. Every frame
is compared with one composed from scratch, so the numbers on the screen are
the ones the compositor has.

## The keyboard

A key passes through three places, and each has its test.

`tests/539_compositor_scancodes_runtime.mlx` covers the bytes of brixOS's
`/devices/keyboard` (`compositor/scancodes.mlx`). Extended keys are read
after their `0xE0`, and the six bytes of the Pause key are one press and
one release of `KEY_PAUSE`, not a Control and a Num Lock: a Control held
meanwhile stays held. A sequence that breaks off costs no key after it.

`tests/535_compositor_key_repeat_runtime.mlx` covers what the compositor
makes of those keys (`compositor/xkb.mlx`). A PS/2 keyboard repeats a held
key by sending its press again, and such a press must go to no one. So
Shift, Control, Alt and AltGr held past the repeat's delay are let go at
their one release, and a held Caps Lock locks once. Of two Shifts or two
Controls, one still holds the modifier when the other is let go. All of
that is checked with a German keymap (`tests/support/xkb/de-ru.xkb`) and
without any; without one Right Alt is an Alt, and the pair rule holds for
it and Left Alt too.

`tests/537_compositor_modifier_sides_runtime.mlx` checks that same rule of
pairs for the compositor's own use of Alt, Shift and Control in
`compositor/windows.mlx` (Alt+drag moves a window, Ctrl+Alt+F1 switches
terminals, Alt+Shift+Q quits the compositor), also while the session is
locked.

On the client's side `tests/536_ui_keyboard_keys_runtime.mlx` asks
`std.ui.wayland.keyboard` which modifier a key holds under the keymap the
compositor sent. Right Alt is the third level on a German keymap and Alt on
a US one, and with both layouts loaded the answer follows the group in use.
Caps Lock can be a Control and Menu a Super where the keymap says so.
Without a keymap, or after one that cannot be read, the keys mean what
their names say. Asking must leave the keymap's state untouched, or the
next key typed would come out wrong.

## The lock's answer

Umbra asks the login service one thing, and takes the answer when it is
there (`projects/desktop/lock/login.mlx`: `begin` and `step`).
`tests/1014_lock_answers_runtime.mlx` plays the bus itself, so that every
message comes from whom the test says and in the order it says, and holds
what opens the lock: a reply "true" to this attempt's Unlock from the
connection the bus itself named as the service for this attempt, and
nothing else. "True" with the serials the calls will have, sent before
anything was asked, before the owner is named and after, by another
connection or by the service to a serial of the attempt before (it
answered twice, or after the lock had stopped waiting for it): passed
over, and a wrong password after it is denied. An owner named by
somebody who is not the bus, an error from the service or the bus, a name
that is no connection's, the bus gone in the middle: no entry, and the
next attempt begins anew. The password is in no buffer once the Unlock
went, and a second one typed while the first is checked is wiped unsent.
(The window's side of it, with the real bus and a forger on it, is
`tools/check_lock.sh`, which also holds that the blurred backdrop, made
beside the window's loop, is under the card a moment after the plain
first frame.)

The greeter's Restart and Shut Down go the same way
(`projects/desktop/greeter/login.mlx`: `beginEnd` and `step`).
`tests/1016_greeter_end_runtime.mlx` plays the bus and holds that the
call is out at once and nothing is waited for, what each answer means
(`true` accepted, `false` and the error AccessDenied refused, any other
error and a reply that is no boolean no answer), that beside a login and
the question for the accounts each answer is taken as what it answers,
that a request without an answer ends by the clock after ten seconds and
its late "yes" is nobody's, and that a bus that went ends it at once.

## Display settings

On brixOS the display's mode can change while the desktop runs.
`tests/491_desktop_mode_change_runtime.mlx` holds what the compositor does
then. `compositor/output_size.mlx` lays everything out anew: the top bar
and the dock at their edges, maximized, snapped and tiled windows in the new
work area, fullscreen ones over the whole screen, and every other window in
proportion to the screen and inside it. A window that fits both screens is
back where it was, to a pixel, after a change and its way back.

`compositor/mode_question.mlx` then asks whether to keep the mode. The test
checks the question's place on small and large screens, its words in English
and German, and its answers: Enter or the Keep button keeps the mode, Escape
or Go back returns to the one before, and every other key and click is held
from the windows. A key or button that was down when the question came up is
let go to the window that had it, so that no drag or repeat hangs.

`tests/492_display_page_runtime.mlx` holds the other end, the Display page
of the settings (`settings/display.mlx`), and the wire between the two
(`compositor/mode_change.mlx`). The page reads the compositor's file: the
modes to choose, the ones that cannot be set with the kernel's reason, and
whether a change applies at once or at the next start. A request,
`org.mlx.Display.Ask`, goes over a channel in MLXIPC's native format, and
the page must tell each answer from the others: set, refused, another mode
waiting, no such mode, not allowed, failed. An asker that is not the
settings program is let go unheard.

`tests/1011_display_ask_runtime.mlx` holds that the page does not wait
for the answer. Setting a mode takes a second on a Radeon and may take
the card's twenty, and the page's window must go on meanwhile: `begin`
returns with the request sent, `step` says nothing came while the
compositor is at it and hands the answer over when it is there, a second
request is not made while one waits, a compositor that never answers
ends the request by the clock and one that goes ends it at once.

## The editor's text

Comet and Observatory edit with `projects/desktop/shared/editor.mlx`: one
block of text and a table of where each line starts. A key used to move
all the text after the cursor a byte at a time and then read the whole
text again for its lines, 2.9 to 9 ms a key in a text of 4 MiB (more than
a frame at 144 Hz, for every letter). The text now moves by blocks, and
the table is brought up to date from the edit itself: the lines that
began in what went are taken out, those the new text begins are put in,
the later ones move by the difference. A letter in the middle of 4 MiB
costs 0.12 to 0.13 ms, at its start 0.3 to 0.5 ms, at its end 0.2 µs.
When the table is full (more lines than it holds) the whole text is read
as before.

`tests/1013_editor_lines_runtime.mlx` holds both against the plain way,
at chance: selections of every size replaced, deleted, typed over, new
lines, tabs, backspaces, undo and redo, each step compared a byte at a
time with a text the test keeps itself and with the line starts a
reading of the whole text finds; then more lines than the table holds,
and a text that does not fit.

## Apps, the dock and the panels

The dock, the launcher and the top bar must agree on what an app is.
`tests/454_desktop_apps_runtime.mlx` holds that one notion
(`shared/apps.mlx` and `shared/pins.mlx`) over data directories that
`tests/run_desktop_apps.sh` lays out, with the repository's bundles beside
desktop entries of foreign software:

- an app is found by its window's app id, its entry's file name, its
  `StartupWMClass` or the last part of a reverse-DNS id, whatever the case,
  and a bundle wins over a desktop entry for the same program;
- its name, its icon file and its entry's path come from that one entry;
- a pin stands for an app whatever name it was pinned by, unpinning removes
  every pin of that app, and the pins file is written and read back even in
  a home without `.config`;
- one search finds an app's program for the list of apps and for the start
  alike: `PATH` first, then the volumes on brixOS, where a bundle's own
  program comes before both. An app whose program is missing is not
  offered, a start of it says so, and one whose program arrives later is
  taken in at the next look.

Notifications and tray icons name their icon by a path that another program
chose. `tests/691_png_icon_file_runtime.mlx` checks that
`std.png.loadFileLimited`, which `beacon` and the top bar's tray read them
with, takes only a regular file of at most the given size. `/dev/zero`
would otherwise be read until the memory ran out, and a pipe nobody writes
to would block the program for good; both are refused at once, as are a
directory and a file past the limit.

`tests/944_notification_fate_runtime.mlx` holds what happens to a
notification's bubble at a tick of `beacon`'s
(`notifications/fate.mlx`): it stays, its time is up, or it has faded out.
A bubble dismissed a millisecond after the tick read its clock must still
fade out. Taking the later time from the earlier one used to wrap around:
the bubble vanished at once, and `beacon` ended where 64-bit arithmetic is
checked.

## Pulsar

`tests/541_pulsar_gpu_tab_runtime.mlx` drives the task manager's window
(`pulsar/window.mlx`) without a display, on a CPU canvas, and reads back
what it shows: the words from the functions that make them, the curve, the
bars and the dots from the pixels.

- The two tabs, Processes and GPU, change by Ctrl+Tab, Ctrl+Shift+Tab and a
  click, and the keys that choose and end processes do nothing on the GPU
  tab.
- A process's memory is its own, with what it shares told in the footer,
  and its load is told apart into its own work, the kernel's and the wait
  for the kernel; the parts never exceed the whole, also when the figures
  were read while they grew. `sysinfo processes` says the same of the same
  records.
- The GPU tab goes through a card's life: no card, an idle one, one and two
  processes at work, a lost context, a ring left down, a record that does
  not say the card's work, no card again. Each has its own words, and a
  figure the system did not give is not shown.
- The curve and the figures under the cards cover the last sixty seconds
  and nothing older.
- On Linux the figures come from the files amdgpu keeps under
  `/sys/class/drm` (`pulsar/gpu.mlx`), read here from a tree the test makes;
  the tab says which figures that source cannot give.

The machine behind it is `tests/support/pulsar_machine.mlx`: a clock the
test moves by a second, fifteen processes with fixed shares, and a card
whose record is written by the kernel's encoder and read by `std.gpucard`.
What the window shows has thus gone the way it goes on brixOS, from the
record's bytes on.

## What a program may do

A program has its own windows and nothing of another program's. What goes
beyond that is a right, decided by what the kernel says about the program
and never by the name it gives itself
([Rights](../../projects/desktop/compositor/README.md#rights) in the
compositor's README).

`tests/784_compositor_rights_runtime.mlx` holds the compositor's part
(`compositor/rights.mlx`). First the rule, on made-up clients: a program
called `orbit` in another directory, of another user or replaced on the
disk has no right, the compositor's own helpers have theirs, and the
capture program has none by its name. Then the gate, on real connections:

- an ordinary client is not told of the window lists, the capture
  managers, the session lock or data control, and binding one by its number
  is refused; so it cannot read the pixels of another client's window, which
  the same client can when it is granted every right;
- the dock sees the window lists and the locker the session lock, and
  neither sees more;
- an ordinary client's layer surface gets neither the overlay layer nor the
  keyboard for itself, and goes below the windows when it would cover the
  screen, alone, together with another one or by a subsurface;
- a client without the keyboard cannot set the clipboard, except the dock.

`tests/785_bus_rights_runtime.mlx` holds the same idea on the message bus
(`ipc/policy.mlx`, with `std.appid` for the question who a program is).
The names of the desktop's services, and the permissions that read other
programs' data or act for the user, belong to the system's own programs
that the table names for them. Neither another program of such a name, nor a
sandboxed app, nor another system program has them, and the user's own rules
can take them away but not give them.

`tests/786_compositor_lock_hotkey_runtime.mlx` checks that no window can
take the lock hotkey. A window that inhibits the shortcuts (a remote
desktop, a virtual machine) gets Super and the other hotkeys of the
settings, but Super+L still starts the locker and does not reach the window.
Otherwise a window that shows a picture of the lock screen would be typed
the password.

`tests/690_compositor_client_requests_runtime.mlx` sends the compositor
what a broken or hostile client could, a case at a time. The server must
refuse the request with a protocol error, or take it held to a bound, and
serve on; before, each of these crashed it, had it read freed memory or
held up the other clients:

- a surface given a second role (a subsurface made a window, a popup or a
  drag's icon);
- shared memory buffers whose size overflows, or with a side past 16384
  pixels;
- damage, viewports, popups and margins at the ends of `i32`, a positioner
  without a size, a buffer of one pixel shown at 40000 x 40000;
- 40000 buffers of one client destroyed at once, while another client still
  has to be answered within a second and a half.

Both this test and the one of the rights run against
`tests/support/compositor_clients.mlx`: the compositor's own globals,
served by a forked process over a socket pair with `std.crash` installed.
The test plays the client and afterwards asks how the server ended, so a
crash of the compositor's code is told from a request it refused.

## Sound

`tests/910_resonance_system_runtime.mlx` holds what `resonance`, the sound
server, asks of the system it runs on (`projects/desktop/audio/system.mlx`,
on brixOS `system.brixos.mlx`). Its timers run against the clock: none is
readable before its period, and a pause of several periods is caught up in
one read, so that no time is lost. Then what the two systems answer
differently: Linux has ALSA's cards, answers PulseAudio apps and says which
process holds a device; brixOS has none of these, and the terminate event
ends the process.

`tests/support/sound_chooser.mlx` picks the output in the two places where a
person does, the top bar's popup and the settings' Sound page, without a
window. `tools/check_audio.sh` runs it against `resonance` on the session's
bus; after the click, the server's state must name that output and the place
must show it as the one played to.

Neither place waits for the server. Both ask for its state again and
again (the bar every three seconds, every half second while its popup is
open; the page every half second), and both used to wait for the answer
on the window's own thread, the bar up to half a second and the page up
to a whole one: a server that was busy or stopped held the clock, the
pointer and the sliders. Now the request goes out (`std.audio.askStatus`),
the window's loop watches the connection, and the state is taken when it
is there (`takeStatus`). `sound_chooser topbar --stalled` and `settings
--stalled` hold it: with the server stopped by the check, ten of the
bar's seconds and ten of the page's ticks must take under 100 ms together
(they took ten seconds each before, and take none now). The page's fifth
of a second of sleep after a recording permission was switched is a due
time its tick looks at.

`tests/1015_sound_recheck_runtime.mlx` holds that due time: the server is
told to ask the bus again when the fifth of a second is over and not
before, however often the tick looks and wherever the window is by then
(a page left at once keeps the window ticking until the word went, where
it first went out at the moment the page was left, before the bus had
read the file); a window that closes meanwhile waits the rest out and
says it.

Control's Apps page asks the session bus for the apps' permissions every
second while it is shown and sends it every choice. It takes the answers
when they are there (the window's loop watches the connection); it waited
a second for the list in every second, and two at a choice, on the
window's thread. `tools/check_apps_page.sh` runs the page without its
window (`tests/support/apps_page.mlx`, under Control's name beside the
bus, which is what gives it `ipc.manage`) against synapse: the list as the
bus has it; a choice that is the bus's rule in `ipc.conf` and in the list
the page asks for after its answer; a choice the bus refuses, whose reason
is the page's; and the bus stopped for three seconds of the page's ticks,
in which no step of the page (a question, a choice, a look) may take over
100 ms, after whose first second the page says that there is no MLXIPC,
and after which the list is there again.

## Work beside the window

Two places of the desktop's programs that stood their window still are
done by tasks of `std.task` beside the loop, and each has a test that
stands in for the loop (it waits on the works and takes what was posted,
as a window does for `EVENT_WORK`).

`tests/1050_nebula_jobs_runtime.mlx`: Nebula's files
(`projects/nebula/app/jobs.mlx`). A save returns at once and writes a
copy of the document as it was when it was asked for
(`projects/nebula/core/snapshot.mlx`: the layers' maps of tiles, no
pixels), also when the layer is painted over meanwhile; a place that
cannot be written and a save that is cancelled leave the file that was
there and no `NAME.new` beside it; the same file asked for twice before
it began is written once, from the newer copy; an autosave gives way to
a save; a file is read into an image of its own, a broken and a missing
one say what reading them in place says; a reading given up tells its
asker at once and the next file is read after it; the end of the program
waits for the file being written, and no tile is left of the copies.
Files written and read after pauses, each by a thread of the pool that
is new (the test lets a thread without work end after 5 ms; it is a
second otherwise), do not make the blocks out of the heap grow
(`std.leaks`): a thread that ends keeps nothing, not its copy of the
table of formats either (`formats.forgetList`).

`tests/1052_nebula_file_actions_beside_runtime.mlx`: the File menu over
those tasks, played with scripts (`projects/nebula/actions/file.mlx`).
Save returns before the file is there and the status line says so; the
file gets the picture as it was when Save was asked, and a document
painted on meanwhile still counts as changed. Close while the file is
written closes nothing and says that the document closes once it is
saved: it does when the file is there, the Save / Discard / Cancel
question comes instead when it was painted on since, and a file that
could not be written brings its dialog and keeps the document. Quit
waits for the file the same way. Save twice in a row writes the newer
picture; a cancelled save leaves the file as it was and says "Not
saved". Open returns at once and the document comes when the file is
read; a damaged file brings the dialog it always brought, a cancelled
opening says "Not opened", the same file asked twice is opened once.
What a task ends with is for the document it was asked for as it was
then: Revert asked and the document closed while its file is read
changes none of the documents made since, not the one that has the
closed one's place in memory either; Save and Revert at once make the
document what Save wrote (a file is read after the writings asked for
before it); a file asked to be opened and saved over by another document
before it was read opens as it was.

`tests/1053_nebula_save_while_painting_runtime.mlx`: documents made by
chance (sizes, layers of noise) and each written by a task while edits
drawn by chance go on: fills, brush strokes, undo and redo, layers
added, removed, merged, raised, hidden, mirrored and rotated, groups,
clones and masks, the whole image rotated, mirrored and cropped. The
file the task wrote is byte for byte the file the same document gave
when written in place at the moment of the order, in OpenRaster, KRA and
PNG; the same edits played with a file written beside them and without
end in the same document; and as many tiles are in use afterwards.
Arguments run more documents by hand (the first chance, how many).

`tests/1051_app_icons_beside_runtime.mlx`: the launcher's icons
(`projects/desktop/shared/app_icons.mlx`), over a data directory the test
makes under `/tmp`. Nothing is read in the call that asks for the icons;
each comes as it is made, the very pixels `apps.loadIcon` gives in place;
an entry whose icon is no picture, or names no file, keeps its letter and
is not asked for again. Asked again after the list was read anew, every
icon comes from the cache (`$XDG_CACHE_HOME/mlx/icons`) and none from its
file; an icon file that changed is made anew while the others still come
from the cache; cache files cut short are not believed; of two askings in
a row the newer one's icons are the list's; an entry whose icon is no
file (a pipe nobody writes into) is not opened, keeps its letter, and
the asking ends.

All four are in `tests/run_std_modules.sh`. Nebula's own tests
(`projects/nebula/test.sh`) run the File menu through the same tasks: a
program without a window waits for each file, so a script goes on with
the file written.

## Running them

Three scripts compile and run most of this page's tests, named here by their
numbers, with the self-hosted compiler: `tests/run_wayland.sh` (446, 690,
703 and 784), `tests/run_desktop_apps.sh` (454, with the directories it
needs) and `tests/run_std_modules.sh` (491, 492, 535, 536, 537, 539, 541,
559, 691, 785, 786, 910 and 944). No script names 421, 540, 557 and 787; they are
compiled and run by hand, 540 from the repository's root, where it finds the
card's firmware files. As in the scripts, a program that leaves with the
status 13 has passed; any other number means that a check failed:

```sh
test=tests/557_dock_drop_glow_accent_runtime.mlx
mlx-out/bin/compiler/mlx4 --quiet "$test" -o /tmp/dock-glow
/tmp/dock-glow; echo $?
```
