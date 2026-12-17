# Hardcore Challenge Tracker

WoW addon (Lua 5.1, Ace3) for two-sided hardcore contests between friends, created in game. Primary client: **WoW Forever** (Interface
16001), a retail-engine fork, installed at `C:\Program Files (x86)\World of Warcraft\_forever_`.
README.md describes the architecture; read it before structural changes.

## Commands

- `python tools/dev.py test [filter] [--seed N]`: syntax check plus the full suite against a mocked client.
  After sync changes, run several seeds.
  Run it after every change. It also fails on lint: addon code reading undefined globals or writing
  globals.
- `python tools/dev.py log` / `db`: read the in-game debug log, captured errors and saved data from
  SavedVariables. They are written only on `/reload` or logout.
- `python tools/dev.py link`: junction the repo into the game's AddOns folder (done once).
- `python tools/dev.py package`: build the release zip.

## Rules

- No globals. Use the shared namespace `ns`. Client-specific API use goes in `Core/Compat.lua` only.
- Register WoW events through `ns.Events:On` and internal messages through `ns.Events:Subscribe`.
  Both run handlers in `ns.SafeCall`.
- Trackers call `ns.Player`, and only `Player` and `Sync` write to `ns.Store`.
- Merging must stay monotonic and idempotent (see Data/Store.lua). Never allow a field to go
  backwards from network data.
- Definition IDs in Config/Definitions.lua are permanent.
- Validate all network input in `Sync/Protocol.lua`. Never `error()` on peer data.

## WoW Forever facts (verified against installed Forever addons; `/hct diag` re-checks them in game)

- `WOW_PROJECT_ID == WOW_PROJECT_CAMELOT` (18). Retail addon restrictions apply:
  no `COMBAT_LOG_EVENT_UNFILTERED`, and some values are secret (`issecretvalue`).
- `GetRealmName()` returns `""` and `GetRealmID()` returns 0. `UnitName` returns a first name and a
  surname. Addon-message senders arrive as "First Surname". Characters are keyed by GUID.
- Professions: `GetProfessions`/`GetProfessionInfo` and `C_SkillInfo`; skill line IDs differ from
  classic, so match by name.
- ChatThrottleLib drops messages during chat lockdown; Sync re-broadcasts to compensate.
- Battle.net: friends list via `C_BattleNet.GetFriendAccountInfo`; data via `BNSendGameData` (255 bytes
  through ChatThrottleLib, unordered delivery, `BN_CHAT_MSG_ADDON`). Guild sends must use one priority.
