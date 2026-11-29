# Preview on demand, VueScan-style names, one exposure per roll

2026-11-29

## Why

- Strips with fewer than six frames: today the app previews all six as soon as the
  holder is in, wasting time on empty positions.
- The user is used to VueScan's `YYYY-MM-DD-0001+` file names and wants them, editable.
- A B&W roll looked dark. Likely cause: every preview uses its own auto exposure, and the
  film base is the thinnest spot over all frames, blank ones included. A blank frame
  auto-exposed on clear B&W base gives a base that doesn't match the other frames.
- After the holder is in, the roll name and the film type (Color / B&W / Slide) can't be
  changed any more while previewing. Both should be changeable at any time.
- Positives are more useful than negatives for judging previews.

## Goals

1. Preview starts with a button, for the frames you select.
2. File names follow an editable pattern, default `YYYY-MM-DD-0001+`; the roll name stays
   in the folder name only.
3. One exposure for the whole roll, so all frames (and the film base) are comparable.
4. Previews show as positives by default.
5. Roll name and film type editable at any time.

## Non-goals

- No change to the queue, editing, export sheet or update flow.
- No dust removal, no overscan, no auto-crop.

## Anti-goals

- A file is never overwritten, lost, or written into a folder that no longer exists.
- Full strips must not get slower to start: no extra clicks for six frames.

## Approaches considered

**Preview selection**
- A (picked, Claude's call): all six frames selected when the holder goes in;
  "Preview 6 frames" button. Short strip: ⇧-click to narrow, button reads "Preview 4 frames".
- B: nothing selected; always pick. Two clicks on every strip, including full ones.

**Names**
- A (picked, Claude's call): an editable field showing the *next* name; the `+` marks
  the counting number.
- B: fixed pattern, only the number counts. Rejected: the user asked to edit it.

**Roll name** — user decided: in the folder name only, not in file names.

## Design

### 1. Preview on demand
- When the holder is sensed, nothing is scanned. All six frames are selected.
- Side panel action: primary button "Preview N frames" (N = selected frames not yet
  previewed), key **P**. It replaces "Start queue" as the primary button while no frame
  is previewed yet.
- Frames left out stay empty (dashed). Select them later and press the button again.
- Disabled while a preview or the queue runs (the scanner is busy).
- Blank detection stays: a previewed frame that looks blank is still marked skipped.

### 2. File names
- Roll card gets a "File names" field showing the next name, e.g. `2026-11-29-0007+`.
- Pattern = any text with one run of digits followed by `+`. The digits are the next
  number; their count is the padding.
- At launch, if the pattern begins with a `YYYY-MM-DD` date, it is set to today's date.
  The number keeps counting across strips, rolls and days (stored in UserDefaults),
  like VueScan. The user can type over it, e.g. back to `0001`.
- A frame gets its name when it starts scanning (scan order), and keeps it. Skipped and
  never-scanned frames use no number. Changing the pattern affects only frames not yet
  scanned.
- If a name already exists in the roll's Raw folder, the number skips ahead.
- Files: `<name>_raw.tif` (Raw/), `<name>.tif`, `<name>.jpg`. Replaces `fileStem`
  (`Roll01_07`).
- The strip keeps showing frame positions (01–06, 07–12); the frame's file name shows in
  the side panel header subtitle once scanned.
- Pattern field without a `+`: show a short hint and keep the last valid pattern.

### 3. One exposure per roll
- The first previewed frame on the roll uses auto exposure; the app reads back the
  exposure times (`scan-exposure-time-r/g/b`) and keeps them as the roll exposure.
- All later previews and scans of the roll (all strips) use that exposure, unless a
  frame has its own manual exposure (existing per-frame override).
- If the first frame turns out blank, the roll exposure is taken from the next non-blank
  frame instead, and frames previewed with the blank frame's exposure are previewed again.
- Settings card: shows the roll exposure, with "Measure again" (on the selected frame).
  Measuring again re-previews the roll's previewed, unscanned frames.
- The film base estimate then compares like with like; blank frames remain a valid
  base sample.
- To check on the scanner: exposure times read back after AE; whether preview exposure
  times carry over to the scan dpi. If they don't, scale or measure at scan dpi — decide
  after the hardware check.

### 4. Positives in preview
- `showPositivePreview` defaults to on. The strip thumbnails of previewed frames show
  positives too.
- **B** flips between positive and negative for previewed frames, as it does for scanned ones.
- Positives can shift slightly while more frames come in (the roll's look is measured
  over all previewed frames).

### 5. Roll name and film type at any time
- The scan panel gets the Roll card (name + file names) and the Conversion card
  (Color / B&W / Slide), same as the edit panel has. Film type is only used in the
  conversion, so changing it just re-renders.
- Renaming the roll applies on Return or when the field loses focus: the roll folder
  `~/Pictures/Dual Scan/<date> <roll>` is renamed on disk and frames' `rawURL`s follow.
  Pending raw saves finish first. If a folder with the new name exists, keep the old
  name and say so.

## Left to the builder
- Exact layout of the new fields inside the existing glass cards.
- How the rename waits for pending saves.
- Self-test updates: it currently waits for the automatic preview; it must press Preview,
  test a 4-frame preview, the name counter, folder rename, and roll exposure (simulator).
- Simulator: report exposure times so the roll-exposure path can be tested.
