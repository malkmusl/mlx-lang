# WebKit, built by this repository

WPE WebKit and the libraries it needs, built with this repository's own
toolchain alone: `./mlx build` (build.mlx, std.build) declares the steps,
mlx-cc compiles every C and C++ file, mlx-ar makes the archives, the
Mlx compiler's linker links, mlxlibcpp and mlx-unicode (compiler/libc/icu,
ICU's C API over std.unicode) are the libraries WebKit runs on. What WebKit's
CMake build makes with Perl, Python, Ruby and gperf is made here by
programs written in Mlx (generators/), and their output is that of
WebKit's own generators to the byte.

The sources are WPE WebKit 2.54.1's tree: `WEBKIT_SOURCE` (the directory
with `Source/`), by default projects/webkit/upstream, the release tarball
as it is and never modified (UPSTREAM.md: what was imported, how to
upgrade; tools/check_webkit_upstream.sh holds the tree to it). The
default is the path in the checkout, so the compiles' command lines, and
the result cache's entries, are the same in every checkout and worktree.

Two of WebKit's ports are built, by the same steps from a description
of each (`Port` in build.mlx): JSCOnly (JavaScriptCore alone, the
generic event loop) and WPE, whose lower layers stand on GLib, GObject
and GIO, here mlx-glib (compiler/libc/glib). A third is this
repository's own, PlatformMlx (PORT.md): WebCore and PAL on JSCOnly's
lower layers, with no GLib. Voyager, the browser of the Mlx desktop,
runs on it: [projects/voyager/README.md](../voyager/README.md), with
pictures.

    ./mlx build webkit-bmalloc        bmalloc and libpas (libbmalloc.a)
    ./mlx build webkit-wtf            WTF, the JSCOnly port, on mlx-unicode (libWTF.a)
    ./mlx build webkit-jsc-derived    what JavaScriptCore's build generates
    ./mlx build webkit-webcore-derived  what WebCore's build generates (the WPE port)
    ./mlx build webkit-jsc            JavaScriptCore: the LLInt in x86-64 assembly, Baseline JIT and DFG (libJavaScriptCore.a)
    ./mlx build webkit-jsc-shell      mlx-out/webkit/bin/jsc, on mlxlibc alone (below)
    ./mlx build webkit-angle          ANGLE, WebGL's OpenGL ES (libANGLE.a, libGLESv2.a)

    ./mlx build webkit-wpe-bmalloc    the WPE port's bmalloc
    ./mlx build webkit-wpe-wtf        WTF for WPE (PlatformWPE.cmake's sources) on mlx-glib and mlx-unicode
    ./mlx build webkit-wpe-jsc-derived  what JavaScriptCore's build generates for WPE
    ./mlx build webkit-wpe-jsc        JavaScriptCore for WPE, C_LOOP, with its GLib API and the remote inspector's GLib sources
    ./mlx build webkit-wpe-jsc-shell  mlx-out/webkit/wpe/bin/jsc
    ./mlx build webkit-wpe-wtf-test   mlx-out/webkit/wpe/bin/wtf-test (tests/wtf-wpe.cpp)
    ./mlx build webkit-wpe-jsc-glib-test  mlx-out/webkit/wpe/bin/jsc-glib (tests/jsc-glib.c)
    ./mlx build webkit-wpe-webcore    WebCore for WPE (libWebCore.a); not all of it compiles yet, see WEBCORE.md
    ./mlx build webkit-mlx-port       libmlxwebport.so and libmlxpixels.so, the Mlx side of the Mlx port (port/mlx)
    ./mlx build webkit-mlx-pal        PAL for the Mlx port (mlx-out/webkit/mlx/lib/libPAL.a)
    ./mlx build webkit-mlx-webcore    WebCore for the Mlx port (libWebCore.a); see PORT.md for what compiles
    ./mlx build webkit-mlx-webcore-test  mlx-out/webkit/mlx/bin/webcore-test (tests/webcore-mlx.cpp): all of it linked
    ./mlx build webkit-mlx-voyager    mlx-out/webkit/mlx/bin/voyager, the browser (projects/voyager)

    ./mlx build webkit                all of it (but WebCore)

    tools/check_webkit_generators.sh [jsconly|wpe]  the generated sources against those of a build by WebKit's generators (JSC_REFERENCE)
    tools/check_webcore_generators.sh WebCore's likewise (WEBCORE_REFERENCE, a WPE build's WebCore/DerivedSources)
    tools/check_wpe_wtf.sh            WTF (WPE) at work: run loop, timers, work queues, strings, URLs
    tools/check_wpe_jsc.sh            JavaScriptCore (WPE) at work: jsc on tests/wpe.js, the GLib API's tests/jsc-glib.c
    tools/check_jsc_mlxlibc.sh        jsc (JSCOnly) on mlxlibc: tests/jsc/*.js as the glibc-linked jsc prints them, no glibc in the process
    tools/check_webkit_mlx_port.sh    the Mlx port linked whole on mlxlibc: nothing left unresolved, a Page made (PORT.md, M2)

How many jobs (`-j N`) is decided by memory, not cores: mlx-cc keeps a
whole unit in one arena until its end, and a WebCore unified source
takes 3–4.5 GB resident there (the JSBindings ones more; a WTF file
0.6 GB, a JSC unified source 1–2 GB). On a machine with 15 GB and four
cores, `-j 4` holds for every target but `webkit-wpe-webcore`, which
runs at `-j 2` (three of its largest units at once get one of them
killed by the kernel, exit 137); 32 GB runs WebCore at `-j 4` too.
Where the time and the memory go, and what was done about them, is in
docs/internals/build-time-notes.md.

The JSCOnly port's objects go to mlx-out/webkit/obj, its archives to
mlx-out/webkit/lib, what is generated to mlx-out/webkit/generated
(JavaScriptCore/ for JSC's, WebCore/ for WebCore's); the WPE port's to
mlx-out/webkit/wpe/obj, lib, generated and bin; the Mlx port's to
mlx-out/webkit/mlx/ (its archives in lib, beside which it links
JSCOnly's libJavaScriptCore.a, libWTF.a, libbmalloc.a and libSkia.a).

## The ports

A `Port` says what WebKit's CMake build takes from `Options<PORT>.cmake`
and the `Platform<PORT>.cmake` files of each library: the configuration
header's lines (`cmakeconfig.h`, NAME VALUE, in config.mlx), the
feature defines the generators take, where the files go, the defines
of bmalloc's, WTF's and JavaScriptCore's sources (as the reference
build's compile lines have them), the source lists, the include
directories and libraries beyond every port's. The steps of a port
other than JSCOnly are named with its tag (`webkit-wpe-wtf`,
`wpe-libWTF.a`, `wpe-wtf/WTF/wtf/URL.cpp`); the generators are
programs shared by the ports.

| | JSCOnly | WPE |
|---|---|---|
| configuration | `config.JSC_ONLY` | `config.WPE`: the `cmakeconfig.h` of a WPE build with C_LOOP, Skia, no video or web audio |
| WTF's sources | `lists/wtf.txt` | `lists/wtf-wpe.txt` (the reference build's 189: `wtf/glib`, `generic/MainThreadGeneric`, `WorkQueueGeneric`, `linux`, `posix`, `unix`, `android`) |
| JavaScriptCore's source lists | `Sources.txt` | and `inspector/remote/SourcesGLib.txt` |
| JavaScriptCore's sources apart | | `lists/jsc-glib-sources.txt` (the GLib API, `API/glib`) |
| forwarding headers | `lists/jsc-headers.txt` | and `lists/jsc-headers-glib.txt` (the remote inspector's) |
| JavaScriptCore's GLib API | | `JavaScriptCoreGLib/`: `jsc/*.h` of `lists/jsc-glib-api.txt` (the 2022 API), `JSCVersion.h`, `Headers/jsc` |
| defines | `BUILDING_JSCONLY__` | `BUILDING_WPE__`, `JSC_GLIB_API_ENABLED`, `GETTEXT_PACKAGE`, `PKGDATADIR` |
| beyond mlx-unicode | | mlx-glib's headers and `libmlxglib.so` |
| C library of its programs | mlxlibc: `mlx-out/libc/libmlxc.so.1` is their loader (`Port.mlxlibc`) | the system's (glibc) |

The inspector's protocol follows each port's feature defines
(`ENABLE_REMOTE_INSPECTOR` and the others of WPE). For WPE, every file
of JavaScriptCore's DerivedSources is the reference build's to the
byte but `LLIntAssembly.h`: the interpreter's offsets are those of the
compiler that compiled the offsets extractor, and GCC lays out
`[[no_unique_address]]` members, which mlx-cc does not, otherwise (in
the WPE configuration `JSC::VM`'s first members). The check compares
it with what WebKit's own offlineasm (Ruby) makes of mlx-cc's
extractor, and that is the same to the byte.

The JSCOnly port's jsc runs on mlxlibc alone, the first milestone of
the Mlx port (PORT.md, M1): it names mlxlibc's loader
(`mlx-out/libc/libmlxc.so.1`, absolute in the checkout) as its
interpreter and mlx-unicode by its path, so it starts with an empty
environment and nothing of glibc in the process: `libc.so.6` is the
loader itself, `libm.so.6` mlxlibc's beside it, mlxlibcpp its C++
library. What jsc asked of glibc beyond mlxlibc was `regcomp` and
`regexec` (JavaScriptCore's configuration files), now in mlxlibc, and
a main thread's stack that `pthread_getattr_np` describes (JSC's stack
limit; mlxlibc said 0 before, and every script overflowed).
`tests/jsc/*.js` are scripts of Intl (node's output), the core language,
number formatting (`numbers.js -- currency`, `-- percent`), a stress of
the runtime (classes, closures, strings and regular expressions, JSON,
typed arrays, Maps, proxies, promises, BigInts, Dates), sorting and typed arrays; their
`.expected` files are what the glibc-linked jsc printed, and
tools/check_jsc_mlxlibc.sh holds the mlxlibc one to them.

`tests/wtf-wpe.cpp` runs WTF (WPE) on mlx-glib: `RunLoop::run()` on
GLib's main loop with a repeating `RunLoop::Timer` and
`RunLoop::dispatchAfter`, `WorkQueue::create` and `dispatch` from its
thread back to the main one, `WTF::String` (UTF-8, case, splitting,
numbers) and `URL` (parsing, relative URLs, file paths).
`tests/wtf-wpe.expected` is what the same program prints built by GCC
against the reference build's WTF and GLib 2.80.

`tests/jsc-glib.c` is a C program of JavaScriptCore's GLib API for WPE
(`<jsc/jsc.h>`: a context evaluating scripts, values made from C, C
functions and a C class called from JavaScript, an exception), and
`tests/wpe.js` a script for the WPE port's jsc; their `.expected` files
are what JavaScriptCore prints for them (`wpe-js.expected` is node's
output with JSC's wording of the ReferenceError). Built by mlx-cc, jsc
prints `wpe-js.expected`, and jsc-glib prints every line of
`jsc-glib.expected` up to `done`, then crashes while its context's VM
is destroyed (`JSC::Heap::lastChanceToFinalize` destroying a cell), so
check_wpe_jsc.sh still fails on it.

## Parts

| File | What |
|---|---|
| `build.mlx` | The steps: the libraries from WebKit's source lists, the generators and their outputs, the forwarding headers (`<bmalloc/...>`, `<JavaScriptCore/...>`), the configuration header |
| `config.mlx` | The JSCOnly and WPE configurations (`cmakeconfig.h`'s defines) and their feature defines |
| `webcore.mlx` | WebCore's generated sources (WPE): the generators run as WebCore's CMake files run its scripts, gperf after them, the copies of the source lists and their unified sources |
| `angle.mlx` | ANGLE as WPE builds it: its configuration (defines, include directories, ANGLEPrefix.h first), the headers it gives WebCore (ANGLE/Headers, includes adjusted as adjust-angle-include-paths.py does) |
| `unified.mlx` | Unified sources: generate-unified-source-bundles.py's bundles of a source list (Sources.txt), made while the steps are declared |
| `lists/` | Source lists the build takes from WebKit's CMake files: WTF's and bmalloc's sources for each port, the `.lut.h` sources, JSC's headers, builtins and inspector domains; WebCore's IDL files (in CMake's order, which the bindings' batches follow), builtins, user agent style sheets, media controls' style sheets and scripts, AT-SPI interfaces, its forwarding headers, include directories and sources compiled apart; ANGLE's sources of libANGLE.a and libGLESv2.a and its public headers |
| `WEBCORE.md` | WebCore for WPE: the libraries it needs and what this repository has of them, and how far mlx-cc compiles it |
| `generators/` | WebKit's code generators in Mlx (below) |
| `tests/` | Programs of the WPE port and what they print: `wtf-wpe.cpp` (WTF), `jsc-glib.c` (JavaScriptCore's GLib API), `wpe.js` (for its jsc); `jsc/`, scripts for the JSCOnly jsc on mlxlibc |
| `PORT.md` | The Mlx port of WebKit (PlatformMlx): its design, milestones, and what of the C API shims (compiler/libc) and the WPE port it retires |

## The generators

| Program | Port of | Makes |
|---|---|---|
| `hashtable.mlx` (webkit-hash-table) | create_hash_table (Perl) | the 102 `.lut.h` static hash tables |
| `bytecodes.mlx` (+ `bytecodelist.mlx`) | generator/main.rb (Ruby DSL of BytecodeList.rb) | Bytecodes.h, BytecodeStructs.h, BytecodeIndices.h, InitBytecodes.asm, BytecodeDumperGenerated.cpp |
| `offlineasm/` (webkit-offlineasm) | offlineasm (Ruby), the C_LOOP backend | LLIntDesiredSettings.h, LLIntDesiredOffsets.h, LLIntAssembly.h (from the extractors mlx-cc compiles) |
| `builtins.mlx` (+ `builtinsmodel.mlx`, `pyregex.mlx`) | generate-js-builtins.py, wkbuiltins | JSCBuiltins.h/.cpp |
| `preferences.mlx` (+ `preferencesyaml.mlx`) | WTF's GeneratePreferences.rb and its ERB template, a YAML reader | JSCWebPreferenceOptions.h |
| `inspectorjson.mlx`, `inspector.mlx` (+ `inspector*.mlx`) | generate-combined-inspector-json.py, generate-inspector-protocol-bindings.py | CombinedDomains.json, inspector/*.h, .cpp, .js |
| `airopcodes.mlx` | b3/air/opcode_generator.rb | AirOpcode.h, AirOpcodeUtils.h, AirOpcodeGenerated.h |
| `wasmops.mlx`, `wasmomg.mlx` (+ `wasmjson.mlx`) | generateWasmOpsHeader.py, generateWasmOMGIRGeneratorInlinesHeader.py | WasmOps.h, WasmOMGIRGeneratorInlines.h |
| `keywordlookup.mlx` | KeywordLookupGenerator.py | KeywordLookup.h |
| `lexerunicode.mlx` | generateLexerUnicodePropertyTables.py | LexerUnicodePropertyTables.h |
| `regextables.mlx` | yarr/create_regex_tables | yarr/RegExpJitTables.h |
| `yarrcanonicalize.mlx` | generateYarrCanonicalizeUnicode | yarr/YarrCanonicalizeUnicode.cpp |
| `yarrunicode.mlx` (+ `ucdsupport.mlx`) | generateYarrUnicodePropertyTables.py | yarr/UnicodePatternTables.h |
| `glibapi.mlx` (webkit-glib-api) | Scripts/glib/generate-api-header.py with unifdef; CMake's configure_file | the GLib API's headers (WPE: JavaScriptCoreGLib/DerivedSources/jsc/*.h, JSCVersion.h) |
| `support.mlx`, `rapidhash.mlx` | | what the generators share; WTF's string hash |

WebCore's (`webcore.mlx` runs them):

| Program | Port of | Makes |
|---|---|---|
| `gperf.mlx` (webkit-gperf, + `gperf*.mlx`) | GNU gperf 3.1, as the scripts and make-hash-tools.pl run it | CSSPropertyNames.cpp, CSSValueKeywords.cpp, HTTPHeaderNames.cpp, the SelectorPseudo*Map.cpp lookups, ColorData.cpp |
| `cssproperties.mlx` (+ `cssprops*.mlx`, `csstext.mlx`) | css/scripts/process-css-properties.py | CSSPropertyNames.h/.gperf, CSSPropertyParsing, the Style* builders, extractors and interpolation maps, CSSStyleProperties+PropertyNames.idl |
| `cssvalues.mlx` | process-css-values.py | CSSValueKeywords.in/.h/.gperf |
| `cssselectors.mlx` | process-css-pseudo-selectors.py | CSSSelectorEnums.h, CSSSelectorInlines.h, UserAgentParts, the SelectorPseudo*Map.gperf inputs |
| `cssarrays.mlx` (+ `csspreprocessor.mlx`) | css/make-css-file-arrays.pl | UserAgentStyleSheets.h, UserAgentStyleSheetsData.cpp |
| `cssjsarrays.mlx`, `cssmin.mlx`, `cssjsmin.mlx`, `cssxxd.mlx` (+ `cssminify.mlx`) | make-js-file-arrays.py, cssmin.py, jsmin.py, xxd.pl | UserAgentScripts.h/Data.cpp, XMLViewer.min.css/.js, XMLViewerCSS.h, XMLViewerJS.h |
| `csscat.mlx` (webkit-cat) | `cmake -E cat` | ModernMediaControls.css, ModernMediaControls.js |
| `names.mlx` (+ `names*.mlx`) | dom/make_names.pl | HTMLNames, SVGNames, MathMLNames, XLink/XML/XMLNS names, the element factories and wrapper factories, WebKitFontFamilyNames, TagName, NodeName, Namespace |
| `events.mlx`, `eventsfactory.mlx` | make-event-names.py, make_event_factory.pl | EventNames.h/.cpp; EventFactory.cpp, EventInterfaces.h, EventHeaders.h and EventTarget's |
| `httpheaders.mlx`, `entities.mlx` | create-http-header-name-table, create-html-entity-table | HTTPHeaderNames.gperf/.h/.serialization.in; HTMLEntityTable.cpp |
| `builtins.mlx` | generate-js-builtins.py (--framework WebCore, --wrappers-only) | the *Builtins.h/.cpp of each object, WebCoreJSBuiltins, WebCoreJSBuiltinInternals |
| `bindings.mlx` (+ `bindings*.mlx`, `idlparser.mlx`, `idlmodel.mlx`) | generate-bindings-all.pl: preprocess-idls.pl, CodeGeneratorJS.pm | the JS*.h/.cpp/.dep of the IDL files, DOMIsoSubspaces.h, DOMConstructors.h, the global scopes' constructor IDL files, supplemental_dependency.tmp |
| `webcoresettings.mlx` | Scripts/GenerateSettings.rb and its ERB templates | Settings.h/.cpp, InternalSettingsGenerated.h/.cpp/.idl |
| `webcorelog.mlx`, `webcoresync.mlx` | generate-log-declarations.py, generate-process-sync-data.py | WebCoreLogDefinitions.h, WebCoreVirtualLogFunctions.h; Document/FrameTree SyncData and SyncClient |
| `webcoredomjit.mlx` | domjit/generate-abstract-heap.rb | DOMJITAbstractHeapRepository.h |
| `webcoreatspi.mlx` | gdbus-codegen 2.80 (--interface-info-header/-body) | AccessibilityAtspiInterfaces.h/.c |

Every source JavaScriptCore's build generates (JSCOnly: 300 files, the
167 unified bundles and the copy of Sources.txt among them; WPE: 302,
with 168 bundles and SourcesGLib.txt, and the 9 headers of its GLib
API) is made so, and every file of
WebCore's DerivedSources for the WPE port (5464 files: the 518 unified
bundles and the copies of the source lists among them). Two of them
name paths and differ by those alone: ColorData.cpp's header repeats gperf's command line with its
output file, and supplemental_dependency.tmp lists the IDL files by
path, the generated one among them.

ANGLE's 305 sources (WebKit's CMake build compiles 307: two are its
precompiled headers, here `-include ANGLEPrefix.h`) compile with mlx-cc,
and libANGLE.a and libGLESv2.a are made. Four include `<zlib.h>`
(MemoryProgramCache.cpp, Program.cpp, angletypes.cpp and
third_party/zlib/google/compression_utils_portable.cc use zlib's deflate
and inflate streams): theirs are mlx-zlib's headers
(mlx-out/include/mlx-zlib, made by the step zlib-headers;
compiler/libc/zlib, over std.flate), and the program linking ANGLE
links mlx-out/lib/libmlxz.so.
