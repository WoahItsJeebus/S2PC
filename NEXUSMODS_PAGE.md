# Keep Crafting

*Because sometimes you just want to yell "keep crafting!" at the fabricator
and walk away.*

## Description

Keep Crafting makes fabricators a little less needy. If you are fed up with
standing around waiting for a machine to finish, load its queue, close the
menu, and leave it to get on with the job.

Queues belong to the fabricator that started them, so you can load up several
fabricators and have them all working independently at the same time. The mod
uses the game's normal crafting system, which means recipe costs, crafting
times, item output, and multiplayer replication are still handled by the
game.

In multiplayer, an active fabricator is reserved for the player who started
its queue. If another player tries to craft with it while it is busy, they
will receive a **"Fabricator in use!"** message and the existing queue will
continue undisturbed.

Version 0.6.6 keeps an active fabricator unfolded until its entire queue is
finished. The range configured by the game remains unchanged; walking farther
away simply cannot trigger folding while queued work remains.

## Installation instructions

1. Install a Subnautica 2-compatible version of UE4SS.
2. Download and extract the mod archive.
3. Copy the `KeepCrafting` folder into:

   ```text
   Subnautica2\Subnautica2\Binaries\Win64\ue4ss\Mods\
   ```

4. Open `ue4ss\Mods\mods.txt` and add:

   ```text
   KeepCrafting : 1
   ```

5. Fully restart the game.

For a Game Pass installation, use the `WinGDK` folder instead of `Win64`.

If you previously installed a build from before the rename, remove the old
`S2PersistentCrafting` folder before copying in the new `KeepCrafting` folder.
Do not leave both versions enabled or merge their `Scripts` folders.

In multiplayer, the host and every joining player should install the same
version of the mod.

## Main features

- Fabricator queues continue after the crafting menu is closed.
- Queues are attached to individual fabricators.
- Multiple fabricators can craft simultaneously.
- Native recipe costs, crafting times, item output, and replication are
  preserved.
- Multiplayer players cannot take over a fabricator that is already busy.
- Displays **"Fabricator in use!"** when another player tries to use an active
  fabricator.
- Keeps active fabricators unfolded until every queued craft finishes.
- Leaves the game-configured fabricator range unchanged.
- Does not add custom items or save data.

## Requirements

- Subnautica 2 Early Access.
- A Subnautica 2-compatible installation of UE4SS.
- In multiplayer, the mod should be installed by the host and all joining
  players.

Version 0.6.6 was developed for Subnautica 2 changelist `121347`, build `607`.
Because the game is still in Early Access, future game updates may change the
native functions used by the mod and require an update.

## Shout outs

A big thank-you to the UE4SS team and contributors for making this kind of
modding possible.

Thanks as well to the Subnautica 2 modding community and to the authors of the
reference mods whose work helped point me toward useful notification,
multiplayer, configuration, and fabricator-related APIs.

And, of course, thanks to Unknown Worlds Entertainment for Subnautica 2.

Keep Crafting is an unofficial fan-made mod and is not affiliated
with or endorsed by Unknown Worlds Entertainment.
