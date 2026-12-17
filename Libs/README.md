# Vendored libraries

Ace3 from https://github.com/WoWUIDev/Ace3 at `master` commit `10daff5` (2026-12-14), unmodified.
License: [Ace3-LICENSE.txt](Ace3-LICENSE.txt).

`master` is used rather than the last release (r1403, 2026-08-12) because the WoW Forever fixes came
after that release: AceDB character and realm keys for surnames and unnamed realms, the ColorPicker
alpha, and AceGUI layout fixes. Release r1403 already has the ChatThrottleLib fix for chat lockdown.

Only the libraries the addon uses are included: LibStub, CallbackHandler-1.0, AceAddon-3.0,
AceConsole-3.0 (needed by AceConfigCmd), AceDB-3.0, AceSerializer-3.0, AceComm-3.0 (with
ChatThrottleLib), AceGUI-3.0 and AceConfig-3.0.

To update, copy those folders from a newer Ace3 checkout over these, update the commit above, and run
`python tools/dev.py test`.
