# Handoff

Written on 2026-12-22 for a new session that knows nothing of the one before it, and brought up to date on
2026-12-23 (twice: after the exports, and after the first Swift of 6.5). Every statement here was checked against
the code, git or GitHub's API on the day it was written; what couldn't be checked says **UNVERIFIED**. CLAUDE.md
(the user's brief and the decisions log, loaded into every session) stays the authority. This file says where the
work stopped and how to pick it up.

## In short

Elenath is a native macOS 27 app for one person: notes and a calendar kept as plain files in a folder they choose,
spaces that can be sealed, search by words and by meaning, and later a small on-device assistant (Nano bot).
Versions up to 0.3.0 are released. Phase 6 (to be released as 0.3.1) is in progress on the branch
`claude/new-session-fplgmb`. It covers macOS 27 only, a bundled sentence-embedding model for search by meaning,
diagnostics, iCloud Drive and small fixes. Step 6.5 ("the candidate models with Core AI") is under way: all four
candidates were exported to Core AI and checked on Linux (2026-12-23), and the Core AI embedder's contract is in
docs/ARCHITECTURE.md ("The bundled model"). In Swift so far: a text's role on `Embedder`, `SentenceModel` and
`SentenceBatches`, tested on Linux. `CoreAIEmbedder` and the candidates' benchmark are next.

The user works in small batches: two or three small tasks, then push, stop and wait for their "continue".

## The repository (checked 2026-12-23)

- **Branch:** `claude/new-session-fplgmb`. Before this update's commit, its head was `b0a00b8` (the first
  handoff) locally and on GitHub, 19 commits ahead of `main`.
- **`main`:** `491c119`, the merge of https://github.com/Visaug36/Elenath/pull/5 (0.3.0). No pull request is
  open; #1 to #5 are merged, one per phase.
- **Releases:** v0.0.1, v0.1.0, v0.1.1, v0.2.0 and v0.3.0, each a prerelease with `Elenath-x.y.z.zip` and its
  `.sha256`. The latest is v0.3.0 (2026-12-01).
- **Version:** `MARKETING_VERSION` is still 0.3.0. CHANGELOG's `[Unreleased]` section holds phase 6 so far.
- **The handoff's commits** (`b0a00b8`, `d2714d6`) add HANDOFF.md, the export scripts in `scripts/embedding/`,
  the contract in docs/ARCHITECTURE.md and entries in CLAUDE.md. They change no Swift. The commit after them
  (6.5's first Swift) adds a text's role, `SentenceModel` and `SentenceBatches`, with their tests.

## What works

Checked on 2026-12-22:

- **On Linux, at `5afb92e`:**
  - swift-format lint passes, and all 684 ElenathCore tests in 70 suites pass (`scripts/dev/core-test.sh` with
    Swift 6.4.2).
  - `scripts/check-rules.sh`, `scripts/check-rules-test.sh` and `scripts/ci/select-xcode-test.sh` pass.
- **CI at `5afb92e`:** "Build and test" passed on the `xcode-27` runner. That covers the rules, lint, 718 tests
  ("Tests: 718 passed, 0 failed, 0 skipped"), the String Catalog check, the arm64 Release archive and zero
  warnings.
- **CI at `cee349e`** (the commit before): "Build and test" (718 tests) and "Crash check" passed.
  - The crash check launches the `-demo` app with `-demoSelfCheck`, which goes through the app's screens and
    actions and runs the retrieval benchmark.
  - Its self-check step took 11 min 13 s.
- **What is built:** CHANGELOG.md lists it for the user, and docs/ARCHITECTURE.md describes each module.
  - Notes: Markdown files, autosave, links, backlinks, tags, tasks and import.
  - Spaces, with sealing.
  - The calendar: Ithil 1.0.0 ported, stored in `<library>/Calendar` in Ithil's format.
  - Quick Capture.
  - Search by words (SQLite FTS5), fused with search by meaning (Apple's `NLContextualEmbedding`), and Related.
  - The text of PDFs and pictures (PDFKit, Vision).
  - Diagnostics, onboarding, settings and the menu bar extra.
  - How all this behaves on the user's own Mac is **UNVERIFIED**: their diagnostics report from 0.3.0 hasn't
    arrived.

Phase 6 so far. All of it is on the branch and green on CI, except the crash check at the head (see below):

- **6.1, macOS 27 only:** deployment target 27.0, arm64 only. Every workflow runs on `xcode-27` with the newest
  stable Xcode, picked by `scripts/ci/select-xcode.sh` (no betas, no release candidates).
- **6.2, the process:**
  - The Screenshots workflow uploads its images as an artifact and never pushes; `scripts/screenshots/fetch.sh`
    copies them into docs/images.
  - Nothing is merged unless every required job passed on the exact commit.
- **6.3, macOS 27's look and scanned pages:**
  - Scanned pages are read on 27, by looking for text down to 1/200 of a page's height
    (`FileTextLimits.minimumTextHeight` = 0.005).
  - Every screen is captured in Night and Dawn.
  - The app icon was checked and isn't boxed on 27.
- **6.4, the benchmark:** 103 questions (30 easy, 31 medium, 42 hard) and 20 unrelated ones, three rankings, the
  choosing rule, and each model's cost.
  - The score to beat comes from the crash check at `cee349e`, with Apple's contextual embedder (the one in use).
  - By its own ranking: recall@5 58%, MRR 0.42.
  - As search shows it: recall@5 34%, with 4.0 stray results per unrelated question from everywhere (0.1 inside
    the sealed space).
  - Cost: 73 to 78 s for 1,000 passages, with Elenath at most 305 to 326 MB while indexing.
  - docs/ARCHITECTURE.md, "The score to beat", has the full table.
- **6.5, first part:** `WordPieceTokenizer`, in Swift, is the tokenizer the four candidates share. It gives the
  same ids as Hugging Face's `tokenizers` 0.23.3 on the 53 texts of its fixture.
- **6.5, the first Swift for the candidates** (tested on Linux; the macOS runner hadn't run it when this was
  written, **UNVERIFIED** there):
  - `Embedder.vectors(for:as:with:)` takes a `TextRole`. The indexer and the background sentences give passages,
    `searchByMeaning` and `rankByMeaning` give queries; `TextRoleTests` fails when any of them is flipped
    (checked by flipping each).
  - `SentenceModel` (`ElenathCore/Meaning/SentenceModel.swift`): the four candidates with their revisions,
    licenses, prefixes from their model cards, lengths and the stamp rule.
  - `SentenceBatches` (`ElenathCore/Meaning/SentenceBatches.swift`): a call's texts as padded, length-sorted
    batches of at most 16, and the model's output back in the call's order, each row checked.
  - At `6ca0942` all of it compiled on the runner. One test, `AlertSynchronizerTests`'
    `overlappingSyncsEndWithTheLatestLibrary`, hit its time limit there: it yielded 100 times and each yield waited
    behind the heavy suites. The commit after it waits for the second sync's turn instead (CLAUDE.md, eighth
    batch).

## The candidates' exports (experiments, 2026-12-22 and 23)

Turning each candidate into a Core AI model, and checking it, in a scratch folder that won't survive the session.

- The scripts are in the repo: `scripts/embedding/export-candidate.py` and `scripts/embedding/check-export.py`.
- The exported files are not in git, and are lost with the container. The user's rule is that only the model
  that is picked is ever committed, never the candidates.

### Status

- **All four exported in float32 and checked** (2026-12-23), each wrapped so that the model pools and normalizes
  by itself, with a dynamic batch (1 to 64) and length (2 to 512):

  | Candidate | Pooling | Export | `.aimodel` | 40 short texts | 4 long texts | padded batch |
  |---|---|---|---|---|---|---|
  | bge-small-en-v1.5 | CLS | 5.7 s | 127 MB | 1.000000 | 512 tokens: 1.000000 | 0.999999 |
  | snowflake-arctic-embed-s | CLS | 7.2 s | 127 MB | 1.000000 | 512 tokens: 1.000000 | 0.999999 |
  | e5-small-v2 | mean | 5.5 s | 127 MB | 1.000000 | 512 tokens: 1.000000 | 1.000000 |
  | all-MiniLM-L6-v2 | mean | 3.7 s | 87 MB | 1.000000 | 256 tokens: 1.000000 | 1.000000 |

  The numbers are the least cosine between coreai-core's vectors (its Python runtime, on Linux) and
  sentence-transformers'. Long texts are the reference's texts joined and cut at the model's length, checked with
  each model's query prefix; the padded batch mixes six short texts and two long ones.
- **float16** (bge only): exported in 6.3 s, 64 MB. On Linux it runs emulated: it loads in 1 s, then takes 7 s
  for a text of 8 tokens and 61 s for one of 64 (float32: 0.16 s and 0.46 s). On its four shortest texts its
  vectors keep a cosine of at least 0.99997 with sentence-transformers' float32 ones. That is why the check has
  `--shortest`, `--long 0` and `--no-batch`.
  - The first try at the check (2026-12-22) seemed to hang: the output went through `grep` under `timeout`, which
    killed `grep` before it printed. Write such output to a file.
- **Not byte for byte the same twice:** two exports of one model have the same weights (the first 132.9 MB of
  `main.mlirb`), but coreai-core names functions with random suffixes and names weights with a hash seeded per
  run (its own comment, in `coreai_torch/debugging/graph_match.py`), and stamps the time in `metadata.json`. A
  fixed `PYTHONHASHSEED` doesn't help. So the model picked is committed, never rebuilt to be compared.
- **Not tried on macOS or in Swift:** loading an `.aimodel` with Core AI, on the runner or on the user's Mac, is
  **UNVERIFIED**.

What the export gives the app:

- One function, `main`, with int32 inputs `input_ids` and `attention_mask` of shape [batch, length] and a float32
  output `embedding` of shape [batch, 384], already unit length. Padding is id 0 with a mask of 0.
- Token ids come from `WordPieceTokenizer.ids(for:maximumLength:)`.
- Questions get the model's query prefix and passages its passage prefix (the table below).

### How to rerun it

In a fresh Linux container (Ubuntu 24.04, x86_64). `SCRATCH` is any folder outside the repo, and the commands run
from the repo's root.

```bash
export SCRATCH="$HOME/elenath-scratch"
python3 -m venv "$SCRATCH/venv-coreai"
"$SCRATCH/venv-coreai/bin/python" -I -m pip install "torch==2.13.0" --index-url https://download.pytorch.org/whl/cpu
"$SCRATCH/venv-coreai/bin/python" -I -m pip install "coreai-torch==0.4.4" "coreai-core==1.0.0" \
    "transformers==4.57.3" "sentence-transformers==5.7.0"
```

Take each candidate's files at its revision, and check its weights (the hashes are in the next section):

```bash
fetch() {  # fetch <Hugging Face repo> <revision> <SHA-256 of model.safetensors>
  d="$SCRATCH/weights/${1#*/}"; mkdir -p "$d/1_Pooling"
  for f in config.json model.safetensors tokenizer.json tokenizer_config.json special_tokens_map.json vocab.txt \
      modules.json sentence_bert_config.json config_sentence_transformers.json 1_Pooling/config.json; do
    curl -sSL --fail -o "$d/$f" "https://huggingface.co/$1/resolve/$2/$f" || rm -f "$d/$f"
  done
  echo "$3  $d/model.safetensors" | sha256sum -c
}
fetch BAAI/bge-small-en-v1.5 5c38ec7c405ec4b44b94cc5a9bb96e735b38267a \
    3c9f31665447c8911517620762200d2245a2518d6e7208acc78cd9db317e21ad
```

(e5-small-v2 has no `config_sentence_transformers.json`; the `rm` leaves it out.) Then export and check:

```bash
export HF_HUB_OFFLINE=1 TRANSFORMERS_OFFLINE=1
d="$SCRATCH/weights/bge-small-en-v1.5"; out="$SCRATCH/exports/bge-small_float32.aimodel"
"$SCRATCH/venv-coreai/bin/python" -I scripts/embedding/export-candidate.py "$d" "$out" --pooling cls
"$SCRATCH/venv-coreai/bin/python" -I scripts/embedding/check-export.py "$d" "$out" \
    ElenathCoreTests/Fixtures/Tokenizer/reference.json
```

- `--pooling` is `cls` for bge and arctic, `mean` for e5 and MiniLM.
- The check takes `--prefix` (e5 needs `"query: "` or `"passage: "`); it reads the length from the model's
  `sentence_bert_config.json`.
- The export prints "exported in … s", "converted in … s" and "saved …". The check prints the inputs, outputs and
  length, then the cosines: about 20 s for float32.
- For float16, add `--dtype float16` to the export and check with `--count 4 --long 0 --shortest --no-batch`
  (about 30 s).
- An output path that already exists is replaced (coreai-core removes it first).

Notes from the runs:

- The warnings that `pooler.dense.*` weights are unused are expected (`add_pooling_layer=False`).
- coreai-torch warns that it was validated only up to torch 2.13.0; it worked.
- PyPI: coreai-core 1.0.0 has wheels for Python 3.11 to 3.15, for Linux x86_64 and macOS arm64
  (`macosx_26_0_arm64`), so CI can export on the macOS runner itself. Running a CI export is **UNVERIFIED**.
- Apple's own encoder recipe is `models/roberta/export.py` in https://github.com/apple/coreai-models. It pins
  coreai-core 1.0.0b3 and coreai-torch 0.4.3, takes `input_ids` only, and leaves pooling to the caller.
- These exports add `attention_mask` (needed for padded batches and for mean pooling) and pool inside the model.
- `/usr/bin/time` isn't in the container: a loop that called it failed quietly.

### The four candidates (read 2026-12-22; all four downloaded and checked 2026-12-23)

| Candidate | Revision | License | Layers | Length | Pooling | Query prefix | Passage prefix |
|---|---|---|---|---|---|---|---|
| BAAI/bge-small-en-v1.5 | `5c38ec7c…` | MIT | 12 | 512 | CLS | R (model card) | none |
| Snowflake/snowflake-arctic-embed-s | `e596f507…` | Apache-2.0 | 12 | 512 | CLS | R (its config) | none |
| intfloat/e5-small-v2 | `ffb93f3b…` | MIT | 12 | 512 | mean | `query: ` | `passage: ` |
| sentence-transformers/all-MiniLM-L6-v2 | `1110a243…` | Apache-2.0 | 6 | 256 | mean | none | none |

R is "Represent this sentence for searching relevant passages: ". bge's model card says v1.5 also works without
it. All four have 384 dimensions and BERT's uncased vocabulary (SHA-256 `07eced37…`).

Full revisions, and the SHA-256 of each `model.safetensors` (each file downloaded and checked against it):

- bge: `5c38ec7c405ec4b44b94cc5a9bb96e735b38267a`, 133,466,304 bytes,
  `3c9f31665447c8911517620762200d2245a2518d6e7208acc78cd9db317e21ad`
- arctic: `e596f507467533e48a2e17c007f0e1dacc837b33`, 132,870,584 bytes,
  `0350e62666ee2403db0223fc7cef6293c951cc63d1d2e71468da9a5aea3b544a`
- e5: `ffb93f3bd4047442299a41ebb6fa998a38507c52`, 133,466,304 bytes,
  `45bfa60070649aae2244fbc9d508537779b93b6f353c17b0f95ceccb1c5116c1`
- MiniLM: `1110a243fdf4706b3f48f1d95db1a4f5529b4d41`, 90,868,376 bytes,
  `53aa51172d142c89d9012cce15ae4d6cc0ca6895895114379cacb4fab128d9db`

## Half done, broken or waiting

1. **The crash check hasn't run since `cee349e`.**
   - At `5afb92e`, "Crash check" and "Take screenshots" were cancelled: "The job was not acquired by Runner of type
     hosted even after multiple attempts". At `b0a00b8` and `d2714d6` (the handoff's commits), "Build and test"
     and "Crash check" were cancelled the same way. The `xcode-27` label is still in `actions/runner-images`'
     README (checked 2026-12-23): GitHub had no runner free, the label didn't change.
   - That commit changed the self-check. The diagnostics now run without their benchmark
     (`Diagnostics.run(model:includingBenchmark: false)`), and the limit in `scripts/selfcheck/run.sh` went from
     600 to 900 s.
   - Whether the self-check now fits its limit is **UNVERIFIED**.
   - Each new commit starts a new CI run (ci.yml runs on every push), so read its result first.
   - This environment can't re-run a job: the API answered 403 when one was tried on 2026-12-22.
2. **6.5 is under way.** Done: the four exports, checked on Linux; the contract (docs/ARCHITECTURE.md, "The
   bundled model (phase 6: being built)"); a text's role, `SentenceModel` and `SentenceBatches`. Not in the repo
   yet:
   - `CoreAIEmbedder` (Core AI's calls, behind `#if canImport(CoreAI)`, compiled only on the runner);
   - a script for a model file's digest (the rule is in the contract);
   - the `candidates.yml` workflow, its pinned `requirements.txt` and `CandidateBenchmarkTests`;
   - the table and the pick, for the user.
3. **6.6 to 6.10 aren't started** (see the next steps).
4. **Known weak spots**, from the crash check at `cee349e` and CLAUDE.md's open items:
   - With the default settings, search by meaning lets 4.0 results through per unrelated question. They get
     tuned again with the chosen model (6.6).
   - Related shows nothing for "Lecture 7" in the demo on the runner (the log says `related to Lecture 7: []`).
   - Back and forward stay in the toolbar while the calendar shows: `LibraryToolbar` in
     `Elenath/Views/LibraryWindow.swift` always adds `ToolbarHistoryButtons`. The brief wants them gone there, with
     ⌘[ and ⌘] still working (6.9).
   - `[[Space/Title]]` links after a space folder is renamed in Finder (6.9):
     - The core rewrites them when a space is renamed (`LinkResolverTests`, "Renaming a space keeps the links
       written with its name").
     - Whether a rename made in Finder leads there is **UNVERIFIED**.
   - Vision on the runner (observed 2026-12-20, per CLAUDE.md; not re-checked):
     - Its accurate text recognition fails with an "E5RT" compile error, and the fast level reads instead.
     - On the user's Mac this is **UNVERIFIED**.
   - Core AI may hit the same problem on the runner's virtual machine: **UNVERIFIED**. Apple's docs name
     `SpecializationOptions.cpuOnly` as an option to try.
   - Planned for later: reading PDFs and pictures in a process of their own (XPC), so a hostile file can't crash
     the app.
5. **Waiting on the user:**
   - The 0.3.0 diagnostics report from macOS 27. It comes before anything else when it arrives.
   - Checks only a real Mac can make:
     - Does Apple's language model answer from the sandboxed, ad-hoc-signed app?
     - Do folder access and notification permission survive installing a new build over the old one? If not,
       releases need a stable self-signed certificate.

## Key decisions and why

CLAUDE.md's decisions log has all of them, newest first. The ones that shape the next steps:

- **Plain files are the truth.**
  - The index is a cache: one SQLite database per space, in the app's container, never in the library.
  - Why: the library can sit in iCloud Drive, a copy of it is a full backup, and the index rebuilds itself.
- **Sealing has one choke point.**
  - Every read of the index goes through `Retrieval` with a `Workplace`, judged by `Reach`.
  - `CalendarReach` holds the calendar's exception: title, time, location, file count and Open Files.
  - `scripts/check-rules.sh` (rule 4) fails when a public query isn't asked in `SealingLeakTests`.
  - Why: a sealed space (the user's Red Cross notes) must never reach another space's search, suggestions or
    prompts.
- **Nothing leaves the Mac.**
  - The app has the sandbox, no network entitlement, no Private Cloud Compute, no other model provider and no
    Core Spotlight. Rules 3 and 7 enforce it.
  - Why: privacy is the product.
- **The core is tested on Linux, the app on CI.**
  - ElenathCore has no UI code and builds with the open-source Swift that matches CI's Xcode.
  - The repo has no Package.swift: `core-test.sh` makes a throwaway one outside it.
  - The app only compiles on the macOS runner.
- **macOS 27 only.** The user's Mac is on 27.2.1 and stays there.
- **Search by meaning is measured, not assumed.**
  - Settings and models are chosen on `RetrievalBenchmark`.
  - The choosing rule was fixed before any candidate was measured. A candidate replaces Apple's model only with:
    - at least 68% recall@5 by its own ranking;
    - an MRR above 0.42;
    - as search shows it, at least 25% recall@5 with at most 0.1 strays per unrelated question.
  - Otherwise Apple's model stays.
  - The table and the pick go to the user before anything is switched.
- **One Swift tokenizer for the four candidates.**
  - They share the vocabulary, the normalizer and the template.
  - It is tested against `tokenizers` 0.23.3, and the vocabulary is a test fixture with its Apache-2.0 license.
- **Model files:**
  - Only the picked model is committed, never the candidates. It uses the smaller weights if the score holds,
    with its license beside it and its SHA-256 checked at build time.
  - An `.aimodel` in an Xcode target needs the Metal Toolchain, which the runner image lacks. Its download is to
    be cached in CI.
- **The process:**
  - Work in batches of two or three small tasks, then push and stop.
  - Test everything locally before the next phase.
  - Merge only when every required job passed on the exact commit.
  - No empty commits just to restart CI; the user taps "Re-run failed jobs" when one is needed.
- **Releases:**
  - Merging to `main` with a dated CHANGELOG section for `MARKETING_VERSION` makes the Release workflow build,
    tag and publish a prerelease by itself. Pushing tags from here is refused (CLAUDE.md; not re-tried).
  - 0.x prereleases may be published after a phase is merged. 1.0.0 is published only when the user says so.
  - Signing stays ad hoc until the update test shows it's needed.
- **The crash check runs the benchmark once,** in its settings sweep, not again in the diagnostics. Timing every
  embedder twice took the self-check to its limit.

## Important files

- `CLAUDE.md`: the brief, the decisions log and the status log. Keep it current.
- `docs/ARCHITECTURE.md`: every module's contract. Write a contract here before its code. For phase 6, read
  "Meaning", "Measuring search by meaning (phase 6)", "The score to beat", "The candidates' tokenizer
  (phase 6)" and "The bundled model (phase 6: the contract, not built yet)".
- `docs/DESIGN.md` (screens and tokens), `docs/FORMAT.md` (the folder format), `docs/IMPORT.md`, and
  `docs/RELEASE_CHECKLIST.md` (section R is the review before every release).
- `CHANGELOG.md`: Keep a Changelog. `[Unreleased]` holds phase 6.
- `Elenath.xcodeproj`:
  - targets `Elenath`, `ElenathCore` (a static framework, no UI) and `ElenathCoreTests` (Swift Testing);
  - folders are synchronized with the file system, so a new file needs no project edit;
  - `Config/Elenath.entitlements` has three keys: the sandbox, app-scope bookmarks, and user-selected read-write
    files.
- `ElenathCore/Meaning/`:
  - `Embedder.swift` (the protocol), `ContextualEmbedder.swift`, `SentenceEmbedder.swift`;
  - `WordPieceTokenizer.swift`;
  - `RetrievalBenchmark*.swift`, `RankingScore.swift`, `Chunker.swift`, `VectorMath.swift`.
- `ElenathCore/Index/`:
  - `Retrieval.swift`: every query, the sealing choke point, `searchByMeaning`, `rankByMeaning`, `related`, and
    `defaultSettings`;
  - `Reach.swift` and `Indexer.swift`.
- `ElenathCore/Calendar/Library/CalendarReach.swift`: the calendar's exception to sealing.
- `Elenath/App/`:
  - `AppModel+Meaning.swift`: `MeaningEmbedders.inUse()`;
  - `Diagnostics.swift`, `DemoSelfCheck*.swift`, `BenchmarkReport+Lines.swift`.
- `ElenathCoreTests/Index/SealingLeakTests.swift` and `ElenathCoreTests/Meaning/`.
- `ElenathCoreTests/Fixtures/Tokenizer/`: the vocabulary, its license, `reference.json`, and a README on how it
  is made.
- `scripts/`:
  - `check-rules.sh` (rules 1 to 7) and `check-rules-test.sh`;
  - `dev/bootstrap-swift.sh` and `dev/core-test.sh`;
  - `ci/select-xcode.sh` and its test;
  - `selfcheck/run.sh`;
  - `screenshots/`;
  - `embedding/`: the tokenizer reference, the export and its check;
  - `check-strings.sh`, `check-warnings.sh` and `install.sh`.
- `.github/workflows/`:
  - `ci.yml`: "Build and test" and "Crash check", on every push and pull request;
  - `screenshots.yml`: on pushes to `claude/**` that touch `Elenath/**` or the screenshot scripts;
  - `release.yml`: on `main`.

## How to run and test

Linux (this kind of container, no Xcode):

```bash
bash scripts/dev/bootstrap-swift.sh
```

That installs Swift 6.4.2 (about 1 GB) into `~/.cache/elenath/swift-6.4.2` unless given another folder. Put its
`usr/bin` first on the PATH, as its last line says. Then:

```bash
bash scripts/dev/core-test.sh
```

That runs swift-format lint, then builds and runs every ElenathCore test. Pass `--filter Name` to run fewer.
`ELENATH_SHADOW_DIR` chooses where the throwaway package goes. On Linux it needs the SQLite headers
(`libsqlite3-dev`); they were there in this container, and a new one having them is **UNVERIFIED**.

```bash
bash scripts/check-rules.sh
bash scripts/check-rules-test.sh
bash scripts/ci/select-xcode-test.sh
```

macOS: only on CI, from here.

- Push to the branch, then read the results:
  - `gh api repos/Visaug36/Elenath/commits/<sha>/check-runs`
  - job logs: `gh api repos/Visaug36/Elenath/actions/jobs/<id>/logs`
- In the logs, "Tests: N passed" gives the test count, and the crash check's `SELF-CHECK note:` lines give the
  benchmark's numbers.
- Screenshots: `scripts/screenshots/fetch.sh [branch]`, then commit docs/images by hand.
- On a Mac, `scripts/install.sh` builds a Release and installs it. The `-demo` launch argument opens an invented
  library in a temporary folder.

GitHub from this environment (observed this session):

- `gh api` REST works for Visaug36/Elenath.
- `gh pr` and the other GraphQL commands are refused.
- Re-running a job answered 403.

## Next steps, in order

1. Read CLAUDE.md's newest decisions and status, and this file. If the user's diagnostics report or a bug report
   has arrived, that comes first.
2. Check CI on the branch's head. "Build and test" and "Crash check" must pass; the crash check hasn't run since
   `cee349e`. If a job gets no runner, the next real commit restarts it, or ask the user to tap "Re-run failed
   jobs".
3. Go on with 6.5 in batches (two or three tasks, push, stop for "continue"), following the contract in
   docs/ARCHITECTURE.md, "The bundled model":
   1. Done: a text's role (`TextRole`), `SentenceModel` and `SentenceBatches`, with tests on Linux.
   2. **`CoreAIEmbedder`**, behind `#if canImport(CoreAI)`, compiled only on the runner: loading (`.default`,
      then `.cpuOnly`), the descriptor check, running `SentenceBatches`' batches, unloading after a minute, and
      its load state for the diagnostics. Apple's Core AI pages are JSON at
      `https://developer.apple.com/tutorials/data/documentation/coreai/<page>.json`; read them before coding. Also
      a script for a model file's digest (`scripts/embedding/`), with the rule in the contract.
   3. **Measure the candidates on the runner:** `candidates.yml` with a pinned `scripts/embedding/requirements.txt`
      (with hashes), exporting each candidate in float32 and float16 from the revisions and SHA-256s above, and
      `CandidateBenchmarkTests` running the benchmark (`sweep`, `best(of:)`) on each, with Apple's contextual
      embedder as the control:
      - recall@1 and recall@5, MRR and strays;
      - the size it adds;
      - the time for 1,000 passages;
      - memory while indexing and while searching.
   4. **Show the user the table and the pick** under the rule in the contract, and switch nothing before their
      OK.
4. The rest of phase 6, per CLAUDE.md:
   - **6.6:** bundle the picked model:
     - commit only it, with its license beside it, and check its SHA-256 at build time;
     - cache the Metal Toolchain in CI;
     - rebuild the index once, from the stamp;
     - tune the settings and Related again;
     - load the model only while indexing or searching, and unload it after a minute idle;
     - keep the vectors in one block of memory;
     - stay under 400 MB.
   - **6.7:** diagnostics for what only the user's Mac can answer, among them which Vision level read a page, and
     its time and memory.
   - **6.8:** iCloud Drive as a supported, tested place for the library.
   - **6.9:** the calendar's toolbar arrows, and `[[Space/Title]]` links after a rename in Finder.
   - **6.10:** the release review (independent reviewers, docs/RELEASE_CHECKLIST.md section R), the docs,
     CHANGELOG 0.3.1, a PR, merging only with every job green on that exact commit, and the release.
5. Then phase 7, Nano bot (0.4.0). It ends at a stop point: the user runs its self-test and sends the report.
