# Visualizable Format Ideas for PetitParser Examples

This document catalogs textual and non-textual formats that would make compelling pure-Dart parsers and interactive browser visualizers in `PetitParserExamples`.

## 1. Overview & Untapped Capabilities

`PetitParserExamples` currently ships **16 interactive browser demos** (`web/index.html`) across four categories:

- **Programming Languages (4):** Dart, Pascal, Python (`indent.dart`), Smalltalk — AST trees.
- **Interpreters & Engines (3):** Lisp, Prolog, RegExp (AST, NFA table, and match highlighting).
- **Mathematics & Expressions (2):** Math Evaluator, Math Plotter (WebGL 2D curves and animated 3D surfaces in `web/math/plot.dart`).
- **Data Formats & Protocols (7):** BibTeX (`stream.dart`), GEDCOM (live syntax highlighting and SVG family graph/fan/timeline/kinship views), JSON, Markdown, Tabular CSV/TSV, URI, XML/XPath.

Several powerful capabilities already present in `pubspec.yaml` have **zero** browser visualizers today:

- **`package:petitparser/debug.dart` & `reflection.dart`:** `trace`, `profile`, `backtrack`, `progress`, `diagnose`, `Analyzer`, `linter`, `transformParser`, and `optimize`.
- **`package:more/graph.dart`:** 10 graph layouts (GEDCOM uses only `LayeredLayout`, `TreeLayout`, `StressLayout`, plus `shortestPath` and `hasCycle`), `toDot`, `fromMermaid`, and 35+ graph algorithms (Tarjan SCC, PageRank, betweenness centrality, Louvain communities, planarity, min-cut, MST, topological sort).
- **`package:more/diff.dart` & `temporal.dart`:** Diffing and temporal utilities.
- **`package:data/numeric.dart`:** Pure-Dart `fft`, interpolation, curve fitting, matrices, and vectors.
- **`package:web` (`^1.1.2`):** Web Audio (`AudioContext`, `OscillatorNode`, `GainNode`, `AnalyserNode`), Compression Streams (`DecompressionStream` for `'deflate'` and `'deflate-raw'`), and Web MIDI (`MIDIAccess`).

### LOC Calibration & Quality Bar

Estimates below (`lib` + `web` LOC) are calibrated against the existing repository (`gedcom`: 4,630 `lib` + 2,523 `web`; `markdown`: 2,628 + 304; `math`: 203 + 1,791; `regexp`: 754 + 466; `uri`: 132 + 109). Per `AGENTS.md`, every example requires reusable pure-Dart code in `lib/<name>.dart` and `lib/src/<name>/`, near-100% unit test coverage using `package:checks`, mandatory `linter(parser)` verification, and a `test/readme_test.dart` entry (typically +35–50% additional test LOC beyond the `lib` + `web` estimates).

---

## 2. Non-Textual Formats in PetitParser 7.3.0

In `petitparser: ^7.3.0`, `Context.buffer` is a `String` and `Parser.parse(String input, {int start = 0})` does not accept `Uint8List` directly. Binary formats still work cleanly via a **Latin-1 byte-string bridge** (`String.fromCharCodes(Uint8List)`), where each UTF-16 code unit holds an unsigned byte `0x00..0xFF` and `buffer.codeUnitAt(pos)` reads it directly. Magic headers (such as `string('\x89PNG\r\n\x1a\n')` or `string('MThd')`) work directly, and reusable binary primitives (`byte`, `uint16BE/LE`, `uint32BE/LE`, `vlq`, `leb128`, `lengthPrefixed`) are 5–20 lines each as custom `Parser<T>` subclasses that pass `linter()`.

Five technical caveats must be engineered around:

1. **Never use browser `TextDecoder('latin1')`:** Under the WHATWG Encoding Standard, `'latin1'` and `'iso-8859-1'` alias Windows-1252, remapping `0x80–0x9F` (e.g., `0x80` to `U+20AC`) and silently corrupting binary streams. Always convert `Uint8List` chunks via `String.fromCharCodes(bytes)` or `dart:convert`'s `latin1.decode`.
2. **Avoid `pattern(...)` and `any().times(n)` on binary bytes:** `pattern()` treats leading `^` and `-` as range/negation metacharacters, and `any().times(n)` allocates `n` 1-character strings per match. Prefer `range()`, `predicate(n, ...)`, or allocation-free `Parser<int>` subclasses.
3. **Hex byte-offset errors:** `Context.toPositionString()` scans `\n` (`0x0A`) for `line:column`, which is meaningless on binary files. Format parse failures as hex byte offsets (e.g., `0x004A`).
4. **Memory ceiling:** Converting a `Uint8List` into a UTF-16 `String` doubles memory (~2 bytes per byte), making it well suited for KB to few-MB payloads (MIDI, PNG, DNS, TTF, Wasm, small WAV/ZIP), not huge multi-100 MB media files.
5. **Grammar architecture by format structure:**
   - *Sequential framed / TLV* (PNG, WAV, Wasm, Binary STL, Protobuf) fits a single top-down PetitParser grammar naturally.
   - *Stateful* (MIDI running status) must dispatch deterministically on peeked bytes (`< 0x80` vs. `>= 0x80`) without mutating external state across backtracking branches.
   - *Random-access / pointer-based* (TrueType `.ttf`, ZIP, DNS compression pointers) parses a header or directory first and invokes `subParser.parse(buffer, start: offset)` on slices.

Binary demos also share a compelling **3-Pane Anatomy Pattern**: **Drag-and-drop / Presets ↔ Color-coded Hex Dump ↔ Parsed Chunk/Field Tree ↔ Domain Visualizer**, where hovering any visual element highlights its exact byte range in the hex view.

---

## 3. Textual Format Candidates

### 1. ABC Music Notation (`.abc`)
- **Wikipedia:** [ABC notation](https://en.wikipedia.org/wiki/ABC_notation)
- **Visualization:** Interactive SVG sheet music engraving (clefs, key/time signatures, accidentals, beamed notes, chords, barlines, ties, lyrics) plus a live Web Audio synthesizer (`AudioContext` + `OscillatorNode` + `GainNode`) with a playhead synced to both score and source tokens.
- **Appeal:** **Very High.** Sight and sound in pure Dart; edits immediately update notation and playback.
- **Uniqueness:** First audio-visual music showcase; rich multi-section grammar (header fields `X: T: M: L: K:`, inline chords `[CEG]`, tuplets `(3abc`, grace notes `{g}`, repeats `|: ... :|`, multi-voice `V:`, and lyrics `w:`).
- **Complexity:** **Med–High to High** (~1,100–1,700 `lib` + ~1,300–2,000 `web`). Requires careful handling of barline accidental scoping, inline key/meter changes (`[K:D]`), repeat-ending jumps (`|1 ... :|2 ...`), and multi-voice horizontal alignment.

### 2. Chess PGN & FEN (`.pgn`)
- **Wikipedia:** [Portable Game Notation](https://en.wikipedia.org/wiki/Portable_Game_Notation), [Forsyth–Edwards Notation](https://en.wikipedia.org/wiki/Forsyth%E2%80%93Edwards_Notation) *(simpler sibling: [Smart Game Format](https://en.wikipedia.org/wiki/Smart_Game_Format))*
- **Visualization:** Interactive SVG chessboard with move scrubber, keyboard navigation, captured pieces, NAG/comment viewer (`!!`, `?!`, `$1`), bidirectional click sync with PGN source, and a **branching variation tree** laid out via `package:more/graph.dart`.
- **Appeal:** **Very High.** Universally recognizable; users can step through master games or drop `.pgn` files.
- **Uniqueness:** Clean tag/movetext/nested-RAV (`(...)`) grammar paired with stateful legal-move simulation and SAN disambiguation (`Nbd2`, `Rfe1`, `O-O-O`, `e8=Q+`, pins, en passant). *(Go SGF `.sgf` is a ~1,200–1,800 LOC sibling mapping `(...;B[pd](;W[dd])(;W[dp]))` directly onto `TreeLayout` + an SVG Goban.)*
- **Complexity:** **Medium** (~900–1,400 `lib` + ~900–1,300 `web`). Modular and straightforward to unit-test thoroughly.

### 3. Graphviz DOT (`.dot` / `.gv`)
- **Wikipedia:** [DOT (graph description language)](https://en.wikipedia.org/wiki/DOT_(graph_description_language))
- **Visualization:** Zero-JS Interactive SVG Graph Studio exposing all 10 `more/graph.dart` layouts (`Layered`, `Tree`, `Force`, `Stress`, `Radial`, `Circular`, `Spectral`, `Shell`, `Grid`), pan/zoom, live graph analytics (shortest path, SCCs, cycles, PageRank, centrality, Louvain communities, planarity, min-cut, MST), and round-trip export (`toDot` / `toMermaid`).
- **Appeal:** **High.** Iconic developer format; turns PetitParser and `more/graph.dart` into a pure-Dart Graphviz studio.
- **Uniqueness:** Completes the missing `parseDot` counterpart to `more/graph.dart`'s existing `ExportGraphExtension.toDot(...)` and generalizes GEDCOM's fixed schema to arbitrary attributed graphs.
- **Complexity:** **Medium** (~700–1,100 `lib` + ~900–1,400 `web`). *Scoping note:* `more`'s `LayeredLayout` does not compute compound-graph cluster packing or `rank=same` constraints, so `subgraph cluster_*` should be rendered as post-hoc bounding boxes (with HTML-like table labels simplified or deferred).

### 4. Mermaid Sequence Diagrams
- **Wikipedia:** [Mermaid (software)](https://en.wikipedia.org/wiki/Mermaid_(software)), [Sequence diagram](https://en.wikipedia.org/wiki/Sequence_diagram)
- **Visualization:** Crisp interactive SVG sequence diagrams (`participant`/`actor`, sync/async/dashed arrows `->>`, `-->>`, `-x`, activation bars `activate`/`deactivate`, `Note over A,B:`, nested frames `alt`/`else`/`opt`/`loop`/`par`/`end`) with step-by-step message replay synced to source lines.
- **Appeal:** **Very High.** One of the most widely used text-to-diagram syntaxes today; instantly legible to engineers.
- **Uniqueness:** Complements (rather than duplicates) `more/graph.dart`'s hand-written flowchart-only `fromMermaid`, demonstrating a clean nested block/statement grammar with **100% deterministic, zero-overlap SVG layout**.
- **Complexity:** **Low–Medium** (~400–650 `lib` + ~650–1,000 `web`). Much simpler layout geometry than DOT clusters.

### 5. EBNF / PEG Grammar & PetitParser Debugger Workbench
- **Wikipedia:** [Extended Backus–Naur form](https://en.wikipedia.org/wiki/Extended_Backus%E2%80%93Naur_form), [Parsing expression grammar](https://en.wikipedia.org/wiki/Parsing_expression_grammar), [Syntax diagram](https://en.wikipedia.org/wiki/Syntax_diagram)
- **Visualization:** Interactive SVG Railroad (syntax) diagrams + live runtime compilation into a `Parser` + **`reflection.dart` & `debug.dart` Dashboard** (linter diagnostics, FIRST/FOLLOW sets, left-recursion cycle visualizer, `trace` tree, `profile` hotspot bars, `progress` cursor chart, `backtrack` heatmap, and `optimize()` node-count diff). Supports inspecting both user-written grammars and existing repository grammars (JSON, URI, Math, RegExp).
- **Appeal:** **High** for PetitParser users, compiler engineers, and educators.
- **Uniqueness:** **Highest meta-value in this list**, directly showcasing `debug.dart` and `reflection.dart` which currently lack web demos.
- **Complexity:** **Med–High** (~850–1,300 `lib` + ~1,200–1,700 `web`). Must gate live execution on `linter()` (blocking `LeftRecursion` and `NullableRepeater`) plus an activation-budget wrapper so user grammars cannot freeze the browser tab.

### 6. SVG Path Data (`d="..."`)
- **Wikipedia:** [SVG](https://en.wikipedia.org/wiki/SVG)
- **Visualization:** Interactive SVG coordinate canvas for all path commands (`M/L/H/V/C/S/Q/T/A/Z`, absolute and relative) with draggable anchor points, Bézier control handles, elliptical arc overlays, step-by-step draw animation, and **bidirectional text sync** (dragging handles rewrites `d`).
- **Appeal:** **High.** Tactile, immediate, and practically useful for UI/SVG authoring.
- **Uniqueness:** Textbook demonstration of why **scannerless PEG parsing beats naive regex tokenizers** (implicit repeated commands, whitespace-free numbers like `M10-20.5.3`, concatenated 1-bit arc flags `a25,25 0 1150,25`).
- **Complexity:** **Medium** (~450–650 `lib` + ~900–1,300 `web`).

### 7. Wavefront OBJ (`.obj`) & Dual ASCII/Binary STL (`.stl`)
- **Wikipedia:** [Wavefront .obj file](https://en.wikipedia.org/wiki/Wavefront_.obj_file), [STL (file format)](https://en.wikipedia.org/wiki/STL_(file_format))
- **Visualization:** Interactive WebGL 3D Mesh Viewer (orbit/pan/zoom camera, wireframe / flat / Phong / normal shading, bounding-box & triangle/manifold stats, `stream.dart` progress).
- **Appeal:** **Very High.** Spinning 3D meshes in pure-Dart WebGL is an immediate showstopper.
- **Uniqueness:** First 3D file format in the repo, building on the WebGL + `Matrix4` pattern from `web/math/plot.dart`. **Dual STL bonus:** STL defines both an ASCII and a Binary specification for the exact same triangle-mesh AST—a dual-parser STL demo uniquely contrasts textual and binary PetitParser grammars side-by-side. *(Use non-indexed `drawArrays` or `OES_element_index_uint` to avoid WebGL 1's 65,535-vertex `Uint16` index cap.)*
- **Complexity:** **Medium** (~500–800 `lib` + ~1,000–1,400 `web`; tighter for STL).

### 8. G-code Toolpaths (`.gcode`)
- **Wikipedia:** [G-code](https://en.wikipedia.org/wiki/G-code)
- **Visualization:** Interactive WebGL 3D **layer-by-layer toolpath visualizer** with a layer height slider, animated printhead scrubber, travel vs. extrusion vs. feedrate color modes, filament length & estimated print-time metrics, and `stream.dart` line streaming for real slicer files.
- **Appeal:** **Very High** (makers, 3D printing, robotics, CNC).
- **Uniqueness:** Structurally distinct from static meshes—a temporal modal state machine tracking `G90`/`G91` (absolute/relative), `G0`/`G1` linear moves, `G2`/`G3` circular arcs, `E` extrusion, `F` feedrate, and `M104`/`M140` temperatures.
- **Complexity:** **Medium** (~450–700 `lib` + ~950–1,350 `web`).

### 9. LaTeX Math Typesetter
- **Wikipedia:** [LaTeX](https://en.wikipedia.org/wiki/LaTeX)
- **Visualization:** Pure-Dart **SVG Mathematical Typesetter** rendering fractions (`\frac`), roots (`\sqrt[n]{x}`), stacked sums/integrals (`\sum_{i=1}^n`), nested super/subscripts, stretchable delimiters (`\left( ... \right)`), Greek letters, and matrices (`\begin{pmatrix}...\end{pmatrix}`) with zero MathJax/KaTeX.
- **Appeal:** **Very High.** Visually striking and directly complements Math Evaluator and Math Plotter.
- **Uniqueness:** Showcases recursive TeX command/group parsing driving a classic **2D box-and-baseline layout engine**.
- **Complexity:** **Med–High** (~650–1,000 `lib` + ~950–1,450 `web`) scoped to core math mode.

### 10. Spreadsheet Formulas & Reactive Dependency DAG
- **Wikipedia:** [Spreadsheet](https://en.wikipedia.org/wiki/Spreadsheet)
- **Visualization:** Editable mini-spreadsheet parsing Excel-style formulas (`=SUM(A1:B5) * IF(C1>0, $D$1, 0)`) alongside an interactive **Cell Dependency Graph** (`more/graph.dart`) highlighting recalculation order (`topologicalSort`), precedent/dependent tracing, and circular-reference detection (`hasCycle()` → `#CIRC!`).
- **Appeal:** **High.** Universally familiar, hands-on, and immediately reactive.
- **Uniqueness:** Unites `ExpressionBuilder`, cell/range reference syntax, reactive evaluation, and `more/graph.dart` DAG algorithms.
- **Complexity:** **Medium** (~500–800 `lib` + ~800–1,200 `web`).

### 11. SMILES Chemical Notation
- **Wikipedia:** [Simplified Molecular Input Line Entry System](https://en.wikipedia.org/wiki/Simplified_Molecular_Input_Line_Entry_System)
- **Visualization:** 2D Skeletal Molecule SVG (rings, single/double/triple/aromatic bonds, heteroatom colors, implicit hydrogens) plus molecular formula, molar mass, SSSR ring count, and graph metrics via `more/graph.dart`.
- **Appeal:** **High.** Pasting Caffeine (`CN1C=NC2=C1C(=O)N(C(=O)N2C)C`) and seeing a crisp skeletal diagram is memorable.
- **Uniqueness:** Linearized cyclic graph grammar (ring-closure digits `c1ccccc1` / `%10`, nested branches `(...)`, bracketed atoms `[13CH3+]`).
- **Complexity:** **Medium (scoped)** / **High (general)** (~600–1,000 `lib` + ~800–1,300 `web`). General 2D chemical depiction (bridged/spiro polycycles, `E`/`Z` stereo, collision avoidance) is hard; keep it Medium by targeting acyclic chains and isolated/simple fused 5–6-membered rings with a `StressLayout` fallback for complex polycycles.

### 12. Newick / Nexus Phylogenetic Trees
- **Wikipedia:** [Newick format](https://en.wikipedia.org/wiki/Newick_format), [Nexus file](https://en.wikipedia.org/wiki/Nexus_file)
- **Visualization:** Interactive SVG Evolutionary Trees — Rectangular Phylogram (scaled branch lengths), Cladogram, Radial/Circular Fan, and Unrooted views — with clade collapse, rerooting, and MRCA evolutionary distance calculation.
- **Appeal:** **Med–High.** Visually gorgeous with Tree of Life or programming-language-lineage presets.
- **Uniqueness:** Tiny recursive grammar (~100–250 LOC) with outsized visual payoff.
- **Complexity:** **Low–Medium** (~350–600 `lib` + ~700–1,000 `web`).

### 13. L-Systems & Parametric Turtle Graphics
- **Wikipedia:** [L-system](https://en.wikipedia.org/wiki/L-system), [Turtle graphics](https://en.wikipedia.org/wiki/Turtle_graphics)
- **Visualization:** Interactive SVG/Canvas fractal & botanical generator (Koch, Dragon, Hilbert, Sierpiński, stochastic plants) with iteration/angle/seed sliders and animated turtle drawing.
- **Appeal:** **High.** Instantly visual and playful.
- **Uniqueness:** PetitParser parses a parametric generative grammar DSL reusing `ExpressionBuilder` for guards/expressions (`A(x) : x > 1 -> F(x)[+A(x*0.7)][-A(x*0.7)]`).
- **Complexity:** **Low–Medium** (~400–700 `lib` + ~700–1,000 `web`).

### 14. iCalendar (`.ics`) & `RRULE`
- **Wikipedia:** [iCalendar](https://en.wikipedia.org/wiki/ICalendar)
- **Visualization:** Month/Week/Agenda calendar grid expanding `RRULE` schedules (`FREQ=MONTHLY;BYDAY=-1FR`), `EXDATE`/`RDATE`, and drag-and-drop `.ics` inspection.
- **Appeal:** **Med–High.** Practical everyday format that demystifies cryptic `RRULE` strings.
- **Uniqueness:** RFC 5545 physical line unfolding (`CRLF` + space/tab continuations), nested `BEGIN:VEVENT ... END:VEVENT`, and `RRULE` sub-grammar.
- **Complexity:** **Medium** (~750–1,200 `lib` + ~800–1,200 `web`) scoped to UTC/floating/fixed-offset times (`more/temporal.dart` helps with date math, not full RFC 5545 `RRULE`/`VTIMEZONE` DST rules).

### 15. ChordPro (`.cho`)
- **Wikipedia:** [ChordPro](https://en.wikipedia.org/wiki/ChordPro)
- **Visualization:** Rendered songsheet with inline chord alignment, SVG guitar/ukulele chord fingering diagrams, and live key transposition.
- **Appeal:** **Med–High.** Lighter musical alternative to ABC notation that musicians immediately understand.
- **Uniqueness:** Interleaved directive tags (`{title: ...}`, `{chorus}`) and inline `[Am]lyrics` paired with chord-voicing rendering and transposition arithmetic.
- **Complexity:** **Low–Medium** (~400 `lib` + ~650 `web`).

### 16. Geospatial WKT (Well-Known Text)
- **Wikipedia:** [Well-known text representation of geometry](https://en.wikipedia.org/wiki/Well-known_text_representation_of_geometry)
- **Visualization:** 2D SVG/Canvas map projection (`POINT`, `LINESTRING`, `POLYGON` with holes, `MULTIPOLYGON`), ring-winding arrows, and area/perimeter/centroid inspection.
- **Appeal:** **Med–High.** Clean GIS/spatial showcase without needing external tile servers.
- **Uniqueness:** Nested coordinate tuples and multi-ring geometry validation.
- **Complexity:** **Low–Medium** (~400 `lib` + ~750 `web`).

### 17. Unified Diff / Git Patch (`.diff`)
- **Wikipedia:** [Diff (Unified format)](https://en.wikipedia.org/wiki/Diff#Unified_format)
- **Visualization:** Side-by-side / unified diff viewer with collapsible hunks, hunk line-count validation, and intra-line word diffing via `package:more/diff.dart`.
- **Appeal:** **Med–High.** Everyday developer format; puts `more/diff.dart` to work in the browser.
- **Uniqueness:** Context-sensitive hunk validation (`@@ -a,b +c,d @@`) verifying exact `+`/`-`/context line counts.
- **Complexity:** **Low–Medium** (~450 `lib` + ~750 `web`).

### 18. Cron Expressions
- **Wikipedia:** [Cron](https://en.wikipedia.org/wiki/Cron)
- **Visualization:** Token-colored 5/6-field breakdown, plain-English explanation, next-N execution timeline, and a yearly schedule density heatmap.
- **Appeal:** **Med–High.** Practical, approachable, and instantly testable.
- **Uniqueness:** Compact range/step/list/weekday grammar (`*/15 9-17 * * MON-FRI`) driving a forward schedule iterator.
- **Complexity:** **Low** (~350 `lib` + ~500 `web`).

### 19. SQL DDL (`CREATE TABLE`)
- **Wikipedia:** [Data definition language](https://en.wikipedia.org/wiki/Data_definition_language)
- **Visualization:** Interactive Entity-Relationship (ER) schema diagram (`more/graph.dart` `LayeredLayout`) showing columns, primary/foreign keys, cardinality edges, and dialect checks.
- **Appeal:** **High.** Classic software engineering visualization.
- **Uniqueness:** Relational constraint extraction (`REFERENCES`, composite keys, `CHECK` constraints) mapped to ER graph layout.
- **Complexity:** **Medium** (~600 `lib` + ~800 `web`).

*(Note on other common textual formats such as YAML, TOML, INI, SemVer, HTTP headers, or Dockerfile: they make good parser exercises—YAML also exercises `indent.dart`—but visually they reduce to another tree or key-value view rather than introducing a distinct visual modality.)*

---

## 4. Binary Format Candidates

### 20. Standard MIDI File (`.mid`)
- **Wikipedia:** [MIDI](https://en.wikipedia.org/wiki/MIDI)
- **Visualization:** Multi-track interactive **Piano Roll** (Canvas/SVG) + **Live Web Audio Polyphonic Synth** (`AudioContext`) with moving playhead + **Synchronized Hex Dump & Chunk/Event Tree** (`MThd`, `MTrk`, tempo map, lyrics, NoteOn/NoteOff). *(Bonus: `MIDIAccess` in `package:web` can stream live Web MIDI output.)*
- **Appeal:** **Very High (Showstopper).** Turning raw binary bytes into a playable piano roll in pure Dart is unforgettable.
- **Uniqueness:** Proves PetitParser on real binary protocols: magic headers, big-endian integers, length-prefixed tracks, **VLQ delta-times**, and **running status** (deterministic dispatch without backtracking corruption).
- **Complexity:** **Med–High** (~800–1,200 `lib` + ~1,200–1,700 `web`).

### 21. PNG Image Container (`.png`)
- **Wikipedia:** [PNG](https://en.wikipedia.org/wiki/PNG)
- **Visualization:** Byte-accurate **Chunk & Hex Anatomy Explorer** (`\x89PNG\r\n\x1a\n`, `IHDR`, `PLTE`, `tRNS`, `gAMA`, `pHYs`, `tEXt`/`iTXt`, `IDAT`, `IEND`), proportional chunk-size bar, live **CRC-32 verification**, palette swatches, image preview, and—concatenating `IDAT` chunks through browser `DecompressionStream('deflate')`—a **per-scanline filter-type heatmap** (`None`/`Sub`/`Up`/`Average`/`Paeth`), plus optional metadata-strip & re-download.
- **Appeal:** **High.** Everyone has PNGs to drag and drop; immediately educational.
- **Uniqueness:** Cleanest, purest showcase of **binary TLV (Type-Length-Value) combinators** and checksum validation.
- **Complexity:** **Low–Medium** (~500–800 `lib` + ~850–1,250 `web`).

### 22. DNS Wire Format (RFC 1035)
- **Wikipedia:** [Domain Name System](https://en.wikipedia.org/wiki/Domain_Name_System)
- **Visualization:** **Wireshark-lite Interactive Packet Inspector** — RFC-style 32-bit header bitfield grid (`ID`, `QR`, `Opcode`, `AA`, `TC`, `RD`, `RA`, `RCODE`), clickable Question/Answer/Authority/Additional tree (`A`, `AAAA`, `CNAME`, `MX`, `TXT`, `NS`, `SOA`), synced hex dump, and **SVG arcs visualizing DNS name-pointer compression jumps (`0xC0 <offset>`)**.
- **Appeal:** **High.** Compact self-contained payloads (50–512 bytes) with zero memory overhead that every developer recognizes.
- **Uniqueness:** Showcases **bitfield unpacking** + **backward-jumping pointer compression** (cycle-safe offset resolution via `parse(buffer, start: ptr)`), structurally distinct from sequential TLV chunks.
- **Complexity:** **Low–Medium** (~450–700 `lib` + ~700–1,000 `web`).

### 23. WAV / RIFF Audio File (`.wav`)
- **Wikipedia:** [WAV](https://en.wikipedia.org/wiki/WAV), [Resource Interchange File Format](https://en.wikipedia.org/wiki/Resource_Interchange_File_Format)
- **Visualization:** RIFF Chunk Tree + Synced Hex Dump (`RIFF`/`WAVE`, `fmt `, `data`, `LIST`/`INFO`) + **Interactive Multi-Channel Waveform** + **STFT Spectrogram** computed offline in pure Dart via `package:data/numeric.dart`'s `fft` (plus optional live `AnalyserNode` during Web Audio playback).
- **Appeal:** **High.** Rich audio-visual payoff with drag-and-drop `.wav` or synthesized presets.
- **Uniqueness:** Connects binary RIFF chunk parsing with `package:data/numeric.dart` FFT (currently unused in web demos).
- **Complexity:** **Low–Medium** (~400–650 `lib` + ~900–1,200 `web`).

### 24. TrueType Font (`.ttf`)
- **Wikipedia:** [TrueType](https://en.wikipedia.org/wiki/TrueType)
- **Visualization:** Interactive **Glyph & Outline Inspector** — parses the SFNT offset table and core tables (`head`, `maxp`, `hhea`, `hmtx`, `cmap` formats 4/12, `loca`, `glyf`, `name`), renders a clickable Unicode glyph grid, and draws any glyph in SVG showing **quadratic Bézier contours, on-curve/off-curve points, implied midpoints, composite glyph overlays, and typographic metrics**, synced with table hex bytes.
- **Appeal:** **Very High.** Deeply visual and tactile; rarely built from scratch in pure Dart.
- **Uniqueness:** Showcases **random-access offset-table binary parsing** + flag-compressed delta coordinates in `glyf`.
- **Complexity:** **Med–High** (~1,000–1,500 `lib` + ~900–1,300 `web`), explicitly excluding OpenType CFF/GSUB/GPOS.

### 25. WebAssembly Binary (`.wasm`)
- **Wikipedia:** [WebAssembly](https://en.wikipedia.org/wiki/WebAssembly)
- **Visualization:** Color-coded Hex Map of all Wasm sections (`Type`, `Import`, `Function`, `Table`, `Memory`, `Global`, `Export`, `Code`, `Data`), **WAT Disassembler**, section-size breakdown, and **Function Call Graph** via `more/graph.dart`.
- **Appeal:** **High** among compiler, PL, and Dart developers.
- **Uniqueness:** Showcases **LEB128 varints**, structured bytecode decoding, and cross-index linking into a call graph.
- **Complexity:** **Med–High to High** (~900–1,800 `lib` + ~1,000–1,400 `web`, depending on MVP 1.0 vs. GC/SIMD opcode scope).

### 26. Protocol Buffers Wire Format (`.pb`)
- **Wikipedia:** [Protocol Buffers](https://en.wikipedia.org/wiki/Protocol_Buffers)
- **Visualization:** Schema-less wire field tree + synced hex dump with interactive type-interpretation toggles (`varint`, `sint`, `fixed32/64`, `float/double`, `UTF-8`, nested submessage).
- **Appeal:** **High.** Very practical for backend and systems engineers debugging raw payloads without `.proto` schemas.
- **Uniqueness:** Minimal TLV tag/wire-type grammar (`(fieldNumber << 3) | wireType`) with heuristic recursive nested-message decoding.
- **Complexity:** **Low** (~350 `lib` + ~650 `web`).

### 27. ZIP Archive (`.zip`)
- **Wikipedia:** [ZIP (file format)](https://en.wikipedia.org/wiki/ZIP_(file_format))
- **Visualization:** Archive anatomy explorer showing End-of-Central-Directory, Central Directory, and Local File Headers, compression-ratio bars, CRC-32 verification, synced hex map, and `DecompressionStream('deflate-raw')` file preview.
- **Appeal:** **High.** Universally recognized binary container format.
- **Uniqueness:** Demonstrates **end-of-file anchored parsing** (locating EOCD near the end of the buffer, then jumping backward to the Central Directory and Local File Headers).
- **Complexity:** **Low–Medium** (~500 `lib` + ~750 `web`).

---

## 5. 2D Spatial / Non-Linear Text Formats

### 28. Conway's Game of Life RLE (`.rle`)
- **Wikipedia:** [Conway's Game of Life](https://en.wikipedia.org/wiki/Conway%27s_Game_of_Life), [Run-length encoding](https://en.wikipedia.org/wiki/Run-length_encoding)
- **Visualization:** Parses `.rle` metadata (`#N`, `#O`, `x = 36, y = 9, rule = B3/S23`) and 2D run-length patterns (`24bo$22bobo...34b2o!`) → **Interactive Canvas 2D Cellular Automaton Simulator** (play/pause/step/speed/draw, population sparkline, Gosper glider gun / Pulsar / Spaceships presets, editable `B.../S...` rule grammar).
- **Appeal:** **Very High.** Iconic, hypnotic, and immediately interactive.
- **Uniqueness:** Compact 2D run-length spatial grammar + rule notation; arguably the **highest visual-payoff-to-LOC ratio** of any candidate.
- **Complexity:** **Low** (~200–350 `lib` + ~550–850 `web`).

### 29. Guitar Tablature (`.tab`)
- **Wikipedia:** [ASCII tab](https://en.wikipedia.org/wiki/ASCII_tab)
- **Visualization:** Parses 6 vertically column-aligned string tracks (`e|---0-2-3---|`, hammer-ons `h`, pull-offs `p`, slides `/`, bends `b`) → SVG Tab + interactive fretboard + plucked-string Web Audio playback.
- **Appeal:** **High.** Relatable, musical, and interactive.
- **Uniqueness:** Column-synchronized multi-track 2D ASCII alignment across parallel lines.
- **Complexity:** **Medium** (~600–900 `lib` + ~900–1,200 `web`).

---

## 6. Summary Comparison Matrix

| # | Format | Kind | Primary Visualization | Appeal | Uniqueness | Complexity | Est. LOC (`lib`+`web`) |
| :- | :--- | :--- | :--- | :---: | :---: | :---: | :---: |
| 1 | [ABC Music Notation](https://en.wikipedia.org/wiki/ABC_notation) | Text | SVG Sheet Music + Web Audio | Very High | Very High | Med–High/High | 2,400–3,700 |
| 2 | [Chess PGN](https://en.wikipedia.org/wiki/Portable_Game_Notation) & [FEN](https://en.wikipedia.org/wiki/Forsyth%E2%80%93Edwards_Notation) | Text | SVG Board + Variation Tree | Very High | High | Medium | 1,800–2,700 |
| 3 | [Graphviz DOT](https://en.wikipedia.org/wiki/DOT_(graph_description_language)) | Text | Multi-layout SVG Graph + Analytics | High | High | Medium | 1,600–2,500 |
| 4 | [Mermaid Sequence](https://en.wikipedia.org/wiki/Mermaid_(software)) | Text | Animated SVG Sequence Diagram | Very High | High | Low–Med | 1,050–1,650 |
| 5 | [EBNF/PEG Workbench](https://en.wikipedia.org/wiki/Extended_Backus%E2%80%93Naur_form) | Text | SVG Railroad + Live Debugger | High | Very High | Med–High | 2,050–3,000 |
| 6 | [SVG Path `d`](https://en.wikipedia.org/wiki/SVG) | Text | Draggable Bézier Canvas + Bi-sync | High | High | Medium | 1,350–1,950 |
| 7 | [Wavefront OBJ](https://en.wikipedia.org/wiki/Wavefront_.obj_file) / [STL](https://en.wikipedia.org/wiki/STL_(file_format)) | Text (+Bin) | WebGL 3D Mesh Viewer | Very High | High | Medium | 1,500–2,200 |
| 8 | [G-code](https://en.wikipedia.org/wiki/G-code) | Text | WebGL 3D Layer Toolpath Viewer | Very High | Very High | Medium | 1,400–2,050 |
| 9 | [LaTeX Math](https://en.wikipedia.org/wiki/LaTeX) | Text | Pure-Dart SVG Math Typesetter | Very High | Very High | Med–High | 1,600–2,450 |
| 10 | [Spreadsheet Formulas](https://en.wikipedia.org/wiki/Spreadsheet) | Text | Reactive Grid + Dependency DAG | High | High | Medium | 1,300–2,000 |
| 11 | [SMILES](https://en.wikipedia.org/wiki/Simplified_Molecular_Input_Line_Entry_System) | Text | 2D Skeletal Molecule SVG | High | Very High | Med (scoped) | 1,400–2,300 |
| 12 | [Newick](https://en.wikipedia.org/wiki/Newick_format) / [Nexus](https://en.wikipedia.org/wiki/Nexus_file) | Text | Phylogram / Cladogram / Radial SVG | Med–High | High | Low–Med | 1,050–1,600 |
| 13 | [L-Systems](https://en.wikipedia.org/wiki/L-system) & [Turtle](https://en.wikipedia.org/wiki/Turtle_graphics) | Text | Fractal & Botanical SVG/Canvas | High | High | Low–Med | 1,100–1,700 |
| 14 | [iCalendar (`RRULE`)](https://en.wikipedia.org/wiki/ICalendar) | Text | Calendar Grid + Recurrence | Med–High | Medium | Medium | 1,550–2,400 |
| 15 | [ChordPro](https://en.wikipedia.org/wiki/ChordPro) | Text | Songsheet + Chord Diagrams | Med–High | Med–High | Low–Med | ~1,050 |
| 16 | [Geospatial WKT](https://en.wikipedia.org/wiki/Well-known_text_representation_of_geometry) | Text | 2D Geometry Map + Winding | Med–High | Med–High | Low–Med | ~1,150 |
| 17 | [Unified Diff](https://en.wikipedia.org/wiki/Diff#Unified_format) | Text | Side-by-Side + Word Diff | Med–High | Med–High | Low–Med | ~1,200 |
| 18 | [Cron Expressions](https://en.wikipedia.org/wiki/Cron) | Text | Schedule Timeline + Heatmap | Med–High | Medium | Low | ~850 |
| 19 | [SQL DDL](https://en.wikipedia.org/wiki/Data_definition_language) | Text | ER Schema Diagram | High | Med–High | Medium | ~1,400 |
| 20 | [MIDI (`.mid`)](https://en.wikipedia.org/wiki/MIDI) | **Binary** | Piano Roll + Web Audio + Hex | **Very High** | **Very High** | Med–High | 2,000–2,900 |
| 21 | [PNG (`.png`)](https://en.wikipedia.org/wiki/PNG) | **Binary** | Chunk Tree + Hex + Filter Heatmap | High | High | Low–Med | 1,350–2,050 |
| 22 | [DNS Wire](https://en.wikipedia.org/wiki/Domain_Name_System) | **Binary** | Bitfield Grid + Pointer Arcs + Hex | High | Very High | Low–Med | 1,150–1,700 |
| 23 | [WAV / RIFF](https://en.wikipedia.org/wiki/WAV) | **Binary** | Waveform + FFT Spectrogram + Audio | High | High | Low–Med | 1,300–1,850 |
| 24 | [TrueType (`.ttf`)](https://en.wikipedia.org/wiki/TrueType) | **Binary** | Bézier Glyph Outlines + `cmap` + Hex | Very High | Very High | Med–High | 1,900–2,800 |
| 25 | [WebAssembly (`.wasm`)](https://en.wikipedia.org/wiki/WebAssembly) | **Binary** | Hex Map + WAT + Call Graph | High | High | Med–High/High | 1,900–3,200 |
| 26 | [Protobuf Wire (`.pb`)](https://en.wikipedia.org/wiki/Protocol_Buffers) | **Binary** | Field Tree + Type Toggles + Hex | High | High | Low | ~1,000 |
| 27 | [ZIP Archive (`.zip`)](https://en.wikipedia.org/wiki/ZIP_(file_format)) | **Binary** | EOCD/Directory Tree + Hex | High | High | Low–Med | ~1,250 |
| 28 | [Game of Life RLE](https://en.wikipedia.org/wiki/Conway%27s_Game_of_Life) | **2D Text** | Interactive Cellular Automaton | **Very High** | High | **Low** | 750–1,200 |
| 29 | [Guitar Tab (`.tab`)](https://en.wikipedia.org/wiki/ASCII_tab) | **2D Text** | SVG Tab + Fretboard + Web Audio | High | High | Medium | 1,500–2,100 |

---

## 7. Strategic Top Picks & Open Design Decisions

### Top Picks by Goal

1. **First Binary Flagship:** **Standard MIDI (`.mid`)** for maximum audio-visual wow factor (Piano Roll + live Web Audio + synced Hex), or **PNG** / **DNS Wire** for a tighter Low–Medium entry point. Either path establishes clean binary primitives (`byte`, `uint16BE/LE`, `uint32BE/LE`, `vlq`, `lengthPrefixed`) reusable across future binary demos.
2. **Strongest Textual Flagships:** **Chess PGN/FEN** (mainstream appeal, clean Medium scope, variation tree), **G-code** or **Dual ASCII+Binary STL** (WebGL 3D showstoppers), or **ABC Music Notation** (sight + sound flagship, higher effort).
3. **Best PetitParser Meta-Showcase:** **EBNF/PEG Railroad & Debugger Workbench** — closes the biggest library showcase gap (`debug.dart` + `reflection.dart`) while adding value across all existing grammars.
4. **Highest Visual-ROI Quick Wins:** **Conway's Game of Life RLE (`.rle`)**, **Mermaid Sequence Diagrams**, **SVG Path `d` Editor**, or **Newick Phylogenetic Trees**.
5. **Best Ecosystem Synergy:** **Graphviz DOT** (unlocks all 10 `more/graph.dart` layouts + analytics + `toDot` round-trip) or **WAV/RIFF** (binary parsing + `data/numeric.dart` FFT + Web Audio).

### Open Design Decisions Before Implementing

- **Shared binary combinators vs. per-example isolation:** Whether binary primitives (`uint16BE/LE`, `uint32BE/LE`, `vlq`, `leb128`, `lengthPrefixed`) should live locally in `lib/src/<format>/` or in a small shared `lib/src/binary/` helper.
- **WebGL helper sharing:** `Matrix4` and orbit-camera utilities currently live privately in `web/math/plot.dart`; if a 3D format (OBJ, STL, or G-code) is chosen, decide whether to extract a shared minimal helper into `web/shared/` or keep each demo self-contained.
- **Curated preset assets:** Formats like `.mid`, `.ttf`, `.obj`, `.gcode`, `.wav`, and `.pgn` need lightweight public-domain, CC0, or synthetic presets sized to keep the web bundle lean.
