# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

ZMK firmware configuration for the Kinesis Advantage 360 Pro split ergonomic keyboard. This is a personal fork of the [Adv360-Pro-ZMK](https://github.com/KinesisCorporation/Adv360-Pro-ZMK) config repo that builds against a [customised ZMK fork](https://github.com/ReFil/zmk/tree/adv360-z3.5-2) (referenced in `config/west.yml`, revision `adv360-z3.5-2`).

## Home row mod variants — IMPORTANT

This repo currently maintains **two home-row-mod (HRM) configurations on separate branches**. Always check `git branch --show-current` before editing HRM-related code so you know which variant you're in.

| Branch | HRM variant | Status |
|---|---|---|
| `V3.0` | **Legacy** — positional cross-hand hold-tap via `hml`/`hmr`/`hm_shift_l`/`hm_shift_r` in `config/includes/mods.dtsi` | stable, in daily use |
| `hrm-sunaku-port` | **Sunaku-style** — per-finger timing, bilateral enforcement layers, multi-mod chord behaviors; ERB-generated via `rake dtsi` | under evaluation |

The branches are intentionally separate — the sunaku port is being thoroughly tested on the Adv360 before any merge to `V3.0`. Do not propose merging them until the user gives explicit approval.

Full design spec for the sunaku variant: `docs/superpowers/specs/2026-04-12-sunaku-hrm-port-design.md`
Implementation plan: `docs/superpowers/plans/2026-04-12-sunaku-hrm-port.md`

## Build Commands

Requires Docker or Podman (Podman preferred if both installed). On macOS, use `colima start --arch x86_64` for Apple Silicon.

- `make` — Build firmware for both halves (left + right .uf2 files)
- `make left` — Build firmware for left half only
- `make clean_firmware` — Delete compiled .uf2 files from `firmware/`
- `make clean_image` — Remove Docker image
- `make clean` — Both of the above plus `clean_dtsi` (on `hrm-sunaku-port`)

**On `hrm-sunaku-port` only:**
- `make dtsi` — Regenerate `config/hrm/*.dtsi` from the ERB templates (runs in a small `adv360-rake` Docker image built from `Dockerfile.rake`). Invoked automatically as a prerequisite of `all` and `left`.

Local builds always produce **Clique** firmware (ZMK Studio support enabled via `-S studio-rpc-usb-uart` and `-DCONFIG_ZMK_STUDIO=y` in `bin/build.sh`). Firmware is also built automatically via GitHub Actions on push/PR (`.github/workflows/build.yml`), which runs two CI jobs: **Build (Legacy)** (no Studio) and **Build (Clique)** (with Studio). The `hrm-sunaku-port` branch's CI also installs Ruby inside the build container to run ERB generation before compile.

There are no tests or linters — correctness is verified by successful firmware compilation and flashing.

### Flashing

1. Connect left half via USB, press **Mod+macro1** to enter bootloader (mounts as USB drive).
2. Copy `left.uf2` to the drive; it disconnects automatically.
3. Power cycle both halves, connect right half via USB, press **Mod+macro3**.
4. Copy `right.uf2` to the mounted drive.
5. `settings-reset.uf2` (in repo root) can be flashed to factory-reset a half if needed.

## Architecture

### File format

All configuration uses ZMK's Devicetree Source (`.dtsi`/`.keymap`) format — a C-like hardware description language with `#include`, `#define`, and tree-structured node syntax. ZMK keycodes and behaviors are documented at https://zmk.dev/docs.

### Include order and key files (legacy variant, V3.0)

The include structure is load-bearing — files must appear in a specific order because Devicetree nodes are position-sensitive:

```
config/adv360.keymap                    ← Main keymap (all layers)
  ├── #include "includes/settings.dtsi" ← MUST come first (global behavior settings)
  └── behaviors { }
        ├── #include "macros.dtsi"              ← Auto-bracket pairs, OS clipboard, double-click
        ├── #include "version.dtsi"             ← Auto-generated version macro (do not edit)
        ├── #include "includes/mods.dtsi"       ← Positional homerow mods (hml, hmr, hm_shift_l/r, hm)
        └── #include "includes/macos_macros.dtsi" ← macOS macros, bracket-letter combos, smart_shift
```

### Include order and key files (sunaku variant, hrm-sunaku-port)

```
config/adv360.keymap
  ├── #define OPERATING_SYSTEM 'M'        ← User override (CAGS on macOS)
  ├── #include "includes/settings.dtsi"   ← Layer-tap + caps_word settings
  ├── #include "hrm/key_positions.dtsi"   ← LEFT_HAND_KEYS, LEFT_PINKY_KEY, etc.
  ├── #include "hrm/hrm_settings.dtsi"    ← GENERATED — all #define defaults
  └── behaviors { }
        ├── #include "macros.dtsi"
        ├── #include "version.dtsi"
        ├── #include "hrm/hrm.dtsi"             ← GENERATED — per-finger HRM behaviors + thumb
        ├── #include "includes/meh_extras.dtsi" ← &hml_meh / &hmr_meh for G/H positions
        └── #include "includes/macos_macros.dtsi"
  keymap { }
        └── (after all user layers)
              #include "hrm/bilateral_layers.dtsi" ← GENERATED — 8 enforcement layers
```

- **Generated files** (`config/hrm/hrm.dtsi`, `config/hrm/hrm_settings.dtsi`, `config/hrm/bilateral_layers.dtsi`) are committed to git. Regenerate via `make dtsi` after editing any `.erb` template in `config/hrm/`.
- **Templates** (`config/hrm/*.dtsi.erb`) use Ruby ERB stdlib only (no gems) — processed by `Rakefile` running in `adv360-rake` Docker image.
- **Hand-written** files: `config/hrm/key_positions.dtsi` and `config/includes/meh_extras.dtsi`.

### Common file reference

- **`config/adv360_left.keymap`** and **`config/adv360_right.keymap`** simply `#include "adv360.keymap"`.
- **`config/includes/settings.dtsi`** — Layer-tap timing, caps_word config. Contains conditional blocks guarded by `HAS_UROB` and `HAS_CAPSLOCK` preprocessor flags (not currently defined — reserved for upstream ZMK feature compatibility).
- **`config/boards/arm/adv360/adv360_left_defconfig`** — Board-level Kconfig for left half (RGB, backlight, BLE, NKRO, USB settings). `adv360_right_defconfig` mirrors for right half.
- **`config/version.dtsi`** — Auto-generated by `bin/get_version.sh` / `bin/get_version_local.sh` at build time. Defines the `macro_ver` version macro. Do not edit manually; it is git-restored after local builds (`git checkout config/version.dtsi`).
- **`config/west.yml`** — West manifest pointing to the custom ZMK fork and revision.

### Layer structure

**V3.0 (11 layers):**

| # | Name | Purpose |
|---|------|---------|
| 0 | Base | QWERTY with positional homerow mods (GACS order) and smart_shift |
| 1 | Kp | Keypad/numpad |
| 2 | Fn | Function keys F1–F12 |
| 3 | Mod | BT profile select, bootloader, RGB/backlight controls, version macro |
| 4 | Nav | Navigation (arrows, home/end/pgup/pgdn) + macOS clipboard macros |
| 5 | Sym | Symbols (Sunaku-inspired layout) |
| 6 | NumFn | Combined numpad + function keys |
| 7 | Left Bracket | Bracket layers for bracket-letter combos |
| 8 | Right Bracket | Bracket layers for bracket-letter combos |
| 9 | Media | Media controls |
| 10 | Sunaku Sym | Additional symbol layer |

**hrm-sunaku-port (19 layers):** layers 0–10 identical to V3.0; layers 11–18 are bilateral enforcement layers (LeftPinky / LeftRingy / LeftMiddy / LeftIndex / RightPinky / RightRingy / RightMiddy / RightIndex). Bilateral layers are auto-activated by per-finger `_hold` macros when `ENFORCE_BILATERAL` is on; they're never selectable via layer-tap.

### Homerow mods strategy

**V3.0 (legacy):** Positional (cross-hand) homerow mods based on [urob's timeless approach](https://github.com/urob/zmk-config#timeless-homerow-mods). Modifier activations are restricted to keys on the opposite hand via `hold-trigger-key-positions`. Shift gets faster timing (`HM_TAPPING_TERM_FAST=200ms`, `HM_PRIOR_IDLE_FAST=100ms`) vs other mods (`HM_TAPPING_TERM=300ms`, `HM_PRIOR_IDLE=150ms`). Home row order is GACS (GUI, Alt, Ctrl, Shift) — defined in `config/includes/mods.dtsi`.

**hrm-sunaku-port (sunaku):** Per-finger timing ramped by finger strength (index 180ms → pinky 270ms at `DIFFICULTY_LEVEL 0`), `tap-preferred` flavor, `ENFORCE_BILATERAL` with 8 recovery layers, multi-mod chord behaviors, `SHIFT_FORGIVENESS` support (firmware opt-in). On macOS with `OPERATING_SYSTEM 'M'`, default mod order is CAGS (LGUI ↔ LCTL swap so ⌘ sits under the middle finger). Full bilateral recovery: if a held mod + same-hand press occurs, the tap-recovery macro releases all mods and types the plain letters. Design and mechanism details in `docs/superpowers/specs/2026-04-12-sunaku-hrm-port-design.md`.

### Key positions

The 76-key matrix positions are defined in `assets/key-positions.md`. Legacy variant uses them as `KEYS_L`, `KEYS_R`, `THUMBS_LEFT`, `THUMBS_RIGHT` in `config/includes/mods.dtsi`. Sunaku variant derives `LEFT_HAND_KEYS` / `RIGHT_HAND_KEYS` and per-finger `LEFT_PINKY_KEY`..`RIGHT_PINKY_KEY` (keycodes, not position numbers) in `config/hrm/key_positions.dtsi`.

## Important conventions

- The `MEH` modifier is defined as `LC(LS(LALT))` (Ctrl+Shift+Alt).
- Layer access uses `lt` (layer-tap) on thumb keys and number row in V3.0; on `hrm-sunaku-port`, thumb-cluster layer access uses the `&thumb` wrapper instead of `&lt`.
- `&smart_shift` is a mod-morph defined in `macos_macros.dtsi`: tap = sticky shift (`&skq LSHFT`), shift+tap = `&caps_word`. Present on both branches.
- `config/version.dtsi` is auto-generated and git-restored after local builds — never commit changes to it.
- Macro names use both `snake_case` (personal macros) and `PascalCase` (Kinesis GUI-generated macros like `Win_Cut`, `Mac_Copy`).
- Parameterized macros `left_bracket_letter` and `right_bracket_letter` (in `macos_macros.dtsi`) use `zmk,behavior-macro-one-param` to type a bracket followed by any key — used in layers 7 and 8.
- On `hrm-sunaku-port`: the Kinesis Layout Editor no longer round-trips the keymap cleanly — the generated ERB output is not editor-friendly. Edit the `.erb` templates and regenerate instead.
