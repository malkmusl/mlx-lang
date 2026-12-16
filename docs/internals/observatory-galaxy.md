# Observatory: the Galactic Architecture update

Status: **G0 (investigation and baseline)**. No production code is changed
in this phase. This page records how the map works today, what limits it
at the scale of this repository, the plan for phases G1 to G9, the test
strategy, and how the baseline is measured.

The feature belongs to MLX Observatory
([`projects/observatory/README.md`](../../projects/observatory/README.md)).
Thread Knowledge (Smart Thread ownership, arenas, synchronisation) is a
separate, later update; this one only leaves room for it (section 9).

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
  (struct members under their struct).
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
| F1 | `collectEdges` stops after `MAX_EDGES` **raw references**, before folding duplicates | `graph.mlx:875` | With ~3.09 M uses only the first ~1.05 M are considered: about two thirds of the uses never reach the layout or the relation counts that depend on edges. Silent truncation of the semantic index. |
| F2 | `addNode` returns `NONE` past `MAX_NODES`, `addName` stores an empty name past `NAMES` | `graph.mlx:244`, `:230` | Not hit today (nodes ≈ 3.6 k files + folders + 136 k declarations + members < 524 k), but silent. |
| F3 | `MAX_PRIMITIVES` 131 072 per frame | `scene.mlx:20` | The overview of the whole repository can need more (spheres + tree lines + import lines + glows); what comes last is dropped. |
| F4 | `project` and `buildScene` touch every node every frame | `map_view.mlx:72`, `:111` | O(N) CPU per frame regardless of what is visible; no hierarchical culling, no LOD. |
| F5 | Index, graph and layout build on the UI thread | `navigation.mlx:25` | Indexing blocks interaction (acceptance: must not). |
| F6 | Top groups are the top folders | `graph.mlx:487-493` | `projects` (989 `.mlx` files: brix, desktop, nebula, webkit, ...) is one group; subsystems below the first level are not identified. |
| F7 | Generated modules (Vulkan, SPIR-V, Wayland protocols, Unicode and timezone tables, the kernel font) are ordinary files | e.g. `compiler/libc/vulkan/api/vulkan_core.mlx`, `std/src/wayland/generated/` | Mass is node count; a file with thousands of constants is as heavy as a subsystem. |
| F8 | Reload is a full rebuild without position carry-over | `navigation.mlx:117` | No continuity guarantee when the tree changes (a new file renumbers every node after it). |
| F9 | One upload of all primitives per frame | `scene.mlx:450` | CPU-to-GPU traffic grows with the scene, not with what changed. |

F1 is a correctness bug independent of the galaxy and is fixed first, in
G1, with a test (section 6).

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
| G4 | compute kernels for force accumulation and the decoration transform; persistent GPU buffers, upload only changed ranges; GPU frustum culling and per-tile binning | `physics_shader.mlx`*, `scene.mlx`, `scene_shader.mlx` |
| G5 | LOD 0 to 4, hysteresis, cross-fades, aggregated bridges | `lod.mlx`*, `map_view.mlx` |
| G6 | core illumination, halos, density nebulae (from real node density only), orbital trails, filaments, depth brightness, distance-dependent labels, optional lensing, quality presets | `scene_shader.mlx`, `map_view.mlx` |
| G7 | free flight, orbit, focus declaration/module/subsystem, tracking, overview, search-to-location with the existing history | `navigation.mlx`, `input.mlx` |
| G8 | incremental update: match nodes by stable key, seed new nodes at their parent, fade removed ones, highlight changed ones, warm-start the solver; prepared hooks for a Git-history mode | `navigation.mlx`, `galaxy.mlx` |
| G9 | full-repository validation and the numbers of section 7 | checks, this page |

Constraints carried through every phase: no third-party dependency, CPU
path kept (lavapipe and `MLX_CANVAS=cpu` must still draw), every existing
Observatory check passing, no decorative points that could be taken for
declarations.

## 5. Room for Thread Knowledge (later update)

Edges get a **relation layer** next to `RELATION_CALL/USE/IMPORT`: an
open set of layer ids, each with its own weight in the force model and
its own style in the renderer, defaulting to off. The future thread
layers (ownership, isolation boundary, arena, arena switch, shared
memory, synchronisation, borrow/lifetime, inter-thread messages) plug in
there and must come from the compiler's metadata, not from guesses. This
update defines the layer interface only and adds no thread semantics.

## 6. Test strategy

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

Not yet measured. The cloud container this phase was written in has no
`mlx-out/bin/compiler/mlx4`, and the bootstrap chain fails at the current
sources (`zig-out/bin/mlx0` cannot build `compiler/selfhost/main.mlx`:
stage-0 lacks builtins used in `std/bootstrap/tinypage_allocator.mlx`
and `std/bootstrap/general_purpose_allocator.mlx`). The numbers are
taken on a machine with a built toolchain before G1 starts, and entered
here:

| Measure | Value |
|---|---|
| index build (ms) | |
| graph build without relax (ms) | |
| relax, 36 rounds (ms) | |
| nodes / edges / raw refs dropped by F1 | |
| frame: project + buildScene (ms) | |
| frame: sort + bin + upload (ms) | |
| frame: GPU (ms) | |
| primitives per overview frame; `full` set? | |
| peak RSS (MiB) | |
