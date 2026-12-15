import Lake

/-! The build, in one file: the package, its libraries and executables, the compiler plugin, and the
`leanFmtArtifact` module facet.

This is the one source in the tree exempt from the `module` keyword — Lake elaborates a lakefile
under its own configuration language, not as a project module. -/

open Lake DSL System

/- The drivers are Lake's protocol for "run this project's tests" and "run this project's
linter". Setting them here makes `lake test` and `lake lint` work in this repository and gives a
consuming project a working example to copy. `leanprover/lean-action` probes `lake check-lint` and
runs `lake lint` when it succeeds, so this is also the CI integration.

Both driver names need guillemets: `lean-fmt` is not a legal Lean identifier and Lake resolves a
driver by `String.toName`, so the bare spelling does not find the executable. The downstream suite's
`lint-driver` case pins the consuming form, which needs them in the package half too. -/
package «lean-fmt» where
  -- The version is the Lean toolchain this build serves, and the release tag is spelled the same
  -- way: a build loads the consumer's `.olean`s, and those load only in the compiler that wrote
  -- them, so there is exactly one right answer per toolchain and no second axis to carry.
  version := v!"4.37.0"
  -- Lake's own statement of that constraint, and what makes a mismatched consumer fail at
  -- resolution rather than somewhere deep in a build.
  fixedToolchain := true
  -- Reservoir indexes these fields straight off the package declaration; keep them in step with
  -- the GitHub repository description and topics.
  keywords := #["formatter", "linter", "formatting", "static-analysis", "code-formatter", "lean4"]
  description := "Code formatter and linter for Lean 4, with editor and CI integration."
  license := "Apache-2.0"
  licenseFiles := #["LICENSE"]
  testDriver := "«test-suites»"
  lintDriver := "«lean-fmt»"
  lintDriverArgs := #["check"]

@[default_target] lean_exe «lean-fmt» where
  root := `Main
  supportInterpreter := true
  weakLinkArgs := #["-lLake"]

/- This library is linked into every compilation of every module of an integrating project,
so its member list is that project's exposure to the formatter. `LeanFmt.Rules` was listed here and
is not any more: nothing here imports it, and while it was listed, editing a rule's message text
rebuilt the plugin, invalidated every integrated module's Lake trace, and changed the compiled bytes
of any module with a finding. The import graph
alone never prevented that; this list is the other half of the same boundary. -/
lean_lib LeanFmtCompilerPlugin where
  roots := #[`LeanFmtCompilerPlugin]
  globs :=
  #[Glob.one `LeanFmtCompilerPlugin, Glob.one `LeanFmt.CompilerPlugin, Glob.one `LeanFmt,
    Glob.one `LeanFmt.Basic, Glob.one `LeanFmt.Digest, Glob.one `LeanFmt.SyntaxArtifact,
    Glob.one `LeanFmt.ArtifactModel, Glob.one `LeanFmt.LosslessSource]

lean_lib LeanFmtApplication where
  roots := #[`LeanFmt.Application]
  globs :=
  #[Glob.one `LeanFmt.ArtifactStore, Glob.one `LeanFmt.Analysis, Glob.one `LeanFmt.Comments,
    Glob.one `LeanFmt.Cache,
    -- The currency decision `LeanFmt.Cache` and `LeanFmt.Application` both call, and
    -- `LeanFmt.Cache.Spec` proves about. It is here, not in `LeanFmtCacheSpec`, because it is
    -- production code: the proof library stays out of the binary, the decision does not.
    Glob.one `LeanFmt.Cache.Decision, Glob.one `LeanFmt.Config, Glob.one `LeanFmt.Discovery,
    Glob.one `LeanFmt.Doc, Glob.one `LeanFmt.Edit, Glob.one `LeanFmt.Formatter,
    Glob.one `LeanFmt.Formatter.Command, Glob.one `LeanFmt.Formatter.NativeLayout,
    Glob.one `LeanFmt.Formatter.Trivia, Glob.one `LeanFmt.GitSelection, Glob.one `LeanFmt.Project,
    Glob.one `LeanFmt.Semantic, Glob.one `LeanFmt.SyntaxArtifact, Glob.one `LeanFmt.Validator,
    Glob.one `LeanFmt.LanguageServer, Glob.one `LeanFmt.Watch, Glob.one `LeanFmt.Application,
    Glob.one `LeanFmt.NativeFormat, Glob.one `LeanFmt.Cli]

/- The plugin shared library bundles the small semantic core at the process boundary. This
later declaration stays the canonical owner for ordinary application imports, so changing
application orchestration cannot invalidate compiler-integrated project modules.

`LeanFmt.Doc`, `LeanFmt.Comments`, and `LeanFmt.Formatter` are deliberately *not* in the plugin
library above: the plugin runs inside every compilation of every downstream module, so its surface
is the semantic core and nothing else. Layout is an application-only frontend capability. -/
lean_lib LeanFmtCore where
  roots := #[`LeanFmt]
  globs :=
  #[Glob.one `LeanFmt, Glob.one `LeanFmt.Basic, Glob.one `LeanFmt.Digest,
    Glob.one `LeanFmt.SyntaxArtifact, Glob.one `LeanFmt.ArtifactModel,
    Glob.one `LeanFmt.LosslessSource, Glob.one `LeanFmt.Rules, Glob.one `LeanFmt.Imports]

/- The proof library has its own target, globbed explicitly and alone, for the
same reason `LeanFmt.Rules` was removed from the plugin target: Lake links every module a library
globs, imported or not. Nothing in the shipped binary or the compiler plugin imports
`LeanFmt.Cache.Spec`, and nothing globs it alongside them, so the model cannot reach either link
closure. A proof about the cache must not be able to rebuild an integrating project.

It *is* a default target, so `lake build` builds it and a proof that stops compiling fails the build
that broke it. A proof library that builds only when someone names it silently rots. A default
target enters no link closure — that follows the executable's import graph, and nothing imports
this.

The `#print axioms` audit is **not** in the module; re-running it is a manual step before marking a claim verified. That is a real loss of
enforcement over keeping it inline: an assumption introduced later will not announce itself in the
build that introduced it. -/
@[default_target] lean_lib LeanFmtCacheSpec where
  roots := #[`LeanFmt.Cache.Spec]
  globs := #[Glob.one `LeanFmt.Cache.Spec]

/- The shared test harness: assertions, process spawning, golden files, JSON projection, and
filesystem fixtures for the unit tier (`tests/Unit`) and the per-suite executables
(`tests/Suites`). A library, so the harness compiles once and the suite executables stay thin.
Nothing in the product imports it. -/
lean_lib TestSupport where
  srcDir := "tests"
  roots := #[`Test]
  globs :=
  #[Glob.one `Test, Glob.one `Test.Harness, Glob.one `Test.Proc, Glob.one `Test.Golden,
    Glob.one `Test.Json, Glob.one `Test.Fixture, Glob.one `Test.LspClient]

/- The suite orchestrator and the package's testDriver: `lake test` runs the unit tier in-process
and then every non-slow registered suite as an executable. See `tests/Test/Runner.lean`.
`check-modules` is an extra dependency so the unit tier's trace characterization finds a fresh
sample: its walk covers every trace in the build tree and skips stale pairs, and building the
largest closure here keeps the no-fresh-pairs outcome — whose message names the repairing build
itself — from firing on an ordinary incremental tree. -/
lean_exe «test-suites» where
  srcDir := "tests"
  root := `Test.Runner
  supportInterpreter := true
  extraDepTargets := #[`«check-modules»]

/- The boundary suite: repo hygiene (module headers, tracked artifacts, the plugin import and
link-closure boundaries). Pure reads against the tracked tree, so it runs in the parallel lane. -/
lean_exe «suite-boundary» where
  srcDir := "tests"
  root := `Suites.Boundary
  supportInterpreter := true

/- The discovery suite: hierarchical configuration discovery on synthetic project
trees in a temp dir -- nesting, extend, symlinks, ignore sources, force-exclude, migration,
determinism, and the 1,200-file timing bound. -/
lean_exe «suite-discovery» where
  srcDir := "tests"
  root := `Suites.Discovery
  supportInterpreter := true

/- The editor suite: a real Neovim client against the live server (tests/lsp/editor.lua
stays Lua -- the value is that the adversary is vim.lsp itself). Skips without nvim 0.11+.
Exclusive lane, slow. -/
lean_exe «suite-editor» where
  srcDir := "tests"
  root := `Suites.Editor
  supportInterpreter := true

/- The security-bench suite: source-rule scan linearity as growth ratios over the
`security-bench` tool's measurements. Parallel lane, slow. -/
lean_exe «suite-security-bench» where
  srcDir := "tests"
  root := `Suites.SecurityBench
  supportInterpreter := true
  needs := #[`@/«lean-fmt-tests»]

/- The ci suite: the docs/ci.md recipes executed against a scratch git consumer and a
git-archive build. Exclusive lane, slow (two full dependency builds). -/
lean_exe «suite-ci» where
  srcDir := "tests"
  root := `Suites.Ci
  supportInterpreter := true

/- The downstream suite: the committed consumer fixture, built against this checkout.
Exclusive lane, slow (a full dependency build). -/
lean_exe «suite-downstream» where
  srcDir := "tests"
  root := `Suites.Downstream
  supportInterpreter := true

/- The performance suite: durable count/ratio/digest gates plus the native negative battery
that proves each gate can fail. Workspace lane (primes the root cache), slow. -/
lean_exe «suite-performance» where
  srcDir := "tests"
  root := `Suites.Performance
  supportInterpreter := true
  needs := #[`@/«lean-fmt-tests»]

/- The stream suite: the stdin/stdout and range surface through real pipes. Workspace lane
(removes the root cache), slow (a 6,000-definition broken-pipe fixture). -/
lean_exe «suite-stream» where
  srcDir := "tests"
  root := `Suites.Stream
  supportInterpreter := true

/- The watch suite: git/filesystem characterizations for the watch selection adapter, plus the
CLI rejection surface. Exclusive lane (edits a tracked fixture in place). -/
lean_exe «suite-watch» where
  srcDir := "tests"
  root := `Suites.Watch
  supportInterpreter := true

/- The modes suite: every product mode over committed and scratch fixtures, with tracked
fixtures restored through `cp -p` backups. Exclusive lane: clears the root cache, writes into
`.lake/build`, and builds a downstream project. -/
lean_exe «suite-modes» where
  srcDir := "tests"
  root := `Suites.Modes
  supportInterpreter := true

/- The LSP suite: lifecycle, recovery, admission, cancellation, and bounds over one-shot
sessions, then diagnostics, formatting, and code actions over a live client. Workspace lane: the
server shares the root cache. -/
lean_exe «suite-lsp» where
  srcDir := "tests"
  root := `Suites.Lsp
  supportInterpreter := true

/- The scale suite: complete selection over a synthetic project, all-hit cacheability, and
single-source invalidation. The fixture and its cache live in a temp dir; parallel lane. -/
lean_exe «suite-scale» where
  srcDir := "tests"
  root := `Suites.Scale
  supportInterpreter := true

/- The native-layout suite: the four invariant families over the declared NativeLayoutFixtures
modules, at three widths, with the hygiene gates. -/
lean_exe «suite-native-layout» where
  srcDir := "tests"
  root := `Suites.NativeLayout
  supportInterpreter := true

/- The formatter-adapter suite: imported adapter syntax through the exact formatter, the typed
throwing/extra-token refusals, and the invalid-token payload replacement. -/
lean_exe «suite-formatter-adapter» where
  srcDir := "tests"
  root := `Suites.FormatterAdapter
  supportInterpreter := true

/- The formatter contract suite: thirteen injected candidate gates and the pinned-digest
identity baseline, through the Test.Oracle admission protocol. -/
lean_exe «suite-formatter» where
  srcDir := "tests"
  root := `Suites.Formatter
  supportInterpreter := true

/- The semantic suite: capture demand-gating, the diagnostics and occurrences differentials
against lean --json, the fixable predicate, RMR-FINAL acceptance on a throwaway project, and the
RSS/wall cost bounds. -/
lean_exe «suite-semantic» where
  srcDir := "tests"
  root := `Suites.Semantic
  supportInterpreter := true

/- The check suite: producer parity and the JSON golden, check/format agreement, broken and
sabotaged runs, the child budget, workers determinism, and the result-cache matrix. Edits
committed fixtures and the root cache; workspace lane. -/
lean_exe «suite-check» where
  srcDir := "tests"
  root := `Suites.Check
  supportInterpreter := true

/- The catalog suite: every live rule's documented example runs against the product,
plus the explain lifecycle contract and the generated-docs drift/link checks. Clears the root
cache; workspace lane. -/
lean_exe «suite-catalog» where
  srcDir := "tests"
  root := `Suites.Catalog
  supportInterpreter := true

/- The machine-readable report formats: flag surface, alias/golden equivalence,
format-independent exit codes, concise/github/sarif/junit, output files, broken pipe, stdin, and
URI encoding. Populates the root cache; workspace lane. -/
lean_exe «suite-reporting» where
  srcDir := "tests"
  root := `Suites.Reporting
  supportInterpreter := true

/- The lossless projection corpus and its mutation battery; carries the independent
`Test.Projection` oracle. -/
lean_exe «suite-lossless» where
  srcDir := "tests"
  root := `Suites.Lossless
  supportInterpreter := true

/- The validator suite: admission proof, eight candidate.py gate rejections, the malformed and
throwing refusals, and the absorbed validator-map-negative defects. -/
lean_exe «suite-validator» where
  srcDir := "tests"
  root := `Suites.Validator
  supportInterpreter := true

/- The import-rule suite: FMT003/004/005, the organizer, and the fix/format split, editing
committed fixtures in place (restored via cp -p). Clears the root cache; workspace lane. -/
lean_exe «suite-imports» where
  srcDir := "tests"
  root := `Suites.Imports
  supportInterpreter := true

/- The syntax-tier rule suite: the FMT006-FMT011 matrix against the exact frontend. Clears the
root .lean-fmt-cache; workspace lane. -/
lean_exe «suite-syntax» where
  srcDir := "tests"
  root := `Suites.Syntax
  supportInterpreter := true

/- The upstream-defect expiry suite: asserts that each toolchain defect `docs/upstream-defects/`
records still reproduces, so a fix upstream turns red rather than leaving a compensation mechanism
dead and indistinguishable from a live one. Runs `lake env lean` over one fixture; workspace lane. -/
lean_exe «suite-upstream-defects» where
  srcDir := "tests"
  root := `Suites.UpstreamDefects
  supportInterpreter := true

/- The suppression suite: source-suppression acceptance over committed fixtures. Clears the
root .lean-fmt-cache in its preamble, so it serializes with the other workspace-touching suites. -/
lean_exe «suite-suppression» where
  srcDir := "tests"
  root := `Suites.Suppression
  supportInterpreter := true

/- The format-suppression suite: format-ignore-next unit copying, CRLF identity, FMT901s, the
EOF comment. Temp setups only; parallel. -/
lean_exe «suite-format-suppression» where
  srcDir := "tests"
  root := `Suites.FormatSuppression
  supportInterpreter := true

/- The comments suite: actual-syntax ownership counts and digests, CRLF stability, comment layout
at three widths. Temp setups and scratch fixtures only; parallel. -/
lean_exe «suite-comments» where
  srcDir := "tests"
  root := `Suites.Comments
  supportInterpreter := true

/- The layout suite: comment ownership over the production corpus, absorbing the doc-properties
and comment-summary subcommands. Read-only against the workspace; parallel. -/
lean_exe «suite-layout» where
  srcDir := "tests"
  root := `Suites.Layout
  supportInterpreter := true

/- The application-formatter suite: preview/diff/cache/publication through the real binary.
Scratch-dir fixtures only; parallel. -/
lean_exe «suite-application-formatter» where
  srcDir := "tests"
  root := `Suites.ApplicationFormatter
  supportInterpreter := true

/- The style suite: the matrix/doc gate, the oracle-admitted frozen candidate, and the safe and
literal fixed points. Temp setups only; parallel. -/
lean_exe «suite-style» where
  srcDir := "tests"
  root := `Suites.Style
  supportInterpreter := true

/- The module-formatter suite: whole-module draft tiling. Builds two fixture libraries into the
main workspace -- additive and idempotent, so the parallel lane admits it; the exclusive compiler
suite is what owns LocalSyntax facet state. -/
lean_exe «suite-module-formatter» where
  srcDir := "tests"
  root := `Suites.ModuleFormatter
  supportInterpreter := true

/- The term-formatter suite: term reflow at four widths. Temp setup only; parallel. -/
lean_exe «suite-term-formatter» where
  srcDir := "tests"
  root := `Suites.TermFormatter
  supportInterpreter := true

/- The declaration-formatter suite: declaration families at four widths. Temp setups; parallel. -/
lean_exe «suite-declaration-formatter» where
  srcDir := "tests"
  root := `Suites.DeclarationFormatter
  supportInterpreter := true

/- The command-formatter suite: command boundaries at three widths plus the self-module draft.
Temp setups only; parallel. -/
lean_exe «suite-command-formatter» where
  srcDir := "tests"
  root := `Suites.CommandFormatter
  supportInterpreter := true

/- The collection-formatter suite: collection layouts at four widths. Temp setup only; parallel. -/
lean_exe «suite-collection-formatter» where
  srcDir := "tests"
  root := `Suites.CollectionFormatter
  supportInterpreter := true

/- The compiler facet suite: builds main-workspace targets, edits LeanFmt/ sources in place,
and corrupts and rebuilds .lake outputs. Exclusive lane -- nothing else may run against this
workspace meanwhile. -/
lean_exe «suite-compiler» where
  srcDir := "tests"
  root := `Suites.Compiler
  supportInterpreter := true

/- The cache suite: entry-granularity invalidation over the self-contained fixture project.
It rebuilds that project's Lake workspace, edits and restores its sources, and stamps the main
binary's mtime, so it serializes with every other workspace-touching suite. -/
lean_exe «suite-cache» where
  srcDir := "tests"
  root := `Suites.Cache
  supportInterpreter := true

/- The block-formatter suite: exact-frontend renders of the block fixture at four widths. Temp
setup file only; parallel lane. -/
lean_exe «suite-block-formatter» where
  srcDir := "tests"
  root := `Suites.BlockFormatter
  supportInterpreter := true

/- The incremental-analyzer suite: the persistent frontend session contract over a temp setup
file. Reads the workspace but builds and writes nothing in it; parallel lane. -/
lean_exe «suite-incremental» where
  srcDir := "tests"
  root := `Suites.Incremental
  supportInterpreter := true

/- The LSP acceptance run, compiled rather than interpreted: `Lean.Data.Lsp.Ipc` is the
client, and an interpreted generic against compiled library code does not link. A slow-lane suite;
the orchestrator picks it up when it exists. -/
lean_exe «suite-lsp-acceptance» where
  srcDir := "tests"
  root := `Lsp.Acceptance
  supportInterpreter := true

/- The unit tier: `LeanFmtTest.lean` split into per-domain modules under `tests/Test/Unit`,
run by the shared harness. The executable's import closure, not a glob, determines what it
builds. -/
lean_exe «lean-fmt-tests» where
  srcDir := "tests"
  root := `Test.Unit
  supportInterpreter := true

lean_exe artifactExtractor where
  srcDir := "tools"
  root := `LeanFmtArtifactExtract
  exeName := "lean-fmt-artifact-extract"
  supportInterpreter := true

/- Structural checks on this package's own module layout. Deliberately not a default target: it reads
the workspace and never contributes to it, so an ordinary `lake build` must not pay for it. -/
lean_exe «check-modules» where
  srcDir := "tools"
  root := `CheckModules
  supportInterpreter := true
  -- Executables that import Lake must link it explicitly, as `lean-fmt` does.
  weakLinkArgs := #["-lLake"]

private def artifactFile (mod : Module) : FilePath :=
  Lean.modToFilePath (mod.pkg.buildDir / "lean-fmt-artifacts") mod.name "json"

private def artifactQueryJson (artifact : Artifact) : Lean.Json :=
  Lean.Json.mkObj
    [("hash", .str artifact.hash.toString), ("ext", .str artifact.ext),
      ("path", .str artifact.path.toString)]

local instance : QueryJson Artifact :=
  ⟨artifactQueryJson⟩

/- The compiler records the formatter payload in Lean's persistent lint log, which is serialized
inside the successful `.olean` — since Lean v4.34, in its `.olean.server` part. This facet owns
both extraction from that exact module artifact and its compact, cacheable output; no candidate
file or post-hoc identity association exists. -/
module_facet leanFmtArtifact (mod : Module) : Artifact := do
  let extractorJob ← artifactExtractor.fetch
  -- `irArts`, not `olean`: since v4.34 the base `.olean` no longer carries the payload — it
  -- lives in the server part — and the `olean` facet's trace does not move when only that part
  -- changes. The parts' own content traces are added below, the same
  -- avoid-recompiling-unchanged-oleans pattern as Lake's `fetchOLeanCore`.
  let dependency :=
    (← mod.irArts.fetch).zipWith (fun arts extractor => (arts, extractor)) extractorJob
  dependency.mapM fun (arts, extractor) => do
      withCurrPackage mod.pkg do
          newTrace s!"{mod.name.toString}:leanFmtArtifact"
          addTrace arts.olean.trace
          if let some serverArt := arts.oleanServer? then
            addTrace serverArt.trace
          buildArtifactUnlessUpToDate (artifactFile mod) (text := true) (ext := "json") (restore :=
              true) (platformIndependent := true) do
              -- The server part goes by its real path: under `LAKE_ARTIFACT_CACHE` the `.olean` is
              -- content-hash-named, so the extractor cannot derive `…​.olean.server` from it.
              let serverArg :=
                match arts.oleanServer? with
                | some serverArt => #[serverArt.path.toString]
                | none => #[]
              proc {
                    cmd := extractor.toString
                    args :=
                      #[mod.name.toString, arts.olean.path.toString, (artifactFile mod).toString] ++
                        serverArg
                    env := #[⟨"LEAN_PATH", (← getLeanPath).toString⟩, ⟨"LEAN_NUM_THREADS", "1"⟩] }

/- A small integration library exercises plugin and facet ownership without making the formatter's
own implementation depend on itself as a compiler plugin. -/
lean_lib CompilerFixtures where
  srcDir := "tests/fixtures/compiler"
  roots := #[`LocalSyntax, `ArtifactLayout, `FrontierMix]
  plugins := #[`@/LeanFmtCompilerPlugin:shared]

lean_lib BrokenCompilerFixtures where
  srcDir := "tests/fixtures/compiler"
  roots := #[`Broken]
  plugins := #[`@/LeanFmtCompilerPlugin:shared]

/- `Layout` is lint-clean and deliberately not canonically laid out: `namespace     Alpha` is five
spaces where the frontend-native formatter renders one.
It is the one fixture that separates "has no findings" from "needs no formatting", which is the
distinction exists to name. -/
lean_lib CheckFixtures where
  srcDir := "tests/fixtures/check"
  roots := #[`Clean, `Findings, `Layout]
  plugins := #[`@/LeanFmtCompilerPlugin:shared]

lean_lib BrokenCheckFixtures where
  srcDir := "tests/fixtures/check"
  roots := #[`MalformedHeader, `UnresolvedImport]

/- Imported open syntax for the actual-node formatter adapter contract. This is a fixture library,
not part of the application or compiler-plugin link closure. -/
lean_lib FormatterAdapterFixtures where
  srcDir := "tests/fixtures/formatter-adapter"
  roots := #[`AdapterSyntax]

/- The native grammar adapter's invariant families, one module each: positional terminal
alignment, comment ownership at every boundary, typed exact islands, offside carriers, and the
grammar shapes mathlib's style linters flag. Declared
modules, not generated buffers: each must reach the adapter through the same exact Lake setup a
project file does, and `tests/Suites/NativeLayout.lean` formats them and then formats the result again
-- an idempotence claim needs a module the frontend can elaborate twice.

They are deliberately *not* canonically laid out; that is the input the suite reflows. `lean-fmt.toml`
excludes every fixture tree wholesale: incidental lint coverage of valid finding-free fixtures
(redundant with this build, which elaborates each of them) is not worth a bare `format` or
`organize` from the repository root rewriting golden inputs. -/
lean_lib NativeLayoutFixtures where
  srcDir := "tests/fixtures/native-layout"
  roots := #[`Alignment, `Boundaries, `Chains, `Islands, `MathlibStyle, `Offside]
  plugins := #[`@/LeanFmtCompilerPlugin:shared]
