# Sunaku-style Home Row Mods Port — Design Spec

**Date:** 2026-04-12
**Branch:** `hrm-sunaku-port` (new, off `V3.0`)
**Scope:** Full port of sunaku's Glove80 home-row-mods architecture (including ERB build pipeline, bilateral enforcement layers, multi-mod chord behaviors, per-finger timing, `SHIFT_FORGIVENESS`, thumb wrappers) into this Adv360 Pro config.

## Motivation

The current `config/includes/mods.dtsi` implements positional cross-hand home row mods with two timing buckets (300ms / 200ms for shift). Sunaku's [Glorious Engrammer](https://github.com/sunaku/glove80-keymaps) uses a considerably more sophisticated architecture: per-finger timing ramps tuned by finger strength, a `DIFFICULTY_LEVEL` global knob, explicit multi-mod chord behaviors with tighter timing windows, per-hand/per-finger mod overrides, and an optional `ENFORCE_BILATERAL` feature that auto-recovers from single-hand mod violations by releasing mods and typing the affected keys as plain letters.

Porting the full architecture (rather than cherry-picking) lets us track sunaku's ongoing changes and inherit future refinements. It also makes subtle correctness properties (e.g., what happens when a mod is held too long and the hand rolls) explicit and testable instead of implicit.

## Decisions locked during brainstorming

| Decision | Value | Notes |
|---|---|---|
| Branch | `hrm-sunaku-port`, new, off `V3.0` | Isolates the port from main config |
| Scope | Full port: per-finger timing, bilateral enforcement layers, multi-mod chords, `DIFFICULTY_LEVEL`, `SHIFT_FORGIVENESS`, thumb layer-access wrapper (`&thumb`), generated via ERB | Core + penumbra per brainstorming. `&stumb` (sunaku's sticky-key thumb variant) not ported — it exists for sunaku's Lower layer which we don't have; would be dead code. Existing `&smart_shift` stays — sunaku's pinky sticky-shift is not ported (our `&smart_shift` fills that role). |
| Build pipeline | Ruby + Rake + ERB, verbatim port of sunaku's generation approach | Dockerized — no local Ruby install required |
| Kinesis Layout Editor compat | Abandoned on this branch | User hand-edits `.keymap` already |
| OS target | `OPERATING_SYSTEM 'M'` → CAGS on macOS (⌃A ⌥S ⌘D ⇧F left / ⇧J ⌘K ⌥L ⌃; right) | ⌘ under middle finger |
| G/H positions | Kept as simple MEH hold-taps outside sunaku's 4-finger system | **TODO:** evaluate extending sunaku's system to a 5th "stretch" finger category later |
| Feature defaults | Sunaku's defaults verbatim (including `DIFFICULTY_LEVEL 0` = 150ms, `ENFORCE_BILATERAL` on, `SHIFT_FORGIVENESS` off) — **only override is `OPERATING_SYSTEM 'M'`** | Rollback to `V3.0` is the mitigation if day-one is too aggressive |
| Out of scope | `ENABLE_MOUSE_KEYS`, Enthium/Dvorak/Colemak alt base layers, Miryoku 32-layer system, world/emoji macros | |

## Prerequisites verified

The pinned ZMK fork (`ReFil/zmk @ adv360-z3.5-2`, HEAD `f1d5fc7` as of 2026-02-07) supports every feature the port needs:

| Feature | Status | Evidence |
|---|---|---|
| `hold-while-undecided` + `hold-while-undecided-linger` | present | `app/dts/bindings/behaviors/zmk,behavior-hold-tap.yaml` |
| `zmk,behavior-macro-one-param` | present | binding YAML in tree |
| `macro_param_1to1`, `macro_press`, `macro_release`, `macro_tap`, `macro_pause_for_release` | present | `app/dts/behaviors/macros.dtsi` |
| `MACRO_PLACEHOLDER` | present (included transitively via `behaviors.dtsi`) | `app/dts/behaviors/macros.dtsi:7` |
| Layer count limit | effectively 255 (uint8 layer ID) | `app/include/zmk/keymap.h` |
| `require-prior-idle-ms` | present | hold-tap YAML |
| `hold-trigger-on-release` | present | hold-tap YAML |

No fork upgrade required.

## Architecture

### New directory structure

```
Adv360-Pro-ZMK/
├── Rakefile                           NEW — minimal rake dtsi task (ERB over templates)
├── Dockerfile.rake                    NEW — ruby:3.3-alpine image for generation step
├── Makefile                           MODIFIED — `make dtsi` runs rake via Docker; `make` depends on it
├── .github/workflows/build.yml        MODIFIED — rake step before firmware build
├── config/
│   ├── adv360.keymap                  MODIFIED — swap home-row bindings, pull new includes, add `#define OPERATING_SYSTEM 'M'`
│   ├── hrm/                           NEW directory
│   │   ├── hrm.dtsi.erb               template (adapted from sunaku's home-row sections; ~450 lines)
│   │   ├── hrm.dtsi                   GENERATED — per-finger hold-tap behaviors, `_hold` / `_tap` macros, `&thumb` thumb-cluster wrapper, positional #define macros
│   │   ├── bilateral_layers.dtsi.erb  template
│   │   ├── bilateral_layers.dtsi      GENERATED — 8 enforcement layer nodes
│   │   ├── hrm_settings.dtsi.erb      template
│   │   ├── hrm_settings.dtsi          GENERATED — all `#define` defaults via `emit_setting_ifndef`
│   │   └── key_positions.dtsi         HAND-WRITTEN — Adv360 76-key matrix mapped to sunaku's LEFT_HAND_KEYS / LEFT_PINKY_KEY / etc.
│   └── includes/
│       ├── settings.dtsi              UNCHANGED (layer-tap + caps_word)
│       ├── macos_macros.dtsi          UNCHANGED
│       ├── macros.dtsi                UNCHANGED
│       ├── meh_extras.dtsi            NEW — simple MEH hold-taps for G/H positions
│       └── mods.dtsi                  DELETED — replaced by generated `config/hrm/hrm.dtsi`. Its `&hm` (non-positional homerow, for `&mm_grescm_gui`) is confirmed unused elsewhere in the repo; safe to drop.
```

### Why this split

Sunaku generates his entire `keymap.dtsi` from one ERB file (~2200 lines ERB → ~10K lines DTS). We don't want that — the existing 11 layers should remain hand-written in `adv360.keymap`. Instead we isolate only the home-row machinery into `config/hrm/`, generated there, and pulled into `adv360.keymap` via:

- `#include "hrm/hrm.dtsi"` inside `behaviors { }` — for the hold-tap + macro definitions
- `#include "hrm/bilateral_layers.dtsi"` inside `keymap { }` — for the 8 enforcement layer nodes
- `#include "hrm/hrm_settings.dtsi"` at the top — for the `#define` defaults

User-level overrides (just `OPERATING_SYSTEM 'M'` initially) go at the very top of `adv360.keymap` so they take precedence over the `#ifndef`-guarded defaults.

### Layer numbering

Bilateral enforcement layers appended after the existing 11. Layer indices 11-18 are referenced from the generated `_hold` macros via `LAYER_LeftPinky` / `LAYER_LeftRingy` / etc. defines:

| # | Name | Source |
|---|---|---|
| 0–10 | Base, Kp, Fn, Mod, Nav, Sym, NumFn, LeftBracket, RightBracket, Media, SunakuSym | existing (unchanged) |
| 11 | LeftPinky | new bilateral layer |
| 12 | LeftRingy | new |
| 13 | LeftMiddy | new |
| 14 | LeftIndex | new |
| 15 | RightPinky | new |
| 16 | RightRingy | new |
| 17 | RightMiddy | new |
| 18 | RightIndex | new |

Bilateral layers never auto-activate via layer-tap from user input — they're activated exclusively by the generated `_hold` macros when a bilateral-variant home-row mod is pressed. Each layer contains `&trans` for every position except the 4 same-hand home-row positions, which are populated with `_bilateral` behavior variants.

### Key position mapping

Derived from `assets/key-positions.md`. Hand-written in `config/hrm/key_positions.dtsi`:

- `LEFT_HAND_KEYS` = current `KEYS_L` ∪ `THUMBS_LEFT`
- `RIGHT_HAND_KEYS` = current `KEYS_R` ∪ `THUMBS_RIGHT`
- `LEFT_PINKY_KEY` / `LEFT_RINGY_KEY` / `LEFT_MIDDY_KEY` / `LEFT_INDEX_KEY` — physical positions of A / S / D / F
- `RIGHT_PINKY_KEY` / `RIGHT_RINGY_KEY` / `RIGHT_MIDDY_KEY` / `RIGHT_INDEX_KEY` — physical positions of `;` / L / K / J

Exact position numbers TBD during implementation; verify against `assets/key-positions.md` before first build.

### Build flow

```
make
  └─→ make dtsi
        └─→ docker run ruby:3.3-alpine rake dtsi
              └─→ ERB templates → config/hrm/*.dtsi
  └─→ docker run zmk-build  (existing)
        └─→ firmware/left.uf2, firmware/right.uf2
```

Rake invocation is sub-second once the Docker image is built; the image is cached.

## Behavior model

For each of the 8 home-row positions (e.g., `left_pinky`), the ERB emits four behaviors:

| Behavior | When used | What it does |
|---|---|---|
| `&left_pinky` | Base layer, `ENFORCE_BILATERAL` off | Plain positional hold-tap: tap → `A`, hold → LCTL (on macOS CAGS). Cross-hand only via `hold-trigger-key-positions = <RIGHT_HAND_KEYS>`. Same-hand press → just types `A`. |
| `&left_pinky_bilateral` | Base layer, `ENFORCE_BILATERAL` on | Hold fires `left_pinky_hold` macro which presses LCTL **and** activates layer 11 (LeftPinky). Release reverses both. |
| `&left_pinky_{ringy,middy,index}` | Inside a same-hand bilateral layer | Chord variant — tighter `CHORD_HOLDING_TIME` (150ms). Used when a second home-row mod is pressed while the first is still held. |
| `&left_pinky_{ringy,middy,index}_bilateral` | Same but with enforcement | Chord + bilateral — if the chord is broken (non-chord key follows), `left_pinky_tap` macro releases all mods and types the two plain letters. |

### The `_hold` macro

Fires on home-row mod press when `ENFORCE_BILATERAL` is on:

1. Press the modifier (e.g., LCTL)
2. Activate the corresponding bilateral layer (e.g., layer 11 LeftPinky) — changes what the 3 other same-hand home-row keys do
3. Pause for release
4. Release the modifier
5. Deactivate the bilateral layer

### The `_tap` macro

Fires on bilateral-violation recovery (when a same-hand home-row key is pressed while inside a bilateral layer):

1. Release ALL currently pressed mods: `LSFT RSFT LALT RALT LCTL RCTL LGUI RGUI`
2. Tap the base letter for the held position (e.g., the `A` that was intended)
3. Tap the letter for the key that just came in

### Worked examples

**1. Cross-hand shortcut (happy path).** Hold A (left pinky ⌃), tap T on right:

1. Press A. `left_pinky_bilateral` undecided.
2. After 270ms (PINKY_HOLDING_TIME at DIFFICULTY_LEVEL 0): decision = hold. `_hold` macro fires → LCTL pressed, layer 11 activated.
3. Tap T on right hand. Layer 11 is `&trans` for right-hand positions → falls through to base → `⌃T`.
4. Release A. Mod released, layer 11 deactivated.

**2. Same-hand roll, bilateral off.** Type `as` fast:

1. Press A. `left_pinky` undecided.
2. Press S before 270ms. Since `hold-trigger-key-positions = <RIGHT_HAND_KEYS>` and S is not in that set, the hold-trigger-on-release + positional semantics resolve the A to **tap**. `a` typed.
3. S types normally. No mod ever engaged.

**3. Same-hand roll, bilateral on, real violation.** Hold A past threshold, then press D:

1. Press A. Wait 270ms+. `_hold` fires → LCTL pressed, layer 11 active.
2. Press D. Layer 11 has `&left_middy_pinky_bilateral` at D's position.
3. Tap-action of that behavior is the `left_pinky_tap` macro: release all mods, tap A, tap D.
4. Output: LCTL released, `ad` typed plain. No accidental ⌘D.

**4. Multi-mod chord.** Build a `⌘⌥T` with two home-row mods:

1. Press D (LGUI on CAGS). Past hold threshold → LGUI engaged, layer 13 (LeftMiddy) active.
2. Press S (LALT) within chord window. Layer 13 has `&left_ringy_middy` at S's position (chord variant, 150ms). After 150ms: LALT engaged.
3. Tap T on right hand. Both mods apply. `⌘⌥T`.
4. Release S, D. Both mods released.

## Settings surface

All generated via `emit_setting_ifndef` so any can be overridden at the top of `adv360.keymap` before the include.

**Global:**
- `OPERATING_SYSTEM` — `'M'` (our only override)
- `DIFFICULTY_LEVEL` — 0 (sunaku default: 150ms tapping resolution)
- `TAPPING_RESOLUTION` — derived from `DIFFICULTY_LEVEL`
- `ENFORCE_BILATERAL` — on (sunaku default)
- `SHIFT_FORGIVENESS` / `THUMB_FORGIVENESS` / `SPACE_FORGIVENESS` — off (sunaku default)

**Per-finger category:**
- `HOMEY_HOLDING_TYPE` / `HOMEY_HOLDING_TIME` / `HOMEY_STREAK_DECAY` / `HOMEY_REPEAT_DECAY` — pinky/ring/middle
- `INDEX_HOLDING_TYPE` / `INDEX_STREAK_DECAY` / `INDEX_REPEAT_DECAY` — index (shift) has its own flavor/timings
- `CHORD_HOLDING_TYPE` / `CHORD_HOLDING_TIME` / `CHORD_STREAK_DECAY` / `CHORD_REPEAT_DECAY` — multi-mod chord tightening

**Per-finger override (ramped by finger strength):**
- `PINKY_HOLDING_TIME` = 270ms, `RINGY_HOLDING_TIME` = 240ms, `MIDDY_HOLDING_TIME` = 210ms, `INDEX_HOLDING_TIME` = 180ms (at `DIFFICULTY_LEVEL 0`)

**Per-position override:**
- `LEFT_PINKY_MOD` / `RIGHT_PINKY_MOD` / … — individual mod per position (default inherits from `PINKY_FINGER_MOD`, which defaults based on OS — LCTL on macOS CAGS)
- `LEFT_PINKY_HOLDING_TIME` / … — individual timing override for asymmetric hands

## G/H positions (out of sunaku's system)

Simple positional hold-taps in `config/includes/meh_extras.dtsi`:

```dts
hml_meh: meh_extra_left {
    compatible = "zmk,behavior-hold-tap";
    flavor = "balanced";
    tapping-term-ms = <HOMEY_HOLDING_TIME>;
    quick-tap-ms = <HOMEY_REPEAT_DECAY>;
    require-prior-idle-ms = <HOMEY_STREAK_DECAY>;
    hold-trigger-key-positions = <RIGHT_HAND_KEYS>;
    hold-trigger-on-release;
    #binding-cells = <2>;
    bindings = <&kp>, <&kp>;
};
// hmr_meh symmetric
```

Invoked as `&hml_meh MEH G` and `&hmr_meh MEH H` in the base layer. Not part of any bilateral layer.

**TODO (future):** evaluate extending sunaku's ERB system to a 5th "stretch" finger category with its own `STRETCH_HOLDING_TIME` etc., unifying G/H under the same infrastructure as the other 8 positions.

## Rakefile

Minimal — only the `dtsi` task, not sunaku's SVG/PDF/define-graph machinery:

```ruby
require "erb"

HRM_DIR   = "config/hrm"
TEMPLATES = FileList["#{HRM_DIR}/*.dtsi.erb"]
GENERATED = TEMPLATES.ext("")  # drops .erb

task default: :dtsi
task dtsi: GENERATED

rule ".dtsi" => ".dtsi.erb" do |t|
  File.write(t.name, ERB.new(File.read(t.source), trim_mode: "-").result)
end

task :clean do
  GENERATED.each { |f| File.delete(f) if File.exist?(f) }
end
```

## Dockerfile.rake

```dockerfile
FROM ruby:3.3-alpine
WORKDIR /app
# ERB is stdlib — no gems needed
CMD ["rake", "dtsi"]
```

## Makefile changes

```makefile
DOCKER_RAKE_IMG := adv360-rake
GENERATED_DTSI  := config/hrm/hrm.dtsi config/hrm/bilateral_layers.dtsi config/hrm/hrm_settings.dtsi

.PHONY: dtsi dtsi-image clean_dtsi

all: dtsi
# ... existing firmware build target follows ...

left right: dtsi

dtsi: dtsi-image $(GENERATED_DTSI)

$(GENERATED_DTSI): $(wildcard config/hrm/*.erb) Rakefile
	docker run --rm -v $(PWD):/app $(DOCKER_RAKE_IMG)

dtsi-image:
	docker build -t $(DOCKER_RAKE_IMG) -f Dockerfile.rake .

clean_dtsi:
	rm -f $(GENERATED_DTSI)

clean: clean_dtsi clean_firmware clean_image
```

## CI integration

`.github/workflows/build.yml` gains a generation step before the existing firmware build, for both Legacy and Clique matrix jobs. Simplest form (Docker-based, mirrors local flow):

```yaml
- name: Generate DTS from ERB
  run: |
    docker build -t adv360-rake -f Dockerfile.rake .
    docker run --rm -v $PWD:/app adv360-rake
```

Alternative: `ruby/setup-ruby@v1` native on CI for speed — Docker only runs locally. Implementation plan may choose either; functional outcome identical.

## Generated file handling

**Generated `.dtsi` files are committed to git.** Same pattern sunaku uses. Rationale:

- PR diffs show what the compiler actually sees — critical for reviewing intricate hold-tap logic.
- `grep` over the repo works without a regeneration step.
- Offline inspection / one-off CI debugging is easier.

Drawback — template changes create larger diffs. Acceptable cost.

## Migration steps (branch order)

1. Create branch `hrm-sunaku-port` off `V3.0`.
2. Commit: Add `Rakefile`, `Dockerfile.rake`, initial scaffolded `config/hrm/*.erb` templates.
3. Commit: Adapt sunaku's ERB sections (home-row mods, thumb layer-access wrapper `&thumb`) into our three templates. Add `config/hrm/key_positions.dtsi` with Adv360-specific matrix defines.
4. Commit: Run `make dtsi`, commit generated `hrm.dtsi`, `bilateral_layers.dtsi`, `hrm_settings.dtsi`.
5. Commit: Add `config/includes/meh_extras.dtsi` with `&hml_meh` / `&hmr_meh`.
6. Commit: Rewrite base layer in `config/adv360.keymap`:
   - Swap `&hml` / `&hmr` / `&hm_shift_l` / `&hm_shift_r` invocations for `&LeftPinky(A,0)` / `&LeftRingy(S,0)` / etc.
   - Keep G/H as `&hml_meh MEH G` / `&hmr_meh MEH H`.
   - Swap the 5 thumb-cluster `&lt` bindings (`&lt LAYER_NAV BSPC`, `&lt LAYER_MEDIA END`, `&lt LAYER_MEDIA PG_DN`, `&lt LAYER_NUMFN ENTER`, `&lt LAYER_SUNAKU_SYM SPACE` at line ~71) to `&thumb` equivalents. Leave the bracket-letter `&lt` invocations on the number row alone — those aren't thumb keys.
   - Add includes for `hrm.dtsi`, `hrm_settings.dtsi`, `bilateral_layers.dtsi`, `meh_extras.dtsi`.
   - Add `#define OPERATING_SYSTEM 'M'` at the very top (before any other include) so it precedes `#ifndef`-guarded defaults.
7. Commit: Delete `config/includes/mods.dtsi`.
8. Commit: Update `Makefile` with `dtsi` target and `dtsi-image` target.
9. Commit: Update `.github/workflows/build.yml` with generation step.
10. Build locally (`make`). Inspect generated files by hand if build fails; fix iteratively.
11. Flash, live-test per verification plan.

Keeping commits small means `git bisect` works if a regression appears.

## Risks

| Risk | Likelihood | Mitigation |
|---|---|---|
| **CAGS swap causes muscle-memory pain** — ⌘ moves from pinky (A) to middle (D). Thousands of ⌘C/⌘V/⌘T per day. | High | `OPERATING_SYSTEM 'M'` is a single `#define`. If intolerable, switch to `#define MACOS_USE_GACS` and muscle memory restored. Worst case: rollback to `V3.0`. |
| **`DIFFICULTY_LEVEL 0` (150ms) too aggressive day one.** Half of current 300ms. Every mod twitchy. | High | User accepts; fallback is to bump `DIFFICULTY_LEVEL` to 3–5 via one `#define`. |
| **`ENFORCE_BILATERAL` on day one fires unexpected recoveries.** Same-hand rolls that used to silently fail now auto-type two characters. | Medium | User accepts. Toggle via `#undef ENFORCE_BILATERAL` if noisy. |
| **`SHIFT_FORGIVENESS` + mod-click conflict.** Holding shift for mouse selection then releasing types the underlying letter. | Low | Off by default per sunaku. Not enabled. |
| **Generated DTS compile errors aren't localized to ERB source.** `cpp`/zmk-build errors point into generated file. | Medium | Always `make dtsi` locally and inspect before building firmware. Generated files committed so diffs are visible. |
| **Layer count changes may expose enforcement layers in Studio UI.** 8 new layers become visible in Studio's layer picker. | Low | Accepted. Hiding is future work. |
| **Key-position mapping error in `key_positions.dtsi`.** Wrong `LEFT_PINKY_KEY` → bilateral recovery fires at wrong times. | Medium | Cross-reference `assets/key-positions.md`. Optionally bind each position to a visible macro during bring-up and tap each key to verify. |
| **Macro-one-param semantics subtle.** `macro_param_1to1` passing a key to the subsequent `&kp` requires the right ordering of macro sequences — easy to miscopy from sunaku's template. | Medium | Port the template structure verbatim; do not restructure the macro body. |
| **Kinesis Layout Editor compatibility lost.** Generated `.keymap` can't round-trip through the web editor. | Accepted | Explicit scope decision. Branch is for hand-editing only. |

## Verification plan

### Phase 1 — build verification (no hardware)

1. `make dtsi` succeeds; inspect each generated `.dtsi` by hand — verify every position has its expected behaviors, chord variants, and bilateral variants.
2. `make` produces `left.uf2` and `right.uf2` without errors.
3. CI matrix (Legacy + Clique) passes on push.

### Phase 2 — flash verification

4. Both halves flash, pair, boot. Base layer keys type normally (no mods stuck).
5. Activate each of the 11 existing layers via its access key — all still reachable.
6. Tap each home-row key rapidly — all 8 positions type their base letter (A, S, D, F, J, K, L, `;`).

### Phase 3 — behavior probe

7. **Cross-hand mod (positive):** Hold A (left pinky = ⌃ on CAGS), tap T. Expect `⌃T` (new-tab in most browsers). Repeat for all 8 positions with opposite-hand targets.
8. **Same-hand roll:** Type `as`, `ed`, `sd` fast. Expect plain letters (no mod fires), both with `ENFORCE_BILATERAL` on and off.
9. **Bilateral-on sneak-through:** Hold A 500ms, then press D. Expect `ad` typed plain (recovery fired) — no accidental ⌘D. Explicitly confirm no unwanted ⌘ side effect (e.g., no app minimize).
10. **Multi-mod chord:** Hold D (⌘), hold S (⌥) within 150ms chord window, tap T. Expect `⌘⌥T`.
11. **Shift-forgiveness (off, our default):** Hold F 500ms, release with no intervening key. Expect: nothing typed.
12. **G/H MEH:** Hold G, tap any right-hand key. Expect MEH + that key. Symmetric for H.
13. **Thumb behaviors:** Each thumb layer-access reaches its target layer with current feel. No regressions.
14. **Layer-access + mod combo:** Hold F (⇧), access Nav layer via thumb, arrow — expect shifted macOS selection.

### Phase 4 — two-week field test

15. Daily use. Note surprises in a scratch file. If pain severe, fall back via `#define`-level tuning first; rollback to `V3.0` as escape route.

## Rollback

- **Full:** `git checkout V3.0 && make` → flash. ~5 min.
- **Partial (keep ERB infrastructure, revert only defaults):** edit `#define`s at the top of `adv360.keymap` — `#undef ENFORCE_BILATERAL`, raise `DIFFICULTY_LEVEL`, define `MACOS_USE_GACS`. Rebuild.
- **Firmware emergency:** `settings-reset.uf2` (repo root) factory-resets a half; reflash `V3.0` `.uf2`s.

## Open questions / deliberate deferrals

1. **5-finger extension (brainstorming Approach C).** G/H currently use a simple MEH hold-tap outside sunaku's system. Future work: add a fifth finger category (`STRETCH_HOLDING_TIME` etc.) to the ERB so G/H unify with the other 8 positions.
2. **Mouse keys.** Sunaku's `ENABLE_MOUSE_KEYS` + Mouse layer not ported. Orthogonal to home row mods.
3. **Bilateral layers hidden from Studio UI.** Not investigated.
4. **Base layer alternatives.** Enthium/Dvorak/Colemak not ported. Adv360 QWERTY stays.
5. **CI pipeline optimization.** Docker-based generation on every push is fine; could swap to native `ruby/setup-ruby@v1` for speed if CI time becomes a concern.
