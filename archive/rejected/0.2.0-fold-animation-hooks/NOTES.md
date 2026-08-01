# Rejected candidate: 0.2.0

This package is preserved for diagnosis only. It is **not** a
confirmed-working release.

## Result

- Queue persistence, crafting timing, output, and the multiplayer guard
  continued to work.
- The fabricator still folded when the player left its short interaction
  range.
- The runtime log showed that the `SetAnimationState` hook was invoked, but
  its enum-state lookup failed while handling the fold request.

## Package

- File: `S2PersistentCrafting-0.2.0.zip`
- SHA-256:
  `A45EC06A340E873CB16817F10FE349BEC8FE606FAECF0FF82CBC13E8DBD8F8A7`

Version 0.3.0 replaces these animation hooks with the crafter component's
native `PlayerInRangeMaxRange` property.
