#!/usr/bin/env bash
# Runs the std.xml / std.wayland conformance tests with the self-hosted
# compiler and checks that the materialized modules match the canonical XML.
#
#   tests/run_wayland.sh [compiler]     (default: mlx-out/bin/compiler/mlx4,
#                                        then zig-out/bin/mlx1)
#
# Every test exits 13 on success. Run from any directory.
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-}}
if [[ -z "$compiler" ]]; then
    for candidate in mlx-out/bin/compiler/mlx4 zig-out/bin/mlx1; do
        if [[ -x "$candidate" ]]; then compiler=$candidate; break; fi
    done
fi
if [[ -z "$compiler" || ! -x "$compiler" ]]; then
    echo "run_wayland.sh: no Mlx compiler found (./mlx makes one)" >&2
    exit 1
fi

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
failures=0
for test in tests/240_*.mlx tests/241_*.mlx tests/242_*.mlx tests/243_*.mlx tests/244_*.mlx tests/245_*.mlx tests/246_*.mlx tests/269_*.mlx; do
    if ! "$compiler" --quiet "$test" -o "$work/test" 2> "$work/errors"; then
        echo "FAIL (compile) $test"
        cat "$work/errors"
        failures=$((failures + 1))
        continue
    fi
    set +e
    timeout 60 "$work/test" > /dev/null
    status=$?
    set -e
    if [[ $status -eq 13 ]]; then
        echo "ok   $test"
    else
        echo "FAIL (exit $status) $test"
        failures=$((failures + 1))
    fi
done

# The compositor's damage tracking (frames composed in what changed must
# equal frames composed from scratch), its hit-testing with input regions,
# what it takes of a buffer committed with damage (the part named, and
# the surface must hold what a whole copy gives), and a frame's rows on
# their way into a framebuffer (copied, red and blue swapped, blended over
# the picture before: the same pixels as a pixel at a time) with the frame
# clock that paces them. The counter in the title bars, which makes no
# frames of its own. And what a misbehaving client's requests do to
# the compositor's request handling (refused, never fatal to it).
# And the frame composed in tasks (the processor renderer's parallel
# loops): byte for byte the frame composed on one thread.
# And what a program may do beyond its own windows (rights.mlx): the rule
# against forged names, and the gate (the window lists, capture, the
# session lock, data control, layer surfaces) for nobody's client and for
# the compositor's own.
for test in tests/268_compositor_damage_runtime.mlx tests/270_compositor_input_region_runtime.mlx tests/290_compositor_commit_damage_runtime.mlx tests/446_compositor_framebuffer_runtime.mlx tests/690_compositor_client_requests_runtime.mlx tests/703_compositor_title_counter_runtime.mlx tests/784_compositor_rights_runtime.mlx tests/1020_compositor_frame_tasks_runtime.mlx tests/1021_compositor_background_beside_runtime.mlx; do
    if ! "$compiler" --quiet "$test" -o "$work/test" 2> "$work/errors"; then
        echo "FAIL (compile) $test"
        cat "$work/errors"
        failures=$((failures + 1))
        continue
    fi
    set +e
    timeout 120 "$work/test" > "$work/output"
    status=$?
    set -e
    if [[ $status -eq 13 ]]; then
        echo "ok   $test"
    else
        echo "FAIL (exit $status) $test"
        cat "$work/output"
        failures=$((failures + 1))
    fi
done

for example in examples/wayland-client/main.mlx examples/wayland-server/main.mlx projects/desktop/terminal/main.mlx projects/desktop/compositor/main.mlx projects/desktop/dock/main.mlx projects/desktop/launcher/main.mlx projects/desktop/settings/main.mlx projects/desktop/capture/main.mlx tools/wayland-test-host/main.mlx; do
    if "$compiler" --quiet "$example" -o "$work/example"; then
        echo "ok   $example (builds)"
    else
        echo "FAIL (compile) $example"
        failures=$((failures + 1))
    fi
done

# The compositor's shell and renderer as shared objects (loaded again while
# it runs), and the shell's handler tables.
for module in shell render; do
    if "$compiler" --quiet --shared --no-libc "projects/desktop/compositor/${module}_module.mlx" -o "$work/libmlx-$module.so"; then
        echo "ok   projects/desktop/compositor/${module}_module.mlx (builds with --shared --no-libc)"
    else
        echo "FAIL (compile) projects/desktop/compositor/${module}_module.mlx"
        failures=$((failures + 1))
    fi
done
# mlx-capture's OBS plugin (a plugin: arenas of its own for OBS's threads).
if "$compiler" --quiet --plugin projects/desktop/capture/obs.mlx -o "$work/mlx-capture.so"; then
    echo "ok   projects/desktop/capture/obs.mlx (builds with --plugin)"
else
    echo "FAIL (compile) projects/desktop/capture/obs.mlx"
    failures=$((failures + 1))
fi
if python3 tools/check_compositor_modules.py > /dev/null; then
    echo "ok   the compositor shell's handler tables are complete"
else
    python3 tools/check_compositor_modules.py || true
    failures=$((failures + 1))
fi

if std/protocols/wayland/materialize.sh --check "$compiler" > /dev/null 2>&1; then
    echo "ok   std/src/wayland/generated is current"
else
    echo "FAIL std/src/wayland/generated is stale; run std/protocols/wayland/materialize.sh"
    failures=$((failures + 1))
fi

if [[ $failures -ne 0 ]]; then
    echo "$failures failure(s)"
    exit 1
fi
