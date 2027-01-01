# User interfaces: `std.ui`

`std.ui` is user interfaces on any platform (a Wayland buffer, an Android
window): layout (this module), drawing (`std.ui.canvas`, `std.ui.text`,
on the CPU or the GPU) and widgets (`std.ui.view` and the modules after
it, see [Widgets](#widgets)). Its first building blocks are
rectangles, insets, alignment, containers, stacks and a screen whose edges
can be reserved for bars. It is integer layout math on screen pixels (x to
the right, y down) and knows nothing about drawing: a layout hands out
rectangles, and the caller draws into them with what it has (the CPU, or
the Vulkan `text` shader of `std.gpu`). `fillRect` is the
one drawing helper.

```mlx
const ui = @import("std.ui")

// The whole surface, minus what the system covers (status bar, navigation bar).
var screen = ui.screen(width, height, ui.insets(status_bar, 0, 0, 0))
// A top bar: 48 content pixels below the status bar.
const bar = ui.reserveTop(&screen, 48)
// A title centered in the bar, 8 pixels in from its edges.
const box = ui.container(bar.content, ui.uniform(8), ui.centered())
const title = ui.placeIn(&box, ui.size(title_width, title_height))
// screen.free is what is left for the content under the bar.
```

## Geometry

| Type | Fields |
| --- | --- |
| `Rect` | `x`, `y`, `width`, `height` (`i32`) |
| `Size` | `width`, `height` |
| `Insets` | `top`, `right`, `bottom`, `left`: space kept free at each edge |

`rect`, `size` and `insets` build them; `uniform(n)` is the same inset on
every edge and `symmetric(vertical, horizontal)` one per axis. `right` and
`bottom` give the first column and row past a rectangle, `isEmpty` is true
for a zero or negative size, `contains(area, x, y)` tests a pixel,
`intersect(a, b)` is the overlap (empty when there is none) and
`inset(area, insets)` shrinks a rectangle, never below a size of 0.

## Alignment

`Align` is where a child goes along one axis: `start` (left or top),
`center`, `end`, or `fill` (stretched to the space). An `Alignment` has one
for each axis; `alignment(horizontal, vertical)` builds one, and
`topLeft`, `topCenter`, `topRight`, `centerLeft`, `centered`,
`centerRight`, `bottomLeft`, `bottomCenter`, `bottomRight` and `stretch`
name the usual ones.

`place(outer, size, alignment)` is where a child of `size` goes inside
`outer`. The child keeps its size (except along a `fill` axis) even when it
does not fit; a centered child that is too large overflows both ends
equally (one pixel more at the start when the overflow is odd), and the
caller decides whether to clip it with `intersect`.

## Bands, containers and stacks

`takeTop(&area, n)`, `takeBottom`, `takeLeft` and `takeRight` cut a band of
`n` pixels (at most what is there, never negative) off one edge of `area`,
return it and leave the rest in `area`.

A `Container` holds one child: `container(bounds, padding, alignment)`,
`content(&box)` is the area inside the padding and `placeIn(&box, size)`
the child's rectangle in it.

A `Stack` lays children out one after another along an `Axis`
(`horizontal` or `vertical`) with `spacing` between them, each aligned
across the axis: `stack(area, axis, spacing, cross)`, then
`next(&stack, size)` for each child. `used` and `count` say how much of
the axis is taken; children past the end still get a rectangle, outside the
area.

## Screen

`screen(width, height, safe)` is a whole surface: its `bounds`, the `safe`
insets the system covers, and the `free` area not reserved yet (`bounds`
inside `safe`). `reserveTop(&screen, height)` and `reserveBottom` take a bar
of `height` content pixels from the free area and return a `Band`:
`content` is the bar's part clear of the safe insets, for its children, and
`area` is what to paint as its background. The first bar at an edge covers
that edge's safe inset too (its background goes behind the status bar), and
`area` always spans the full width.

## Drawing

`fillRect(pixels, width, height, stride, area, color)` blends a 0xAARRGGBB
color (straight alpha) over the part of `area` inside a buffer of
0xAARRGGBB pixels: alpha = (255 × a + 127) / 255, each channel
(color × alpha + under × (255 − alpha) + 127) / 255, result opaque. That is
the `text` shader's arithmetic at full coverage, and on the GPU
`text.fill` in `std/src/gpu/text.mlx` draws the same rectangle
(the shader with no glyphs and every pixel starting fully covered);
`tests/263_vulkan_text_runtime.mlx` checks the two pixel for pixel.

On Android, the safe insets are the space `std.android.reservedInsets`
reserves: the status and navigation bars for an app that is not fullscreen,
nothing for a fullscreen one (see [android.md](android.md#reserved-space)).
Every component is laid out in `screen.free`.
`examples/vulkan-android` lays out its frame this way: only the
background is filled into the reserved bands (`takeTop`/`takeBottom`/`takeLeft`/
`takeRight` of the bounds), and the label goes at the top center of
`screen.free`, clipped to it with `text.drawIn`.

## Canvas and text

`std.ui.canvas` draws in premultiplied ARGB: `clear`, `fillRect`,
`fillRoundedRect`, `strokeRoundedRect` (smooth corners, the coverage of
`ui.roundedCoverage`), `drawImage`/`drawImageRect` (`std.png` images,
bilinear) and `setOpacity` (what is drawn fades). A `Canvas` is pixels, or
with `device` a `std.ui.gpu_canvas.Device`: then every call is a command
the `paint` compute shader draws, the same pixels as the CPU
(`std.ui.gpu_upload` takes images and glyph atlases to the GPU).
`std.ui.text` loads a font (`loadText`, `loadMonoText`: the usual places
on Linux desktops and on Android), `measure`s and `drawText`s;
`drawCells` draws a character to a cell of a grid, each cut to its cell
(a terminal's).

On the CPU the pixel loops go by rows: an opaque fill stores words and
copies blocks (`storePixels`), a translucent fill, a row of a glyph's
coverage (`coverSpan`) and a scaled image mix a pixel's four channels in
64-bit words, with nothing divided and nothing called for a pixel; what
is off the canvas is cut away once, before the rows. `over(under, color,
coverage)` says what a pixel becomes, and every loop gives what calling
it pixel by pixel would (`tests/470_canvas_loops_runtime.mlx` compares
them with such loops, bit for bit). `tools/draw-bench` times them on a
canvas in memory.

What runs every frame takes none of the compiler's value arena, which a
window's loop gives back only where it turns (`std.turns`): a call that
took some made every frame larger. Text keeps what its drawing works in
(a row's coverage, what the colour gave over a pixel) in its `Text`, a
terminal's frame its row of cells, the rows' sums and a run's
characters in its `std.ui.terminal.View`, and the file chooser a row's
note in its `Chooser`; an image is scaled 256 columns at a time (three
arrays of 1 KiB, what a function's frame takes); `view.region`,
`view.pushClip` and `ui.next` hand rectangles on without a variable
given another value, and `std.ui.scheme.glass` (which `theme.at`, the
look an app takes every frame, calls with the desktop's colours) hands
on the scheme it reads without a scheme variable. drawText and
drawCells took 4128 bytes of the arena a call, `drawImageRect` 6 KiB, a
widget 16 bytes, a terminal's frame 20 KiB and a KiB a row drawn,
`theme.at` 48 bytes (`tests/525_std_drawing_arena_runtime.mlx` measures
each with `std.turns` and compares what is drawn, and the colours, with
the code it replaced).

## Frames in part

A window's frame costs what it changes. A `std.ui.host` app that draws
every frame whole says nothing: its frame is compared with the one
before (the other of the panel's two buffers still holds it), and the
rectangle that differs is what the compositor is told changed
(`wl_surface.damage`): a clock's digits, an icon under the pointer. An
app that keeps what it drew calls `host.keepFrames(host, true)`; its draw
then finds the frame before in the canvas whenever `host.kept` says so
(not for the first frame, after a resize, or when the GPU draws), draws
only what changed and names it with `host.damage`, or says
`host.unchanged` (no frame goes out). An app that draws parts only now
and then (Nebula while a stroke is painted) says before each frame which
it will be: off again, the frame is drawn whole into the other buffer and
compared as before, where a whole frame drawn into the kept one would be
all damage. An app whose pixels something else writes (the graphics card
a browser's page) says `host.later(host, true)` from its draw, before it
has drawn: the frame waits, and no buffer changes, until the app says
`false`, which draws it. `std.ui.terminal.update` is a draw of parts: it keeps
what each cell shows, draws the cells that changed, moves rows of
pixels for text that scrolled, and returns the rectangle
(`tests/471_terminal_cells_runtime.mlx`). The screen under it,
`std.terminal`, moves its cells by blocks when lines scroll or
characters are put in and taken out (a scrolled line: about 2 µs on 80 x
24 cells); `tests/1012_terminal_moves_runtime.mlx` holds every such move
against a screen the test keeps a cell at a time, and the history the
lines leave into. With `MLX_FRAMES_SAY=1` in the
environment every frame is said in a line on the program's errors
(`frame: org.mlx.terminal 652x396 drawn in 153 us, changed 16x16 at
110,22`), and kepler says what it composed for it. With
`MLX_LOOP_SAY=1` a window says one line when its loop ends: the longest
time the loop was away from its wait (its handlers and draws between
two looks at the events), the sum and the number of turns (`loop:
longest away from its events 41466 us, in all 7910649 us in 336 turns`).
That longest time is what a window that stands still is measured by.
`std.ui.glyphs` has the small marks widgets use (check mark, arrows,
chevron, cross, dot, magnifier, plus). `std.ui.vector` draws shapes
smooth (anti-aliased) into an image: paths of lines and quadratic and
cubic curves filled by their coverage (the signed-area accumulation
`std.truetype` draws glyphs with), rectangles, rounded rectangles and
their outlines, ellipses, rings, arcs and lines with round ends, painted
in a colour (`paint`) or cut out (`erase`); the desktop's symbols are
drawn with it once at their size and then drawn as images.

## Widgets

`std.ui.view` is the context widgets draw in (`Ui`: the canvas, a
`std.ui.theme.Theme`, three fonts, the pointer, focus). Widgets are
functions called every frame between `view.begin` and `view.end`; each
draws itself and names its rectangle with an id (`view.id("save")`,
`view.idOf(list, row)`, or the app's own numbers). What is under the
pointer comes from those rectangles (the last named lies on top, cut to
`pushClip`), so the app tests nothing against its layout:

```mlx
view.begin(&context, &canvas)
if controls.button(&context, view.id("save"), area, "Save", controls.BUTTON_PRIMARY, true) { save() }
if controls.checkRow(&context, view.id("names"), row, "Names", state) { toggle() }
const redraw = view.end(&context)          // true: draw again

// From the platform's events:
if view.pointerMove(&context, x, y) { redraw() }
const pressed = view.pointerButton(&context, true)   // the id under the pointer
const clicked = view.pointerButton(&context, false)  // the id clicked, kept for its widget
```

A click is kept until the widget of its id takes it (the widget returns
true) on the next frame; `view.end` says to draw again then. An app with
its own input handling can use the ids returned by `pointerButton`, or
`view.hitAt`, instead (MLX Observatory uses its hit codes + 1 as ids).
When what a click starts must happen before the next frame (control
records the keys typed right after a click on a hotkey row), the event
handler runs the frame once on `view.layoutCanvas()` (a 0 x 0 canvas: the
widgets take the click, nothing is drawn). With `projects/desktop/shared/
panel.mlx`, a draw that sets `panel.dirty` (when `view.end` says so) gets
the next frame.

| Module | Widgets |
| --- | --- |
| `std.ui.controls` | `button` (plain, normal, primary; disabled), `smallButton`, `toggleButton`, `iconButton`, `miniButton` (a small button in a row), `menuButton` (opens a list), `splitButton` (an action and an arrow for its list), `closeButton` (round, a cross), `chevronButton` (back, forward), `link` (underlined under the pointer), `chip` (a small button in a line of text), `crumb` (a step of a path), `swatch` (a colour to choose), `valueRow` (a row with a value box at its right, such as a key binding being recorded), `checkBox`/`checkRow`/`checkRowIn` (on, off, mixed; a colour of its own), `radioRow`, `switchToggle`/`switchRow` (a settings row), `slider` (a value dragged or clicked along, or turned with the wheel; the Sound and Display pages of [`projects/desktop/settings`](../../projects/desktop/settings/page.mlx)), `heading` (a section that folds), `segment` (a choice), `pill`, `progress`, `sparkline`, labels |
| `std.ui.field` | a one-line text field: `Field` (text of any length in a block of `std.heap` that grows with it, wiped when given up; `init`, `clear`, `wipe`, `deinit`; caret, selection), `fieldKey` (typing, Backspace/Delete by character or word, arrows, Home/End, Shift selecting, Ctrl+A, Enter, Escape), `textField` (drawn, a click places the caret; without the focus it shows the text's start), `notedField` (a note at its right, such as a count, and a text colour of its own) |
| `std.ui.scroll` | `Scroll` (offset, content, view), the wheel over an area, `bar` (drag the thumb, page by a click), `indicator` (the same as a thin bar over the content, without a track), `mark`s on the bar, the rows in view |
| `std.ui.lists` | list and side bar rows (lit, chosen, indent, note, room for an icon), `rowBackground` and `part` (a row the app fills, whose parts have ids of their own), `columnHeader` (a sortable column's title), a fold arrow, a divider |
| `std.ui.tabs` | a tab bar: tabs with a cross that closes them, a dot for unsaved changes |
| `std.ui.popup` | a popup's frame (it takes the pointer from what is under it), menu items and separators, tooltips, wrapped text |
| `std.ui.theme` | colours and sizes: `dark()` (the desktop apps), `light()`, `at(lightness)` between them, `mix` |
| `std.ui.appearance` | the desktop's colour scheme (`appearance.conf`, followed through inotify, gliding when switched): every panel keeps one, `std.ui.host.lightness` gives it |
| `std.ui.keys` | keys as widgets take them: Linux input codes and modifier bits on every platform |
| `std.ui.app` | what a platform gives a std.ui app: the events (pointer, buttons, wheel, keys, configured, closed, tick; drags and drops where there are any), `Draw` and `Handler`, and `feed` (a pointer event to the widgets) |
| `std.ui.host` | the platform itself, one API for all: a Wayland window on Linux, a NativeActivity on Android (see Platforms) |

## Platforms

A std.ui app is a `Draw` and a `Handler` (`std.ui.app`) over the app's
own state; the platform calls them. `std.ui.host` is the platform: the
compiler takes `std/src/ui/host.linux.mlx` for Linux targets and
`std/src/ui/host.android.mlx` for `--target=aarch64-android` (see
`std.platform`), and both have the same functions, so one source builds
for both. A program has both entries; the other platform's does nothing:

```mlx
const host = @import("std.ui.host")

pub fn main(arguments: [][*]const u8) -> !void {
    const state = newState()     // its std.ui.view.Ui, theme, fonts
    state.*.host = host.create(options(), @ptrCast(*anyopaque, state), draw, onEvent).?
    host.offerGpu(state.*.host)   // draw on the GPU where Vulkan works
    try host.open(state.*.host, arguments)
    try host.run(state.*.host)
}

export fn ANativeActivity_onCreate(activity: usize, saved_state: usize, saved_state_size: usize) -> void {
    const state = newState()
    state.*.host = host.create(options(), @ptrCast(*anyopaque, state), draw, onEvent).?
    const opened = host.openActivity(state.*.host, activity, saved_state, saved_state_size)
}
```

`create` only allocates, so the app has its host before the first event.
`offerGpu`, before `open`, asks for the GPU canvas: the app then draws on
the GPU when a Vulkan device works (`MLX_CANVAS=cpu` still keeps it on the
CPU). An app that does not call it draws on the CPU and links none of the
GPU's opening (`std.ui.gpu_canvas.offer` makes `open` reachable, and
without it the compiler leaves `std.vulkan` out): on Linux no Vulkan
driver path and not the system's dynamic linker that loads Mesa's
drivers, so the program is static, as every program is on brixOS (where
`std.vulkan.system` has no C function). Nebula, which composes its canvas
pixel by pixel, is such an app. A program on `std.ui.wayland.panel`
itself asks with `panel.offerGpu()` before `connect`; on Android the
activity always looks for Vulkan.
The app asks the platform through the host: `redraw`, `setTick`,
`width`/`height`, `insets` (the system bars' space), `scale` (pixels per
logical pixel), `screen` (a `std.ui.app.Screen`: the output's size and the
part of it the desktop leaves to windows, in logical pixels; all 0 until
the compositor has described an output, on Android the window's size), `typed` and `modifiers` (the current key; `thirdLevel`:
the key types its third level, AltGr's, and the keyboard leaves Control
and Alt out of `modifiers` for it), `modifiersOfKey` (the modifiers any
key holds in the keymap's layout in use, Right Alt Alt on US and AltGr
on most others, Caps Lock Control under ctrl:nocaps), `wheelPixels`,
`showKeyboard`/`hideKeyboard`, `home` (where its files are),
`environmentValue`, `log`; what only a desktop has (`setTitle`,
`setBlur`, `setFullscreen` after `open`, `showPointer`, `acceptDrops`, `startDrag`)
does nothing on a phone.

The system clipboard goes through the host too. An app sets it with
`beginClipboard`, one `addClipboard(mime, data)` for each type other apps
may ask for, then `publishClipboard`; the host keeps the bytes and serves
them whenever another app reads. `clipboardHas(mime)` and
`readClipboard(mime)` see whichever app set it last (on Linux another
client's bytes come through a pipe, a second at most per part),
`clipboardIsOurs` says whether that was this app, and `clearClipboard`
empties it. On Linux this is `wl_data_device`'s selection
(`std.ui.wayland.panel_clipboard`); a phone has no system clipboard yet,
so there an app's own copy is all there is. polaris puts copied files
up as `x-special/gnome-copied-files`, `text/uri-list` (with
`application/x-kde-cutselection` for a cut) and the paths as text, and
pastes any of these from other apps. The primary selection, the text last
selected that a middle click pastes, is `setPrimary(text)` and
`readPrimary()` (`std.ui.wayland.panel_primary` on
`zwp_primary_selection_device_v1`, offered as UTF-8 text; nothing on a
phone): vector sets it to what is selected and pastes it on a
middle click.

| Platform | Drawn by | Input |
| --- | --- | --- |
| Linux (`std.ui.wayland.panel`) | the GPU (linux-dmabuf or shared memory) when the app offered it (`offerGpu`), else the CPU | pointer, wheel, keyboard (`std.xkb`), drag and drop |
| Android | the GPU (`std.ui.gpu_canvas` into a `VK_KHR_android_surface` swapchain, frames by `AChoreographer`), the CPU into the locked window without Vulkan | the finger is the left button; dragged past a slop it scrolls (`EVENT_WHEEL`, no click), held still it is the right button; keys (a hardware or the on-screen keyboard) as Linux codes; `$HOME` is the app's `internalDataPath` |

```mlx
fn onEvent(context: *anyopaque, kind: u32, a: u32, b: i32) -> void {
    if app.pressing(kind, a, b) { layOut(context) }   // widgets where they are now
    if app.feed(&state.*.ui, kind, a, b) == app.FEED_CLICK { layOut(context) }   // taken now
}

fn layOut(context: *anyopaque) -> void {
    var nowhere = view.layoutCanvas()
    draw(context, &nowhere)
}
```

Laid out before a press, the widgets are where the app's state puts them
even when the press comes before the first frame (a platform may deliver
it then) or after a change not drawn yet.

On Wayland the window opens at `Options.width`/`height` unless the
desktop gives less room: a desktop that sends `xdg_toplevel`'s
`configure_bounds` (xdg_wm_base version 4; brixOS's desktop sends the
screen without its bars) leaves the first size at most that. A program's
own least size (`Options.minWidth`/`minHeight`, through
`std.ui.wayland.panel.openWindowAtLeast`) stays the floor: under smaller
bounds the window opens at that, not below it. Without one, the least size
the window asks for is the size it opens at (`openWindow`); when the
bounds cut that, the least size is lowered to the new size and sent
again, so the desktop does not hold the window above the room there is.

`examples/android/widgets.mlx` is a settings screen of switch rows, a
check row, segments and a button, from one source on Android and on the
desktop; control is one on Wayland.

## Work beside the window

What takes long (a directory read, a picture decoded, a search) runs in
tasks beside the window's loop, and the loop takes what they made:
`std.ui.work` and `std.task`'s `Works` and `Work(T)`
([`memory-and-concurrency.md`](memory-and-concurrency.md), "Work beside a
loop", has the example and the rules).

```mlx
const work = @import("std.ui.work")

work.attend(state.*.host, state.*.works.wake())   // once: EVENT_WORK from here on
...
if kind == app.EVENT_WORK { /* take from each Work(T) while it has a value, then its takeEnd() */ }
if kind == app.EVENT_CLOSED { work.close(state.*.host, state.*.works.wake()) }
```

`EVENT_WORK` (`std.ui.app`) comes when work posted something or ended;
many posts before the loop wakes are one event. The loop sleeps as it
did, on one handle more, and only in a program that attends: the hosts
know nothing of tasks (`watchWork` takes two functions and a token), and
`std.ui.work` is the one module of std.ui that imports `std.task`. The
loop asks before each wait what to wait on, so works that were closed by
their own `close` and spawned on again are attended still, and works
nothing was spawned on cost a call a turn and no descriptor. The state
that holds the works stays where it is (on the heap, as the state of
every std.ui program) until `work.close`, which a window that goes
calls before its state does.

On Android std has no threads: a body runs within the call that spawns
it, and the host asks after each event it hands the app, so the same
program takes its values in the same handler. A state that holds owners
(`task.Works`, an `std.owned.List`) cannot give `state.*.host` to
Android's `redraw`, which hands it on to the system (`MLX-E6007`);
`examples/work/main.mlx` is therefore the desktop's.

`tools/check_ui_work.sh` runs `examples/work/main.mlx` in a window under
the Wayland test host: some nine hundred names reach the loop in parts,
works closed by their own `close` deliver the next reading too, clicks
that ask again show the newest reading alone, and a window closed while
its work waits in the kernel for a minute ends at once.

The file manager (`projects/desktop/files`) works on files this way.
Copying, moving, trashing, deleting, putting back and emptying the trash
are requests to `projects/desktop/shared/transfers.mlx`: one runs at a
time as a pool task over std.fs's trees in steps, those handed in
meanwhile wait in their order, and the status bar says how far the
running one is ("Copying 3 of 12, 2400 files, 1.2 GB") beside a Cancel
button. A copy is a pool task and not a Safe Thread: `task.Works` runs
pool tasks, a thread needs a `Scope` that a handler cannot hold open,
and one request at a time holds one of the pool's threads while it
waits for the disk. Cancel and a closing window end the request at its
next step (a file, or 4 MiB of a large one): the item it was at is
removed at the target, the items done stay, and a move has removed
nothing at the source that is not whole at the target. What failed is
said in the same words as before, when the request has ended; the folder
is read again then. The window's state holds the jobs (plain
bookkeeping); the works and the task's place are a variable of
`changes.mlx`, because a struct that holds a place of work is held to
the ownership rules in every function that touches it.
`tests/1001_file_jobs_runtime.mlx` runs the requests without a window
(order, second names, stopping, closing, moves, failures, the trash);
`tools/check_files_work.sh` runs the file manager in a window on a
folder of 40,000 files: pasted twice at once, cancelled, cut and pasted,
and closed during the copy.

The dock (`projects/desktop/dock/jobs.mlx`) hands what is dropped on a
pinned folder, on its stack or on the trash, and Empty Trash, to the same
requests: a drop returns at once, the folder or the trash carries a bar
under its icon while its request runs (filled as far as the dropped
paths are done), its menu has Cancel then, and the dock's lines about a
drop ("orbit: moved to the trash", "orbit: dropped into ...") are
written when the request has ended. A panel attends works with
`panel.watchWork`, as std.ui's host does for a window.

Both make the pictures of files the same way
(`projects/desktop/shared/thumbs.mlx`, the freedesktop thumbnail cache):
a picture without a thumbnail is queued, and one pool task makes the
queued ones as a batch, one after the other, posting each. The app gets
EVENT_WORK, looks its pictures up again and draws; no tick asks for
them (the file manager's tick stays at 250 ms, the dock's at a second).
One picture is decoded at a time in the whole program, and a PNG whose
header claims more than 40 megapixels is not decoded at all, so a folder
of 12-megapixel pictures holds one of them in memory (48 MB of pixels),
not as many as there are processors. When the folder shown changes, the
batch ends after the picture it is at and the new folder's pictures are
the next batch. The work was a child process before (fork, wait4 and a
priority set by a Linux call number); it is a task now, on both
systems. A thumbnail and a mark of failure get the time of the file as
the task found it, not the time they were written at, so a file that is
replaced while the task reads it is newer than what was made of it and
is asked for again. `tests/1003_thumbs_task_runtime.mlx` runs it without
a window: made and read back from the cache, the marks of failure, the
large picture not decoded, a batch ended by a changed folder, a picture
replaced while it is read, the works closed on a batch.

The file manager reads the folder it shows the same way
(`projects/filemanager-shared/reading.mlx`): a pool task reads the
directory and asks every entry what it is, and posts the records in
parts. A folder being opened shows its first 256 entries at once and the
rest as it comes, every 100 ms, each time in the order the folder is
sorted by; a folder read again (it changed, F5, after a paste) keeps what
it shows until the new reading is whole, then has its selection and its
cursor back by name and is scrolled where it was (the names are taken
when the new list arrives, so what was clicked meanwhile is what stays
selected). Asking again ends the
reading before. What makes or renames an entry says which name to select
when the reading brings it (`folder.selectWhenRead`). While something
points at entries by their place (a press, the menu, renaming) the parts
wait. `tests/1004_folder_reading_runtime.mlx` runs the reading without a
window: whole and in parts, what each entry is, a path that is no
folder, asked again during a reading, the works closed during one.

## A window on a thread of its own

`host.run` is the loop of a program's first thread. A program whose
first thread belongs to something else that must not wait for a window
(Voyager's: WebCore runs there, and a page's script can compute for
seconds) runs the window's loop on a Safe Thread of `std.thread` with
`host.runBeside`:

```mlx
const result = try task.scope(u32) |s| {
    const shown = try s.thread(u32, thread.Options.named("window")) {
        // create, open, then:
        try host.runBeside(state.host)
        return 0
    }
    // ... the first thread's own work ...
    return try shown.join()
}
```

The host is created, opened, run and closed on that one thread; nothing
of it is touched from another. `runBeside` is the same loop as `run`
(events, the tick, `watchDescriptor`, `later`, the kept frame and its
damage) without what belongs to the process's first thread: the turns'
bookkeeping of `std.turns` and the leak watch stay with the first
thread's loop, the thread's own turns are counted by `std.thread`. It
draws on the CPU into the compositor's shared buffers: the graphics
card's path keeps its state for one thread, so a window that was offered
the card (`offerGpu`) is refused with a line on standard error, and
`runBeside` returns an error. What the two threads say to each other goes through
`std.sync` (channels, `Shared`, atomic words) and a wake the loop watches
(`std.task.wake`'s `make`, `raise`, `clear`, and `waits` for
`watchDescriptor`); the compiler refuses a variable both would reach
(`MLX-E7008`). Android has no threads in std; `runBeside` does nothing
there.

`examples/beside/main.mlx` is the smallest such program, and
`tools/check_ui_beside.sh` runs it under the Wayland test host: the
window answers the pointer and a new size while the first thread
computes for two seconds, with `MLX_THREAD_CHECK=1`, and the thread
report names nothing shared, for Linux and for brixOS.

## Tests

`tests/284_ui_widgets_runtime.mlx` drives the widgets on a CPU canvas as
a platform does (hover, clicks, a press let go elsewhere, a popup over a
button, check rows, switches, segments, a row whose parts take their own
clicks, a split button, a disabled back button, a crumb, a link, a
swatch, a value row, a column header, a thin indicator, events through
`std.ui.app.feed`, a text field edited by keys, a list scrolled by the
wheel and by its bar, a tab closed, clipping, wrapping).
`tests/412_ui_chooser_runtime.mlx` drives `std.ui.chooser` without a window
(places, the path field, Tab completion, the last folder kept).
`tests/409_ui_field_long_runtime.mlx` edits a text field of 4 KB and more
(set, typed into the middle, grown past 8 KB, selected, deleted), draws it
scrolled so the caret at its end is in view, places the caret by a click
and a drag in the scrolled text, and wipes and frees its block.
`tools/check_ui_bounds.sh` opens `examples/android/widgets.mlx` (no
least size of its own) under `tools/wayland-test-host` with bounds larger
than it, shorter, smaller both ways and none, and checks the size it
opens at and the least sizes it asks for (the host logs each
`set_min_size`).
`tools/emulate_android_app.py` runs `examples/android/widgets.mlx` against
a model of Android (Unicorn), drawn by a mock Vulkan driver and again on
the CPU, and taps a switch row and a segment and drags over a row.
`tests/264_ui_layout_runtime.mlx` covers the geometry, every alignment
(including children that do not fit), bands, containers, stacks, a screen
with safe insets and reserved top and bottom bars, and `fillRect`'s
blending and clipping. The Files app's parts have their own:
`tests/288_filemanager_responsive_ui_runtime.mlx` holds its one layout
for Wayland and Android to its breakpoints (a sidebar or rail on wide
screens, a drawer on compact ones, Search and the sidebar toggle always
reachable, density scaling sizes but not the breakpoint);
`tests/1002_filemanager_visible_range_runtime.mlx` holds the range of
items a drawing visits (`firstVisible`, from the scroll position, to the
first item below the content) to what a walk over every item finds;
`tests/289_canvas_mobile_buffer_runtime.mlx` draws into a padded
RGBA_8888 buffer at its row stride, swapping red and blue only there and
never writing the padding; `tests/285_filemanager_trash_runtime.mlx`
makes the trash's folders under `XDG_DATA_HOME`.
