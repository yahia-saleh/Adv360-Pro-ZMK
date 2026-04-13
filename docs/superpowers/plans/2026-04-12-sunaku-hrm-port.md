# Sunaku-style Home Row Mods Port — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Port sunaku's Glove80 home-row-mods architecture (per-finger timing, bilateral enforcement layers, multi-mod chord behaviors, `DIFFICULTY_LEVEL`, `SHIFT_FORGIVENESS`, `&thumb` wrapper) onto this Adv360 Pro config, via an ERB-based code-generation pipeline, on a new `hrm-sunaku-port` branch.

**Architecture:** Add a Ruby/Rake + ERB code-generation step that runs inside a small Docker image. ERB templates in `config/hrm/` generate three `.dtsi` files that replace `config/includes/mods.dtsi`. The base layer of `config/adv360.keymap` is rewritten to invoke sunaku's per-position macros (`&LeftPinky(A,0)` etc.) instead of the current `&hml`/`&hmr` behaviors. Eight new ZMK layers (11-18) are added for bilateral-violation recovery. Generated files are committed to git.

**Tech Stack:** Ruby 3.3 (ERB stdlib only, no gems), Rake, Docker, ZMK firmware (fork `ReFil/zmk@adv360-z3.5-2`), C preprocessor, Devicetree Source.

**Reference spec:** `docs/superpowers/specs/2026-04-12-sunaku-hrm-port-design.md`

**Reference upstream source:** `~/code/glove80-keymaps/keymap.dtsi.erb` (sunaku's original ERB; we extract and adapt the home-row-mod sections)

**Hardware testing note:** Compilation can be verified by the implementing agent via `make`. Flashing and live hardware testing must be done by the user.

---

## File Structure

| File | Role |
|---|---|
| `Rakefile` | NEW. Minimal rake `dtsi` task — runs ERB over each `config/hrm/*.dtsi.erb` template. |
| `Dockerfile.rake` | NEW. Tiny `ruby:3.3-alpine` image for generation. |
| `Makefile` | MODIFIED. New `dtsi` + `dtsi-image` targets; existing `left`/`right`/`all` depend on `dtsi`; `clean` adds `clean_dtsi`. |
| `.github/workflows/build.yml` | MODIFIED. New generation step runs before firmware compile on both Legacy and Clique matrix jobs. |
| `config/hrm/key_positions.dtsi` | NEW (hand-written). Defines `LEFT_HAND_KEYS`, `RIGHT_HAND_KEYS`, `LEFT_PINKY_KEY`…`RIGHT_INDEX_KEY` for the Adv360 76-key matrix. |
| `config/hrm/hrm_settings.dtsi.erb` | NEW (template). Emits all `#define` defaults: `DIFFICULTY_LEVEL`-derived `TAPPING_RESOLUTION`, per-finger mod assignments, per-finger timing, `CHORD_*` timing, `INDEX_*` timing, `THUMB_*` timing, `STICKY_*` timing. |
| `config/hrm/hrm_settings.dtsi` | NEW (GENERATED). Included at the top of `adv360.keymap` after any user-level overrides. |
| `config/hrm/hrm.dtsi.erb` | NEW (template). Emits all per-finger hold-tap behaviors (normal + bilateral + chord + chord-bilateral variants), the `_hold`/`_tap` macros, per-position `#define` macros (`LeftPinky` etc.), and the `&thumb` wrapper. |
| `config/hrm/hrm.dtsi` | NEW (GENERATED). Included inside the `behaviors { }` block of `adv360.keymap`. |
| `config/hrm/bilateral_layers.dtsi.erb` | NEW (template). Emits 8 ZMK layer nodes (LeftPinky, LeftRingy, LeftMiddy, LeftIndex, RightPinky, RightRingy, RightMiddy, RightIndex), each with `&trans` everywhere except the 4 same-hand home-row positions. |
| `config/hrm/bilateral_layers.dtsi` | NEW (GENERATED). Included inside the `keymap { }` block of `adv360.keymap`. |
| `config/includes/meh_extras.dtsi` | NEW (hand-written). Simple positional hold-taps `&hml_meh` / `&hmr_meh` for the G/H positions. |
| `config/adv360.keymap` | MODIFIED. Adds `#define OPERATING_SYSTEM 'M'`, new includes, new layer-index `#define`s, new bilateral-layer nodes; swaps 10 home-row hold-tap invocations and 5 thumb-cluster `&lt` invocations. |
| `config/includes/mods.dtsi` | DELETED. Replaced by generated `config/hrm/hrm.dtsi`. |

## Adv360 key position and keycode reference (for this plan)

**Critical:** Sunaku's template uses two parallel naming conventions. Both are needed:

- **Position numbers** (0..75) — used in `hold-trigger-key-positions` and as indices into the bilateral layers' `bindings` array.
- **Keycodes** (ZMK `&kp` arguments like `A`, `S`, `SEMI`) — used by the tap-recovery macro to emit the actual letter.

The `LEFT_PINKY_KEY` family holds **keycodes**, not positions. They're passed to `&kp` in the tap macro.

| Position | Keycode | Role | Letter |
|---|---|---|---|
| 29 | `A` | `LEFT_PINKY_KEY` = A | A |
| 30 | `S` | `LEFT_RINGY_KEY` = S | S |
| 31 | `D` | `LEFT_MIDDY_KEY` = D | D |
| 32 | `F` | `LEFT_INDEX_KEY` = F | F |
| 33 | `G` | (G — MEH, not in sunaku's system) | G |
| 40 | `H` | (H — MEH, not in sunaku's system) | H |
| 41 | `J` | `RIGHT_INDEX_KEY` = J | J |
| 42 | `K` | `RIGHT_MIDDY_KEY` = K | K |
| 43 | `L` | `RIGHT_RINGY_KEY` = L | L |
| 44 | `SEMI` | `RIGHT_PINKY_KEY` = SEMI | ; |

---

## Task 1: Create branch and initial commit

**Files:**
- None yet (just branch).

- [ ] **Step 1: Create and check out the branch from V3.0**

Run:
```bash
git checkout V3.0
git pull
git checkout -b hrm-sunaku-port
```

Expected: `Switched to a new branch 'hrm-sunaku-port'`.

- [ ] **Step 2: Verify working tree is clean**

Run:
```bash
git status
```

Expected: `nothing to commit, working tree clean` (or only the untracked `docs/superpowers/` and `CLAUDE.md` from prior work — those are fine; they were committed on V3.0 already via the spec-writing commit).

---

## Task 2: Add Rakefile and Dockerfile.rake

**Files:**
- Create: `Rakefile`
- Create: `Dockerfile.rake`

- [ ] **Step 1: Write the Rakefile**

Create `Rakefile` with exactly this content:

```ruby
require "rake"
require "erb"

HRM_DIR   = "config/hrm"
TEMPLATES = FileList["#{HRM_DIR}/*.dtsi.erb"]
GENERATED = TEMPLATES.ext("")

task default: :dtsi
task dtsi: GENERATED

rule ".dtsi" => ".dtsi.erb" do |t|
  puts "erb #{t.source} → #{t.name}"
  File.write(t.name, ERB.new(File.read(t.source), trim_mode: "-").result)
end

task :clean do
  GENERATED.each { |f| File.delete(f) if File.exist?(f) }
end
```

- [ ] **Step 2: Write the Dockerfile.rake**

Create `Dockerfile.rake` with exactly this content:

```dockerfile
FROM ruby:3.3-alpine
RUN apk add --no-cache make
WORKDIR /app
CMD ["rake", "dtsi"]
```

- [ ] **Step 3: Build the docker image to verify it's valid**

Run:
```bash
docker build -t adv360-rake -f Dockerfile.rake .
```

Expected: Successful build ending with `Successfully tagged adv360-rake:latest` (or equivalent).

- [ ] **Step 4: Commit**

Run:
```bash
git add Rakefile Dockerfile.rake
git commit -m "Add Rakefile and Dockerfile.rake for ERB generation step"
```

---

## Task 3: Create key_positions.dtsi

**Files:**
- Create: `config/hrm/key_positions.dtsi`

- [ ] **Step 1: Create the directory**

Run:
```bash
mkdir -p config/hrm
```

- [ ] **Step 2: Write the key_positions.dtsi**

Create `config/hrm/key_positions.dtsi` with exactly this content:

```c
// Adv360 Pro key-position map for sunaku-style home row mods.
// Derived from assets/key-positions.md.
// Hand-written; not generated.

// Full left hand (alphas + inner + outer thumbs)
#define LEFT_HAND_KEYS              \
     0  1  2  3  4  5  6            \
    14 15 16 17 18 19 20            \
    28 29 30 31 32 33 34            \
    46 47 48 49 50 51               \
    60 61 62 63 64                  \
    35 36 52                        \
    65 66 67

// Full right hand (alphas + inner + outer thumbs)
#define RIGHT_HAND_KEYS             \
     7  8  9 10 11 12 13            \
    21 22 23 24 25 26 27            \
    39 40 41 42 43 44 45            \
       54 55 56 57 58 59            \
          71 72 73 74 75            \
    37 38 53                        \
    68 69 70

// Home-row anchors — ZMK KEYCODES (not positions), passed to &kp in the tap-recovery macro.
#define LEFT_PINKY_KEY   A
#define LEFT_RINGY_KEY   S
#define LEFT_MIDDY_KEY   D
#define LEFT_INDEX_KEY   F

#define RIGHT_INDEX_KEY  J
#define RIGHT_MIDDY_KEY  K
#define RIGHT_RINGY_KEY  L
#define RIGHT_PINKY_KEY  SEMI
```

- [ ] **Step 3: Commit**

Run:
```bash
git add config/hrm/key_positions.dtsi
git commit -m "Add hand-written Adv360 key positions for sunaku-style HRM"
```

---

## Task 4: Create hrm_settings.dtsi.erb template

**Files:**
- Create: `config/hrm/hrm_settings.dtsi.erb`

- [ ] **Step 1: Write the settings template**

Create `config/hrm/hrm_settings.dtsi.erb` with exactly this content:

```erb
// GENERATED from config/hrm/hrm_settings.dtsi.erb — do not edit.
// Run `make dtsi` to regenerate.

<%
  emit_setting_ifndef = lambda do |name, value|
%>
#ifndef <%= name %>
#define <%= name %> <%= value %>
#endif
<% end %>

//
// DIFFICULTY_LEVEL → TAPPING_RESOLUTION (100ms..500ms in 100ms steps; 0 = sunaku default 150ms)
//
#ifdef DIFFICULTY_LEVEL
  #if DIFFICULTY_LEVEL > 0 && DIFFICULTY_LEVEL < 6
    #ifndef TAPPING_RESOLUTION
      #define TAPPING_RESOLUTION ((6 - DIFFICULTY_LEVEL) * 100)
    #endif
  #endif
#endif

<%
  TAPPING_RESOLUTION_DEFAULT = 150
  emit_setting_ifndef.(:TAPPING_RESOLUTION, TAPPING_RESOLUTION_DEFAULT)

  resolve_tap_timing = lambda do |ms|
    delta = ms - TAPPING_RESOLUTION_DEFAULT
    if delta.zero?
      "TAPPING_RESOLUTION"
    elsif delta > 0
      "(TAPPING_RESOLUTION + #{delta})"
    else
      "(TAPPING_RESOLUTION - #{-delta})"
    end
  end
%>

//
// ENFORCE_BILATERAL: on by default (sunaku default). Undef at top of adv360.keymap to disable.
//
#ifndef ENFORCE_BILATERAL
#define ENFORCE_BILATERAL
#endif

//
// Per-finger mod assignments.
//   Default: GACS on Win/Linux, CAGS on macOS (LGUI↔LCTL swap).
//   Override MACOS_USE_GACS to keep GACS on macOS.
//
#ifndef PINKY_FINGER_MOD
  #if OPERATING_SYSTEM == 'M' && !defined(MACOS_USE_GACS)
    #define PINKY_FINGER_MOD LCTL
  #else
    #define PINKY_FINGER_MOD LGUI
  #endif
#endif

<% emit_setting_ifndef.(:RINGY_FINGER_MOD, :LALT) %>

#ifndef MIDDY_FINGER_MOD
  #if OPERATING_SYSTEM == 'M' && !defined(MACOS_USE_GACS)
    #define MIDDY_FINGER_MOD LGUI
  #else
    #define MIDDY_FINGER_MOD LCTL
  #endif
#endif

<% emit_setting_ifndef.(:INDEX_FINGER_MOD, :LSFT) %>

<%
  # Per-position mod defaults (inherit from finger category unless explicitly set).
  %w[PINKY RINGY MIDDY INDEX].each do |finger|
    %w[LEFT RIGHT].each do |hand|
      emit_setting_ifndef.("#{hand}_#{finger}_MOD", "#{finger}_FINGER_MOD")
    end
  end
%>

//
// HOMEY (pinky/ring/middle) category timing
//
<%
  emit_setting_ifndef.(:HOMEY_HOLDING_TYPE, '"tap-preferred"')
  emit_setting_ifndef.(:HOMEY_HOLDING_TIME, resolve_tap_timing.(240))
  emit_setting_ifndef.(:HOMEY_STREAK_DECAY, resolve_tap_timing.(150))
  emit_setting_ifndef.(:HOMEY_REPEAT_DECAY, resolve_tap_timing.(300))
%>

//
// CHORD (multi-mod) category timing
//
<%
  emit_setting_ifndef.(:CHORD_HOLDING_TYPE, :HOMEY_HOLDING_TYPE)
  emit_setting_ifndef.(:CHORD_HOLDING_TIME, resolve_tap_timing.(150))
  emit_setting_ifndef.(:CHORD_STREAK_DECAY, :HOMEY_STREAK_DECAY)
  emit_setting_ifndef.(:CHORD_REPEAT_DECAY, :HOMEY_REPEAT_DECAY)
%>

//
// INDEX (shift) category timing — separate HOLDING_TYPE for faster shift activation
//
<%
  emit_setting_ifndef.(:INDEX_HOLDING_TYPE, '"tap-preferred"')
  emit_setting_ifndef.(:INDEX_STREAK_DECAY, resolve_tap_timing.(150))
  emit_setting_ifndef.(:INDEX_REPEAT_DECAY, resolve_tap_timing.(300))
%>

//
// Per-finger HOLDING_TIME ramp (weaker fingers wait longer):
//   index 180ms → middy 210ms → ringy 240ms → pinky 270ms (at TAPPING_RESOLUTION=150).
//
<%
  index_ht = TAPPING_RESOLUTION_DEFAULT + 30  # 180ms
  middy_ht = index_ht + 30                    # 210ms
  ringy_ht = middy_ht + 30                    # 240ms
  pinky_ht = ringy_ht + 30                    # 270ms

  emit_setting_ifndef.(:INDEX_HOLDING_TIME, resolve_tap_timing.(index_ht))
  emit_setting_ifndef.(:MIDDY_HOLDING_TIME, resolve_tap_timing.(middy_ht))
  emit_setting_ifndef.(:RINGY_HOLDING_TIME, resolve_tap_timing.(ringy_ht))
  emit_setting_ifndef.(:PINKY_HOLDING_TIME, resolve_tap_timing.(pinky_ht))
%>

//
// Per-finger-hand overrides (inherit from finger unless explicitly set).
//
<%
  FINGERS = %w[pinky ringy middy index]
  HANDS   = %w[left right]
  SETTINGS = %w[HOLDING_TYPE HOLDING_TIME STREAK_DECAY REPEAT_DECAY]

  FINGERS.each do |finger|
    finger_up = finger.upcase
    SETTINGS.each do |suffix|
      # Per-finger settings default to HOMEY_* (except INDEX_HOLDING_TYPE / INDEX_STREAK_DECAY
      # / INDEX_REPEAT_DECAY which are set explicitly above; their #ifndef guards win).
      emit_setting_ifndef.("#{finger_up}_#{suffix}", "HOMEY_#{suffix}")
      emit_setting_ifndef.("#{finger_up}_CHORD_#{suffix}", "CHORD_#{suffix}")
      HANDS.each do |hand|
        emit_setting_ifndef.("#{hand.upcase}_#{finger_up}_CHORD_#{suffix}",
                              "#{finger_up}_CHORD_#{suffix}")
      end
    end
  end
%>

//
// THUMB (layer access) timing
//
<%
  emit_setting_ifndef.(:THUMB_HOLDING_TYPE, '"balanced"')
  emit_setting_ifndef.(:THUMB_HOLDING_TIME, resolve_tap_timing.(200))
  emit_setting_ifndef.(:THUMB_REPEAT_DECAY, resolve_tap_timing.(300))
%>
```

- [ ] **Step 2: Commit**

Run:
```bash
git add config/hrm/hrm_settings.dtsi.erb
git commit -m "Add hrm_settings.dtsi.erb template for sunaku-style HRM"
```

---

## Task 5: Generate and verify hrm_settings.dtsi

**Files:**
- Generate: `config/hrm/hrm_settings.dtsi`

- [ ] **Step 1: Run rake to generate the file**

Run:
```bash
docker run --rm -v "$(pwd):/app" adv360-rake rake dtsi
```

Expected: Output includes `erb config/hrm/hrm_settings.dtsi.erb → config/hrm/hrm_settings.dtsi`.

- [ ] **Step 2: Inspect the generated file**

Run:
```bash
cat config/hrm/hrm_settings.dtsi | head -40
```

Expected: Output starts with `// GENERATED from config/hrm/hrm_settings.dtsi.erb`. Should contain `#define TAPPING_RESOLUTION 150`, `#define ENFORCE_BILATERAL`, `#define RINGY_FINGER_MOD LALT`, and `#define INDEX_FINGER_MOD LSFT`.

- [ ] **Step 3: Verify key settings are present**

Run:
```bash
grep -E '^#define (PINKY|RINGY|MIDDY|INDEX)_HOLDING_TIME' config/hrm/hrm_settings.dtsi
```

Expected (exact):
```
#define PINKY_HOLDING_TIME (TAPPING_RESOLUTION + 120)
#define RINGY_HOLDING_TIME (TAPPING_RESOLUTION + 90)
#define MIDDY_HOLDING_TIME (TAPPING_RESOLUTION + 60)
#define INDEX_HOLDING_TIME (TAPPING_RESOLUTION + 30)
```

If any line is missing or wrong, re-check the ERB template before proceeding.

- [ ] **Step 4: Commit the generated file**

Run:
```bash
git add config/hrm/hrm_settings.dtsi
git commit -m "Generate hrm_settings.dtsi"
```

---

## Task 6: Create hrm.dtsi.erb template

**Files:**
- Create: `config/hrm/hrm.dtsi.erb`

- [ ] **Step 1: Write the behaviors template**

Create `config/hrm/hrm.dtsi.erb` with exactly this content:

```erb
// GENERATED from config/hrm/hrm.dtsi.erb — do not edit.
// Run `make dtsi` to regenerate.
//
// This file is #included inside the `behaviors { }` block of adv360.keymap.

<%
  FINGERS = %w[pinky ringy middy index]
  HANDS   = %w[left right]
  SETTINGS = %w[HOLDING_TYPE HOLDING_TIME STREAK_DECAY REPEAT_DECAY]
  PAIRED_HANDS = { "left" => "right", "right" => "left" }

  def snake(*parts)
    parts.compact.join("_")
  end

  def camel(*parts)
    parts.compact.map { |p| p.to_s.capitalize }.join
  end

  def const(*parts)
    snake(*parts).upcase
  end

  instances = FINGERS.flat_map { |f| HANDS.map { |h| [h, f] } }

  emit_behavior = lambda do |hand, finger, chord|
    source            = snake(hand, finger)
    target_parts      = [hand, finger, chord].compact
    target            = snake(*target_parts)
    target_camel      = camel(*target_parts)
    opposite_hand_up  = PAIRED_HANDS[hand].upcase

    SETTINGS.each do |suffix|
      setting_name = const(target, suffix)
      inherit_from =
        if chord
          const(hand, finger, :chord, suffix)
        else
          const(finger, suffix)
        end
%>
#ifndef <%= setting_name %>
#define <%= setting_name %> <%= inherit_from %>
#endif
<%
    end

    [nil, :_bilateral].each do |variant|
      behavior_name = "#{target}#{variant}"
%>
<%= behavior_name %>: <%= behavior_name %> {
  compatible = "zmk,behavior-hold-tap";
  flavor = <%= const(source, :holding_type) %>;
  hold-trigger-key-positions = <<%= opposite_hand_up %>_HAND_KEYS>;
  hold-trigger-on-release;
  tapping-term-ms = <<%= const(source, :holding_time) %>>;
  quick-tap-ms = <<%= const(source, :repeat_decay) %>>;
  require-prior-idle-ms = <<%= const(source, :streak_decay) %>>;
  #binding-cells = <2>;
<%
      if variant
        if chord
%>
  bindings = <&kp>, <&<%= source %>_tap>;
<%
        else
%>
  bindings = <&<%= target %>_hold>, <&kp>;
<%
        end
      else
%>
  bindings = <&kp>, <&kp>;
<%
      end

      unless chord
%>
#ifdef SHIFT_FORGIVENESS
  #if <%= target.upcase %>_MOD == LSFT || <%= target.upcase %>_MOD == RSFT
  hold-while-undecided;
  retro-tap;
  #endif
#endif
<%
      end
%>
};
<%
    end  # variant loop

    if chord
      chord_const = const(hand, chord)
%>
#define <%= target_camel %> <%= target %>_bilateral <%= chord_const %>_MOD <%= chord_const %>_KEY
<%
    else
      base_const = const(hand, finger)
%>
<%= target %>_hold: <%= target %>_hold {
  compatible = "zmk,behavior-macro-one-param";
  wait-ms = <0>;
  tap-ms = <0>;
  #binding-cells = <1>;
  bindings
    = <&macro_param_1to1>
    , <&macro_press &kp MACRO_PLACEHOLDER>
    , <&macro_press &mo LAYER_<%= target_camel %>>
    , <&macro_pause_for_release>
    , <&macro_param_1to1>
    , <&macro_release &kp MACRO_PLACEHOLDER>
    , <&macro_release &mo LAYER_<%= target_camel %>>
    ;
};
<%= target %>_tap: <%= target %>_tap {
  compatible = "zmk,behavior-macro-one-param";
  wait-ms = <0>;
  tap-ms = <0>;
  #binding-cells = <1>;
  bindings
    = <&macro_release
        &kp LSFT &kp RSFT
        &kp LALT &kp RALT
        &kp LCTL &kp RCTL
        &kp LGUI &kp RGUI>
    , <&macro_tap &kp <%= target.upcase %>_KEY>
    , <&macro_param_1to1>
    , <&macro_tap &kp MACRO_PLACEHOLDER>
    ;
};
#ifdef ENFORCE_BILATERAL
#define <%= target_camel %>(key, layer_index) <%= target %>_bilateral <%= base_const %>_MOD key
#else
#define <%= target_camel %>(key, layer_index) <%= target %> <%= base_const %>_MOD key
#endif
<%
    end
  end

  # Emit non-chord (base-layer) behaviors for all 8 positions first.
  instances.each { |hand, finger| emit_behavior.(hand, finger, nil) }

  # Then emit same-hand chord variants (only within-hand permutations).
  instances.permutation(2).each do |(h1, f1), (h2, f2)|
    emit_behavior.(h2, f2, f1) if h1 == h2
  end
%>

//
// Thumb layer-access wrapper
//
thumb: thumb_layer_access {
  compatible = "zmk,behavior-hold-tap";
  flavor = THUMB_HOLDING_TYPE;
  tapping-term-ms = <THUMB_HOLDING_TIME>;
  quick-tap-ms = <THUMB_REPEAT_DECAY>;
  #binding-cells = <2>;
  bindings = <&mo>, <&kp>;
#ifdef THUMB_FORGIVENESS
  retro-tap;
#endif
};
```

- [ ] **Step 2: Commit**

Run:
```bash
git add config/hrm/hrm.dtsi.erb
git commit -m "Add hrm.dtsi.erb template for per-finger HRM behaviors"
```

---

## Task 7: Generate and verify hrm.dtsi

**Files:**
- Generate: `config/hrm/hrm.dtsi`

- [ ] **Step 1: Run rake**

Run:
```bash
docker run --rm -v "$(pwd):/app" adv360-rake rake dtsi
```

Expected: Output includes `erb config/hrm/hrm.dtsi.erb → config/hrm/hrm.dtsi`.

- [ ] **Step 2: Verify all 8 non-chord behaviors emit**

Run:
```bash
grep -E '^(left|right)_(pinky|ringy|middy|index): ' config/hrm/hrm.dtsi
```

Expected: 8 lines — one per hand × finger combination.

- [ ] **Step 3: Verify bilateral variants emit**

Run:
```bash
grep -c '_bilateral: ' config/hrm/hrm.dtsi
```

Expected: `32` (8 base + 24 chord variants, all with `_bilateral` siblings = 32 total bilateral definitions).

- [ ] **Step 4: Verify chord variants emit**

Run:
```bash
grep -cE '^(left|right)_[a-z]+_[a-z]+: ' config/hrm/hrm.dtsi
```

Expected: `24` (4 fingers × 3 other-finger chords × 2 hands).

- [ ] **Step 5: Verify per-position macros**

Run:
```bash
grep -E '^#define (Left|Right)(Pinky|Ringy|Middy|Index)\(' config/hrm/hrm.dtsi
```

Expected: 8 lines — `#define LeftPinky(key, layer_index) ...` etc.

- [ ] **Step 6: Verify `&thumb` wrapper is emitted**

Run:
```bash
grep -A 2 '^thumb: thumb_layer_access' config/hrm/hrm.dtsi
```

Expected: The `thumb:` node definition followed by `compatible = "zmk,behavior-hold-tap";`.

- [ ] **Step 7: Commit the generated file**

Run:
```bash
git add config/hrm/hrm.dtsi
git commit -m "Generate hrm.dtsi"
```

---

## Task 8: Create bilateral_layers.dtsi.erb template

**Files:**
- Create: `config/hrm/bilateral_layers.dtsi.erb`

- [ ] **Step 1: Write the template**

Create `config/hrm/bilateral_layers.dtsi.erb` with exactly this content:

```erb
// GENERATED from config/hrm/bilateral_layers.dtsi.erb — do not edit.
// Run `make dtsi` to regenerate.
//
// This file is #included inside the `keymap { }` block of adv360.keymap.
// Each layer contains `&trans` for every position except the 4 same-hand
// home-row positions, which carry bilateral-chord variants that recover
// from single-hand mod violations by releasing mods and typing the plain letters.

<%
  FINGERS = %w[pinky ringy middy index]
  HANDS = %w[left right]

  # Adv360 76-key matrix has positions 0..75. Build a flat ordered binding list.
  TOTAL_KEYS = 76

  # Home-row anchor positions (must match config/hrm/key_positions.dtsi).
  HOME_POS = {
    %w[left pinky]  => 29,
    %w[left ringy]  => 30,
    %w[left middy]  => 31,
    %w[left index]  => 32,
    %w[right index] => 41,
    %w[right middy] => 42,
    %w[right ringy] => 43,
    %w[right pinky] => 44,
  }

  emit_layer = lambda do |hand, finger|
    target       = "#{hand}_#{finger}"
    layer_name   = "bilateral_#{target}"
    display_name = "#{hand.capitalize}#{finger.capitalize}"
    bindings     = Array.new(TOTAL_KEYS, "&trans")

    FINGERS.each do |other|
      next if other == finger
      pos = HOME_POS[[hand, other]]
      # Binding name: e.g., left_middy_pinky_bilateral.
      # Chord naming: <hand>_<secondary>_<primary>_bilateral where the layer is for the primary.
      behavior = "#{hand}_#{other}_#{finger}_bilateral"
      constant = "#{hand.upcase}_#{finger.upcase}"
      bindings[pos] = "&#{behavior} #{constant}_MOD #{constant}_KEY"
    end
%>
<%= layer_name %> {
  display-name = "<%= display_name %>";
  bindings = <
<%
    # Print in a readable 7-per-row grid for easier visual debugging.
    bindings.each_slice(7).with_index do |row, i|
%>    <%= row.join(" ") %>
<%
    end
%>  >;
};
<%
  end

  HANDS.each do |hand|
    FINGERS.each { |finger| emit_layer.(hand, finger) }
  end
%>
```

- [ ] **Step 2: Commit**

Run:
```bash
git add config/hrm/bilateral_layers.dtsi.erb
git commit -m "Add bilateral_layers.dtsi.erb template"
```

---

## Task 9: Generate and verify bilateral_layers.dtsi

**Files:**
- Generate: `config/hrm/bilateral_layers.dtsi`

- [ ] **Step 1: Run rake**

Run:
```bash
docker run --rm -v "$(pwd):/app" adv360-rake rake dtsi
```

Expected: `erb config/hrm/bilateral_layers.dtsi.erb → config/hrm/bilateral_layers.dtsi`.

- [ ] **Step 2: Verify 8 layer nodes present**

Run:
```bash
grep -cE '^bilateral_(left|right)_(pinky|ringy|middy|index) \{' config/hrm/bilateral_layers.dtsi
```

Expected: `8`.

- [ ] **Step 3: Spot-check one layer — `bilateral_left_pinky` should have non-trans bindings at positions 30/31/32 (S/D/F) and trans everywhere else**

Run:
```bash
awk '/^bilateral_left_pinky {/,/^};/' config/hrm/bilateral_layers.dtsi | head -30
```

Expected: Shows the layer with `&trans` at position 29 (the pinky anchor itself) and `&left_ringy_pinky_bilateral LEFT_RINGY_MOD LEFT_RINGY_KEY` / middy / index at positions 30/31/32.

- [ ] **Step 4: Count total bindings per layer = 76**

Run:
```bash
awk '/^bilateral_left_pinky {/,/^};/' config/hrm/bilateral_layers.dtsi | grep -oE '(&trans|&[a-z_]+_bilateral[^;]+)' | wc -l
```

Expected: `76`.

- [ ] **Step 5: Commit the generated file**

Run:
```bash
git add config/hrm/bilateral_layers.dtsi
git commit -m "Generate bilateral_layers.dtsi"
```

---

## Task 10: Create meh_extras.dtsi

**Files:**
- Create: `config/includes/meh_extras.dtsi`

- [ ] **Step 1: Write the file**

Create `config/includes/meh_extras.dtsi` with exactly this content:

```c
// Simple positional hold-taps for the G / H inner-home positions.
// Not part of sunaku's 4-finger per-finger system; kept separately.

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

hmr_meh: meh_extra_right {
    compatible = "zmk,behavior-hold-tap";
    flavor = "balanced";
    tapping-term-ms = <HOMEY_HOLDING_TIME>;
    quick-tap-ms = <HOMEY_REPEAT_DECAY>;
    require-prior-idle-ms = <HOMEY_STREAK_DECAY>;
    hold-trigger-key-positions = <LEFT_HAND_KEYS>;
    hold-trigger-on-release;
    #binding-cells = <2>;
    bindings = <&kp>, <&kp>;
};
```

- [ ] **Step 2: Commit**

Run:
```bash
git add config/includes/meh_extras.dtsi
git commit -m "Add meh_extras.dtsi for G/H MEH hold-taps"
```

---

## Task 11: Update adv360.keymap — imports, layer indices, base layer bindings

**Files:**
- Modify: `config/adv360.keymap`
- Delete: `config/includes/mods.dtsi`

- [ ] **Step 1: Read the current file to understand exact positions before editing**

Run:
```bash
sed -n '1,30p' config/adv360.keymap
```

This shows the current header (includes, `#define LAYER_*`, `#define MEH`, etc.). The next steps make surgical edits.

- [ ] **Step 2: Add `OPERATING_SYSTEM` define and new layer indices at the top**

Using your editor, in `config/adv360.keymap`, add the `#define OPERATING_SYSTEM 'M'` line and the new layer-index defines. Find the existing block that looks like:

```c
// layers
#define LAYER_BASE 0
#define LAYER_KEYPAD 1
#define LAYER_FN 2
#define LAYER_MOD 3
#define LAYER_NAV 4
#define LAYER_SYM 5
#define LAYER_NUMFN 6
#define LAYER_LEFT_BRACKET 7
#define LAYER_RIGHT_BRACKET 8
#define LAYER_MEDIA 9
#define LAYER_SUNAKU_SYM 10

#define MEH LC(LS(LALT))
```

Replace it with:

```c
// User-level overrides — MUST precede hrm_settings.dtsi include so that
// its #ifndef-guarded defaults see these first.
#define OPERATING_SYSTEM 'M'

// layers
#define LAYER_BASE 0
#define LAYER_KEYPAD 1
#define LAYER_FN 2
#define LAYER_MOD 3
#define LAYER_NAV 4
#define LAYER_SYM 5
#define LAYER_NUMFN 6
#define LAYER_LEFT_BRACKET 7
#define LAYER_RIGHT_BRACKET 8
#define LAYER_MEDIA 9
#define LAYER_SUNAKU_SYM 10

// Bilateral enforcement layers — never selectable via layer-tap; auto-activated
// by the per-finger _hold macros when a bilateral-variant mod is pressed.
#define LAYER_LeftPinky  11
#define LAYER_LeftRingy  12
#define LAYER_LeftMiddy  13
#define LAYER_LeftIndex  14
#define LAYER_RightPinky 15
#define LAYER_RightRingy 16
#define LAYER_RightMiddy 17
#define LAYER_RightIndex 18

#define MEH LC(LS(LALT))
```

- [ ] **Step 3: Add hrm_settings.dtsi include + key_positions.dtsi include at the top, after existing ZMK includes**

Find the line:
```c
// personal includes
#include "includes/settings.dtsi"
```

Replace with:
```c
// personal includes
#include "includes/settings.dtsi"

// Sunaku-style HRM infrastructure
#include "hrm/key_positions.dtsi"
#include "hrm/hrm_settings.dtsi"
```

- [ ] **Step 4: Replace the old `mods.dtsi` include inside `behaviors { }`**

Find the line:
```c
#include "includes/mods.dtsi"
```

Replace with:
```c
#include "hrm/hrm.dtsi"
#include "includes/meh_extras.dtsi"
```

- [ ] **Step 5: Rewrite the base-layer home-row bindings (line ~69 of current adv360.keymap)**

Find the base-layer row with A S D F G / H J K L ; — it's the third `bindings = <` row of the `default_layer` node. The current line is:

```
  &kp ESC        &hml LCTRL A                &hml LALT S   &hml LGUI D   &hm_shift_l LSHFT F          &hml MEH G   &none                                    &kp LSHIFT   &kp LALT                      &kp LGUI                &kp LSHIFT                                                       &none   &hmr MEH H   &hm_shift_r LSHFT J         &hmr LGUI K                &hmr LALT L                 &hmr LCTRL SEMI              &kp SQT
```

Replace with (preserving the inner-thumb bindings in the middle untouched):

```
  &kp ESC        &LeftPinky(A,0)             &LeftRingy(S,0)   &LeftMiddy(D,0)   &LeftIndex(F,0)          &hml_meh MEH G   &none                                    &kp LSHIFT   &kp LALT                      &kp LGUI                &kp LSHIFT                                                       &none   &hmr_meh MEH H   &RightIndex(J,0)            &RightMiddy(K,0)           &RightRingy(L,0)            &RightPinky(SEMI,0)          &kp SQT
```

- [ ] **Step 6: Rewrite the 5 thumb-cluster `&lt` bindings (line ~71)**

Find the row containing `&lt LAYER_NAV BSPC` etc. Current content:

```
  &mo 2          &none                       &none         &none         &none                                                         &lt LAYER_NAV BSPC   &kp DEL      &lt LAYER_MEDIA END           &lt LAYER_MEDIA PG_DN   &lt LAYER_NUMFN ENTER   &lt LAYER_SUNAKU_SYM SPACE                                    &none                       &none                      &none                       &none                        &mo 2
```

Replace each of the 5 `&lt` thumb-cluster invocations with `&thumb`:

```
  &mo 2          &none                       &none         &none         &none                                                         &thumb LAYER_NAV BSPC   &kp DEL      &thumb LAYER_MEDIA END           &thumb LAYER_MEDIA PG_DN   &thumb LAYER_NUMFN ENTER   &thumb LAYER_SUNAKU_SYM SPACE                                    &none                       &none                      &none                       &none                        &mo 2
```

Leave the bracket-letter `&lt LAYER_LEFT_BRACKET N1` etc. invocations on the number row alone — those are NOT thumb keys.

- [ ] **Step 7: Add the bilateral_layers.dtsi include at the end of the `keymap { }` node**

Scroll to the end of the `keymap { }` node (after the last layer — likely the `sunaku_sym` layer). Directly before the closing `};` of the `keymap { }` block, add:

```c
    #include "hrm/bilateral_layers.dtsi"
```

- [ ] **Step 8: Delete the old mods.dtsi**

Run:
```bash
git rm config/includes/mods.dtsi
```

- [ ] **Step 9: Commit**

Run:
```bash
git add config/adv360.keymap
git commit -m "Wire sunaku-style HRM into adv360.keymap base layer"
```

---

## Task 12: Update Makefile

**Files:**
- Modify: `Makefile`

- [ ] **Step 1: Read current Makefile**

Run:
```bash
cat Makefile
```

Familiarize yourself with the existing targets — don't remove them.

- [ ] **Step 2: Prepend new variables and the dtsi target**

The existing Makefile defines `DOCKER := $(shell { command -v podman || command -v docker; })` on line 1 (supports podman or docker). Reuse that variable.

At the **top** of `Makefile`, directly after the `.PHONY: all left clean_firmware clean_image clean` line (line 12), add:

```makefile
DOCKER_RAKE_IMG := adv360-rake
GENERATED_DTSI  := config/hrm/hrm_settings.dtsi config/hrm/hrm.dtsi config/hrm/bilateral_layers.dtsi
RAKE_TEMPLATES  := $(wildcard config/hrm/*.dtsi.erb) Rakefile

.PHONY: dtsi dtsi-image clean_dtsi

dtsi: dtsi-image $(GENERATED_DTSI)

$(GENERATED_DTSI): $(RAKE_TEMPLATES)
	$(DOCKER) run --rm -v $(PWD):/app $(DOCKER_RAKE_IMG) rake dtsi

dtsi-image:
	$(DOCKER) build -t $(DOCKER_RAKE_IMG) -f Dockerfile.rake . >/dev/null

clean_dtsi:
	rm -f $(GENERATED_DTSI)
```

- [ ] **Step 3: Make `all` and `left` depend on `dtsi`**

Edit the existing targets so `dtsi` is a prerequisite. Specifically:

Change line 14 from:
```makefile
all:
```
to:
```makefile
all: dtsi
```

Change line 26 from:
```makefile
left:
```
to:
```makefile
left: dtsi
```

(There's no separate `right:` target in the current Makefile — `all` already builds both halves.)

- [ ] **Step 4: Extend the `clean` target to also clean generated dtsi**

Change line 44 from:
```makefile
clean: clean_firmware clean_image
```
to:
```makefile
clean: clean_firmware clean_image clean_dtsi
```

- [ ] **Step 5: Smoke-test the Makefile**

Run:
```bash
make clean_dtsi
make dtsi
```

Expected: The three `.dtsi` files are removed then regenerated. `ls config/hrm/*.dtsi` should show `hrm_settings.dtsi`, `hrm.dtsi`, `bilateral_layers.dtsi`.

- [ ] **Step 6: Commit**

Run:
```bash
git add Makefile
git commit -m "Wire dtsi generation into Makefile; top-level targets depend on it"
```

---

## Task 13: Update CI workflow

**Files:**
- Modify: `.github/workflows/build.yml`

**Important context:** Both jobs in `build.yml` use `container: image: zmkfirmware/zmk-build-arm:stable`, so every step runs inside the ZMK build container. Docker-in-Docker is impractical there. Instead, install Ruby inside that container and run ERB directly against the stdlib (avoiding the `rake` gem dependency too).

- [ ] **Step 1: Add the generation step to the Legacy job**

In `.github/workflows/build.yml`, locate the `jobs.build.steps` list. Directly after the `- name: Checkout` step (line 12-13), insert:

```yaml
      - name: Generate DTS from ERB
        run: |
          apt-get update -qq
          apt-get install -y -qq ruby
          for template in config/hrm/*.dtsi.erb; do
            output="${template%.erb}"
            ruby -rerb -e "print ERB.new(File.read(ARGV[0]), trim_mode: '-').result" "$template" > "$output"
          done
```

- [ ] **Step 2: Add the same step to the Clique job**

Repeat for `jobs.build-clique.steps`. Insert the same `Generate DTS from ERB` step directly after that job's `- name: Checkout` step (around line 69).

- [ ] **Step 3: Sanity-check the workflow file parses**

Run:
```bash
python3 -c "import yaml; yaml.safe_load(open('.github/workflows/build.yml'))"
```

Expected: Exits 0 with no output (valid YAML). If it errors, fix the indentation — YAML is whitespace-sensitive.

- [ ] **Step 4: Commit**

Run:
```bash
git add .github/workflows/build.yml
git commit -m "Run DTS generation step in CI before firmware build"
```

---

## Task 14: Build firmware locally

**Files:** none (verification only)

- [ ] **Step 1: Clean everything**

Run:
```bash
make clean
```

Expected: all generated files + firmware + Docker image cleaned.

- [ ] **Step 2: Build both halves**

Run:
```bash
make
```

Expected: Successful build ending with `left.uf2` and `right.uf2` in the `firmware/` directory. This step will take several minutes (Docker image build + ZMK compile × 2).

- [ ] **Step 3: Verify firmware outputs exist**

Run:
```bash
ls -la firmware/*.uf2
```

Expected: two files, `left.uf2` and `right.uf2`, both non-empty.

- [ ] **Step 4: If the build failed, diagnose from the cpp-processed keymap**

Common failure modes:
- `LEFT_HAND_KEYS` undefined → `key_positions.dtsi` not included before the behaviors that reference it. Verify the include order in `adv360.keymap`.
- `MACRO_PLACEHOLDER` undefined → `behaviors.dtsi` (which defines it) not yet included. Already handled by existing `#include <behaviors.dtsi>` at top.
- `LAYER_LeftPinky` undefined → make sure the new `#define LAYER_LeftPinky 11` etc. block was added before the `#include "hrm/hrm.dtsi"`.
- Layer count exceeded → unlikely (fork supports 255), but check total layer nodes in the generated `bilateral_layers.dtsi`.

No commit on this task — it's a verification checkpoint.

---

## Task 15: Stage for hardware verification (user action)

**Files:** none (user verification)

This task is performed by the user, not an automated agent.

- [ ] **Step 1: Flash both halves**

Follow the steps in the repository's `README.md` / `CLAUDE.md`:
1. Left half: USB connect, press **Mod+macro1** to enter bootloader, copy `firmware/left.uf2`, power cycle both halves.
2. Right half: USB connect, press **Mod+macro3**, copy `firmware/right.uf2`.

- [ ] **Step 2: Run the behavior probe from the spec's verification plan, Phase 3 (items 7-14)**

Refer to `docs/superpowers/specs/2026-04-12-sunaku-hrm-port-design.md` section "Verification plan, Phase 3 — behavior probe".

Required checks:
1. Cross-hand mod (positive): hold A (left pinky = ⌃ on CAGS) + tap T → `⌃T` new-tab.
2. Same-hand roll, bilateral on: type `as` fast → plain `as`.
3. Same-hand sneak-through, bilateral on: hold A 500ms, press D → the tap-recovery macro in `left_middy_tap` releases all mods, then taps D (LEFT_MIDDY_KEY), then taps A (the parameter = LEFT_PINKY_KEY). **Output is `da`, not `ad`** — faithful to sunaku's macro ordering. Key verification: no ⌃D side effect (LCTL released before any keypress), and the recovery letters both appear.
4. Multi-mod chord: hold D (⌘) past 210ms (MIDDY_HOLDING_TIME) — layer 13 LeftMiddy activates. While still holding D, press and hold S (⌥) past 240ms (RINGY_HOLDING_TIME). While both held, tap T. Result: `⌘⌥T`. Note: chord variants use the secondary finger's normal holding time, not a tighter 150ms window (the `CHORD_*` settings exist as overrides but aren't referenced by the generated behavior bodies — faithful to sunaku's template).
5. G/H MEH: hold G, tap any right-hand key → MEH+key.
6. Thumb cluster: each thumb layer-access reaches its target layer; existing layer-tap feel preserved.
7. Layer + mod: hold F (⇧) + thumb-access Nav + arrow → shifted selection on macOS.

- [ ] **Step 3: Rollback path if unacceptable**

```bash
# Full rollback to V3.0:
git checkout V3.0
make
# then reflash halves with the fresh V3.0 firmware/*.uf2 files.

# Partial rollback (keep infrastructure, soften defaults):
# Edit config/adv360.keymap, add at the very top:
#   #undef ENFORCE_BILATERAL
#   #define DIFFICULTY_LEVEL 3   // 300ms (matches old config)
#   #define MACOS_USE_GACS       // keep old mod order
# Rebuild and reflash.
```

---

## Self-review notes

**Spec coverage audit:**
- ERB pipeline → Tasks 2, 4, 6, 8 (template creation); Tasks 5, 7, 9 (generation verification).
- Per-finger timing → Task 4 (hrm_settings template emits ramped `*_HOLDING_TIME`).
- Bilateral enforcement layers → Tasks 8, 9, 11 (template + generation + include wiring).
- Multi-mod chord behaviors → Task 6 (emit_behavior called with chord argument for same-hand permutations).
- `DIFFICULTY_LEVEL` → Task 4.
- `SHIFT_FORGIVENESS` → Task 6 (conditional `hold-while-undecided` + `retro-tap` block for INDEX positions).
- `&thumb` wrapper → Task 6 (emitted after home-row loop); Task 11 Step 6 (consumer rewire).
- OS-aware mod swap → Task 4 (CAGS on macOS logic).
- G/H MEH → Task 10 (meh_extras.dtsi) + Task 11 Step 5 (base layer consumer).
- Deletion of `config/includes/mods.dtsi` → Task 11 Step 8.
- Makefile / CI integration → Tasks 12, 13.
- Build verification → Task 14.
- Hardware verification → Task 15 (user).

**Placeholder scan:** No "TBD", no "implement later", no "similar to Task N". All ERB templates, all rewrite diffs, and all commit messages are concrete.

**Type/name consistency:** `LeftPinky` / `LeftRingy` / `LeftMiddy` / `LeftIndex` / `RightPinky` / `RightRingy` / `RightMiddy` / `RightIndex` used consistently for camel-case macro names throughout. `LAYER_<CamelCase>` layer-index macros match the camel-case macro names. `bilateral_<hand>_<finger>` used consistently for layer node names. Snake-case `left_pinky_hold`, `left_pinky_tap` etc. for the support macros.
