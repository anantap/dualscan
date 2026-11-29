# Preview on demand, VueScan names, one exposure per roll — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Preview starts with a button for the selected frames; files get editable `YYYY-MM-DD-0001+` names; one exposure per roll; previews show as positives; roll name and film type editable at any time.

**Architecture:** All logic lives in `AppModel` (SwiftUI `@Observable`), with one new pure type `NamePattern`. The project has no unit-test target; tests are checks in the self-test (`--selftest <dir>`, simulated scanner) that write `check <name>: ok` / `check <name>: FAIL …` lines to `log.txt`. CI greps those lines. A new `--checks-only` flag ends the self-test right after the pure checks, for fast runs.

**Tech Stack:** Swift 5 / SwiftUI, macOS 26, XcodeGen, `app/build.sh`, SANE avision (static).

**Spec:** `docs/superpowers/specs/2026-11-29-preview-names-exposure-design.md`

## Global Constraints

- Work on branch `preview-names`. Commit per task locally; **do not push** until the user has seen simulator screenshots and said OK (pushing to main publishes a release).
- English UI, existing glass-card style, existing components (`GlassCard`, `CardKey`, `Dim`, `FieldBox`, `Seg`, `.chip`).
- Single-key shortcuts only via `KeyCommand` (never menu shortcuts).
- Default name pattern: `YYYY-MM-DD-0001+` with today's date, e.g. `2026-11-29-0001+`.
- Files: `<name>_raw.tif` in `<rollFolder>/Raw/`, `<name>.tif`, `<name>.jpg`.
- Roll folder: `~/Pictures/Dual Scan/<date> <roll name>`; the roll name is not in file names.
- The self-test must never write to the real UserDefaults for names.
- A file is never overwritten, lost, or written into a folder that no longer exists.

## Review Focus

1. Renaming the roll while the queue is scanning: a raw save in flight must land in the renamed folder, not the old path. → Task 6 check `rename while scanning`.
2. Editing the name pattern into something without `+` (or empty): the app keeps the last valid pattern, never crashes or names files `""`. → Task 1 checks `pattern invalid`.
3. The number reaches more digits than the padding (`9999+` → `10000`). → Task 1 check `pattern overflow`.
4. A blank frame previewed first must not become the roll exposure. → Task 4 check `blank first`.
5. Pressing P / the button with only already-previewed frames selected does nothing (no re-scan). → Task 3 check `preview nothing new`.

## Build and run

```bash
cd ~/dualscan && ./app/build.sh
OUT=/private/tmp/claude-501/-Users-ananta-Documents-Claude/d2cf554b-5281-4bde-ada0-f87991d3f109/scratchpad/selftest
rm -rf "$OUT"; "app/build/Dual Scan.app/Contents/MacOS/Dual Scan" --selftest "$OUT" [--checks-only]
grep -E '^check ' "$OUT/log.txt"
```

"Run the checks" below means this; a step passes when every `check` line it names reads `ok` and no line reads `FAIL`.

---

### Task 1: `NamePattern` and fast checks

**Files:**
- Create: `app/Sources/Model/NamePattern.swift`
- Modify: `app/Sources/SelfTest.swift` (add `runChecks()` at the start of `run`, `--checks-only`)

**Interfaces:**
- Produces:
  - `struct NamePattern: Equatable { let text: String; init?(_ text: String) }` — valid when `text` contains exactly one run of digits immediately followed by `+`; anything else → `nil`.
  - `var next: String` — the name the next frame gets: text with the `+` removed.
  - `func advanced() -> NamePattern` — number + 1, padded to at least the original digit count.
  - `func skipping(_ taken: Set<String>) -> NamePattern` — advances while `next` is in `taken`.
  - `func withDate(_ day: String) -> NamePattern` — if `text` starts with `\d{4}-\d{2}-\d{2}`, replaces it with `day`; otherwise unchanged.
  - `static func defaultPattern(day: String) -> NamePattern` → `"\(day)-0001+"`.
  - `SelfTest.check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "")` — logs `check <name>: ok` or `check <name>: FAIL <detail>`.

- [ ] **Step 1: Write the checks** in `SelfTest.runChecks()`:

```swift
let p = NamePattern("2026-11-29-0001+")!
check("pattern next", p.next == "2026-11-29-0001")
check("pattern advance", p.advanced().text == "2026-11-29-0002+")
check("pattern overflow", NamePattern("A-9999+")!.advanced().next == "A-10000")
check("pattern invalid", NamePattern("2026-11-29") == nil && NamePattern("") == nil && NamePattern("a1+b2+") == nil)
check("pattern suffix", NamePattern("Portra-07+-x")!.advanced().next == "Portra-08-x")
check("pattern skip", p.skipping(["2026-11-29-0001", "2026-11-29-0002"]).next == "2026-11-29-0003")
check("pattern date", p.withDate("2026-12-01").text == "2026-12-01-0001+" && NamePattern("Roll-0004+")!.withDate("2026-12-01").text == "Roll-0004+")
check("pattern default", NamePattern.defaultPattern(day: "2026-11-29").text == "2026-11-29-0001+")
```

`run` calls `runChecks()` first; with `--checks-only` in `CommandLine.arguments` it then calls `NSApp.terminate(nil)`.

- [ ] **Step 2: Build and run with `--checks-only`** — expected: build fails (`NamePattern` undefined).
- [ ] **Step 3: Implement `NamePattern`.** Note `"a1+b2+"` is invalid because there are two `digits+` runs; the date's digits are not followed by `+` so they don't count.
- [ ] **Step 4: Run the checks with `--checks-only`** — all `pattern *` lines `ok`.
- [ ] **Step 5: Commit** `git checkout -b preview-names && git add -A app/Sources docs && git commit -m "Name pattern like VueScan: date plus a counting number"`

### Task 2: Files get names from the pattern

**Files:**
- Modify: `app/Sources/Model/Frame.swift` (add `var fileName: String?`; `reset()` clears it)
- Modify: `app/Sources/Model/AppModel.swift` (`fileStem` ~596, `runQueue` ~339, init)
- Modify: `app/Sources/UI/SidePanel.swift` (`RollCard`)
- Modify: `app/Sources/SelfTest.swift`, `.github/workflows/mac-app.yml`

**Interfaces:**
- Consumes: `NamePattern` (Task 1).
- Produces:
  - `AppModel.namePattern: NamePattern` — stored in UserDefaults key `"namePattern"` unless `persistNames == false`; at init loaded (or `defaultPattern(day:)`) then `.withDate(day)`.
  - `@ObservationIgnored var persistNames = true` — the self-test sets it to `false` before touching the pattern.
  - `func assignName(_ f: Frame)` — if `f.fileName == nil`: `namePattern = namePattern.skipping(taken)` where `taken` = stems of files in `rollFolder/Raw` (minus `_raw.tif`) ∪ `fileName`s of `frames + earlierScans`; then `f.fileName = namePattern.next`, `namePattern = namePattern.advanced()`.
  - `fileStem(_ f: Frame) -> String` returns `f.fileName ?? f.name`.

- [ ] **Step 1: Write the checks** in the self-test, at its start: `model.persistNames = false; model.namePattern = NamePattern("Test-0001+")!`. After strip 1's queue finishes:

```swift
let raws = (try? FileManager.default.contentsOfDirectory(atPath: model.rollFolder.appendingPathComponent("Raw").path))?.sorted() ?? []
check("names strip 1", raws == (1...5).map { String(format: "Test-%04d_raw.tif", $0) }, raws.joined(separator: ","))
check("names next", model.namePattern.text == "Test-0006+", model.namePattern.text)
```

(Strip 1 scans 01–05; 06 is blank and skipped.) After strip 2: `check("names strip 2", raws.count == 10 && raws.last == "Test-0010_raw.tif", …)`. Update the existing `raw files` log as-is.

- [ ] **Step 2: Build and run the full self-test** — expected: `names strip 1` FAIL (files are `Roll01_01_raw.tif`).
- [ ] **Step 3: Implement.** Call `assignName(f)` in `runQueue` right before `scanner.scan`, so the name follows scan order. `RollCard`: add a second field "File names" under Name, showing `namePattern.text`; it edits a local draft and commits on Return / focus loss through `NamePattern(draft)`; invalid → keep the old pattern and show `Dim("Needs a number followed by +, like 0001+")`. Change the card's hint to "The folder is named after the roll. You choose where to export after scanning."
- [ ] **Step 4: Run the full self-test** — `names strip 1`, `names next`, `names strip 2` ok; `exported 10 base TIFFs` still in the log.
- [ ] **Step 5: CI** — in `mac-app.yml` add `grep -q 'check names strip 2: ok' "$OUT/log.txt"` and `! grep -q 'check .*: FAIL' "$OUT/log.txt"`.
- [ ] **Step 6: Commit** `"Files are named like VueScan: 2026-11-29-0001, editable"`

### Task 3: Preview on demand

**Files:**
- Modify: `app/Sources/Model/AppModel.swift` (`waitForHolder` ~232, `previewAll` ~255 → `previewFrames`, `previewedCount`)
- Modify: `app/Sources/UI/Keyboard.swift`, `app/Sources/UI/SidePanel.swift` (`ScanPanel` actions, head count), `app/Sources/UI/StageView.swift` (empty-strip state if it says "Reading the strip")
- Modify: `app/Sources/SelfTest.swift`

**Interfaces:**
- Produces:
  - `var selectedToPreview: [Frame]` — selected frames with `phase == .empty`.
  - `func previewSelected()` — starts `previewFrames(selectedToPreview)` in a `Task`; no-op when empty, `previewRunning` or `queueRunning`.
  - `func previewFrames(_ list: [Frame]) async` — the old `previewAll` body over `list` (Task 4 extends it).
  - `var previewTotal: Int` — frames in the running preview, for the head card count `"\(done)/\(previewTotal)"`.
  - `KeyCommand.preview`, key `p`.
- `waitForHolder()` sets `holderIn = true`, `selection = Set(frames.indices)`, `selectedIndex = 0`, and does **not** preview.

- [ ] **Step 1: Write the checks.** Replace the self-test's start (`await wait { model.previewRunning }` …) with:

```swift
await wait { model.holderIn }
check("no auto preview", model.previewedCount == 0 && !model.previewRunning && model.selection.count == 6)
shot("1-holder-in")
model.select(0); model.select(3, modifiers: .shift)
model.perform(.preview)
await wait { model.previewRunning }; try? await Task.sleep(for: .seconds(1)); shot("2-previewing")
await wait { !model.previewRunning }
check("preview 4", model.frames.map { $0.phase == .empty } == [false, false, false, false, true, true])
model.select(0); model.perform(.preview)
check("preview nothing new", !model.previewRunning)
model.select(4); model.select(5, modifiers: .shift); model.perform(.preview)
await wait { !model.previewRunning && model.previewedCount == 6 }
```

For strip 2, after `model.eject()`: `await wait { model.stripNumber == 2 && model.holderIn }; model.perform(.preview); await wait { model.previewedCount == 6 && !model.previewRunning }`.

- [ ] **Step 2: Build and run the full self-test** — expected: build fails (`.preview` undefined).
- [ ] **Step 3: Implement.** `ScanPanel` actions: when `selectedToPreview` isn't empty, a button `"Preview frame 03"` / `"Preview N frames"` (`.help("P")`), `.primary` while no frame on the strip is previewed yet, otherwise a normal chip; disabled while previewing or the queue runs. Keep "Start queue" below it. `perform(.preview)` returns false when `previewSelected` would be a no-op.
- [ ] **Step 4: Run the full self-test** — `no auto preview`, `preview 4`, `preview nothing new` ok; open `1-holder-in.png` and `2-previewing.png` in Preview (`open`) and check the button and count.
- [ ] **Step 5: CI** — add `grep -q 'check preview 4: ok'`.
- [ ] **Step 6: Commit** `"Preview starts with a button, for the frames you select"`

### Task 4: One exposure per roll

**Files:**
- Modify: `app/Sources/Model/AppModel.swift`, `app/Sources/Model/Frame.swift`
- Modify: `app/Sources/Scanner/SaneScanner.swift:111`, `app/Sources/Scanner/SimulatedScanner.swift`
- Modify: `app/Sources/UI/SidePanel.swift` (settings card ~227)
- Modify: `app/Sources/SelfTest.swift`

**Interfaces:**
- Consumes: `previewFrames(_:)` (Task 3).
- Produces:
  - `AppModel.rollExposure: RGBExposure?` — kept across strips; cleared only by `measureExposureAgain()` (and a new roll, if one exists).
  - `Frame.atRollExposure: Bool` — true when its preview/scan used `rollExposure`; `reset()` clears it.
  - `func requestSettings(for f: Frame, preview: Bool) -> ScanSettings` — `preview ? rollSettings : settings(for: f)`; if `autoExposure` and `rollExposure != nil`: `autoExposure = false`, `exposure = rollExposure!`. Used for every `ScanRequest`.
  - `func measureExposureAgain()` — `rollExposure = nil`, then `previewFrames` over the selected frame first, then every other previewed, unscanned frame.
- `SaneScanner`: `if r.preview || s.autoExposure` → `if s.autoExposure` (previews now honour a locked exposure).
- `SimulatedScanner`: returns `r.settings.exposure` when `!autoExposure`; with AE returns `(412, 980, 1240)`, except frame 6 (blank) returns `(150, 150, 150)`.
- `previewFrames` rule: after a frame's preview, if `rollExposure == nil` and the frame isn't blank, `rollExposure = result.exposure` and the frame is `atRollExposure`. When the list is done, frames that are previewed, unscanned and `!atRollExposure` are previewed once more (at `rollExposure`).

- [ ] **Step 1: Write the checks** after the strip 1 preview:

```swift
check("roll exposure", model.rollExposure == RGBExposure(r: 412, g: 980, b: 1240))
check("all at roll exposure", model.frames.allSatisfy(\.atRollExposure))
```

In strip 2, after its preview: `model.select(5); model.measureExposureAgain(); await wait { !model.previewRunning }` then `check("blank first", model.rollExposure == RGBExposure(r: 412, g: 980, b: 1240) && model.frames[5].atRollExposure)`.

- [ ] **Step 2: Build and run the full self-test** — expected: build fails (`rollExposure` undefined).
- [ ] **Step 3: Implement.** Settings card: with Auto on, under the Exposure row show `Dim("Roll: R 412 · G 980 · B 1240")` (or "Measured on the first preview" when nil) and a small chip "Measure again", disabled while previewing or the queue runs.
- [ ] **Step 4: Run the full self-test** — `roll exposure`, `all at roll exposure`, `blank first` ok.
- [ ] **Step 5: Commit** `"Measure exposure once per roll, so every frame and the film base compare"`

### Task 5: Positives in preview

**Files:**
- Modify: `app/Sources/Model/AppModel.swift:91` (`showPositivePreview = true`)
- Modify: `app/Sources/UI/MainView.swift:90` (thumbnail), `app/Sources/UI/Keyboard.swift` (`.beforeAfter`)
- Modify: `app/Sources/SelfTest.swift`

**Interfaces:** none new. Thumbnail: `frame.isScanned || model.showPositivePreview ? (frame.positiveThumb ?? frame.negativeThumb) : frame.negativeThumb`. `.beforeAfter`: scanned → `showBefore.toggle()`; previewed → `showPositivePreview.toggle()`; else return false.

- [ ] **Step 1: Write the check** after strip 1's preview: `let was = model.showPositivePreview; model.perform(.beforeAfter); check("B flips preview", was && !model.showPositivePreview); model.perform(.beforeAfter)`; and `shot("3-preview-positive")`.
- [ ] **Step 2: Run** — `B flips preview` FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** — ok; open `3-preview-positive.png` and check the strip and stage show positives.
- [ ] **Step 5: Commit** `"Previews show as positives; B shows the negative"`

### Task 6: Roll name and film type at any time

**Files:**
- Modify: `app/Sources/Model/AppModel.swift` (`rollName`, `saveRaw` ~385, new `renameRoll`)
- Modify: `app/Sources/UI/SidePanel.swift` (`RollCard` name field, `ScanPanel` content)
- Modify: `app/Sources/SelfTest.swift`, `.github/workflows/mac-app.yml`

**Interfaces:**
- Produces:
  - `rollName` becomes `private(set)`; the field edits a draft and commits via `func renameRoll(to name: String) async -> Bool`.
  - `renameRoll`: trims; empty or unchanged → true, nothing happens. If `rollFolder` doesn't exist on disk yet → just set `rollName`. Otherwise: set `@ObservationIgnored var renaming = true`, wait until `savesInFlight == 0`, if the target folder exists → `message = "There's already a folder called “<date> <name>”."`, return false; else `moveItem`, set `rollName`, rewrite `rawURL` of `frames + earlierScans` to the new folder, `renaming = false`.
  - `saveRaw`: waits while `renaming`, then `savesInFlight += 1` … `-= 1` (defer); the URL is computed **after** the wait.
- `ScanPanel` shows `RollCard()` and the same Conversion card as the edit panel (`Seg` over `FilmType` + `FilmBaseRow` unless slide) — extract the edit panel's card into `struct ConversionCard: View` and use it in both.

- [ ] **Step 1: Write the checks.** In strip 2, start the queue, wait until `model.frames[0].phase == .scanning`, then:

```swift
let old = model.rollFolder
let ok = await model.renameRoll(to: "Renamed")
check("rename while scanning", ok && !FileManager.default.fileExists(atPath: old.path) && FileManager.default.fileExists(atPath: model.rollFolder.path))
```

After the strip ejects by itself: `check("rename keeps files", model.rollScans.allSatisfy { $0.rawURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false })`. Then make a folder `"<day> Taken"` in `libraryRoot` and `check("rename refused", await model.renameRoll(to: "Taken") == false && model.rollName == "Renamed")`.

- [ ] **Step 2: Build and run the full self-test** — expected: build fails (`renameRoll` undefined).
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run the full self-test** — the three rename checks ok, `exported 10 base TIFFs` and `pixels identical` still present; open `3-preview-done.png` and check the Roll and Conversion cards in the scan panel.
- [ ] **Step 5: CI** — add `grep -q 'check rename keeps files: ok'`.
- [ ] **Step 6: Commit** `"Change the roll name and film type at any time; the folder follows"`

### Task 7: Show the user, then push

- [ ] **Step 1:** Run the full self-test; `open` the screenshots `1-holder-in`, `2-previewing`, `3-preview-positive`, `3-preview-done`, `4-editing-while-scanning` in Preview. Every `check` line `ok`.
- [ ] **Step 2:** Wait for the user's OK. Fix what they ask for, re-run, re-show.
- [ ] **Step 3:** On OK: `git checkout main && git merge --ff-only preview-names && git push` (CI builds and publishes; the app updates via its popup).

### Task 8: On the scanner (with the user, hardware connected)

- [ ] **Step 1:** Preview a strip; log `rollExposure` (add a `SelfTest.log`-style `print` or show it in the settings card — it's already shown). Expected: not `100/100/100` (the driver read back real AE values). If it's 100/100/100, the driver doesn't write the AE result back: stop and tell the user.
- [ ] **Step 2:** Scan one frame at 3200 dpi with the roll exposure and compare its brightness with its preview (histogram highlights in the same place). If the scan is clearly brighter/darker, exposure times don't carry over between dpi: bring the numbers to the user before changing anything.
- [ ] **Step 3:** The B&W strip with the blank frame: preview it all and check it no longer comes out dark.
