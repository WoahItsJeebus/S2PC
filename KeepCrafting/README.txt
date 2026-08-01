Keep Crafting v0.6.6

INSTALL
-------
Copy this KeepCrafting folder into:

  Subnautica2\Subnautica2\Binaries\Win64\ue4ss\Mods\

Then add the following line to ue4ss\Mods\mods.txt and restart the game:

  KeepCrafting : 1

Use WinGDK instead of Win64 for a Game Pass installation.

MULTIPLAYER
-----------
Install the mod for the host and every joining player. A queue stays attached
to its physical fabricator. Other fabricators can run independently. A player
trying to submit a recipe to another player's active fabricator receives the
message "Fabricator in use!".

QUEUE-AWARE FOLDING
-------------------
A standard fabricator cannot fold while its current craft or any queued craft
remains. The native PlayerInRangeMaxRange value stays unchanged at its normal
game-configured value (300 cm in the tested build).

The mod temporarily detaches that fabricator's native out-of-range folding
callback as soon as its queue-update event reports work. If replication is
late and the machine already started folding, the native in-range transition
unfolds it again and restores Busy. Vanilla ReadyToStartCraft and
ReadyToSpawnProxy animation phases are left untouched so fabrication begins
without a forced restart. After a fabricator has started working, the watcher
waits for that physical fabricator's IsCrafterBusy state to remain false for
three checks. Live state traces show it stays true through between-item pauses
and becomes false after the entire queue finishes, even when the view-model
queue and progress values remain stale. This requires no native completion
hook. Every active-work check also honors that busy state, so a container or
chest cannot make the brief progress drop between queued items look like queue
completion. After confirmed completion, the replicated-queue recovery scan
ignores the stale busy transition caused by folding until a real new queue or
craft begins. The folding callback is then restored. If the player is already
beyond the normal range, the native out-of-range behavior is invoked once so
the machine folds normally. Another interaction such as a chest or container
also cannot leave an active fabricator's Busy animation deactivated.

Refineries, modification stations, and vehicle fabricators are not changed.

CONSOLE DIAGNOSTICS
-------------------
keepcrafting_status
keepcrafting_probe
keepcrafting_enable
keepcrafting_disable

Use keepcrafting_probe to log each standard fabricator's queue, range,
distance, folding-callback, and animation state.
