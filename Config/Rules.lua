-- Config/Rules.lua
-- The scoring rules and lobby defaults, the same for every contest. Contests themselves (name,
-- sides, members, faction rule) are created in game from the Contest tab; see Data/Lobby.lua.
local _, ns = ...

ns.Rules = {
    title = "Hardcore Challenge",

    -- Suggested side names and the colors of side 1 and side 2.
    defaultTeams = {
        { name = "Crimson Vanguards", color = { r = 1.00, g = 0.25, b = 0.25 } },
        { name = "Azure Guardians", color = { r = 0.25, g = 0.55, b = 1.00 } },
    },
    defaultCap = 3, -- players per side suggested when creating a contest
    maxCap = 20,

    scoring = {
        -- Points per level gained, by bracket: levels 1-20 give 1 each, 21-40 give 3, 41-60 give 5.
        -- Back-loaded so a long-lived high-level character is worth more than many fresh alts.
        levelBrackets = {
            { upTo = 20, points = 1 },
            { upTo = 40, points = 3 },
            { upTo = 60, points = 5 },
        },
        -- A dead character keeps this share of its level, achievement and bounty points (rounded
        -- down per category). Feat points are never reduced.
        deathPenalty = 0.5,
    },
}
