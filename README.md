# Keep Crafting

Keep Crafting is a UE4SS Lua mod for Subnautica 2 that lets a
fabricator keep working through its queue after its menu is closed.
The name is the command you wish you could yell at the machine when you are
fed up with standing around waiting for it.

## Features

- Closing a fabricator menu no longer clears that fabricator's queue.
- A standard fabricator's native out-of-range folding callback is temporarily
  detached while its current craft or any queued craft remains.
- `PlayerInRangeMaxRange` stays at the value configured by the game (300 cm
  in the tested build).
- Opening a chest, container, or another interaction no longer leaves an
  active standard fabricator's crafting animation deactivated.
- Queues remain attached to the game's own per-fabricator crafter component.
  Multiple fabricators can therefore run independent queues at the same time.
- The vanilla replicated crafting path remains responsible for ingredients,
  timers, output, and multiplayer synchronization.
- A player may continue adding recipes to the queue they started.
- A different player who tries to submit a recipe to a busy fabricator sees
  `Fabricator in use!` and their recipe is not submitted.
- The mod never clears another player's queue as a takeover fallback.

## Requirements

- Subnautica 2 Early Access
- The Subnautica 2 UE4SS build
- Multiplayer: install the mod for the host and every joining player

The current release was developed against Subnautica 2 changelist `121347`
(build `607`, July 10, 2026). Native names can change while the game is in
Early Access; the mod reports an incomplete installation and leaves the
affected behavior vanilla if a required hook cannot be installed.

Version `0.1.0`, which contains the confirmed-working queue and multiplayer
behavior without the animation hold, is preserved under
[`archive/0.1.0-confirmed-working`](archive/0.1.0-confirmed-working).
The unsuccessful `0.2.0` animation-hook experiment is retained separately
under [`archive/rejected`](archive/rejected) and is not a confirmed release.
The live-validated `0.6.3` animation baseline is preserved under
[`archive/0.6.3-confirmed-working`](archive/0.6.3-confirmed-working).

## Installation

1. Install UE4SS for Subnautica 2.
2. Copy the `KeepCrafting` folder into:

   ```text
   Subnautica2\Subnautica2\Binaries\Win64\ue4ss\Mods\
   ```

3. Add this line to `ue4ss\Mods\mods.txt`:

   ```text
   KeepCrafting : 1
   ```

4. Restart the game.

For Game Pass installations, use `WinGDK` in place of `Win64`.

## Queue-aware folding

Each `UWECrafterComponent` owns a `UWEListenPlayerInRange` object whose
`OutOfRangeCallback` normally invokes `OnPlayerOutOfRange`. As soon as the
fabricator view model receives its native queue-update event, the mod removes
only that binding from a standard fabricator. Its real
`PlayerInRangeMaxRange` value remains untouched.

The binding stays removed while `bCraftingInProgress` is true or the owning
fabricator view model reports a non-zero `QueueSize`. Unlike the raw
`ActiveCrafts` array, which can retain inactive entries, those fields
distinguish real work from an idle fabricator. This prevents folding during
transitions between individual items and waits for the entire queue. A
one-second scan also discovers replicated or late-loaded in-progress crafts,
and each fabricator has an independent 200 ms watcher.

If replicated state is detected after folding has already started, the
watcher invokes the component's native `OnPlayerInRange` transition while the
out-of-range callback is detached, then repairs `Busy` only if the state is
actually `Deactivated`. The vanilla `ReadyToStartCraft` and
`ReadyToSpawnProxy` phases are never overridden, so the initial fabrication
sequence is not stalled or restarted.

After a fabricator has been observed working, its per-fabricator watcher waits
for `UWECrafterComponent.IsCrafterBusy()` to remain false for three 200 ms
checks. Live state traces show that this physical-component state stays true
through the between-item pauses and becomes false after the entire queue,
while the view-model queue and progress values can remain stale. This avoids
hooking the actor's complex native completion signature. The original
out-of-range binding is then restored and native folding is invoked when the
player is beyond the unchanged range.

Once completion is confirmed, that physical fabricator is excluded from the
replicated-active recovery scan until a positive queue update or a new
`bCraftingInProgress` transition proves that new work started. This prevents
the native fold transition's brief stale-busy state from reopening the hold
and producing an open/close loop.

After all work finishes, the original binding is restored. If the local
player is beyond the unchanged native range, the mod calls
`OnPlayerOutOfRange` once so vanilla folding occurs. Other interactions such
as opening a chest or container may independently deactivate the animation;
while work remains, the same watcher restores it to `Busy`. Refineries,
modification stations, and vehicle fabricators are not changed.

## Multiplayer behavior

Crafting itself is not reimplemented in Lua. The mod preserves
`USN2FabricatorViewModel`'s connection to the native `UWECrafterComponent`,
whose `ActiveCrafts` state is replicated by the game. This is what keeps
materials, output, timers, and one queue per physical fabricator on the
authoritative game path.

The busy check uses the game's reflected `IsCraftingInProgress` and
`IsLocalCraftingInProgress` view-model properties. The player who owns the
active queue may add more items; another player is blocked at recipe
submission. Failure to display the local notification does not permit a
takeover or clear the existing queue.

Folding-callback control and visual-state repair are evaluated locally on each
participant. Install the mod on the host and every joining player so each
client applies the same rules to loaded fabricators.

## Diagnostics

The following commands are available through the UE console:

```text
keepcrafting_status
keepcrafting_probe
keepcrafting_enable
keepcrafting_disable
```

`keepcrafting_probe` logs each standard fabricator's active-work state,
reported range state, unchanged range, player distance, callback binding, and
animation state. `keepcrafting_disable` restores vanilla menu-close clearing
and every temporarily removed folding callback.

## Development

Run the local checks with:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\test.ps1
```

The supplied reference mods were used for the Subnautica 2 notification and
host/client patterns. The reflected fabricator API was verified against the
installed game binary rather than inferred from an older Subnautica release.
