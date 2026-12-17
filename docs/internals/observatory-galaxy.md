# Observatory: the Galactic Architecture update

Status: **implemented (G1, G2, G4 to G8; G3 without the worker thread;
the galaxies simulated with mass, matter and antimatter, section 8),
checked by `galaxy_check` and measured (section 7); the thread parts of
G3 are not done.** G4 runs the placement, the softened repulsion and the
scene's tile binning as compute kernels, each checked against the CPU. Sections 1 and 2
record the map as it was before (G0); section 4.1 says what each phase
became and what is left; section 8 is the galaxy as it is now.

The feature belongs to MLX Observatory
([`projects/observatory/README.md`](../../projects/observatory/README.md)).
Thread Knowledge (Smart Thread ownership, arenas, synchronisation) is a
separate, later update; this one leaves it out (section 5).

## 1. The map as it is

### 1.1 Data flow

```
navigation.buildIndex                    (projects/observatory/navigation.mlx:25)
  index.create / addTree / build         tools/codemap/index.mlx: files, symbols, refs
  graph.build                            projects/observatory/graph.mlx:434
    folders + files + declarations       one Node per shown thing, a tree
    countUses, collectImports
    collectEdges                         refs -> weighted node pairs (graph.mlx:871)
    layout.sizes                         pack children around parents (layout.mlx)
    colors
    layout.relax(graph, 36)              36 rounds of edge pull (layout.mlx)
    relative -> absolute positions
  analysis, workarounds, crashes, metrics
map_view.buildScene  (every frame)       project every node, cull, emit primitives
scene.render                             sort, bin into 16x16 tiles, GPU compute
scene_shader                             one workgroup per tile: spheres, glows, lines
```

Everything above runs on the UI thread, synchronously: `buildIndex`
reads the tree, builds the index, the graph and the layout, and only then
returns (`navigation.mlx:25-58`). The time is shown as "N files read in
M ms" (`buildMilliseconds`).

### 1.2 The graph (`graph.mlx`)

- `Node` is an array-of-structs record: tree links (`parent`,
  `firstChild`, `nextSibling`), the index symbol, the top group, counts
  (`files`, `declarations`, `uses`), the packed sphere (`radius`,
  `shell`, `extent`, `center*`) and the position (`x`, `y`, `z`).
- Node kinds: `DIRECTORY`, `FILE`, `DECLARATION`; declarations nest
  (struct members and an enum's values under their type). A file's own
  constants and variables go under the function or type of the file
  that uses them most (the first of equals; through the constants that
  use them; `findOwners`), so they orbit it as its moons and the
  hierarchy holds; only those no function or type of their file uses
  stay the file's own planets. In this repository 29 500 of them.
- The "groups" are the root's children, i.e. the top folders
  (`compiler`, `std`, `projects`, `tools`, `tests`, ...). Colors come from
  the group index (`groupColor`) and the symbol kind (`kindColor`).
- Edges: every reference that is not a declaration or an import becomes a
  pair (node around the user, node around the used), sorted and folded
  into `(from, to, weight)` with `pull = ln(1 + weight)`. Pairs inside one
  subtree are dropped (`isUnder`). `byTarget` orders them by the used.
- Capacities are fixed and allocated up front: `MAX_NODES` 524 288,
  `MAX_EDGES` 1 048 576, `NAMES` 4 MiB, `MAX_IMPORTS` 262 144. The
  index's own: `MAX_FILES` 32 768, `MAX_SYMBOLS` 2 097 152, `MAX_REFS`
  8 388 608 (`tools/codemap/index.mlx:37-39`).

### 1.3 The layout (`layout.mlx`)

- `sizes`: bottom up, each node's radius from its counts (logarithmic),
  its children packed around it: up to 48 children of a folder or file by
  `packClose` (64 directions, the smallest enclosing sphere), more on one
  Fibonacci shell by `packShell`. Each node gets its own deterministic
  turn (`turnOf`, a hash of the node number).
- `relax`: 36 rounds. Each edge pulls its ends together; forces are summed
  up the tree, each node moves by its mean pull scaled to its parent's
  room, a spring (0.1) pulls it back to where it was packed, and it may
  not leave 45 % of the room. `separate` pushes overlapping folder
  siblings apart (only folders with 2 to 64 children, O(k²) each).
- The cost per round is O(nodes + edges); there is no all-pairs force, so
  there is no O(N²) term today, but also no repulsion between unrelated
  structures except sibling separation.
- Deterministic for the same index: node numbers follow the file order,
  every random choice is a hash of the node number.

### 1.4 Rendering (`map_view.mlx`, `scene.mlx`, `scene_shader.mlx`)

- Per frame `project` transforms **every** node on the CPU (pinhole
  camera, `math3d.mlx`), culls behind the eye and filtered nodes.
- `buildScene` emits, per frame: folder hazes, tree lines, import lines,
  spheres (on screen, at least 0.45 px), relation and search glows,
  finding glows and lines. Spheres are impostors (2D discs lit in the
  shader), not meshes.
- `scene.mlx` sorts the primitives back to front, bins them into 16x16
  tiles and uploads them; the SPIR-V compute shader (built in Mlx with
  `std.spirv.builder`) draws each tile. Without a GPU, `drawCpu` draws the
  same picture. One host-visible buffer is re-filled every frame.
- `MAX_PRIMITIVES` is 131 072 (`scene.mlx:20`); on overflow the rest is
  left out and `full` is set (`scene.mlx:134`, `:266`).

### 1.5 Camera and navigation (`navigation.mlx`, `input.mlx`, `math3d.mlx`)

- Orbit camera (target, distance, yaw, pitch), drag to orbit, wheel to
  zoom, pan; `flyTo` eases target, yaw and pitch and interpolates the
  distance logarithmically with a "bump" for long jumps (950 ms).
- Back/forward history, go up, search with fly-to, selection with
  outgoing (cyan) and incoming (orange) relations.
- The "galaxy turns" only in the scripted demo (`demo.mlx`, `spin`); the
  layout itself is static between rebuilds.

### 1.6 Updates

`navigation.reload` rebuilds the whole index, graph and layout, then
restores the selection, focus and hidden groups by path keys (`keyOf` /
`findKey`). Positions are not carried over; continuity comes only from
the layout being deterministic. There is no transition, no fade in or
out.

### 1.7 Threads and GPU available to build on

- `std.thread` (raw threads with their own arena, Smart Threads step 8,
  [`threads/SMART-INTERFACE.md`](threads/SMART-INTERFACE.md)) is usable
  now; nothing in this update depends on unfinished Smart Thread work.
- `std.gpu` (`gpu.Kernel`, `gpu.Buffer`) and `std.spirv.builder` already
  run Observatory's compute shader on Vulkan (lavapipe in the checks) and
  are the place for compute kernels of the simulation.

## 2. Findings at full scale

The target is this repository: about 3 573 files, 136 458 declarations,
3 086 381 uses.

| # | Finding | Where | Consequence |
|---|---|---|---|
| F1 | `collectEdges` stopped after `MAX_EDGES` (1 048 576) **eligible** references, before folding duplicates | `graph.mlx:875` | The cap counted only the uses that become edges (between two nodes of the graph, not within one declaration), not all 3.09 M uses: measured, 1 028 074 eligible uses against the cap of 1 048 576, so nothing was dropped yet, but the repository was at 98 % of it and the next growth would have cut silently. (G0 first read this as two thirds of the uses lost; that was wrong.) Fixed in G1: the edge arrays grow, `galaxy_check` recounts. |
| F2 | `addNode` returns `NONE` past `MAX_NODES`, `addName` stores an empty name past `NAMES` | `graph.mlx:244`, `:230` | Not hit today (nodes ≈ 3.6 k files + folders + 136 k declarations + members < 524 k), but silent. |
| F3 | `MAX_PRIMITIVES` 131 072 per frame | `scene.mlx:20` | The overview of the whole repository can need more (spheres + tree lines + import lines + glows); what comes last is dropped. |
| F4 | `project` and `buildScene` touch every node every frame | `map_view.mlx:72`, `:111` | O(N) CPU per frame regardless of what is visible; no hierarchical culling, no LOD. |
| F5 | Index, graph and layout build on the UI thread | `navigation.mlx:25` | Indexing blocks interaction (acceptance: must not). |
| F6 | Top groups are the top folders | `graph.mlx:487-493` | `projects` (989 `.mlx` files: brix, desktop, nebula, webkit, ...) is one group; subsystems below the first level are not identified. |
| F7 | Generated modules (Vulkan, SPIR-V, Wayland protocols, Unicode and timezone tables, the kernel font) are ordinary files | e.g. `compiler/libc/vulkan/api/vulkan_core.mlx`, `std/src/wayland/generated/` | Mass is node count; a file with thousands of constants is as heavy as a subsystem. |
| F8 | Reload is a full rebuild without position carry-over | `navigation.mlx:117` | No continuity guarantee when the tree changes (a new file renumbers every node after it). |
| F9 | One upload of all primitives per frame | `scene.mlx:450` | CPU-to-GPU traffic grows with the scene, not with what changed. |

F1 was a latent limit independent of the galaxy; it is fixed in G1, with
a check (section 6).

## 3. Target model

### 3.1 Hierarchy

| Galactic entity | Software | Source of truth |
|---|---|---|
| Universe | the indexed workspace | graph root |
| Galaxy | subsystem | folder cut (3.2) |
| Galactic core / black hole | hub declarations of a subsystem | in-degree and betweenness of the edge graph, normalised (3.3) |
| Spiral arm | group of closely coupled modules inside a subsystem | deterministic community detection on file edges, constrained to the subsystem |
| Star cluster | module or package (folder) | folder tree |
| Star system | source file | index file |
| Star | declaration | index symbol |
| Orbiting body | field, member, nested declaration | index parent |
| Gravitational connection | dependency | `edgeFrom/edgeTo/edgeWeight` |
| Intergalactic bridge | edges between subsystems, aggregated | sum of edge weights per subsystem pair |

Nothing is placed by name. Subsystems are found from the structure:

### 3.2 Subsystem cut (G1)

Start at the root's children. A folder is split into its children when
(a) it holds a large share of the workspace's declaration mass and (b) its
children are weakly coupled to each other compared with their internal
coupling (cross weight / internal weight below a threshold). Repeat until
nothing splits, with a minimum size. Both thresholds are configuration,
not names. Expected (to be verified, not assumed): `projects` splits into
`brix`, `desktop`, `nebula`, `webkit`, ...; `compiler` may split into the
self-hosted compiler, `cc`, `libc`, `libcpp`. A stable **subsystem id**
is the folder path of the cut node, so it survives renumbering.

### 3.3 Mass and normalisation

- Raw relevance: incoming edge weight and distinct users.
- Effective mass: `log(1 + relevance)`, then per file a cap that grows
  with the square root of the declaration count, so a file of 5 000
  constants weighs like a mid-size module, not like a subsystem.
- "Generated" is detected from the data, not from paths: a file whose
  declarations are mostly constants or enum members with no outgoing uses
  and a very high count. Such files are laid out as **rings** (their
  members on orbits of a disc around the file, by declaration order), so
  Vulkan and SPIR-V stay recognisable without dominating.

### 3.4 Three layers of state

| Layer | Content | Deterministic | Persisted |
|---|---|---|---|
| Semantic equilibrium | positions from the forces | yes: same index + same config = same bits | per stable key (for continuity) |
| Orbital decoration | rotation of galaxies, subsystems, orbits of members | yes as a function of time `t` | no |
| Interaction | camera, selection, freeze, fades | no | no |

Drawn position = equilibrium position transformed by the orbital
decoration at time `t`. The decoration is a pure function (rotation
about each container's centre with an angular speed from its mass and
radius, differential: inner faster than outer), so it can never drift,
collapse or change what is connected to what, and "Static architecture
mode" is simply `t` fixed.

### 3.5 Forces (G2, G3)

Per level, on the CPU first, GPU in G4:

- Macroscopic (galaxies): subsystem centres attract by aggregated bridge
  weight, repel each other (all pairs; tens of subsystems), softened.
- Microscopic (modules, files, declarations): springs along edges
  (`ln(1 + w)`, as today), repulsion by Barnes–Hut on an octree per
  subsystem (θ ≈ 0.7, softening ε relative to the node radius), a pull
  toward the parent centre (hierarchical gravity), sibling boundaries
  as today.
- Local: members and generated constants on orbits (decoration only).
- Integration: velocity Verlet with damping, a velocity cap, an adaptive
  step from the largest acceleration, and convergence by total kinetic
  energy; fixed iteration order and no parallel reductions in floating
  point whose order can change, so the result is reproducible.
- Only nodes in visible or recently changed subsystems are simulated at
  full rate; others are frozen at equilibrium (cluster-level
  simulation).

### 3.6 Semantic LOD (G5)

LOD 0 subsystems, LOD 1 subsystem cores and module clusters with
aggregated bridges, LOD 2 folders and files with file edges, LOD 3
declarations with their edges, LOD 4 members and per-reference detail.
The level is chosen per container from its projected size, with
hysteresis and a cross-fade. A container below its level is drawn as one
impostor at the mass centre of its children, so the transition is
spatially continuous. The index and the full graph stay in memory at
every level; LOD selects only what is simulated and drawn.

## 4. Plan

Each phase ends with tests, numbers where they apply, this page updated,
and a review before the next.

| Phase | Deliverable | Files (new: *) |
|---|---|---|
| G0 | this page; baseline numbers (section 7) | `docs/internals/observatory-galaxy.md`* |
| G1 | fix F1/F2 (no silent caps: grow or report), subsystem cut, stable keys, mass normalisation, generated-module detection | `graph.mlx`, `galaxy.mlx`* (hierarchy), codemap check |
| G2 | equilibrium solver with springs, softened repulsion, hierarchical gravity, damping, adaptive step; orbital decoration; simulation controls (pause, speed, gravity, orbit speed, damping, reset, freeze subsystem, static mode) | `physics.mlx`*, `orbits.mlx`*, `layout.mlx`, sidebar controls |
| G3 | octree + Barnes–Hut per subsystem, cluster-level and adaptive-rate simulation; layout and simulation on a worker thread (`std.thread`) with double-buffered positions | `octree.mlx`*, `physics.mlx` |
| G4 | compute kernels for force accumulation and the decoration transform; persistent GPU buffers, upload only changed ranges; GPU frustum culling and per-tile binning | `physics_shader.mlx`* (became `galaxy_shader.mlx`*, `galaxy_gpu.mlx`*, `galaxy_place.mlx`*), `scene.mlx`, `scene_shader.mlx` |
| G5 | LOD 0 to 4, hysteresis, cross-fades, aggregated bridges | `lod.mlx`*, `map_view.mlx` |
| G6 | core illumination, halos, density nebulae (from real node density only), orbital trails, filaments, depth brightness, distance-dependent labels, optional lensing, quality presets | `scene_shader.mlx`, `map_view.mlx` |
| G7 | free flight, orbit, focus declaration/module/subsystem, tracking, overview, search-to-location with the existing history | `navigation.mlx`, `input.mlx` |
| G8 | incremental update: match nodes by stable key, seed new nodes at their parent, fade removed ones, highlight changed ones, warm-start the solver; prepared hooks for a Git-history mode | `navigation.mlx`, `galaxy.mlx` |
| G9 | full-repository validation and the numbers of section 7 | checks, this page |

Constraints carried through every phase: no third-party dependency, CPU
path kept (lavapipe and `MLX_CANVAS=cpu` must still draw), every existing
Observatory check passing, no decorative points that could be taken for
declarations.

### 4.1 What each phase became

The plan's files were folded together where that was simpler:
`galaxy.mlx` holds the cut, masses, equilibrium, rotors and transitions
(the plan's `physics.mlx`, `orbits.mlx`, `lod.mlx`); `octree.mlx` is the
Barnes–Hut tree; the drawing is in `map_view.mlx`.

| Phase | Done | Not done (yet) |
|---|---|---|
| G1 | Edge arrays grow (no cap); dropped nodes and names counted (`droppedNodes`, `droppedNames`) and checked; stable node keys (hash of the parent's key, kind and name); subsystem cut from mass share and coupling, with hubs (below); generated modules detected from the data and normalised to 4·√mass | |
| G2 | Galaxies in a deterministic softened equilibrium pulled by their bridges (damping, step cap, adaptive step, energy stop, ≤ 600 steps); from there a live N-body simulation of every file and declaration (`physics.mlx`, section 8): mass by use, dead code as antimatter, uses and belonging as springs, leapfrog integration; the orbital rotors remain as decoration when it is off; controls: pause, speed, gravity, orbits, damping, reset, freeze subsystem, static | The equilibrium's integrator is damped semi-implicit Euler (the simulation's is leapfrog) |
| G3 | Octree with Barnes–Hut (θ 0.6, softened) for the repulsion of folders and files in `relax`; per galaxy and per kind (matter, antimatter) for the simulation's gravity, walked as a dual tree; adaptive-rate simulation: one galaxy at a time, its forces sliced over frames within a budget, those in view first | No worker thread and no double buffering (threads are left out of this update); real time on the CPU needs the frame time for a step of 0.34 s per 1.5 s simulated (section 8) |
| G4 | PLACE kernel (`galaxy_shader.mlx`, run by `galaxy_place.mlx`): every node through its rotor's frame to the screen, with the culling decisions (behind, off screen, out, collapsed) as flags that the CPU's depth-first walk reads; persistent device buffers, nodes uploaded only when the layout changed (`layoutVersion`), rotor frames only when they moved, nothing dispatched when nothing changed. The choice CPU or GPU is made per level of detail from running means of both (the other side probed every 90 frames, one-time costs left out), so a slow device never makes a frame slower. REPEL kernel (`galaxy_gpu.mlx`): exact softened all-pairs repulsion for `relax`, opt-in (`MLX_GALAXY_GPU_RELAX=1`) because floating-point results of another device would change the layout from machine to machine. BIN kernel (`scene_shader.mlx`, four passes without atomics: coarse per 8×8 tiles, counts, a scan within a budget, fine lists): the scene's per-tile lists are built on the GPU and read there; by default only on a device that is not a CPU (`MLX_SCENE_BIN`) | Forces of the springs and of the pull to the parent stay on the CPU (relax is not bound by repulsion: section 7.3); measurements on a real GPU |
| G5 | LOD 0–4 from the camera; hierarchical culling over the depth-first order (a subtree behind the camera or off the screen is skipped whole); subtrees too small to see drawn as their root (threshold by quality); aggregated bridges between galaxies; declarations fade in by size | Hysteresis and cross-fades between LOD levels; impostors at mass centres (a collapsed subtree is drawn as its root node) |
| G6 | Galaxy cores lit (blue-white), black holes (dark, ringed), the disc's haze per galaxy at its slant (from its real extent), files drawn as stars and declarations as points on their orbits, orbital trails for planets of files, filaments, depth brightness, quality presets (low, medium, high); labels by distance (only galaxies from afar, then their arms) | Optional lensing |
| G7 | Free flight (Ctrl+arrows, Ctrl+Page Up/Down), orbit (as before), focus declaration (Enter), module (Alt+M), subsystem (Alt+G), tracking (the camera follows its focus as the galaxy turns), overview (Home), search-to-location and history (as before) | |
| G8 | A reading again is matched by stable key: everything starts from where it rested, new nodes emerge, changed ones (what they use) are lit, removed ones fade where they were; the counts are in the note | The packing is recomputed, not incremental: adding one file can move unrelated nodes (14 units on `projects/observatory`, `galaxy_check --evolve`). No Git-history mode; `remember` and `beginTransition` are where it would hook in |
| G9 | `galaxy_check` on the repository and the numbers of section 7.3 | Measurements on an RX 580; this page's numbers are from a cloud VM with lavapipe |

## 5. Room for Thread Knowledge (later update)

Threads are still in progress, so this update leaves them out entirely:
no thread semantics, no layer interface yet. The place for them stays
the edges' relation (next to `RELATION_CALL/USE/IMPORT`): an open set of
layer ids, each with its own weight in the equilibrium (where the
bridges pull today) and its own style in the drawing, off by default.
The thread layers (ownership, isolation boundary, arena, arena switch,
shared memory, synchronisation, borrow/lifetime, inter-thread messages)
are to come from the compiler's metadata, not from guesses.

## 6. Test strategy

What exists: `projects/observatory/galaxy_check.mlx` (run by
`tools/check_observatory.sh` on its test tree, on a copy with a file
added, and with `MLX_GALAXY_REPO=1` on the repository) checks edge
completeness against an independent recount, distinct ordered edges, no
dropped nodes or names, every node in exactly one galaxy, galaxy spheres
apart, bridges equal to the uses between galaxies, generated masses
normalised, bit-identical equilibrium on a second build, Barnes–Hut
against the exact sum, an hour of motion (every node stays at its
distance from its rotor's pivot; reset draws the equilibrium), an
unchanged reading with nothing new, changed or gone, and a file added
that emerges. The GPU/CPU picture comparison runs with
`MLX_CODEMAP_STILL=1` (the galaxy at rest, so both runs draw the same).
On a Vulkan device (lavapipe in the check, where `MLX_GALAXY_NEED_GPU=1`
makes a missing device a failure) `galaxy_check` also compares PLACE
with the CPU for four cameras on a galaxy in motion (at most 0.04 % of
nodes decided otherwise, positions within 0.05 px), checks that nothing
is uploaded or dispatched when nothing changed and that a step of motion
uploads only the rotor frames, compares REPEL with the exact sum in
double precision, renders a crowded scene binned on the CPU and on the
GPU and requires the same pixels, and builds the layout with REPEL twice
(bit-identical). `check_observatory.sh` runs the app once more with
everything on the GPU (`gpu-compute`: `MLX_GALAXY_GPU=1
MLX_SCENE_BIN=gpu`) and compares its picture with the GPU run.
The plan as written in G0 follows; the synthetic-tree cut test and the
"no unrelated node moves" bound are not in it yet.

- **Unit-level (Mlx test programs under `projects/observatory`, run by
  `tools/check_observatory.sh`):**
  - edge completeness: on a generated tree with more raw references than
    the old cap, the sum of `edgeWeight` equals the number of eligible
    references (regression for F1);
  - subsystem cut: a synthetic tree with two weakly coupled and two
    strongly coupled folders splits only the first;
  - mass normalisation: a 10 000-constant file's mass stays below a fixed
    share of the total;
  - determinism: building twice gives bit-identical equilibrium
    positions (a checksum of the position arrays);
  - stability: the decoration over a simulated hour keeps every node
    within its container's sphere; total kinetic energy of the solver
    decreases to the threshold;
  - Barnes–Hut vs exact forces on small trees: error below a bound;
  - incremental update: adding one file moves no node of an unrelated
    subsystem by more than ε and keeps all stable keys;
  - no fabricated connections: every drawn filament maps to an existing
    edge or an aggregate of existing edges.
- **End to end:** the existing `tools/check_observatory.sh` flow (search,
  select, fly, filters, CPU and lavapipe drawing) must stay green; new
  steps for the controls and LOD via `MLX_CODEMAP_TRACE`.
- **Pictures:** `tools/observatory_screenshots.sh` for the README.

## 7. Baseline

### 7.1 What to measure

On the full repository, separately: index build, graph build, `sizes`,
`relax`, per-frame `project` + `buildScene`, sort/bin, upload, GPU
dispatch, CPU draw; peak resident memory; primitives per frame and
whether `scene.full` was set; application frame time (not compositor
FPS). Tools: `mlx-out/bin/mlx-profile` then `mlx-codemap hot`,
`MLX_LEAK_CHECK=1` then `mlx-codemap memory`, `MLX_CODEMAP_TRACE=1` for
the build time the app already reports, and the demo script (`demo.mlx`)
for a fixed camera path so runs are comparable. Target hardware for the
frame-time goal: AMD RX 580 at 3840 × 1080 on the native driver;
lavapipe numbers are recorded but are not the target.

### 7.2 Static numbers (from the source)

| Quantity | Value |
|---|---|
| Graph arrays allocated at start (`graph.init`) | nodes 524 288 × `@sizeOf(Node)`, plus 14 per-node f64 arrays (≈ 56 MiB), edge arrays ≈ 1 M × 40 B (≈ 40 MiB), names 4 MiB |
| Per-frame work | O(all nodes) projection and culling; up to 131 072 primitives |
| Layout | 36 rounds × (nodes + edges) on the UI thread |

### 7.3 Measured numbers

Taken on a cloud VM (no GPU: Vulkan through lavapipe, which rasterises
on the same CPU and so also slows the CPU-side numbers), the repository
at this branch: 3 595 files, 558 756 symbols, 3 105 773 uses.

Build (`galaxy_check .`, headless, the same code as the app):

| Measure | Before (G0 code) | After |
|---|---|---|
| index build (ms) | 3 092 | 3 104 |
| graph: tree and edges (ms) | | 333 |
| graph: galaxy prepare (keys, order, masses, cut, bridges) (ms) | | 219 |
| graph: sizes (ms) | | 657 |
| graph: relax, 36 rounds (ms) | 1 240 (2 218 with the tree) | 2 117 (Barnes–Hut repulsion added) |
| graph: arrange (equilibrium, rotors) (ms) | | 62 |
| graph build in all (ms) | 2 218 | 3 388 |
| nodes / edges / eligible uses | 204 029 / 597 874 / 1 026 644 | 204 381 / 598 953 / 1 028 639 (none dropped) |
| peak RSS, index + graph + checks (MiB) | 1 031 | 1 127 |
| galaxies / generated modules / cores / black holes / bridges / rotors | | 57 / 33 / 53 / 46 / 190 / 5 746 |
| Barnes–Hut vs exact (mean, share off by > 10 %) | | 1.4 %, 0.7 % |

Frames (the app on the repository under `tools/wayland-test-host`, a
demo script flying from the universe into `std/src`, the Vulkan
subsystem, one file and back to a subsystem; `MLX_CODEMAP_FRAMES=1`;
1 180 × 760, GPU path on lavapipe). CPU side per frame, median / 95th
percentile, in ms:

| Level | motion | projection and culling | scene | CPU in all | primitives | nodes placed |
|---|---|---|---|---|---|---|
| LOD 0 (universe) | 1.2 / 1.8 | 6.2 / 8.3 | 7.1 / 10.1 | 15.3 / 21.9 | 17 088 | 35 353 of 204 330 |
| LOD 1 (a galaxy) | 1.3 / 2.0 | 4.6 / 6.8 | 4.4 / 6.8 | 11.1 / 15.9 | 7 203 | 21 667 |
| LOD 2 (modules) | 1.3 / 1.7 | 2.9 / 3.7 | 3.9 / 4.9 | 9.0 / 11.1 | 10 874 | 10 864 |
| LOD 3 (a file) | 1.3 / 2.2 | 2.7 / 3.3 | 3.0 / 7.2 | 8.1 / 14.6 | 8 149 | 9 013 |

With the culling but the scene's loops still over all 204 k nodes, the
universe took 19.3 ms median; walking only the placed nodes made it
15.3. There is no frame baseline of the G0 code (it was not measured
before the change). `scene.full` was not reached (at most ~17 600 of
131 072 primitives).

G4 on the same machine (`galaxy_check .` and the demo script; the
GPU is lavapipe, so the GPU's work runs on the same CPU cores):

| Measure | Value |
|---|---|
| PLACE vs CPU: nodes decided otherwise, worst position | 0, 0.000 px |
| PLACE, all 204 k nodes: GPU in all / on the device / CPU | 1.9 / 1.3 / 32.0 ms |
| REPEL, 4 046 points: mean error, GPU / CPU Barnes–Hut | 0.003 ‰, 8.3 / 17.8 ms |
| relax with REPEL / on the CPU | 1 969 / 2 021 ms |
| BIN: pixels differing from the CPU's binning | 0 |

Frames at LOD 0, CPU side, median, in ms:

| Configuration | projection and culling | scene in all | of it binning | CPU in all |
|---|---|---|---|---|
| CPU only (`MLX_GALAXY_GPU=0`) | 6.1 | 14.3 | 11.1 (stays on the CPU) | 25.4 |
| default (PLACE chosen, binning on the CPU on a CPU device) | 3.5 | 12.3 | 11.1 | 23.4 |
| everything on the GPU (`MLX_GALAXY_GPU=1 MLX_SCENE_BIN=gpu`) | 3.5 | 12.2 | 2.0 | 14.2 |

On lavapipe the binning on the "GPU" competes with the rasteriser for
the same cores, so the whole frame period is longer with it (151.6 against
134.6 ms) although the CPU side is shorter; that is why the default bins
on the GPU only on a device that is not a CPU. At LOD 3 the default
chooses the CPU for the placement (1.4 against 2.8 ms): few nodes are
placed there, and the dispatch costs more than it saves.

The galaxy as discs (section 8) on the same machine: the graph build
is about as long as before (`sizes` 150 instead of 535 ms, `relax`
about 2.2 instead of 1.9 s, as it keeps the nodes in their discs), the
equilibrium rests after about 1 050 steps. At LOD 0 more is placed
(about 99 k nodes: the planets show as points from further away) but
fewer primitives are drawn (13.5 k: a folder in a galaxy is a haze, not
a sphere); the CPU side is 19.6 ms median (with motion, PLACE on the
GPU).

Not measured here: the GPU's time per frame (lavapipe is not the
target), compositor FPS (the test host is not a compositor), and
3840 × 1080: the test host passes bounds, but the app keeps its own
window size (1 180 × 760). The CPU side does not depend on the
resolution; the 60 FPS goal at 3840 × 1080 on an RX 580 is to be
checked on that machine with the same script and `MLX_CODEMAP_FRAMES=1`.

## 8. The galaxy as it is now

- **One galaxy, the root at its middle** (the default; `galaxy.single`,
  `MLX_GALAXY_MANY=1` for the subsystems below as galaxies of their
  own). The whole repository is one disc in the plane y = 0 that turns
  about one axis, the root's. Its files are the stars: depth first from
  the folders at the top (the most used of each folder first), cut into
  equal shares on four arms (three under 1 200 files, two under 200)
  that start evenly round the root. **The arms are made by the
  rotation**: laid out as straight spokes, each star is turned by how
  far the disc turns at its distance in a time T, w(r) T with w(r) =
  sqrt(G M(<r) / r³), M(<r) the files' mass within r (their
  declarations and uses, weighed where a first laying put them). The
  core turns faster than the rim, so a spoke becomes a trailing spiral,
  wound tight at the core and open at the rim; T is chosen so that the
  core has gone two turns more than the rim. The arms are so wide that
  they run into each other and the spiral is barely seen. The physics
  turns the disc on the same way, so the arms keep winding. A galaxy of
  under 200 files is a loose logarithmic spiral (pitch 0.44), as a dozen
  bodies set beside the turn before throw each other out. So
  a big folder (`projects`, `tests`, `compiler`) spans a long stretch of
  an arm or more than one and small ones share one, and each folder is
  one stretch. The arms grow together, each by its share at a time; a
  star goes where it touches none placed before (a grid of cells finds
  those near it), a little to the side of its arm's line by its key, and
  the arms are laid twice, the second time spaced so that each reaches
  as far out as the longest did (a thin arm is a sparse one), from the
  edge of a core a seventh as wide as the first time's arms reached: the
  middle is not crowded, the arms do not run out as far; the stars of
  an arm are spaced 40 % wider than its mean at the core, 40 % closer at
  the rim, where the arm is widest, so it is as dense out there. Every
  folder below the root rests at the middle, its sphere round what it
  holds; the files at the top are stars close round the root. `relax`
  leaves the folders where they are, a star by at most 30 % of its size.
  The core's light and the disc's haze are at the root, the folders
  have no haze of their own (each would be a disc round much of the
  galaxy). The physics then has one galaxy of all bodies, no tides.
  Measured on this repository: 3 600 files on four arms of 900, the
  core two turns ahead of the rim, laid out in 170 ms.
- **The whole codebase in full detail**: `MLX_GALAXY_FULL=1` (or the
  demo's `full on`) draws every node, none collapsed, the smallest at
  least 0.6 pixels; the demo's `camera PITCH DISTANCE` looks at the
  root's middle from PITCH (thousandths of a radian, 1450 from above)
  and DISTANCE (thousandths of its radius), and `tile K I J` draws the
  tile in column I, row J of a picture K views wide and high (the
  background is the whole picture's, so the tiles join without seams).
  A scene holds up to 524 288 primitives. The poster of this repository:
  64 tiles of 1 920 × 1 080, 15 360 × 8 640 pixels, 204 000 nodes, in
  30 s.
- **Subsystems** are cut top-down from the root: a folder holding at
  least 6 % of the mass splits into its children when at least two of
  them hold 0.8 % each, the uses between its children are under 40 % of
  the uses inside it, and its small children are few (at most 16, under
  30 % of it). A folder of at least 12 % with more small children than
  that becomes a **hub**: its substantial children are satellite
  galaxies (laid out outside it, orbiting it), its small ones its core.
  On this repository: 57 galaxies, among them `std/src` (hub; satellites
  `shaping`, `sql`, `truetype`, `ui`, `unicode`, `wayland`, `vulkan.mlx`),
  `compiler/libc` (hub; `freetype`, `glib`, `harfbuzz`, `icu`, `pulse`,
  `soup`, `vulkan`), `compiler/cc`, `compiler/selfhost`,
  `projects/brix/kernel`, `projects/desktop`, `projects/nebula`,
  `projects/webkit`, `tests`, `docs`. No name decides any of it.
- **Generated modules** (≥ 160 declarations, ≥ 75 % constants, fields or
  members, < 0.5 uses out per declaration): 33, among them the Vulkan
  and SPIR-V headers; laid out as rings, weighing 4·√ of what they hold.
- **Spiral arms**: a galaxy folder with three or more children packs
  them on two or three logarithmic spiral arms around its heaviest child
  (the core); arms turn about the galaxy's axis, inner faster.
- **One disc**: everything in a galaxy lies in its plane. Its folders
  take the galaxy's turn and pack flat (a folder of more than 48 a
  spiral of its own); a file is a star with its declarations on rings
  around it, in the disc (its orbits, each ring as roomy as its biggest
  planet needs); `relax` moves a node in a galaxy only within the disc,
  an arm's member by at most 8 % of its parent's room and a planet by
  4 %, so the uses do not undo the arms.
- **The universe is a plane, weighted by coupling**: the galaxies'
  equilibrium moves them in one plane only (each a little above or
  below it by its key), so seen from above none covers another. A
  bridge pulls by its coupling, `uses(A, B) / √(U_A · U_B)` with `U` all
  bridge uses of a galaxy (1: they use only each other), not by its
  count of uses: what every galaxy uses (`std`) is no well that all
  fall into (by count, `std/src` and `std/bootstrap` were the strongest
  partner of 25 of the 57 galaxies and pulled them into one pile). The
  gap kept between two galaxies shrinks with their coupling, from 1.75
  times their radii summed plus 60 % of the mean radius (uncoupled) to
  1.15 times (coupling 1), so coupled galaxies are neighbours
  (`harfbuzz` and `shaping`, `glib` and `soup`, `freetype` and
  `truetype`, `tests` and the kernel). Every galaxy's step and speed are
  measured against at least half the mean radius, so small ones get to
  where they rest (before, they stayed where the tree had put them).
  Discs tilt at most ±34° out of the plane. The root's sphere is round
  the box the galaxies fill; the first view looks down on the plane at
  a slant. Measured on this repository (`MLX_GALAXY_DUMP=1
  galaxy_check .`): heights spread 15 against 934 and 1 122 across, no
  galaxy covering another from above (41 of 57 before), 19 of 57 with
  their most coupled partner among their three nearest (6 before); the
  rest are tied to none strongly.
- **Drawn as a galaxy**: from afar a galaxy is its disc's haze (an
  ellipse at its slant), a blue-white core and its stars; inside a
  galaxy a folder is a haze, a file a point in a soft light, a
  declaration a point (the 3D spheres come back at level 4). The tree's
  and the imports' lines show from level 2 on; of the filaments between
  galaxies only each galaxy's strongest; from afar only the galaxies are
  named, at level 1 their arms too.
- **Cores and black holes**: a galaxy's most used declaration is its core
  (lit); a declaration used from at least 400 others is a black hole
  (dark, ringed): `Allocator`, `String`, `Rect`, `VkStructureType`, ...
- **Bridges** are the uses between two galaxies, summed; they pull the
  galaxies together in the equilibrium (logarithmically) and are drawn
  as filaments from afar.
- **Simulated, with mass, matter and antimatter** (`physics.mlx`):
  every file and declaration in a galaxy is a body that every other one
  of its galaxy pulls on, live, frame by frame. A declaration weighs 1
  and 1 more per use of it (the more used, the heavier); a file is a
  star weighing what its declarations weigh. **Dead code is
  antimatter**: a declaration that nothing uses, nor anything in it
  (not `main`, not in a generated module), weighs −1. Like attracts
  like, matter and antimatter repel, so dead code is driven out of what
  is used into the galaxy's halo (held beyond 1.5 radii and slowed
  there); where it still meets matter it annihilates (a white flash, the
  code stays). Gravity is the softened sum over every pair: every body
  pulls on every other (`gravity.mlx`, a dual tree walk as in falcON:
  one octree of buckets of 16, each cell with its matter and its
  antimatter apart so no sum mixes signs, each with its monopole and
  quadrupole; the walk goes over pairs of cells, mutually, at θ 0.75: a
  far pair adds each cell's pull to the other's local expansion to the
  second order (19 numbers per cell), a near pair of buckets is summed
  body by body both ways; the expansions are passed down the tree and
  evaluated at each body. Within 2 % (mean) of the exact sum. A galaxy
  of up to 512 bodies is summed exactly. The tree is built anew every
  eighth step and refit, its cells' sizes and moments, in between; on a GPU device the
  REPEL kernel's exact sum with signed weights for galaxies of 1 024
  bodies and more); the other galaxies act as tides (their matter less
  their antimatter at their middles, linearised about the galaxy's
  middle; the galaxies keep their places in the plane). Every use
  between two bodies of a galaxy is a spring (strength ln(1 + uses),
  resting at their distance at rest), and every living declaration is
  held by what it is in (its file or declaration) by a spring quicker
  than its orbit, so the neighbours' tides do not strip a star of its
  planets. Each galaxy has its own G: its rim turns once in about four
  minutes, no planet in under 30 s. The start is the equilibrium with
  each body on a circular orbit about what it is in, in the disc
  (`v² = r·a`; round the middle no faster than round the mass within its
  distance, weighed in 256 rings, so a near neighbour on a tight arm
  does not fling it out); only the start is deterministic. Leapfrog
  (kick, drift, kick), a step at most 1.5 s, speeds capped; a body that
  holds many (an enum of 900 members) is as heavy for its springs as
  they need so it swings at most half a radian a step. Live, one galaxy
  steps at a time: its tree is walked a slice per frame (the walk, then
  the expansions down, then the forces of eight buckets at a time)
  within a budget that keeps the simulation at the speed asked (what a
  simulated second cost, times the frame's period: at least 6 ms, at
  most 10 ms, so a slow frame does not buy itself a bigger budget and
  get slower still; the simulation falls behind the clock instead;
  those in view first, then round robin), and
  until they are done it is drawn on its way from where it was to where
  it goes; then its folders, files and declarations are put round what
  they hold again. A galaxy is drawn anew (and goes up to the GPU, all
  its bodies) only once its fastest body has moved more than 0.02 % of
  its reach since it was last drawn; below that the move is not seen.
  **The galaxy starts static**: it is laid out once (the arms wound by
  the rotation, layout.mlx) and stays as laid out; nothing flies about
  afterwards, and a frame costs no simulation and no upload. The
  simulation runs only when asked for: Alt+T, or `MLX_CODEMAP_LIVE=1`
  from the start. Paused, static (Alt+T, `MLX_CODEMAP_STILL`), frozen or
  during a transition nothing steps; static and reset put everything
  back at rest. Measured here (lavapipe, whole repository, the camera
  turning): static 17 ms of CPU a frame (median; 107 ms when it was
  simulated live with the 45 ms budget and every body uploaded every
  frame), live 28 ms. `MLX_GALAXY_PHYSICS=0` turns it off (the rotors of before then
  turn the galaxy as decoration); `MLX_GALAXY_PHYSICS_GPU=0|1` never or
  always uses the GPU's exact sum. Checked by `galaxy_check`: after a
  simulated minute no body lost (no NaN), at least 95 % of the matter
  within 1.25 radii of its galaxy, the antimatter pulled outward more
  than the matter (its mean pull along the way out; in this repository
  80 times the matter's) and no further in than it started, the same
  run twice the same bits.
  Measured on this repository (cloud VM, lavapipe, so the CPU path):
  204 460 bodies, 43 405 of them antimatter (21 %), 758 944 bonds, in
  one galaxy; preparing 0.6 s (once per reading); a step of the whole
  galaxy 0.34 s (it was 0.8 s with the walk per bucket: the walk 0.22 s,
  the expansions down 5 ms, the forces 21 ms), so with steps of 1.5 s
  the whole universe moves in real time on a CPU that has the frame's
  time for it; here, where lavapipe draws a frame in 100 to 140 ms, 26
  s are simulated in 30 s. Gravity against the exact sum: 1.5 % (mean),
  1.4 % of the bodies off by over 10 %. After a simulated minute all of
  the matter within 1.25 radii, 2 869 annihilations.
- **Keys**: Alt+G subsystem, Alt+M module, Enter declaration, Home
  overview, Ctrl+arrows and Ctrl+Page Up/Down free flight, Alt+P pause,
  Alt+T static, Alt+Z reset, Alt+F freeze the selection's subsystem,
  Alt+O trails, Alt+N bridges, Alt+Q quality, Alt+[ and Alt+] speed. The
  sidebar's Galaxy section has the same switches, steppers for speed,
  orbits, gravity and damping, and shows the level of detail and how
  many nodes were drawn and skipped.
- **GPU compute** (G4): `MLX_GALAXY_GPU=0` keeps everything on the CPU,
  `=1` places on the GPU at every level (otherwise the faster side is
  chosen per level); `MLX_SCENE_BIN=gpu|cpu` overrides where the tiles
  are binned; `MLX_GALAXY_GPU_RELAX=1` computes the layout's repulsion on
  the GPU. `MLX_CODEMAP_FRAMES=1` logs per frame `frame sim project scene
  raster total prims placed culled collapsed lod gpu words device bin
  binned period` (`gpu` 1 when placed on the GPU, `words` uploaded,
  `device` the PLACE time on the device, `bin` the binning time, `binned`
  1 when binned on the GPU, `period` the time since the frame before).
