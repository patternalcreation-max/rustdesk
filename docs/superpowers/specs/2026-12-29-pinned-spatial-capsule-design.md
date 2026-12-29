# Ruang 2.0 Pinned Spatial Capsule Design

## Intent

Ruang should feel like a fast iPad control surface for long Windows sessions. The current capsule has good coverage, but its actions are packed into a single horizontal command strip. App positions move under the user's thumb, field input can wait for a focus RPC, and app switching gives little progress feedback. This design gives the surface a stable spatial layout and moves secondary actions into a deliberate hold menu.

## Goals

- Keep three or four app slots in stable positions. The active app receives a visual state in place.
- Establish a three-zone capsule with app navigation, core actions, and overflow actions.
- Open a pie menu from a hold on the empty area of the Ruang capsule. The menu exposes available copy, paste, keyboard, apps, compose, snip, and overflow actions.
- Preserve automatic keyboard display when the user taps an editable remote field. Repeated taps must re-request the keyboard after iPadOS hides it.
- Reduce verified input latency with a short focus lease that is scoped to the field, token, session epochs, display, and time.
- Show a pending state on the target app while an app switch waits for `RuangPresentation` to paint.
- Provide a useful home empty state and collapse the empty library area.
- Degrade glass blur when frame timing exceeds the active iPad budget.

## Non-goals

- Long-press behavior on the remote canvas remains pointer, drag, and right-click behavior.
- The implementation does not add a new privacy acknowledgement protocol. The shield remains a session-control affordance until the host supplies an explicit privacy state.
- Clipboard restore safety is preserved. The existing clipboard consumer timing is not shortened in this slice.
- No new Flutter or native dependencies are introduced.
- The Windows 90 host and the iPad 84 installation remain untouched during implementation and verification.

## Anti-goals

- A single strip with every action at equal visual weight.
- App chips that reorder below the user's thumb on every foreground event.
- A pie menu that opens on ordinary remote-canvas long-press input.
- Animations that consume the frame budget or delay input.
- Hidden actions without a visible More entry or a discoverable hold affordance.

## Constraints

- Use the existing Flutter 3.24.5 toolchain and the current RustDesk mobile architecture.
- Build on `_RemotePageState`, `RuangLivingCapsule`, `RuangQuickApps`, `RuangTyping`, `RuangPresentation`, and `RuangFrameMeter` instead of adding a parallel session UI.
- Preserve current capability checks from `RuangLink` before displaying or enabling actions.
- Keep input blocked until the selected app has a fresh decoded and painted frame.
- Keep the current event-driven foreground path and bounded clipboard locking.
- Test behavior in `flutter/test` with the existing `work/dev90.ps1` harness.

## Approaches

### A. Pinned Spatial Capsule

Use fixed app slots, a left session cluster, a right core-action cluster, and a More entry. Put secondary actions in a radial hold menu attached to the capsule. Add the focus lease, pending app state, empty home state, and adaptive blur in the same product direction.

This is the chosen approach because it directly addresses spatial instability, command-strip overload, and the user's request to hold for copy and paste.

### B. Context-Adaptive Minimal Pill

Show only the app shelf and three core actions. Open a context sheet for the remaining actions based on the active app.

This reduces visual weight and implementation surface, but secondary actions become less discoverable during a session.

### C. Existing Strip Polish

Keep the current action strip and add spacing, motion, pending feedback, and stable ordering.

This is the smallest change. It leaves the main command-strip overload in place and does not meet the premium spatial goal.

## Interaction design

### Capsule layout

The active capsule has three visual zones.

```text
[ Exposé / session ] [ pinned app 1 ] [ pinned app 2 ] [ pinned app 3 ] [ core action ] [ More ]
```

The active ring stays on the selected slot. A pending ring can appear on the target slot while the remote frame is being presented. The keyboard accessory row replaces the broad action row when keyboard mode is active.

### Hold menu

The empty capsule background owns the hold recognizer. A hold threshold of about 420 ms opens a radial menu centered on the capsule. Movement beyond 16 logical pixels cancels the menu before it opens. The menu filters entries by current capabilities and state. Copy, paste, keyboard, apps, compose, snip, and More are the initial entries. Existing button taps remain available for the small set of core actions.

The remote canvas keeps its existing gesture recognizers. The hold menu must not participate in the canvas gesture arena.

### Field keyboard

`_onField` keeps the current editable-field guard and calls `_showRoomKeyboard()` when `auto-keyboard` is enabled, the field can show a keyboard, the tap is local, and no image preview is active. `_showRoomKeyboard()` must continue to request the `EditableTextState` keyboard immediately and schedule a post-frame retry when the state is not mounted yet. A repeated field tap must request the keyboard again when the focus node still exists but iPadOS has dismissed the keyboard.

### Focus lease

`RuangTyping` owns a short verified-focus lease. A lease entry is valid only for the exact field id, field token, link epoch, navigation input epoch, display, and an unexpired monotonic timestamp. A successful focus RPC renews the lease. A lease hit returns locally. New clicks, cancel or dismiss events, app activation, navigation suspension, front-window changes, access changes, epoch changes, and display changes invalidate the lease. A stale RPC response cannot renew a newer lease. Clipboard and transfer paths still perform a full focus recheck after the lease expires.

### App switch pending state

The app picker publishes a pending token before activation. The capsule renders a progress ring on the target slot and prevents competing picks. The pending state clears only after the matching `RuangPresentation` callback or a validated failure. Desktop input remains blocked until the paint barrier accepts the new frame.

### Adaptive glass

The frame meter exposes a hysteresis-based glass quality mode. The capsule uses the current translucent style while frame timing stays within budget. It switches to low blur or solid fill after sustained over-budget frames and returns only after a sustained recovery window. The mode change is throttled to avoid per-frame rebuilds. High contrast and reduced-motion settings continue to force the solid path.

### Home empty state

When no peers are available, the home page shows a compact card with the primary connect action and one short setup hint. The peer library no longer reserves a large minimum height while empty. The populated library keeps its current list behavior.

## Verification

- Widget tests prove the hold menu opens only after the threshold, cancels on movement, filters unavailable actions, and leaves canvas gestures unaffected.
- Widget tests prove an editable field enables the keyboard path and a repeated tap requests it again.
- Unit tests prove focus leases expire, reject stale responses, and invalidate on each session boundary.
- Widget tests prove app pending state clears only for the matching presentation token.
- Widget tests prove the empty home state collapses its library area and exposes the connect action.
- Existing Ruang, adaptive display, clipboard, and workspace tests remain green.
- Analyze and `git diff --check` must pass before packaging.
- Physical iPad verification remains required for keyboard presentation, hold feel, glass quality, and app-switch p95 timing.

## Builder decisions

- Use the capsule body as the hold target. Do not add a competing long-press recognizer to the remote canvas.
- Use the existing `RuangAction` enum for menu results unless a new action is required by a testable capability.
- Store pinned app identities with the existing Ruang preference mechanism and fall back to the current app list when no pins exist.
- Use the existing `RuangPresentation` callback as the source of truth for pending completion.
- Implement the focus lease in `RuangTyping` with monotonic time and explicit invalidation methods.
- Prefer small focused helpers and existing widget test patterns over a broad refactor of `_RemotePageState`.

## Resolved contracts

### Pinned slots

- The shelf has exactly four visible slots.
- Pins are stored per peer under the existing Ruang preference namespace as a JSON array of identity records. Each record stores `windowId` when available and falls back to the host token when no stable window id exists.
- Pin and unpin are available from an app-tile hold context action and the More menu. The app-tile context action does not open the capsule hold menu.
- A pinned window that disappears remains as an unavailable placeholder in its slot. A later window with the same identity returns to that slot. Unpinned windows fill only genuinely empty slots.
- With no stored pins, the current host order fills up to four slots. Foreground changes highlight the matching slot and never reorder pinned slots.
- A token or window identity that no longer matches the selected slot cannot complete an activation. The app revision and identity are checked before applying a response.

### Hold menu

- The menu opens after 420 ms on the empty capsule body. A move beyond 16 logical pixels before opening cancels it.
- Selection is a tap on a wedge. A center tap or a tap outside the menu dismisses it. Drag-to-select is deliberately excluded to avoid conflict with capsule docking and scroll gestures.
- Entries are capability-filtered and expose explicit semantic labels with 44 logical pixel hit targets. The initial entries are Copy PC, Paste PC, Keyboard, Apps, Compose, Snip or Copy to iPad, and More.
- Core tap actions remain available in the compact capsule. The remote canvas keeps its existing long-press and drag recognizers.

### Focus lease

- The lease TTL is exactly 350 milliseconds measured by an injected monotonic microsecond clock. Production uses a `Stopwatch`-backed clock and tests provide a deterministic clock.
- The lease key is `(field id, field token, link epoch, navigation input epoch, display)`. A local hit is accepted only when every component matches and the timestamp is before expiry.
- A successful focus response renews the lease only if its serial, link epoch, context tuple, and current field still match. A stale response cannot renew a newer lease.
- `click`, `cancel`, and `dismiss` clear the lease. App activation, foreground-token changes, navigation suspension, access blocking, link epoch changes, and display changes call the explicit invalidation method.
- Insert, compose, chat key, image paste, and return-to-input keep the full focus recheck when the lease is absent or expired.

### Adaptive glass

- A `RuangGlassQuality` state has `full`, `lowBlur`, and `solid` values.
- Frame timings use a 16,667 microsecond budget. Three consecutive over-budget samples enter `lowBlur`, and thirty consecutive recovered samples return to `full`. A 500 millisecond transition cooldown prevents flapping.
- `lowBlur` uses a 5 sigma blur. `solid` removes the backdrop filter. High contrast, reduced motion, and an explicit solid preference always force `solid`.
- Quality changes are published only at transitions. The frame timing listener never rebuilds the capsule per frame.

### Pending presentation

- `RuangPresentation` carries the target app identity token as well as the display.
- The callback completes only when the current `ruangTarget` instance, app token, link epoch, navigation input epoch, and current display all match.
- A timed-out or failed target restores the previous presentation target only when the current target is still the failed instance. A newer target is never overwritten.
- The capsule receives `pendingToken`, shows a progress ring only on the matching tile, exposes a live semantic status, and keeps competing picks and desktop input blocked until matching paint.

### Home empty state

- The peer library exposes an explicit empty state when no peers are available.
- The empty state contains one primary connect action and one short setup hint. Its container collapses to content height instead of reserving 340 logical pixels.
- A populated library keeps the current title and list behavior. Large text, narrow portrait, and landscape layouts keep the connect action reachable and labeled.
