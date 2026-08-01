# Keep Crafting 0.1.0

Status: confirmed working in Subnautica 2 on July 24, 2026.

Game version:

- Changelist: `121347`
- Build: `607`

Confirmed behavior:

- A fabricator retains and processes its queue after the menu closes.
- Crafted items are produced at the correct crafting-time intervals.
- Craft output is still delivered correctly.
- Crafting uses independent queues on different physical fabricators.
- The multiplayer recipe-submission guard loads successfully.

Known visual issue:

- Walking far enough away makes the fabricator fold closed even though its
  queue continues to process correctly.

Package:

- `S2PersistentCrafting-0.1.0.zip` (original development name)
- SHA-256:
  `DDA76C90348D0BE2AFBEC6BBDBCD728AFA1DDF686E07BEC9337B63165F2DA499`

Installed-source verification:

- `Scripts/main.lua` matched the confirmed installed copy:
  `E106569B620DDB9730962CAE64CE78461D2AFE0CD66FA1BC4EF859915DB041FF`
- `Scripts/policy.lua` matched the confirmed installed copy:
  `20C16B6BBF67155D7A6BDB1B0E5522B4E79C5280521BBA0D27C60C7C76FCEEEE`
