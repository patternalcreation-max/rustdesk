# Pinned Spatial Capsule Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make Ruang 2.0 a stable iPad control surface with pinned app slots, a capsule hold menu, reliable auto-keyboard behavior, lower input latency, visible app-switch progress, adaptive glass quality, and a useful empty home state.

**Architecture:** Keep the existing `_RemotePageState` session path and add focused state helpers beside the current Ruang widgets. `RuangQuickApps` owns stable identities and pending selection, `RuangTyping` owns the short verified-focus lease, `RuangPresentation` owns token-scoped paint acknowledgement, and small widgets own the hold menu and quality state. Existing canvas gestures and host capability checks remain the source of truth.

**Tech Stack:** Flutter 3.24.5, Dart 3.5.4, existing RustDesk Flutter widgets, `ChangeNotifier`, `ValueListenableBuilder`, and the current `work/dev90.ps1` test harness.

**Spec:** `docs/superpowers/specs/2026-12-29-pinned-spatial-capsule-design.md`

## Global Constraints

- The shelf has exactly four visible slots.
- Pins are stored per peer under the existing Ruang preference namespace as a JSON array of identity records.
- The menu opens after 420 ms on the empty capsule body and cancels after 16 logical pixels of movement before opening.
- The lease TTL is exactly 350 milliseconds measured by an injected monotonic microsecond clock.
- Frame timings use a 16,667 microsecond budget. Three consecutive over-budget samples enter `lowBlur`, and thirty recovered samples return to `full`.
- `RuangPresentation` carries the target app identity token as well as the display.
- The Windows 90 host and iPad 84 installation remain untouched.
- No new Flutter or native dependencies are introduced.

## Review Focus

- A pinned window disappears and reappears with the same slot. Test in Task 1.
- A hold gesture competes with capsule taps, vertical docking, and canvas long-press. Test in Task 2.
- A stale focus response arrives after a new click or epoch change. Test in Task 3.
- A stale A→B→A presentation callback arrives after the target changes. Test in Task 4.
- Frame quality flaps around the budget or the home layout is empty at large text scale. Test in Tasks 5 and 6.

---

### Task 1: Stable pinned app slots

**Files:**
- Modify: `flutter/lib/mobile/widgets/ruang_quick_apps.dart`
- Modify: `flutter/lib/mobile/ruang/surface.dart`
- Modify: `flutter/lib/mobile/pages/ruang_session.dart`
- Modify: `flutter/lib/mobile/pages/ruang_bar_session.dart`
- Test: `flutter/test/ruang_quick_apps_test.dart`

**Interfaces:**
- `RuangAppPin` stores `windowId`, optional token fallback, serializes to one JSON object, and exposes a stable identity key.
- `RuangQuickApps` accepts the loaded pins and an `onPinsChanged` callback, exposes four `RuangAppSlot` values, and provides `togglePin(RuangApp app)`.
- `RuangQuickApps.pendingApp` returns the currently opening app object or null.

- [ ] **Step 1: Add failing pin contract tests**

Add tests for JSON round-trip, a four-pin cap, per-slot order surviving foreground updates, missing pinned placeholders, reappearance in the original slot, token rotation with a stable window id, and unpinned fallback when no pins exist. Replace old assertions that require MRU reordering.

- [ ] **Step 2: Run the focused tests and confirm the pin tests fail**

Run `& .\dev90.ps1 -Tests @('test/ruang_quick_apps_test.dart')` from `D:\IOS APPs\Ruang-2.0\work`.

Expected result is failure because the current implementation moves the active window to index zero and has no persisted pin identities.

- [ ] **Step 3: Implement stable identities and persistence**

Add `RuangAppPin` with JSON serialization. Add `pinned-apps` to the per-peer preference keys. Make `RuangQuickApps` resolve fresh host windows by `windowId` first and token second, retain unavailable pinned slots, cap visible slots at four, and keep active foreground changes as highlight-only updates. Persist changes through the callback. Keep the existing revision and object-identity guards for stale taps.

- [ ] **Step 4: Wire pin loading and app-tile pin actions**

Load the JSON preference in `_startRoom`, pass pins into `RuangQuickApps`, and save through the existing `_prefs` writer. Pass a pin callback through `_buildBar` so an app-tile hold can toggle its pin without opening the capsule hold menu.

- [ ] **Step 5: Run the focused tests and verify they pass**

Run the same `ruang_quick_apps_test.dart` command. Expected result is PASS for all pin, missing-window, token-rotation, and stale-target tests.

- [ ] **Step 6: Commit the task**

```bash
git add flutter/lib/mobile/widgets/ruang_quick_apps.dart flutter/lib/mobile/ruang/surface.dart flutter/lib/mobile/pages/ruang_session.dart flutter/lib/mobile/pages/ruang_bar_session.dart flutter/test/ruang_quick_apps_test.dart
git commit -m "Ruang: keep pinned app slots stable"
```

### Task 2: Capsule hold menu and spatial layout

**Files:**
- Create: `flutter/lib/mobile/ruang/hold_menu.dart`
- Modify: `flutter/lib/mobile/ruang/capsule.dart`
- Modify: `flutter/lib/mobile/pages/ruang_bar_session.dart`
- Test: `flutter/test/ruang_hold_menu_test.dart`
- Test: `flutter/test/ruang_surface_test.dart`

**Interfaces:**
- `RuangHoldMenuEntry` contains `id`, `label`, `icon`, `enabled`, and `RuangAction action`.
- `RuangHoldMenu` takes the filtered entries, an `onSelect` callback, and an `onDismiss` callback.
- `RuangLivingCapsule` receives `pendingToken`, `glassQuality`, `onHoldAction`, and `onPin` callbacks.

- [ ] **Step 1: Add failing hold-menu and semantics tests**

Test the 420 ms threshold, cancellation after 16 logical pixels, wedge tap dispatch, center/outside dismissal, capability filtering, explicit labels, 44 logical pixel hit targets, and pin context separation. Add a capsule test that confirms the three-zone layout exposes four stable app slots and a pending slot indicator.

- [ ] **Step 2: Run the focused tests and confirm they fail**

Run `& .\dev90.ps1 -Tests @('test/ruang_hold_menu_test.dart','test/ruang_surface_test.dart')`.

Expected result is failure because no capsule-background hold recognizer or radial menu exists.

- [ ] **Step 3: Implement `RuangHoldMenu`**

Build a local overlay with a 420 ms hold timer, a 16-pixel movement cancel path, tap-only wedge selection, center/outside dismissal, capability-filtered entries, and semantic labels. The overlay must stay inside the capsule widget tree and must not register on the remote canvas.

- [ ] **Step 4: Reshape `RuangLivingCapsule`**

Keep Exposé/session controls on the left, four pinned slots in the center, and core actions plus More on the right. Use the keyboard accessory row when keyboard mode is active. Move Copy PC, Paste PC, Keyboard, Apps, Compose, Snip or Copy to iPad, and More into the hold menu where they are secondary. Keep tap actions for the compact core set and preserve hold-to-send.

- [ ] **Step 5: Wire actions and pending state**

Pass filtered entries from `_buildBar` using current link capabilities. Route selected entries through existing `_action` and `_chord` paths. Add a progress ring and live semantic label only to the tile matching `pendingToken`. Keep disabled actions visibly disabled.

- [ ] **Step 6: Run focused tests and commit**

Run the focused test command again. Expected result is PASS with no gesture or accessibility exceptions.

```bash
git add flutter/lib/mobile/ruang/hold_menu.dart flutter/lib/mobile/ruang/capsule.dart flutter/lib/mobile/pages/ruang_bar_session.dart flutter/test/ruang_hold_menu_test.dart flutter/test/ruang_surface_test.dart
git commit -m "Ruang: add capsule hold menu"
```

### Task 3: Auto-keyboard and verified-focus lease

**Files:**
- Modify: `flutter/lib/mobile/widgets/ruang_link.dart`
- Modify: `flutter/lib/mobile/pages/ruang_session.dart`
- Modify: `flutter/lib/mobile/pages/ruang_bar_session.dart`
- Modify: `flutter/lib/mobile/pages/remote_page.dart`
- Test: `flutter/test/ruang_typing_test.dart`
- Test: `flutter/test/ruang_surface_test.dart`

**Interfaces:**
- `RuangTyping` accepts `RuangFocusContext Function()? context` and `int Function()? nowMicros` injection points.
- `RuangTyping.invalidateLease()` clears only the verified lease. `click`, `cancel`, and `dismiss` also clear it through their existing serial paths.
- The lease key is `(field id, field token, link epoch, navigation input epoch, display)` with an exact 350 ms TTL.

- [ ] **Step 1: Add failing lease and keyboard tests**

Add deterministic tests for before, exactly at, and after 350 ms, monotonic clock movement, every context mismatch, stale response after click or dismiss, and invalidation on app activation, foreground change, navigation suspension, access block, epoch change, and display change. Add widget-level coverage for local editable field taps, repeated taps after the keyboard hides, external taps, protected fields, preview mode, and auto-keyboard disabled.

- [ ] **Step 2: Run the focused tests and confirm they fail**

Run `& .\dev90.ps1 -Tests @('test/ruang_typing_test.dart','test/ruang_surface_test.dart')`.

Expected result is failure because every `stillFocused` call currently sends a focus RPC and the widget-level policy cases are not pinned.

- [ ] **Step 3: Implement the monotonic lease**

Add a `Stopwatch`-backed production clock and injectable test clock. Store the exact context tuple and lease expiry. Return a local hit only for a complete match. Renew only from a response that still matches serial, epoch, context, current field, token, and display. Never allow an older response to renew a newer lease.

- [ ] **Step 4: Wire invalidation and preserve safety boundaries**

Invalidate before new clicks, app activation, foreground-token changes, navigation suspension, blocked access, link epoch changes, and display changes. Keep full rechecks for insert, compose, chat keys, paste, transfer, and return-to-input when the lease is absent or expired. Preserve `_showRoomKeyboard()` immediate request and its post-frame retry for repeated iPadOS keyboard presentation.

- [ ] **Step 5: Run tests and commit**

Run the focused command again. Expected result is PASS with no extra focus RPC on a valid lease hit and no stale input accepted.

```bash
git add flutter/lib/mobile/widgets/ruang_link.dart flutter/lib/mobile/pages/ruang_session.dart flutter/lib/mobile/pages/ruang_bar_session.dart flutter/lib/mobile/pages/remote_page.dart flutter/test/ruang_typing_test.dart flutter/test/ruang_surface_test.dart
git commit -m "Ruang: add scoped verified focus lease"
```

### Task 4: Token-scoped app presentation

**Files:**
- Modify: `flutter/lib/models/ruang_presentation.dart`
- Modify: `flutter/lib/mobile/pages/ruang_bar_session.dart`
- Modify: `flutter/lib/mobile/widgets/ruang_quick_apps.dart`
- Test: `flutter/test/ruang_presentation_test.dart`
- Test: `flutter/test/ruang_workspace_test.dart`

**Interfaces:**
- `RuangPresentation(int display, String token, VoidCallback present)` exposes the app token used for stale callback validation.
- `_waitForWindow(RuangApp app, bool Function() valid)` owns one target instance and restores the previous target only when the current target is still that instance.

- [ ] **Step 1: Add failing A→B→A, timeout, and input-block tests**

Test matching token and target completion, stale callback rejection, A→B→A replacement, failed target cleanup, timeout cleanup, matching pending completion, and input remaining blocked until paint.

- [ ] **Step 2: Implement token validation and cleanup**

Pass the app token into `RuangPresentation`. Require target identity, token, link epoch, navigation input epoch, display, and pending app match before completing. In `finally`, restore the previous target only if the failed target is still installed, otherwise leave the newer target untouched.

- [ ] **Step 3: Run the focused tests and commit**

Run `& .\dev90.ps1 -Tests @('test/ruang_presentation_test.dart','test/ruang_workspace_test.dart')` and commit the passing implementation.

```bash
git add flutter/lib/models/ruang_presentation.dart flutter/lib/mobile/pages/ruang_bar_session.dart flutter/lib/mobile/widgets/ruang_quick_apps.dart flutter/test/ruang_presentation_test.dart flutter/test/ruang_workspace_test.dart
git commit -m "Ruang: validate app presentation tokens"
```

### Task 5: Adaptive glass quality

**Files:**
- Modify: `flutter/lib/mobile/ruang/performance.dart`
- Modify: `flutter/lib/mobile/ruang/surface.dart`
- Modify: `flutter/lib/mobile/ruang/capsule.dart`
- Modify: `flutter/lib/mobile/pages/remote_page.dart`
- Modify: `flutter/lib/mobile/pages/ruang_bar_session.dart`
- Test: `flutter/test/ruang_performance_test.dart`
- Test: `flutter/test/ruang_surface_test.dart`

**Interfaces:**
- `enum RuangGlassQuality { full, lowBlur, solid }`.
- `RuangGlassQualityController` exposes `quality`, `observeFrame(Duration frameTime)`, `reset()`, and publishes only on quality transitions.
- `RuangGlass` accepts `RuangGlassQuality quality` in addition to its existing style and opacity parameters.

- [ ] **Step 1: Add failing hysteresis tests**

Test three over-budget samples entering `lowBlur`, thirty recovered samples returning to `full`, cooldown preventing flapping, reset behavior, low-blur sigma, solid filter removal, and high-contrast or reduced-motion precedence.

- [ ] **Step 2: Implement the quality controller**

Use the 16,667 microsecond budget, 3/30 hysteresis windows, and 500 ms transition cooldown. Keep the existing brightness tone sampling separate. Do not notify listeners for individual frame samples.

- [ ] **Step 3: Wire scheduler timings and glass rendering**

Register a `SchedulerBinding` timing callback in the remote page lifecycle and remove it in dispose. Pass the controller quality into the capsule and active glass. `lowBlur` uses sigma 5, `solid` avoids `BackdropFilter`, and explicit solid, high contrast, or reduced motion wins.

- [ ] **Step 4: Run tests and commit**

Run `& .\dev90.ps1 -Tests @('test/ruang_performance_test.dart','test/ruang_surface_test.dart')` and commit after PASS.

```bash
git add flutter/lib/mobile/ruang/performance.dart flutter/lib/mobile/ruang/surface.dart flutter/lib/mobile/ruang/capsule.dart flutter/lib/mobile/pages/remote_page.dart flutter/lib/mobile/pages/ruang_bar_session.dart flutter/test/ruang_performance_test.dart flutter/test/ruang_surface_test.dart
git commit -m "Ruang: adapt glass quality to frame budget"
```

### Task 6: Home empty state

**Files:**
- Modify: `flutter/lib/mobile/widgets/ruang_home.dart`
- Modify: `flutter/lib/mobile/pages/connection_page.dart`
- Test: `flutter/test/ruang_home_test.dart`

**Interfaces:**
- `RuangConnection` receives `bool peersEmpty` and uses it to choose the empty card and compact library sizing.

- [ ] **Step 1: Add failing empty-state tests**

Test the empty card title, primary connect action, short setup hint, collapsed library height, large text, narrow portrait, and landscape. Keep a populated-library regression test for the existing title and list.

- [ ] **Step 2: Wire the current peer model**

Pass `PeerTabModel.currentTabCachedPeers.isEmpty` from `ConnectionPage` through the existing `Consumer` path. Keep the peer widget mounted for populated lists.

- [ ] **Step 3: Implement responsive empty layout**

Render an accessible compact card with the connect action and hint. Remove the 340 logical pixel minimum only for the empty case. Preserve scroll and text-scale behavior.

- [ ] **Step 4: Run tests and commit**

Run `& .\dev90.ps1 -Tests @('test/ruang_home_test.dart')` and commit after PASS.

```bash
git add flutter/lib/mobile/widgets/ruang_home.dart flutter/lib/mobile/pages/connection_page.dart flutter/test/ruang_home_test.dart
git commit -m "Ruang: add compact home empty state"
```

### Task 7: Integration, judge review, and acceptance

**Files:**
- Modify only files required by the preceding tasks.
- Test: all `flutter/test/ruang*_test.dart` files and `flutter/test/adaptive_display_test.dart`.

- [ ] **Step 1: Run the complete Ruang suite**

Run `& .\dev90.ps1` from `D:\IOS APPs\Ruang-2.0\work`. Expected result is all tests passing.

- [ ] **Step 2: Run Dart analysis and diff checks**

Run `& .\dev90.ps1 -Analyze`, `git diff --check`, and inspect `git diff HEAD~7..HEAD --stat`. No analyzer errors or whitespace errors are allowed.

- [ ] **Step 3: Dispatch three judge engineers**

Ask the slots/menu judge, focus/keyboard judge, and visual/presentation judge to inspect the final diff and tests. Each category must return PASS. Any BLOCK finding must be fixed with the smallest necessary diff and retested.

- [ ] **Step 4: Verify regression surface**

List every modified existing file and runtime path. Confirm the legacy path remains unchanged when Ruang is disabled, capabilities are absent, or the user has no pins.

- [ ] **Step 5: Commit the accepted integration**

```bash
git add flutter docs/superpowers
git commit -m "Ruang: ship pinned spatial capsule workflow"
```

- [ ] **Step 6: Report acceptance status**

Report commit hashes, test counts, judge verdicts, host preservation, and the physical iPad checks still required for keyboard feel, hold-menu feel, glass quality, and app-switch p95.
