# Nebula

Nebula is the painting program of the Mlx desktop: layers, brushes,
selections, filters, transforms and the file formats painters use, in one
program written in Mlx on `std` alone. The same sources build one
standalone executable for each system: `nebula` for Linux, and
`--target=x86_64-brixos` for brixOS, where it runs on the native
interface (its bundle is
[`projects/desktop/apps/Nebula.app`](../desktop/apps/Nebula.app/app.ini),
id `org.mlx.nebula`, the program brixOS opens pictures with).

![Painting: strokes of the freehand brush, a rectangle and an ellipse;
the colour wheel, the brush's options and the layers on the
right](screenshots/painting.png)

<table>
<tr>
<td width="50%"><img src="screenshots/filter-menu.png" alt="The Filter menu open over a stroke"><br>
<b>Menus.</b> The header's menus come from the actions' tables; the
filters are grouped as their registry groups them.</td>
<td width="50%"><img src="screenshots/german-selection.png" alt="The German interface with an elliptic selection being made"><br>
<b>German.</b> Every text is English and German (the locale, or the
setting); here the elliptic selection with its marching ants.</td>
</tr>
</table>

![Nebula on brixOS under QEMU: started from the launcher, its window
fitted to the 1280 x 800 screen, four strokes painted with the mouse; the top
bar and the dock show it with its icon](screenshots/brixos.png)

The picture above is brixOS's desktop in QEMU (1280 x 800). The others
are frames of `nebula --script` (no window; see
[Scripts](#scripts)). In a window on the desktop the bars and dockers are
the desktop's glass, as its other apps are; a script's picture has no
alpha, so it does not show that.

## What is there

- **Engine** ([`core/`](core/)): images of layers in 64 x 64 tiles that
  share memory until written (a copy is free, undo is the tiles kept);
  paint, group, fill, filter, clone, vector and file layers and masks;
  130 blend modes; the projection redrawn only where something changed;
  filters, the projection and transforms made as jobs of 256 x 256 pixels
  (a claim of new tiles, `core/device.mlx`) on several processors at once
  (`std.task`); a
  history of named steps; selections as masks (combine, grow, shrink,
  feather, border); transforms (free, perspective, warp, cage, liquify,
  mesh); flood and enclose fill; gradients; palettes; a rasterizer for
  paths.
- **Brushes** ([`brush/`](brush/)): tips (automatic and predefined),
  sensors and curves for 24 options, smoothing and stabilizer, and the
  engines: pixel, eraser, smudge, clone, filter, deform, quick, sketch,
  spray, hairy, shape, particle, hatching, curve, grid, dyna.
- **Filters** ([`filters/`](filters/)): adjustments (levels, curves, HSV,
  colour balance, ...), blurs, sharpening and noise reduction, edges and
  emboss, artistic, map, gradient map, palettize; generators (noise,
  patterns, gradients).
- **Window** ([`ui/`](ui/), [`app/`](app/)): header, brush options bar,
  toolbox, document tabs, status bar, dock areas with tabbed dockers
  (colour, palette, tool options, brush presets, layers, history,
  overview, channels, histogram, grid, timeline), dialogs and a file
  dialog of its own, shortcuts and settings kept in
  `~/.config/mlx/nebula.conf`.
- **Tools** ([`tools/`](tools/)): brushes, shapes, selections, move,
  transform, crop, fills, gradient, colour sampler, smart patch, text,
  zoom, pan, measure, view rotation, assistants.
  Mirroring and the quarter and half turns
  ([`core/transform.mlx`](core/transform.mlx)) make a layer of many
  tiles block by block by tasks, like the other transforms: a 4000 x
  3000 layer in 37 to 89 ms where it took 91 to 251 (28 to 48 ms of
  processor time over all threads where one thread took 54 to 125).
- **Files** ([`io/`](io/)): PNG, JPEG, WebP, BMP, TGA, PNM, QOI read and
  written; ORA, KRA, PSD, GIF and TIFF. PNG (and with it the layers of
  ORA and KRA) and TIFF's Deflate strips are filtered and compressed by
  tasks in blocks of 128 KiB (`std.flate.blocks`): of the processor time
  of saving a 4000 x 3000 picture, a quarter to a third is left in the
  window's thread (PNG 5.1 s to 1.5 s, ORA 9.1 s to 2.8 s, KRA 5.0 s to
  1.9 s, TIFF 3.9 s to 1.2 s; the rest runs on the other processors).
  Files are written and read beside the window
  ([`app/jobs.mlx`](app/jobs.mlx), tasks of `std.task`): Save, Export,
  the autosave, Open and Revert return at once and the window goes on.
  A save writes a copy of the document as it was when it was asked for
  ([`core/snapshot.mlx`](core/snapshot.mlx): the layers' maps of tiles
  and no pixels; a tile painted on meanwhile is one tile more, 16 KiB,
  while the file is written), so a person paints on, and the document
  counts as saved as of that copy. The status bar says "Saving NAME… 40 %"
  or "Opening NAME…" with a Cancel beside it. The file is whole or as it
  was: written as `NAME.new`, then put in its place, also when the disk
  fills, the save is cancelled or the program ends. One file is written
  at a time, in the order asked (a file is read while another is
  written, but one and the same file is read after the writings asked for
  before and written after the readings); what a task ends with goes to
  the document it was asked for and to no other that has its place since;
  a save stops an autosave being written;
  Close and Quit wait for a document's file and ask when it was painted
  on since; a file that could not be written says so and keeps its
  document open and changed. With a 4000 x 3000 image of four layers of
  noise (a 56 MB ORA; on a machine busy with other work) the window's
  loop stood 37 to 52 s at Save, 8 to 11 s at Export to PNG, 9 to 13 s
  at an autosave and 1.4 to 1.8 s at Open; it now stands 3 to 12 ms at
  the asking (the copy: 1.4 to 5.9 ms in the mean, no tile more) and 2 ms
  when the read image comes, and the file is there after 25 to 53 s of
  painting on. The program's memory peak is the same (490 to 494 MB). Not beside the window yet: recovering autosaves
  at the start, and a reading is not stopped inside a decoder.
  An ORA or KRA file
  holds the picture of the whole as a second PNG as large as the image
  (`mergedimage.png`: OpenRaster asks for it, so a saved document keeps
  it); the autosaved copies, which only Nebula reads, leave it out
  (`SaveOptions.composite`): a copy of the same picture takes 0.8 s of
  the window's thread and 2.4 s of all processors where it took 3.8 to
  5.1 s, and is half as large.
- **Animation** ([`core/animation.mlx`](core/animation.mlx)): keys on
  layers, holds, onion skin, PNG sequence export; KRA keeps the keys.

## Building and running

    ./mlx --quiet projects/nebula/main.mlx -o nebula
    ./mlx --quiet --target=x86_64-brixos projects/nebula/main.mlx -o nebula-brixos
    ./nebula

`./mlx build` builds it with the desktop (`mlx-out/bin/nebula`) and puts
it into the brixOS image as Nebula.app. Nebula draws on the CPU (it says
`nebula: drawing on the cpu`): it never asks std.ui for the GPU canvas,
so neither build links a Vulkan driver path, and both are static
programs that need no C library: no interpreter, no shared library
(`tools/check_nebula.sh` holds them to that).

## Tests

    projects/nebula/test.sh            # all; or test.sh 01 32 ... by number
    tools/check_nebula.sh              # the tests, both builds, a script, a window
    tools/check_brix_nebula.sh         # on brixOS itself, booted in QEMU

Every test is a program `tests/NN_name.mlx` that exits 13 when all is
well, built for Linux and for brixOS and run here. 08_claim and
09_spread do the jobs of a claim on four threads: the pixels are those of
one thread. `tools/check_nebula.sh`
also plays a script without a window and drives the program in a window
under `tools/wayland-test-host`: the canvas shows, a stroke paints,
Ctrl+Z takes it back. `tools/check_brix_nebula.sh` boots brixOS's desktop
with Nebula.app in QEMU and does the same there: started from the
launcher, its window on the screen, a stroke with QEMU's mouse, Ctrl+Z.

## Scripts

`nebula --script FILE` plays input without a window, one step a line:
`size W H`, `new W H RRGGBB`, `color RRGGBB`, `tool KEY`, `drag X0 Y0 X1 Y1
[STEPS]`, `click X Y`, `key Ctrl+Z`, `type TEXT`, `action KEY`, `wait MS`,
`german`, `expect X Y AARRGGBB`, `expect-note TEXT`, `shot FILE.png` and
more ([`app/script.mlx`](app/script.mlx) lists them). The pictures above
are made so.

## To do

Nebula is not finished. What is known to be open:

- [x] **The tests are green again** (54 of 54 with mlx4 0.1.2219, for
      Linux and brixOS). 50_kit builds for brixOS (the limit below is not
      met any more). 56_filedialog did not crash: it ended with 139 =
      check 130 + 9, the dialog's rounded corners over the window's glass
      (translucent); the test checks the pixels its shape covers.
      57_chrome: the history shares its panel with the layers, which are
      in front (the test clicks its tab), and the bars are glass
      (translucent, not opaque). 63_tools_transform: Control of Ctrl+Z stayed held for
      the next press when no key event followed its release, so a press
      picked "the layer under the pointer" (app/loop.mlx now takes the
      keys held at every pointer event; check 179). Keys held as the
      keyboard leaves the window are forgotten there: std.ui (the leave
      says nothing of them; the next enter says them again) and the
      script's keyboard (check 255; `tools/check_nebula.sh` turns the
      wheel after a leave with Control down). The test finds window
      pixels and marks as the canvas draws them (with the canvas's middle
      on half a pixel an image pixel's middle is the border of two window
      pixels). 67_docker_color: the palette's arrow keys bring the chosen
      row into view, the export proposes a file's name ("Sky/Sea" was a
      path; DEL is a dash too, check 244), and the test clicks the colour
      tab where the narrower dock shows it. 57's bars and docks are held
      to at least the glass's cover (nothing around the canvas clearer
      than the glass).
- [x] **The canvas on whole pixels.** An area or an image of odd size
      put the view's middle on half a window pixel: at 100 % a window
      pixel's middle was the border between two image pixels, and what the
      pointer touched (a hard 1-pixel brush, a pick, a fill) went by
      rounding. Now, where image pixels can lie on window pixels (the view
      not turned, at a whole zoom or a whole fraction of one),
      viewport.middle moves the middle by less than half a pixel so that
      they do; the canvas view, its overlays and the tools all go by it.
      A zoom at the pointer keeps the image pixel under it at 1 and more
      (of the two whole places next to the exact one, the nearer, unless
      only the other keeps the pixel), and exactly the point at any other
      zoom; turning keeps the point while turned and the pixel when it
      comes upright. Aligned, image and window places go from the whole
      place of image point (0, 0) by whole numbers, so a border at a whole
      window place (the area's middle, where menu, keyboard and sliders
      zoom) is exact, not a hair beside it that kept the neighbouring
      pixel; a place within float noise of a half always rounds the same
      way, so a drag at 300 %, 600 % or 1200 % moves the image a pixel per
      pixel; and below 1 a zoom to another whole fraction anchors on the
      exact point, so down to 50 % and back up keeps the pixel the pointer
      was on (at 50 % a window pixel's middle is an image pixel border),
      while a zoom to one between (a wheel step to 62.5 %) or a turn keeps
      the point shown, held inside the exact point's pixel (at 50 % to a
      hair; on a border, to the rounding of whole pixels, the pixel on the
      shown point's side, never one the pointer's window pixel does not
      show; the status bar, which takes the pixel past a border, can have
      named the neighbour before). The canvas view composes aligned
      views by the same whole grid as the tools' toImage, so the image's
      last column at 50 % is drawn exactly when a click there finds the
      image. tests/51_viewport checks it over odd areas, mirrored, up and
      down the zoom steps at many pointers, round trips through the
      fractions, no-op zooms and turns at the middle for 20000 centres,
      one-pixel drags, and zooms and turns from 50 %, 33 % and 25 % for
      2000 centres and for centres whole pixels round across a half
      (checks 25-65); 53 checks the image's last column and row at 50 %
      and 25 % (241), and 53 and 65 ask for the same pixel
      under the pointer where they asked for the same point.
- [x] **Compiler: a limit near 3820 functions.** `--target=x86_64-brixos`
      refused tests/50_kit.mlx at 3821 functions or more (std/src/
      demangle.mlx:238 "return value does not match function type"). With
      mlx4 0.1.2219 the kit has 3874 and builds; which change lifted the
      limit was not looked into.
- [x] **The colour body.** A double click on the body in the colour
      docker opens it large: a dialog (Colour Body) as large as the
      window allows, at most 720 pixels of the screen a side whatever the
      scale, with a picker of its own. It starts from the docker's view
      (turn, cut, shape), picks and turns as the small one does (click,
      drag, Shift+drag), and closes on Escape, Close or a double click in
      it; the docker's body then takes the view it was left in. The
      small body is not drawn while the large one is open; the large
      one's memory is given back when it closes. At 720 a side its sharp
      picture takes 0.7 s of a core (OKLab) to 1.1 s (the sRGB cube cut),
      1 to 1.6 s when its points are made first, and holds 156 MB, 243 MB
      with a cut, most of it the points (at 1440, which twice the scale
      gave before, 2.8 to 5 s and 237 to 324 MB with the points made).
      The sharp picture (four samples a pixel, each refined) was
      drawn whole in the frame that needed it. Now the plain one (a
      sample a pixel: 6 ms at 260 x 260, 30 to 40 ms at 600 and 720) is
      shown at once and the sharp one is made in steps of 8 ms over the
      frames after (colorsolid.begin and advance); while steps are left
      the picker asks the kit for the next frame (its wakeIn, as
      dockers/timeline.mlx does: app/loop.mlx is unchanged). The sharp
      picture is there after 6 to 20 frames at 260, 29 to 94 at 600 and
      85 to 132 at 720; a step goes past its 8 ms by up to one step of
      work (9 ms at 260, 17 ms at 600, 22 ms at 720). The cubes' faces
      are where the ray meets their planes. A cube's cut face is where
      the lightness along the ray first comes down to the cut from the
      front: what of the ray is not lighter than the cut is one stretch,
      found by Newton's steps from the dot's depth (or a walk from the
      front when they find nothing), and its front end by Newton's steps
      kept between places on either side of it. Seen from below at a
      slant a ray can go below the cut and come up through it again
      before the back; steps only from the dot's depth then ended behind
      the face or inside the body, and showed colours up to 110 off in a
      channel from what is picked there (the sRGB cube cut at 0.6,
      turned 0.9 and tipped -0.7: 52 pixels of 200 x 200 wrong; now none
      in 120 views, cuts and cubes). OKLab's body is searched along the
      ray as before, but the search no longer misses faces seen at a
      slant and thin edges, nor the far side of a fold behind a dot of
      the near side (its steps behind the dot no longer double), and a
      sample no dot covers between dots far apart is
      searched from the depth of the dots on either side (6 samples at
      most). Against what pickAt picks (a march along each ray), every
      third pixel of 27 views of OKLab's body at 200 x 200: before this
      work up to 80 pixels of a view were more than 8 off in a channel,
      up to 255; now at most one, up to 23. Holes in OKLab's body (a
      transparent pixel with the eight round it opaque): none at 260 or
      720 (1 and 10 before; the last one at 720 went with the black tip's
      points). CPU time of one sharp render, before this
      work and now (best of 5 with the points kept, a load of 1 to 2.5 on
      4 cores): at 260 x 260 OKLab 140 and 91 ms, cut at 0.6 134 and 61,
      the sRGB cube 66 and 40, cut at 0.6 934 and 156, the linear cube
      273 and 75; at 600 x 600 OKLab 773 and 487, the sRGB cube cut at
      0.6 5155 and 771. The switch between OKLab and sRGB moves every
      colour to its place in the other in 250 ms (eased), plain on the
      way, sharp at its end; a click on the way turns it back from where
      it is. Tests: 38 checks 11, 12, 14 to 18 (the steps start with the
      plain picture and end with the one render() makes; seen() while
      the dots are drawn; the planes against the faces searched along
      the ray: inside the body within 1 of 255 in a channel, at its edge
      within 2; a switch at 0 and at 1 is each shape exactly; what is
      shown is what is picked, within 2 for the sRGB cube cut and seen
      from below, within 8 at a fold of OKLab's body; no holes) and
      39_colorbody (in the docker: the steps and the wake, the Shift
      pick, the cut that follows the colour, the switch, the large view,
      at twice the scale too); every new check failed with its own number
      on code broken on purpose. screenshots/colorsolid.gif is test 38's
      demonstration (NEBULA_SHOTS: 72 frames, 70 ms each),
      colorsolid-docker.png test 39's picture of the docker, cut to it.
- [ ] **The colour body on the GPU.** Not written. It waits for a GPU it
      can run and be tested on: on brixOS the kernel lists no compute
      ring, so vkCreateDevice is refused; QEMU, where brixOS is tested,
      has no card; and the compute shader compiler has no floats, no
      `break` and no calls, which the search along the ray needs. On
      Linux the Vulkan compute path works only on the host's card model.
- [x] **OKLab's black tip.** The sharp OKLab body's outline is now as
      clean at its black tip as elsewhere. The cube root put the faces'
      points far apart there (at 720 a side the first about 37 samples
      from the tip), farther than the search between dots reaches. Now
      the three faces at black have points of their own (up to 0.1 in
      the other channel, closer together towards black; 1.2 % more
      points, drawn only where OKLab is shown); nothing below 0 counts as
      inside (a millionth of light made the body round black up to 0.02
      larger, where pickAt picked black and nothing was drawn); and the
      search from the dots and pickAt's march look for a thin sliver of
      the body between two steps past different bounds of it (a wedge
      near an edge, black to blue the worst). The points after the
      faces' rows are drawn a part a step (the cut face's alone took
      14 ms in one step at 720). Against an exact reference (along a ray
      the channels are cubics), within 0.3 of the tip in 16 views:
      samples showing the ground where the body is were up to 233, 1208
      and 1976 at 260, 600 and 720, pixels more than 8 off up to 63, 340
      and 567, holes up to 1, 5 and 7; now none of each, nor anywhere in
      the picture, nor in a sweep of 224 views at 260 and 720. A sharp
      render, before and now (best of 5): OKLab 87 and 93 ms at 260, 478
      and 505 at 600; cut at 0.6 60 and 63, 321 and 333; the cubes within
      2 to 4 %; OKLab's plain picture 5 to 11 % longer (6.3 ms at 260);
      12 frames until sharp at 260 (11 before). Tests: 38 checks 19 to 23,
      and check 18 now wants no hole at 720; each failed with its own
      number on code broken on purpose. The screenshots are remade.
      Still so, as before: the last step (the whole picture shrunk again)
      takes 11 to 13 ms at 600 and 16 to 18 at 720, and opaque samples
      reach one sample past the outline.
- [x] **OKLab further.** The palette's nearest colour is the nearest in
      OKLab with a and b counted twice (color.distanceOklab2), not by
      CIE76's distance in Lab: palette.nearest, the Finder, and so
      quantize and filters/palettize.mlx without a dither. OKLab's own
      distance (a and b once) counts a step of colour near grey for less
      than the eye does: with it 88 of the 256 greys went to a coloured
      entry of the web-safe palette (a grey of 128 to 0x669999, of 10 to
      0x330000), 40 of the default palette's; counted twice no grey does,
      in the web-safe, default, Material and PC palettes, as with CIE76.
      A dither now takes the nearest in the bytes (their straight
      distance), where every dither took CIE76's before: the error that
      diffusion (Floyd-Steinberg, Atkinson) spreads and the thresholds a
      pattern adds are in the bytes, and a nearest by another distance
      moves a flat area's mean (a grey of 10 on the web-safe palette came
      out with a mean red of 14.6 under Floyd-Steinberg by OKLab, 22.3
      under Bayer's 8 x 8; by the bytes 10.0 and 10.4). So GIF's
      indices, which are dithered, go by the bytes too. A brush mixes in
      OKLab or in the bytes (Settings.mixing; "mixing = oklab" or "srgb" in a
      preset; the default, and what a preset without the key gets, is
      OKLab). In OKLab a soft edge, an opacity or a flow below 1 mixes
      the colours in OKLab: built up, Normal is blend.NORMAL_OKLAB;
      washed, the overlay's colour is raised in OKLab and the overlay
      merges as NORMAL_OKLAB. The colour smudge mixes what it picks up
      in OKLab, smearing and dulling: blue into yellow at a half is a
      sky blue (108, 171, 199), not the bytes' grey. The alpha comes out
      as in the bytes, to the bit; the colours mix premultiplied (each
      counts by its alpha), so a transparent pixel's colour does not
      count. A pixel covered wholly or not at all is what it was before.
      Painting a mask (amounts, not colours) mixes in the bytes. Tables
      keep it fast: the cone roots of the last 1024 colours, a table of
      cube roots, and 16384 mixes remembered. A soft stroke of 40
      pixels, 560 across (microseconds, before and after, the mean of 3
      runs of 40 rounds): washed 7085 and 7451 over two colours (5 %),
      7227 and 8687 over a gradient (20 %); built up 6441 and 13037
      (2.0 times), 6536 and 22161 (3.4 times; every pixel a colour of its
      own). The colour smudge in test 34's long strokes over a gradient:
      smearing about 10600 and 5700 dabs a second, dulling 23500 and
      17500.
      Tests: 19_oklab (new: color.oklab8 and the mixes against the
      formulas, the alpha to the bit, premultiplied, spans, the soft
      edge's middle pixel against an OKLab mix worked out in the test,
      covered and uncovered pixels exact, presets), 18 checks 49, 64, 65
      (a palette where the bytes and CIE76 call olive nearest to yellow
      and OKLab the pale yellow), 45 (no entry nearer by distanceOklab2),
      236 (diffusion's nearest in the bytes), 238 (the patterns keep a
      flat area's mean, greys and colours), 239 (every grey's nearest is
      a grey entry, by nearest() and in a picture), 34 checks 91 to 94
      (the smudge in OKLab, in the bytes, a translucent colour, dulling);
      every new check failed with its own number on code broken on
      purpose.
      Still in the bytes: the clone, filter and deform brushes' soft
      edges, the sketch engines' own wash, the shape tool's brushed
      outline, and median cut and k-means for palettes made from a
      picture. The brush editor has no switch for the mixing yet.
- [x] **Reviews of wave 4.** Each package (painting, shape and selection
      tools; the other tools; the actions; dockers and animation; layered
      formats and assistants; the further brush engines and the colour
      and palette dockers) was attacked, fixed and checked again by
      someone else. Each fix and each claim that had no check now has
      one that fails with its own number on code broken on purpose.
      What changed for a painter:
      - The hand zooms with Control and turns with Shift; painting snaps
        to the assistants, and the tools that place points to the grid
        and the guides; the guides show while another tool is in use;
        a crop moves the assistants; the measure belongs to its image.
      - Gestures and assistant sets are tied to an image's number, so a
        closed image's half-finished gesture or set never lands in a new
        one. The smart patch stays inside the image; shapes paint greys
        on masks.
      - Merge Down mixes the lower layer as it is shown and keeps clones
        showing what they showed; Select Opaque and Colour Range read
        what a layer shows.
      - Animated layers: transforms, Duplicate and Merge Down cover every
        frame; playback goes on whatever docker is in front; KRA keeps
        the keys, the rate and the clip, ORA and PSD say they keep only
        the frame shown.
      - KRA and ORA keep the painting assistants (open and Revert give
        them back); a save says what its format left out, an opening
        what it could not read; PSD reads ZIP channels and clipping.
      - Every engine has a built-in preset, so all 16 can be chosen;
        copies under wrap-around and mirrors are stable and exact; the
        clone brush's source is set with Control+click; the colour
        history fills (not when erasing); dyna's build-up keeps its
        opacity.
      Still open: Close All settles a busy tool only for the document in
      front; the Image menu's crop and scale do not move the assistants;
      other formats and flattening keep only an animated layer's frame
      shown; Krita's keys for filters other than HSV; clone from the
      sample cannot be reached; the fill tools do not note colours; no
      check strokes with mirror and wrap-around together.
- [x] **The window on a small screen.** It asked for 1280 x 800, more
      than a 1024 x 768 screen has. The desktop tells a new window the
      most it is to take (xdg_toplevel.configure_bounds: the screen
      without its bars), but std.ui bound xdg_wm_base at version 3 and so
      never heard it; it binds version 4 now, and a size the compositor
      leaves to the window is at most those bounds (every std.ui app's,
      on brixOS and on a Linux desktop alike). `tools/check_nebula.sh`
      opens Nebula under bounds of 1000 x 700 (tools/wayland-test-host's
      WIDTHxHEIGHT) and checks the window has that size. Not below the
      least size the window gives, though (std.ui's openWindowAtLeast
      hands it over before the first configure; the compositor holds a
      resize to it): under bounds of 640 x 400 Nebula opens at its
      720 x 480 and asks for no less (the host logs each least size). A
      window without a least size of its own goes down with the bounds,
      its least size too (`tools/check_ui_bounds.sh`). The
      compositor (projects/desktop/compositor, scene.place) placed a
      window that wide at the cascade's step and let it run past the
      screen's right edge; it moves it in now, as it already did at the
      bottom.
- [x] **Modifier keys let go.** A key's own change of the modifiers
      comes after it (Wayland's order), so app/loop.mlx takes a modifier
      key as held from its press and let go from its release, unless
      another key of it still is: both Shifts down, one let go, Shift is
      held (the shapes' square, the selection's box and the sampler held
      by Control stay; checks 163 in 61, 216 in 60, 32 in 63). What a key
      holds comes from the keymap, in the layout in use (std.ui's
      host.modifiersOfKey, any key; with us,de Right Alt is Alt in one and
      AltGr in the other, tests/536): Right Alt holds Alt on the US layout
      and none of its own as AltGr on the German, British, French and
      Swiss ones (checks 7 and 9 in 63, 158 and 159 in 54); Caps Lock made
      a Control (ctrl:nocaps) holds Control while it is down and takes the
      sampler like a Control key, as Right Alt made one (ctrl:ralt_rctrl)
      does (checks 218, 233-235 in 60); the keys that hold a modifier
      other than their names say are counted per modifier, apart from
      the one held as the keyboard came: Caps Lock's release leaves a
      Control held as the keyboard came (230-232), Caps Lock and Right
      Alt both made a Control hold it till both are let go, either first
      (236, 237), Caps Lock down as the keyboard came lets go of its
      Control at its release (238), and a repeat is no press (239). Any
      key the keymap gives a modifier counts, also one far past the
      usual keys (Fn made a Super: 536). A modifier held as the keyboard
      came (the window is told the modifier, not the key) is held until
      its own release (check 5 in 63; a Control so, the sampler stays
      over the other Control's tap, 226 in 60); what the keyboard no
      longer says is held is dropped at the next key or pointer event (a
      Control the keymap does not tell of: checks 220, 221 in 60), but
      not while a key types its third level, for which the keyboard
      leaves Control and Alt out (AltGr+E with both Controls held: 228).
      The sampler stays while any Control is held (checks 219, 229). The
      shapes tool takes Shift and Alt from the pointer's events as well.
      The menu bar's Alt tap: the other Alt going down while one is held
      is a key between, either order (checks 116, 119, 153 in 54); AltGr
      alone opens nothing (118), even where the keymap's reading says Alt
      but the keyboard says none after its press (a keymap std.xkb cannot
      read falls back to the keys' names: 166); an Alt down as the keyboard left
      (Alt+Tab) opens nothing when let go back here (156); a Right Alt
      whose release was lost is dropped at the next event (165); the tool
      sees every release, the one that opens the menu bar too. On brixOS
      the compositor drops a held key's repeated presses (the PS/2
      keyboard's typematic repeat), which kept a modifier held past the
      repeat's delay held after its release and made Caps Lock lock and
      unlock (tests/535_compositor_key_repeat_runtime.mlx, through the
      backend's own xkb.fromDevice); the kernel puts the keys of the PS/2
      keyboard and of each USB keyboard (one source each, two USB ones
      too) into one stream so that a key held on more than one goes up at
      its last release, lets go of what a keyboard no longer read held,
      and passes Pause as one unit that holds no Control (tests/538); the
      compositor reads Pause as Pause, not as Right Control let go
      (tests/539); its own Alt, Shift and Control keep a pair's modifier
      while its other key is held (tests/537).
      The palette's keys put a row's top in view in a docker shorter than
      a row (check 112 in 67).
- [x] **brixOS.** It runs there (the picture above: launcher, top bar,
      dock, painting). `tools/check_brix_nebula.sh` boots the desktop's
      image with Nebula.app in QEMU, starts it from the launcher by the
      keyboard (Super, "neb", Enter) and checks that its window is on the
      1024 x 768 screen (1020 x 642 at 2, 52), that the canvas shows the
      new image, that a stroke dragged with QEMU's mouse paints and that
      Ctrl+Z takes it back.
- [x] **The desktop's look beyond its glass.** Nebula has a header as
      Comet has (ui/header.mlx, 44 pixels at scale 1, the window's top):
      the menus' titles set into it at the left; the document's name in
      the middle with a dot in the prism's middle colour while it has
      changes and the folder it is in (the home as "~"), or the
      documents' tabs when there are two or more and they fit; New,
      Open, Undo, Redo and Save at the right; Comet's prism line along
      its bottom. Save is Comet's primary button. It takes presses while
      the document in front has changes not saved or no file yet, and
      it writes the document's own file without a dialog when it has
      one in a format that keeps the image (checks 160-165 in 73). The
      window's title names the document in front ("*" while it has
      changes), also right after New (138). Where the titles and the
      name do not both fit (below 825 pixels in English and 971 in
      German at scale 1) a menu button takes the titles' place and
      opens them as a strip under the header. A press on a title that
      opens nothing, in the header or in the strip, closes the open
      menu as a press anywhere else does; a press on the strip's frame
      does not (150-157). The brush's options are a slimmer glass bar
      (32 pixels) under the header. The right dock area goes from the
      header down beside the bar when the bar keeps all its controls
      there (from 1096 pixels wide in English, 1113 in German), so its
      dockers are taller; otherwise the bar runs across the window and
      the dock goes under it (brixOS's 1020 x 642). From 1000 pixels
      wide no control of the bar goes to its "more" list (checks 185-195
      in 57). Alt tapped alone, F10, the menus' mnemonics and the
      shortcuts reach every action as before (54's checks on the Alt tap
      hold). tests/73_header checks the line pixel for pixel (dark,
      light, scale 2), the name, the buttons, the menus opened from the
      header by the pointer, Alt and F10, the strip, and every part in
      its place at 720 x 480 and 1024 x 768 in English and German at
      scale 1, and at 1440 x 960 and 2048 x 1536 at scale 2.
      check_nebula.sh looks at the line and the title in a window.
      check_brix_nebula.sh finds the line on brixOS's screen: a row
      unlike the glass above and under it along the window, from 12
      pixels in; with NEBULA_SHOTS=DIR it keeps its screen dumps (the
      brixOS picture above is one). The other pictures come from
      screenshots/make.sh.

      <table>
      <tr>
      <td width="50%"><img src="screenshots/header-light.png" alt="The light theme in brixOS's window (1020 x 642): two documents' tabs in the header, one with changes; the brush's options across the window"></td>
      <td width="50%"><img src="screenshots/header-narrow.png" alt="The least window in German: the menu button and the strip of titles under the header"></td>
      </tr>
      </table>
- [x] **Canvas settings.** The canvas view takes its look from the theme
      and the Preferences' Canvas page (ui/canvasview.mlx lookOf), and
      each of those is in the look's key, so a change shows at the next
      frame. The ground: 50 is the theme's own, 0 black, 100 white; the
      rim around the image goes toward the theme's text or, where that is
      near the ground's lightness, toward black or white. The
      checkerboard: its size in window pixels (8, times the scale) and two
      colours, each the theme's (no alpha, the default; the Preferences
      show the theme's swatch) or a chosen one (counted opaque). The pixel
      grid shows from the chosen zoom (800 %, at least 100 %, 0 never)
      while View > Pixel Grid is on. The defaults are the look the view
      had; the settings' old ones (a ground of 25, 16 px, white and light
      grey, 2400 %) were never used. nebula.conf holds every setting, its
      default too, so a file written before holds those old defaults as
      if they were chosen: the file now says its version first
      ("version = 2"), and a value read from a file without one that was
      such an old default takes today's, so the canvas looks as it did;
      any other value was chosen and stays (app/settings.mlx upgrade();
      checks 201-208 in 58). The cursor: the brush tools (brush, line,
      dynamic, multibrush, patch) draw the tip's outline, the cross in its
      middle, both or neither; the sampler's circle goes with the outline;
      the tools with a crosshair keep it. Antialiased outlines off puts the
      marks the tools draw (the cursor, lines, circles, the selection's
      ants) on whole pixels. tests/59_canvas_settings checks each setting
      in the drawn pixels (checks 20-43), a change after a first draw
      (50-53, 70) and the cursor (60-69); 58 checks the new defaults.
- [x] **Faster repaint while painting.** A frame of painting (a stroke
      dragged with a tool that has a brush's outline, that outline moved
      over the canvas, the brush's tick, the ants' step) draws only what
      changed on the canvas (canvasview.refreshParts: the paint, the
      outline where it was and where it is, the ants when they step, the
      pointer's lines on the rulers; each in a rectangle of its own, those
      that overlap as one, so that ants far from the brush's outline do
      not make one rectangle across the canvas) and the status bar's
      pointer field (statusbar.refreshPointer), and names only those
      rectangles to the compositor (app/loop.mlx). The window is drawn
      whole after any other event (a key, a press, the pointer over a
      docker); while a menu, a list, a dialog or anything else lies over
      the canvas; when what the window around the canvas is drawn from
      changed (the loop sums it up: the layout, the look, the widgets
      under the pointer, the document's history, selection and view, the
      tool, the colours, the brush); when the status bar's other fields
      would say something else (it sums them up, the memory among them,
      after the canvas was drawn: bringing the canvas up to date makes
      and drops tiles); and after the image changed while a docker shows
      its pixels (the overview, the histogram, the channels say so:
      api.showsImage). The window keeps its frame only before a frame of
      painting (std.ui's host.keepFrames(host, on) is a switch now): a
      frame drawn whole goes into the other buffer and is compared with
      the one before. At 1280 x 800 without a window, a frame of a
      stroke takes 0.20 to 0.23 ms instead of 5.6 to 6.1 ms drawn whole
      (294 of 300 frames are frames of painting), the brush's outline
      moved 0.03 to 0.04 ms instead of 4.9 to 6.0 ms (300 of 300); with
      the ants of a 500 x 400 selection marching at the other corner of
      the canvas, a frame names 11,465 pixels on average and none names
      more than a quarter of the window (as one rectangle: 66,047, and 40
      of 300 frames more than a quarter). In a window under the test host
      (a stroke of 60 motions, then the outline moved 60 times, 16 ms
      apart) 187 of 192 frames were frames of painting and took 0.04 to
      0.9 ms (median 0.09 ms) against 5.8 to 10.6 ms drawn whole.
      tests/74_partial_frames plays two Apps event for event, one
      drawing frames of painting and one drawing every frame whole, and
      after each frame compares their windows pixel for pixel and the
      named rectangles with the pixels that changed (each scene's checks
      are its base + 1 to + 9); scene 180 has the ants far from the
      brush's outline (188: a frame names more than a quarter of the
      window), and scene 190, with one App, frames in which drawing the
      canvas makes tiles, each frame of painting compared with the same
      App's frame drawn whole right after it (194: the memory field).
- [ ] **Compiler, further:** 64-bit arithmetic does not trap on overflow;
      constant expressions that overflow their type compile; `<<` cuts the
      bits it shifts out; `std.io.printFmt` with an empty tuple does not
      link.
- [ ] **std**: std.fs's path locals take 4 KiB of the value arena a call
      (settings saves); `+| -| *|` were fixed for narrow types only.
