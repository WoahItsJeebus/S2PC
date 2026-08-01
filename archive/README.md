# Confirmed-working releases

This directory preserves immutable packages that have been confirmed in the
game. Do not replace an archived ZIP when making a new release; add another
version directory instead.

| Version | Status | Game build | Notes |
| --- | --- | --- | --- |
| 0.1.0 | Confirmed working | CL 121347 / build 607 | Persistent queues, correct timing and output, multiplayer craft guard |
| 0.3.0 | Confirmed working | CL 121347 / build 607 | Stable queue behavior plus configurable 5–100 metre fold distance |

Version 0.3.0 was originally tested under the development name
`S2PersistentCrafting`. Its exact confirmed ZIP is preserved unchanged. The
public release was subsequently renamed to **Keep Crafting** and repackaged
with name-only changes.

## Rejected candidates

Failed experiments are kept separately under `rejected/` so they cannot be
mistaken for confirmed releases.

| Version | Result | Notes |
| --- | --- | --- |
| 0.2.0 | Rejected | Animation hook fired but failed during enum-state lookup; fabricator still folded |
| 0.4.0 | Rejected | Hooks registered, but native-to-native fold transitions bypassed their callbacks |
