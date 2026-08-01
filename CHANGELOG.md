# Changelog

## Unreleased

## 0.6.6

- Prevent the replicated-queue recovery scan from reopening a completed
  fabricator when its native fold transition briefly reports busy again.
- Keep the completed state independently per physical fabricator.
- Clear that completed-state guard only when a real positive queue update or
  a new `bCraftingInProgress` transition proves that fabricator started again.

## 0.6.5

- Preserve the confirmed 0.6.4 animation and final-fold behavior.
- Always include the physical fabricator's `IsCrafterBusy()` result when
  deciding whether work remains, preventing the brief progress drop between
  queued items from restoring folding while a chest or container is open.
- Match repeated UE4SS wrappers for the same crafter by Unreal object identity
  instead of Lua wrapper-table identity, keeping later queue updates attached
  to the correct per-fabricator hold.

## 0.6.4

- Preserve the live-validated 0.6.3 startup and continuous-animation behavior
  unchanged.
- After a fabricator has been observed working, poll that physical component's
  `IsCrafterBusy()` state and require three stable idle checks before restoring
  folding. Live traces show this remains true between queued items and becomes
  false after the entire queue, unlike the stale view-model queue/progress.
- Avoid the physical `SN2Fabricator.OnCraftingCompleted` hook and its complex
  array/interface signature.
- Restore the exact out-of-range binding and invoke native folding even when
  `bCraftingInProgress` remains stale after the last item.
- Archive 0.6.3 as the confirmed animation baseline.

## 0.6.3

- Stop forcing `Busy` over the vanilla `ReadyToStartCraft` and
  `ReadyToSpawnProxy` phases, which caused a brief pause and animation
  restart before fabrication began.
- Repair `Busy` only after another action has actually changed the state to
  `Deactivated`.
- Track `ForwardCraftingCompleted` per fabricator and decrement the private
  queue count, because bypassing native queue clearing can leave the
  reflected `QueueSize` stale after the final item.
- Restore the exact out-of-range binding within one watcher tick after the
  last completion, with distance and fold-decision diagnostics in the log.

## 0.6.2

- Attach folding protection from the reflected
  `SN2FabricatorViewModel.OnCrafterQueueUpdated` callback instead of relying
  on a recipe-submission hook that does not execute on the live native path.
- Preserve the queue size delivered by that callback so protection remains
  active between individual crafts.
- Recover from late replication by invoking the component's native
  `OnPlayerInRange` transition before restoring `Busy`, allowing a fabricator
  that already started folding to unfold and resume its visible animation.
- Add integration coverage for immediate queue attachment, late-fold
  recovery, queue transitions, and final native folding.

## 0.6.1

- Fix idle fabricators remaining unfolded because `ActiveCrafts` retains
  inactive entries after work has ended.
- Use `bCraftingInProgress` plus the owning view model's real `QueueSize` to
  distinguish current and queued work.
- Correct the reflected view-model accessors to `CrafterComponent`,
  `IsCraftingInProgress`, and `IsLocalCraftingInProgress` as exposed by build
  607.
- Keep the exact game-configured fold range unchanged; the live build reports
  300 cm rather than the previously documented 500 cm.
- Never clear another player's queue when a multiplayer notification cannot
  be displayed.
- Explicitly exclude modification stations, refineries, and vehicle
  fabricators from standard-fabricator folding control.

## 0.6.0

- Replace active `PlayerInRangeMaxRange` overrides with the confirmed
  `UWEListenPlayerInRange.OutOfRangeCallback` API.
- Leave the fabricator's native game-configured range unchanged at all times.
- Remove only the standard fabricator's `OnPlayerOutOfRange` binding while
  the mod believes current or queued work remains.
- Keep folding blocked through transitions between individual queued items.
- Restore the binding after the entire queue finishes and invoke the native
  out-of-range handler once when the player is already beyond that range.
- Restore all removed bindings when the mod is disabled.
- Confirm the listener and callback ownership against a runtime UE4SS object
  dump and live delegate-binding probe from build 607.

## 0.5.1

- Rename the mod from S2 Persistent Crafting to Keep Crafting.
- Rename the UE4SS folder and log tag to `KeepCrafting`.
- Rename console commands from `s2pc_*` to `keepcrafting_*`.
- Keep the `Busy` animation active when chests, containers, or other player
  interactions deactivate a fabricator that still has same-base queued work.
- Avoid restarting the animation when it is already in the expected `Busy`
  state.

## 0.5.0

- Replace the bypassed animation callbacks with an active monitor started
  from the hookable recipe-submission path.
- Temporarily set qualifying fabricators to a 100,000,000 cm range while
  their queue is active and the local player remains in the same base.
- Preserve and restore the exact original value independently for every
  fabricator.
- Restore on queue completion, base exit, object unload, or mod disable.
- Scan replicated active queues once per second so remote or late-loaded
  activity can receive the same local visual treatment.
- Repair `Busy` directly when the native range tracker continues using a
  cached short range.
- Request the normal non-immediate fold after restoring a machine that is
  beyond its original range.
- Archive 0.4.0 as a rejected candidate after its registered callbacks were
  bypassed by native-to-native calls.

## 0.4.0

- Leave the vanilla `PlayerInRangeMaxRange` unchanged.
- Resolve the local player's current base through
  `ASN2PlayerController:GetBasePlayerIsIn`.
- Resolve each standard fabricator's base through its
  `UWEBaseCellLockComponent`.
- Suppress `Deactivated` only while the queue is active and the local player
  remains inside that same base.
- Use the native `SetAnimationState` API with `bForceImmediate = false` to
  play the fold when the queue finishes or the player exits the base.
- Repair replicated and native-to-native fold paths with dedicated fallback
  hooks.
- Add `keepcrafting_probe` base-resolution diagnostics.
- Rejected after runtime validation: all hooks registered successfully, but
  the fold path bypassed their callbacks.

## 0.3.0

- Replace the rejected animation-state interception with the native
  `PlayerInRangeMaxRange` property.
- Increase the standard fabricator fold-away threshold from roughly 5 metres
  to a configurable 25 metres by default.
- Support values from 5 to 100 metres through `config.txt`.
- Apply the configured range to existing, newly constructed, and
  world-loaded fabricators.
- Restore each component's original range when `keepcrafting_disable` is used.
- Add `keepcrafting_refresh` for manually reapplying the configured range.
- Preserve the unsuccessful 0.2.0 package separately from confirmed releases.
- Superseded as an unconfirmed candidate by the same-base approach in 0.4.0.

## 0.2.0 (rejected candidate)

- Keep a standard fabricator unfolded while its queue is active.
- Preserve the busy/fabrication animation after the player leaves its
  interaction range.
- Fold the machine after the final queued craft if the player is still away.
- Cancel the deferred fold when a player returns.
- Add replicated-animation and out-of-range fallback hooks for native-call
  paths that can bypass the primary state hook.
- Scope animation changes to `ASN2Fabricator` instances; refinery,
  modification-station, and vehicle-fabricator animation remains vanilla.
- Add the confirmed-working release archive.
- Rejected after runtime validation: the state hook fired but failed during
  enum-state lookup, and the fabricator still folded.

## 0.1.0

- Preserve native per-fabricator queues when their menus close.
- Add multiplayer queue ownership checks and the `Fabricator in use!`
  notification.
- Add the notification-unavailable takeover fallback.
