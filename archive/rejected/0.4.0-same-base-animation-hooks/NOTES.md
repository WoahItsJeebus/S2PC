# Rejected candidate: 0.4.0

This package is preserved for diagnosis only. It is **not** a
confirmed-working release.

## Result

- Queue persistence and crafting continued to work.
- The fabricator still entered its folded state after the player left the
  vanilla radius.
- UE4SS successfully registered hooks for `SetAnimationState`,
  `OnPlayerOutOfRange`, `OnPlayerInRange`, and `OnRep_AnimationState`.
- The runtime log contained no callback output or errors when the fold
  occurred. This indicates that the relevant transition used a
  native-to-native path that bypassed reflected UE4SS hooks.

## Package

- File: `S2PersistentCrafting-0.4.0.zip`
- SHA-256:
  `ABF479D09A0F78F0F07A18082D0237C37F60FD411C04DCD967E2BA2B254A1D71`

Version 0.5.0 starts its dynamic-range monitor from the hookable recipe
submission path and repairs animation state from that monitor.
