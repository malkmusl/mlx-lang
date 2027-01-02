# Voyager

Voyager is the web browser of the Mlx desktop. Its engine is WebKit
2.54.1 on this repository's own port of it, PlatformMlx
([`projects/webkit/PORT.md`](../webkit/PORT.md)): WebCore, JavaScriptCore
and Skia compiled from WebKit's release as it is, with the port's own
files beside them, and built with nothing but this repository's
toolchain: mlx-cc compiles the C and C++, mlx-ar archives, the Mlx
compiler's linker links, and it runs on mlxlibc and mlxlibcpp, not on
glibc. Its window is Mlx ([`voyager.mlx`](voyager.mlx), std.ui's widgets
on the Wayland compositor), the engine's side is
[`engine.cpp`](engine.cpp). WebKit is the bootstrap: Voyager's own
engine, Lattice (WebKit translated to Mlx, then reshaped), comes later.

![A tour of Voyager: voyager://about; an address typed into the address
field loads a page of text, an image and a form; a new tab with a long
page scrolled by the wheel, another with planets on their orbits (CSS
animations on the compositor thread); the sidebar folded and opened;
the desktop switched to dark: the toolbar fades and the page follows in
its own dark design, then a page without one is painted dark; a download
with the progress ring round the toolbar's button and the popover
filling up to Done; voyager://version.](screenshots/tour.gif)

The pictures are of Voyager on the desktop's compositor, with the pages
of [`demo/`](demo/) served from this machine (and, in two of them, real
sites). [`tools/voyager_screenshots.sh`](../../tools/voyager_screenshots.sh)
takes them again (see [Pictures](#pictures)).

## Tabs and the sidebar

<table>
<tr>
<td width="50%"><img src="screenshots/tabs-light.png" alt="Four tabs in the sidebar, the first shown"><br>
<b>Tabs.</b> Each tab is a WebCore page of its own; the sidebar lists
them with their titles, a pulsing dot while one loads, its close button
and a row for a new tab. Tabs behind keep running.</td>
<td width="50%"><img src="screenshots/sidebar-folded.png" alt="The sidebar folded to a strip of initials, an animation shown"><br>
<b>The sidebar folded.</b> Ctrl+Shift+B (or the toolbar's first button)
folds it to a strip of the tabs' initials and opens it again, gliding
both ways.</td>
</tr>
</table>

A tab a page opens (`window.open`, a `target=_blank` link) is shown at
once; a link opened with the middle button or Ctrl+click stays behind.
Closing the last tab closes the window.

## The window

The window opens 1440 by 900, smaller where the desktop leaves it less,
and the next time at the size it was last given (maximized, the size it
had before): `window = 1680x1000` in `~/.config/mlx/voyager.conf`
(`--size WIDTHxHEIGHT` asks for one size this once). Where it is too
narrow to leave a page 1000 pixels beside the open sidebar, the sidebar
starts folded.

A page is told a desktop browser's window from its first script on: the
first page is loaded when the compositor has given the window its size
(its connection is made and the machine's fonts are listed meanwhile),
`innerWidth` is the page's, `outerWidth` the window's, `screen.width`
and `screen.availWidth` the output's and the part of it the desktop
leaves to windows (std.ui.host's `screen`), a press's `screenX` its place
in the window (no program is told where on the screen its window is), and
the pointer is a mouse (`hover`, `pointer: fine`). Sites that send what is narrow or touched to
their pages for telephones so send Voyager their desktop's
([`projects/webkit/PORT.md`](../webkit/PORT.md), "What a page is told of
its window"; `tools/check_voyager.sh`, part 28). The pictures on this
page are of a window of 960 by 640 (`tools/voyager_screenshots.sh`).

What WebKit's own browsers switch on for their pages is on in Voyager
as far as the port has it: pictures with `loading=lazy` are fetched as
they come near the window, `visualViewport`, `navigator.sendBeacon`,
`navigator.permissions`, `CompressionStream`, WebKit's site quirks
(PORT.md lists what is still missing beside Epiphany: service workers,
notifications, Web Audio, VP9 among them).

Scrolling and CSS animations of `transform` and `opacity` run on the
compositor thread (PORT.md, M8): the wheel moves the page's layers without
painting it again on the main thread, and the animation above turns at
the display's rate (the tour shows both).

## The whole screen

A page can have all of the screen: `element.requestFullscreen` and a
video's own button (`webkitEnterFullscreen`) take Voyager's toolbar and
sidebar away and have the compositor give the window the screen. A line
at the top says for three seconds how to leave: Escape (the page does
not get the key). F11, another or a new tab, Ctrl+L, a page that is left
and the page's own `document.exitFullscreen` end it too, as does a
compositor that takes the screen back. The pointer's arrow goes after
three seconds at rest and is there again when it moves.

F11 by itself gives any page the screen; Ctrl+L brings the toolbar and
the sidebar for as long as the address field has the keys, and F11 ends
it. The page is told only when the window has its new size, so what it
lays out for the whole screen is drawn once, in the right size
(`tools/check_voyager_fullscreen.sh`).

## Threads

The window has a thread of its own. What a page does (a script that
computes, a long layout, a picture decoded) is done on the process's
first thread, where WebCore has always run; the window, with everything
of Voyager's the user sees but the pages, runs on a second one and
waits for the first for nothing. While a page is busy the toolbar, the
sidebar, the tabs, the address field, the downloads' popover and the
window's size and close button answer as ever, a new tab is there at
once (empty until the engine has heard of it), the wheel scrolls the
page and the boxes in it, and the frames the compositor's thread makes
without the main one (that scrolling, CSS animations of `transform` and
`opacity`, a video's pictures) are shown. What the user asks of the page
meanwhile (a click, a key, an address) waits in its order and happens
when the page is back; of a run of pointer motions or window sizes that
waited, the last counts. A click hits what was under the pointer when it
was made, whatever has scrolled since.

- `pilot.mlx`: the first thread. It starts the window on a Safe Thread
  (std.thread, in a scope: the compiler refuses a variable the two would
  both reach, MLX-E7008), takes the window's commands, calls the engine
  for each, turns WebCore's loop and says what changed of the tabs.
- `voyager.mlx`: the window's thread (std.ui.host's `runBeside`). It
  calls nothing of the engine's. It sleeps until the display server or
  its wake has something; by itself it looks every 15 ms after an input
  and while something is owed (commands that wait, a tab that loads, the
  caret in the address field), and ten times a second at rest.
- `link.mlx`: what passes between them, all of it std.sync: commands
  and news (channels of plain messages, their texts as frozen bytes in
  channels beside them), the frame the window wants and what it got,
  the wheel, a few atomic words, and a wake for each side
  (std.task.wake: an event counter on Linux, a native stream on brixOS).
- `engine.cpp` has two threads of WebKit's own beside the first: one
  copies the shown tab's newest composited frame into the window's
  buffer whenever the window draws, one gives the wheel's steps to the
  page's scrolling thread. Neither asks the first for anything.
  ([`projects/webkit/PORT.md`](../webkit/PORT.md), "Voyager's threads".)

A page that does not take the window's commands for a second is said
not to answer: the window's title gets "(does not answer)" until it
does. Closing the window always ends Voyager: what the user had still
asked for is done, a script that has not come back after a second is
ended, with no other of the pages' run after it, and after four seconds
(a page held by something else than a script) the process ends without
the page.

What the window does wait for is the picture: a draw needs the page's
frame, a copy of a few milliseconds. When it has not come after a
second (a graphics card that hangs), the window goes on without:
it can be closed, its toolbar is drawn again when the frame is there.

Ctrl+C asks the page for its selection and does not wait for it: a
Ctrl+V right after it, in the page or in the address field, pastes what
that copy took, whenever the page says it (in the address field the
keys typed after it wait behind it).

What the wheel still asks the page for: a page with a wheel listener that
may prevent the scrolling has 0.4 s to say so for the first step of a
turn of the wheel (as in Firefox), and is scrolled if it does not; a list
box, a page's zoom with Ctrl held and a page before its first picture are
the first thread's to scroll. What scrolls into view while the page
computes is painted when it is back: a wheel turned far shows the page's
ground until then.

Not yet: a page
that asks with `confirm`, `prompt` or before it is left still asks on
the main thread; with `--no-compositing` (no compositor thread) the
window waits for the page as before. A tab the window opens has an id
of the window's own in the trace (1048576 and up).

`tools/check_voyager_threads.sh` (the compiler's thread report: nothing
shared, Linux and brixOS; a copy with a shared word is refused) and
`tools/check_voyager.sh`, part 30 (hang.html: a script of six seconds,
and one that never ends under a window that is closed);
`tools/check_voyager_window.sh` (the same played hard, with the thread
runtime's checks on: folds, keys and clicks over a page that computes,
a storm of tabs and sizes, the window closed at any moment, a click right
before and right after the wheel, a real wheel turned over such a page
and how many pictures a second were seen of it, keys in a page, a box and
an iframe: [`tests/ruler.html`](tests/ruler.html), whose every pixel says
which part of which scroller it is).

## The address field

<table>
<tr>
<td width="50%"><img src="screenshots/long-url.png" alt="The address field focused, a long URL selected with its end in view"><br>
<b>The address field</b> (std.ui.field) holds an address of any length,
scrolled to the caret: Ctrl+L or a click selects all of it, so typing
replaces it.</td>
<td width="50%"><img src="screenshots/wikipedia.png" alt="Wikipedia's article on WebKit, with Example Domain and Hacker News in the sidebar"><br>
<b>A real site.</b> Wikipedia's article on WebKit over HTTPS (std.tls),
with example.com and Hacker News in the tabs behind.</td>
</tr>
</table>

Enter loads what the field says; an address without a scheme is
`http://`, and `about:about` and `about:version` lead to Voyager's own
pages. Escape gives the keys back to the page. Ctrl+C, Ctrl+X and Ctrl+V
in the field, and Ctrl+C and Ctrl+V in the page, use the compositor's
clipboard.

## Light, dark and forced dark

<table>
<tr>
<td width="50%"><img src="screenshots/about-light.png" alt="voyager://about on a light desktop"><br>
<b>Light.</b> The toolbar and the sidebar are drawn in std.ui.theme's
look for the desktop's colour scheme.</td>
<td width="50%"><img src="screenshots/about-dark.png" alt="voyager://about on a dark desktop"><br>
<b>Dark.</b> The same on a dark desktop: Voyager's pages have a dark
design of their own.</td>
</tr>
<tr>
<td><img src="screenshots/tabs-dark.png" alt="A page with its own dark design, on a dark desktop"><br>
<b>A page's own dark design.</b> On a dark desktop pages get
<code>prefers-color-scheme: dark</code>; this one has a dark design and
is shown in it.</td>
<td><img src="screenshots/forced-dark.png" alt="A page without a dark design, painted dark"><br>
<b>Automatic dark.</b> What a page has light all the same is painted
dark by the engine: by what each thing is, its hues kept, photos as they
are.</td>
</tr>
<tr>
<td><img src="screenshots/hn-forced-dark.png" alt="Hacker News in forced dark"><br>
<b>Forced dark on a real site:</b> Hacker News, which has no dark design.</td>
<td></td>
</tr>
</table>

The scheme is the desktop's (std.ui.appearance:
`~/.config/mlx/appearance.conf`, which the Settings app and the top bar
write; `MLX_COLOR_SCHEME=dark|light` overrides it). Switched while
Voyager runs, the toolbar fades to it and the pages follow at once,
without a reload. On a light desktop pages are shown as they are.

When something in a page was darkened, a moon stands right of the
address. A click shows this site as it is (the moon is then an outline),
another darkens it again; Voyager remembers it. Ctrl+Shift+D does so for
all sites. Both are kept in `~/.config/mlx/voyager.conf`, which can be
written by hand as well:

```
force-dark = on

[force-dark]
example.org = off
```

A line holds for the hosts under its name too (`wiki.example.org`), the
longest name deciding; `file` stands for pages from files.

The same pages on a light and on a dark desktop, six of the engine's own
test pages (`projects/webkit/tests/dark`), none of which has a dark design:

<table>
<tr>
<td width="50%"><img src="screenshots/pair-shop-light.png" alt="A shop, on a light desktop"></td>
<td width="50%"><img src="screenshots/pair-shop-dark.png" alt="A shop, on a dark desktop"></td>
</tr>
<tr><td colspan="2"><b>A shop.</b> The paper turns dark, the cards stay a step above it, the pale banner keeps its warmth and the button its orange; the black logo is lifted, the photo is untouched, and the loaves lose their white paper.</td></tr>
<tr>
<td width="50%"><img src="screenshots/pair-above-light.png" alt="What lies above, on a light desktop"></td>
<td width="50%"><img src="screenshots/pair-above-dark.png" alt="What lies above, on a dark desktop"></td>
</tr>
<tr><td colspan="2"><b>What lies above.</b> A search field and a card on a photo turn dark and the photo does not; a menu and a dialog stand a little lighter than the page they float over; white buttons on a strong colour stay white.</td></tr>
<tr>
<td width="50%"><img src="screenshots/pair-sections-light.png" alt="Sections, buttons, badges, on a light desktop"></td>
<td width="50%"><img src="screenshots/pair-sections-dark.png" alt="Sections, buttons, badges, on a dark desktop"></td>
</tr>
<tr><td colspan="2"><b>Sections, buttons, badges.</b> Dark sections and strong buttons stay with their words, white cards stay above their grey ground, a shadow stays a shadow.</td></tr>
<tr>
<td width="50%"><img src="screenshots/pair-pictures-light.png" alt="Pictures that are drawings, on a light desktop"></td>
<td width="50%"><img src="screenshots/pair-pictures-dark.png" alt="Pictures that are drawings, on a dark desktop"></td>
</tr>
<tr><td colspan="2"><b>Pictures that are drawings.</b> Tiles keep their pattern, signs and logos their hue, words in a picture lose its white, and the colours a bag comes in are shown as they are.</td></tr>
<tr>
<td width="50%"><img src="screenshots/pair-poster-light.png" alt="A poster, on a light desktop"></td>
<td width="50%"><img src="screenshots/pair-poster-dark.png" alt="A poster, on a dark desktop"></td>
</tr>
<tr><td colspan="2"><b>A poster.</b> A large strong colour is deepened instead of glaring, black words on it turn light, and both buttons keep their look.</td></tr>
<tr>
<td width="50%"><img src="screenshots/pair-colours-light.png" alt="Colours that are the content, on a light desktop"></td>
<td width="50%"><img src="screenshots/pair-colours-dark.png" alt="Colours that are the content, on a dark desktop"></td>
</tr>
<tr><td colspan="2"><b>Colours that are the content.</b> Swatches, a palette and a colour picker are left alone; only the page round them is dark.</td></tr>
</table>

## Ads and trackers

Ads and trackers are blocked from the first start on. What a list names is
not loaded (scripts, pictures, frames, `fetch`, WebSockets, pings, and where
a load is sent on to), a frame or a picture that was not loaded leaves no
hole, a window for an ad is not opened, and what a list says is an ad in the
page itself is not shown.

The two are blocked apart. At the toolbar's right end the shield says how
many ads of the page were blocked, the crossed out eye how many trackers. A
click on one leaves this site alone in that (the button is then an outline)
and loads the page again, another blocks there again; Ctrl+Shift+A does so
for the ads of all sites, Ctrl+Shift+P for their trackers. A site that asks
for its ads (bild.de goes to a page of its own that says so) is for the
shield's click, one whose sign-in by way of another site fails for the
eye's. All of it is kept in `~/.config/mlx/voyager.conf`, as for the dark
pages above:

```
block-ads = on
block-trackers = on
block-lists = https://easylist.to/easylist/easylist.txt https://example.org/mine.txt
tracker-lists = https://easylist.to/easylist/easyprivacy.txt

[block-ads]
example.org = off

[block-trackers]
example.net = off
```

The lists are in Adblock Plus' format. Without `block-lists` those of the ads
are EasyList and EasyList Germany, without `tracker-lists` those of the
trackers EasyPrivacy (all three https://easylist.to) and AdGuard's list of
the names by which links say who followed them; together some 120,000 rules
for loads and 28,000 for what is shown. They are not part of Voyager: it
fetches them at its first start and every four days, without cookies, and
keeps them in its profile (`~/.local/share/voyager/filters`). Until they are
there, 48 well-known servers of both kinds are blocked. `own.txt` in that
directory is for rules of your own.

What no list can name is taken from trackers too, on every site whose
trackers are blocked:

- **Another site embedded in a page does not know you from elsewhere.** What
  it keeps (cookies, `localStorage`) it has for that page's site alone: the
  same button of a network on two newspapers sees two strangers. Gone to by
  itself, it has all its own.
- **It hears the page's site, not its address** (`Referer`,
  `document.referrer`), and that you do not want to be followed
  (`Sec-GPC: 1`, `navigator.globalPrivacyControl`). An `<a ping>` is not
  sent.
- **Links to another site are made plain**: names like `fbclid`, `gclid` and
  `utm_source` are taken out, and the stops that only note who went where
  (google.com/url, facebook.com/l.php, youtube.com/redirect and others:
  `links.mlx`) are left out, in an address you type or paste too, and in one
  that a server sends the page on to. A link within one site is left as it
  is, and so is a page that a site sends on to itself. Pages that look at the
  address for your sake, or ask whether you want to go on, are not left out.
- **The machine is harder to tell from others**: the screen is as large as
  the page, and a canvas that is read back has a little noise, the same on
  one site until Voyager ends. Not on Google's pages, whose sign-in and
  documents it disturbs.

On every site, whether its trackers are blocked or not: connections, both
caches, `sessionStorage` and databases are apart for each site, `SameSite`
cookies go only where they belong, and a page's script does not see or write
over an `HttpOnly` cookie.

Not covered: a tracker behind a name of the site's own that no list has (its
CNAME is not followed; EasyPrivacy names many), sites that send you through
their own address and keep a cookie there, fonts and WebGL as marks of the
machine, and your IP address. Other open tabs of a site are as they were
until they are loaded again.

Left out of a list (586 of the three lists' rules): those that are regular
expressions, those that need a script, a style of their own or a selector no
style sheet has (`#?#`), and those with an option Voyager does not know. What
is left answers as another blocker does that reads the same lists
(Ghostery's, asked 53,000 loads and 4,200 pages on 2027-01-01; that one has
no `$genericblock`). YouTube's ads come from the hosts its films do, so no rule names them:
Voyager takes them out of what the page is told of a film, before its
script reads it (`blocklists.mlx`). That is made for YouTube's pages as they
are now, and ends when they say it otherwise.

Reading the lists takes some 40 ms on a thread of its own at the start, a
question 5 to 10 µs, the style sheet for all pages 10 ms once. `filters.mlx`
reads the rules and answers, `filter.h` is the engine's half, the port's
`MlxPrivacy.h` what a protected page gets
(`tools/check_voyager_filters.sh`). WebKit's own extensions are no part of
this engine: they live in the process around it that Voyager does without.

## Form controls in the port's theme

<table>
<tr>
<td width="50%"><img src="screenshots/form-dark.png" alt="Text fields, a select, check boxes, radio buttons, a slider, a meter, a progress bar, a text area and buttons, dark"><br>
<b>Form controls</b> are drawn by the port's theme
(<code>RenderThemeMlx.cpp</code>, <code>ControlFactoryMlx.cpp</code> in
<a href="../webkit/port">projects/webkit/port</a>) in std.ui.theme's
palettes, dark here on a page that allows both schemes.</td>
<td width="50%">The theme draws text fields, search fields, selects,
check boxes, radio buttons, sliders, number fields, meters, progress
bars, text areas and buttons in the look of the desktop's own apps
(std.ui.theme's colours and accent), light or dark: the first page of
the tour has the light ones.</td>
</tr>
</table>

## Downloads

<table>
<tr>
<td width="50%"><img src="screenshots/downloads-popover.png" alt="The downloads popover: one download with its progress, one done"><br>
<b>Downloads</b> are shown as Safari shows them: a button at the
toolbar's right end, with a progress ring round it while anything
downloads; its popover lists them, the newest first, with progress
and time left, then the size and Done.</td>
<td width="50%"></td>
</tr>
</table>

Downloads go to the desktop's download folder (`XDG_DOWNLOAD_DIR`,
`user-dirs.dirs`, else `~/Downloads`). In the popover a running download
can be stopped, a paused one resumed or cancelled, a finished one shown in
its folder (the desktop's Files) or opened with a double click; Clear takes
the finished ones off the list, their files stay. The list is kept in the
profile, so a restart finds it; `voyager://downloads` is the whole list.

## The file chooser

<table>
<tr>
<td width="50%"><img src="screenshots/chooser.png" alt="The file chooser over a page, a home folder listed with its places"><br>
<b>The file chooser.</b> A page's <code>&lt;input type=file&gt;</code>
opens std.ui.chooser over the page, with the places, a path field
that completes with Tab, and the folder it was last used in.</td>
<td width="50%"></td>
</tr>
</table>

## Internal pages

<table>
<tr>
<td width="50%"><img src="screenshots/version.png" alt="voyager://version: the versions of Voyager, the engine and the libraries"><br>
<b>voyager://version</b> (or <code>about:version</code>): Voyager's
version, the engine's, every library in the build (each of them this
repository's), the toolchain, the commit, the user agent and where the
profile and the cache are.</td>
<td width="50%"><img src="screenshots/about-light.png" alt="voyager://about"><br>
<b>voyager://about</b> (or <code>about:about</code>), the page Voyager
starts with: its icon, version and engine, and how pages are composed.</td>
</tr>
</table>

| Page | What it shows |
| --- | --- |
| `voyager://` | the index of Voyager's pages |
| `voyager://about` | Voyager, its version and engine, and what composes pages and paints their tiles now: the graphics card or the processor, and why |
| `voyager://version` | everything about this build, as `chrome://version` |
| `voyager://downloads` | the downloads, with the popover's actions |
| `voyager://gpu` | how pages are composed and what a frame cost the last times one moved (below) |

An unknown `voyager://` page is a 404 page. The pages are made by
[`pages.mlx`](pages.mlx), in the theme's light and dark colours.

## The user agent

```
Mozilla/5.0 (X11; Linux x86_64) Voyager/0.1 (WebKit 2.54.1; Wayland) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/60.5 Safari/605.1.15
```

WebKit's compatibility string as its GLib ports build it, with Voyager's
product right after the platform, as Ladybird puts its own, and a comment
naming the engine and the window system (PORT.md, "The user agent").
`navigator.userAgent` and the requests' `User-Agent` header are the same.

## Keys

| Keys | What they do |
| --- | --- |
| Ctrl+T | a new tab, the address field taking the keys |
| Ctrl+W | close the tab shown (the last one closes the window) |
| Ctrl+Tab, Ctrl+Shift+Tab | the next tab, the one before |
| Ctrl+1 … Ctrl+8, Ctrl+9 | that tab, the last tab |
| Ctrl+L | the address field, all of it selected |
| Enter, Escape (in the field) | load the address; give the keys back to the page |
| Ctrl+Shift+B | fold or open the sidebar |
| Ctrl+Shift+D | on a dark desktop: darken light pages, or show all as they are |
| Ctrl+Shift+A | block ads, or none on any site |
| Ctrl+Shift+P | block trackers, or none on any site |
| Alt+Left, Alt+Right | back, forward |
| Ctrl+C, Ctrl+V | copy, paste (the compositor's clipboard; Ctrl+X too in the address field) |
| Middle click, Ctrl+click on a link | open it in a tab behind |
| Page Up, Page Down, Space, arrows, Home, End | the page's, or the box's or the frame's that was clicked: a page, a line, the beginning, the end |
| Escape (popover open) | close the downloads popover |
| F11 | the page over the whole screen, and back |
| Escape (a page over the whole screen) | leave it |

## Building and running

```
./mlx build webkit-mlx-voyager       mlx-out/webkit/mlx/bin/voyager (and libvoyager.so)
voyager [--font FILE]... [--size WIDTHxHEIGHT] [--profile DIR] [--no-compositing] [--compositing=card|gpu|cpu] [FILE|URL]
```

With no file or address Voyager opens its start page, `voyager://about`
(the desktop starts it that way: `Exec=voyager %u`, the `%u` dropped
when there is nothing to open).
Pages are composed on the graphics card: by its graphics (`gpu`: ANGLE on
Vulkan) where they are to be had, else by its compute kernels (`card`, the
way the desktop's programs draw), else on the CPU; `--compositing` asks for
one, and `VOYAGER_TRACE=1` says which it became and why
([`projects/webkit/PORT.md`](../webkit/PORT.md), "Compositing on the card
without a graphics ring").
What a frame costs, for a test on the real machine: scroll a page, open
`voyager://gpu` in another tab (Ctrl+T) and look at it, or take a photograph
of it. A row there is three seconds in which a page moved, or the last one
or two before another tab was shown (ten frames and more; the last twelve
rows are kept, those of Voyager's own pages are left out), with the page's
site; marked in it is what took longest over a frame: the page's update on
the main thread, its tiles' painting, the compositor or the card. Below the
rows is the newest one in full. With `VOYAGER_TRACE=1` each such span, and
each with fewer frames, is a line on standard error too:

    voyager: gpu: composed by the graphics card (..., our own driver), tiles
    painted by the processor and uploaded; www.example.org, 3.0 s: fps 26.3
    (79 frames), shown 13.0, at most 161 ms apart; a frame: update 20.1
    tiles 4.2 flush 0.9 compose 2.7 wait 0.0 ms; a frame taken: 5.44 ms,
    there 7.55 ms after it was asked for, given to the card in 1.14 and
    drawn and copied by it 4.97 ms later (13.81 MB); our driver a frame: 1.0
    submits 10905 words 237 draws 0.7 passes 977 copies 9.02 MB, in the
    card's submit 0.31 ms, 1.5 waits 2.26 ms, no room 0 times

(A news page scrolled by a script on the development machine, the card a
model that takes 2.5 ms a submit: MLX_VULKAN_CARD=host.)

In the line's order: which path composes and who paints the tiles; the site;
frames composed a second, those the window showed, and the longest time
between two of them (a second and more is a page at rest); the mean of a
page's update on the main thread (style, layout, recording), of an update's
wait for its tiles' painting, of the compositor taking the layers' changes
and uploading tiles (flush), of composing, of the wait for the frame's
pixels; how long taking a frame held the window's thread (where the card
needs more than 8 ms it is not waited for), how long after the window's
asking it was there, and of a frame on the card the time ANGLE's work was
given to it and the time until the card had drawn the frame and copied it
into the window's buffer; then what our Vulkan driver counted a frame
(submits and their words, draws, render passes, copy packets and megabytes
copied by the card, uploads and the window's frame together, the time in the
card's submit, which is the kernel's check of the stream, the waits for the
card and their time, and submits the card had no room for at first). The
driver's part is missing with another driver; on the processor's path the
card's part is missing too. The sums are the process's, so what a tab behind
composes is in the shown one's row (a tab that is not shown composes
nothing).
The page also shows `ANGLE_FEATURE_OVERRIDES_*`,
`MLX_COMPOSITING` and `MLX_PAINTING` of the environment when they are set
(ANGLE obeys the first two after everything the port asks of it).
`MLX_PAINTING=gpu` is a trial: the tiles painted by the card too on our
own driver, which is not the default there (projects/webkit/PORT.md); the
line and the page then say "tiles painted by the graphics card".
`VOYAGER_BLOCK_ADS=0` switches the blocker of ads off for a run,
`VOYAGER_BLOCK_TRACKERS=0` that of trackers, whatever `voyager.conf` says;
what is off asks no list's server.

`VOYAGER_TRACE=1` says on standard error what Voyager does, among it
each page's end: `voyager: tab N loaded: URL TITLE`, or `voyager: tab N
failed: URL (DOMAIN CODE: WHY)`, why as the network layer says it
(`org.mlx.network 3: The secure connection failed: certificate: unknown
authority (GTS Root R1)`; std.http.client's tlsReason for a TLS
handshake), and the pages' console as WebKit writes it to the
system's console: `URL:LINE:COLUMN: CONSOLE ERROR TEXT` for a script's
`console.error` (every argument), `CONSOLE JS ERROR` for an exception no
script caught or a promise rejected with no handler, `CONSOLE SECURITY`
and `CONSOLE NETWORK` for what CSP and the loader warn of.

The build compiles WebKit's sources (it takes a while the first time;
[`projects/webkit/README.md`](../webkit/README.md) says how many jobs
memory allows). Voyager runs on any Wayland compositor, the desktop's
own among them. Its profile (local storage, IndexedDB, cookies, the
downloads' list) is `~/.local/share/voyager`, its HTTP cache
`~/.cache/voyager`; `--profile DIR` puts both elsewhere.
It trusts the system's CA bundle (`/etc/ssl/certs/ca-certificates.crt`
on Linux, `/system/settings/certificates` on brixOS: std.platform's
`CA_CERTIFICATES`; brixOS's is Mozilla's roots for websites,
projects/brix/settings/certificates); `MLXWEB_CA_FILE=PATH` adds the certificates of a PEM
bundle to them. https and wss go through the system's HTTP proxy by
CONNECT when there is one: `https_proxy` (or `HTTPS_PROXY`,
`http://[user:password@]host:port`) and `no_proxy`'s hosts direct, on
brixOS `/system/settings/proxy` (lines `https URL` and `none LIST`) first
with the environment over it (std.http.proxy); http goes direct.
`MLX_NETWORK_TRACE=1` says on standard error which proxy it is.

`libvoyager.so` installs `std.crash` from its `DT_INIT`, before the
engine starts and installs its JIT signal handlers. Fatal faults are
reported on standard error and saved in Mlx's crash log, independently
of whether mlxlibc's loader installed a reporter.
`tests/crash.mlx`, linked with `--library` pointing to `libvoyager.so`,
deliberately faults inside the library without installing a handler in
the executable. It must exit 139, name `voyager_open_file` on standard
error and write `$XDG_STATE_HOME/mlx/crashes.log` (or the default state
directory), with either the system loader or mlxlibc.

`tools/install_compositor_session.sh` installs Voyager with the desktop
when it is built: `voyager` in `PREFIX/bin/mlx`, its desktop entry
(`org.mlx.voyager.desktop`, which the launcher lists; it takes `http`,
`https` and HTML files) and its icon.

`tools/check_voyager.sh` checks it on the compositor under
`tools/wayland-test-host`: pages, input, tabs, the scheme and forced
dark, internal pages, the profile, downloads, the file chooser,
composited scrolling and animations.

## Pictures

`tools/voyager_screenshots.sh [directory]` takes the pictures above again
(into `screenshots/` unless told otherwise). It needs Voyager built and
Python with Pillow; it builds only the compositor, the test host and
`tools/http-test-server`, which serves [`demo/`](demo/) (and its own
`/download/slow`, 2 MB over eight seconds, for the downloads) and, for
the pairs, [`projects/webkit/tests/dark`](../webkit/tests/dark). Each
scenario runs Voyager on the nested compositor under
`tools/wayland-test-host`, as `tools/check_voyager.sh` does: a script of
waits, keys, pointer moves and clicks, and `shot`s of the frames shown,
with the desktop's scheme set in a temporary `appearance.conf` (rewritten
while the tour runs for its switch to dark) or `MLX_COLOR_SCHEME`. The
tour is a `shot` every 100 ms (250 ms while the download comes in, shown
at twice the speed), made 800 pixels wide as they come; Pillow turns the
frames into PNGs and the tour into a GIF with one palette for all its
frames. It takes about four minutes.

The frames a page shows, counted by what the window commits and not by
`requestAnimationFrame`: the test host's script command `times FILE`
writes a line `MS HASH` for every frame Voyager commits (the monotonic
clock's milliseconds and a hash of every 16th pixel of every 16th row: a
frame that shows nothing new has the hash of the one before), and
`scroll N` plays real wheel events. With `MLX_TRACE_COMPOSITOR=2` Voyager
writes the time line of its frame chain (tick, update, tiles, the
compositor's frame, the window's take, wheel events), which
`tools/voyager_chain.py LOG` turns into the table of who waited for whom
(projects/webkit/PORT.md, "The frame chain"). How a page scrolls as it is
seen: the test host's `roll VALUE COUNT EVERY` turns a real wheel by the
clock, `times FILE` and `rows FILE` keep every picture's time and rows,
and `tools/scroll_seen.py TIMES ROWS` reads from them the scrolled
pictures a second, the gaps between them and the time from a step to its
picture (`--chain LOG` from the time line, where a picture says nothing); `MLX_FRAME_CHAIN=serial` is
the chain's order before, to compare with, and `MLX_SCROLLING=main`
takes a page's scrolling tree away (every step of a wheel on the main
thread, as it was; with the tree, the default, the scrolling thread moves
the layers and their frame is composed without the page: PORT.md,
"Scrolling without the page"). `MLX_TEST_WHEEL=AFTER,STEPS,EVERY,DELTA[,X,Y[,TAKE[,BARE]]]`
turns a wheel over the first page and takes its frames from a thread of
the engine's own, as a window on its own thread would, and says what came
of it ("test wheel: ..."): [`tests/threadscroll.html`](tests/threadscroll.html),
a page scrolled while its script runs, is checked with it (what the page
does is in its address: `?spin`, `?hang`, `?frame`, `?listen`, `?smooth`,
`?again`; its first lines say what each is). `tools/check_voyager_driver.sh`
turns that wheel while the graphics card is lost.
`tools/check_voyager.sh` plays a wheel over
[`tests/wheel.html`](tests/wheel.html), whose listener may prevent the
scrolling: the first step of a wheel's sequence is the page's, the rest
scroll at once. Three more scenarios hold what a page making its next
update while the last is painted could break:
[`tests/busy.html`](tests/busy.html) on displays of 120 and 240 frames a
second (a page with a busy main thread never stands still, and no update
of it runs over a frame that the window could still draw),
[`tests/beside.html`](tests/beside.html) (a page beside a video that
plays: no old pixels stay) and
[`tests/webgllate.html`](tests/webgllate.html) (a canvas drawn by WebGL
outside of the page's updates: no half drawn state is seen).

`VOYAGER_SCREENSHOTS_WEB=1` adds the pictures of real sites
(`wikipedia.png`, `hn-forced-dark.png`; Voyager's environment is the
script's, so `MLXWEB_CA_FILE` reaches it). `VOYAGER_SHOTS_ONLY=tour`
(or `light`, `dark`, `pairs`, `chooser`, `downloads`, `web`) runs one
scenario; `VOYAGER=PROGRAM` takes another Voyager than the built one;
`KEEP_WORK=1` keeps the frames and the logs.
