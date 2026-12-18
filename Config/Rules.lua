-- Config/Rules.lua
-- The scoring rules and lobby defaults, the same for every contest. Contests themselves (name,
-- format, teams, members, faction rule) are created in game from the Contest tab; see Data/Lobby.lua.
local _, ns = ...

ns.Rules = {
    title = "Hardcore Challenge",

    -- Contest formats. The identifiers are stored and sent between players: never rename one.
    --   teams     2 to #defaultTeams teams with names the creator picks
    --   factions  Alliance vs Horde: each player picks a side, and only their characters of that
    --             faction count
    --   solo      every player for themselves
    formats = {
        { id = "teams", name = "Teams" },
        { id = "factions", name = "Alliance vs Horde" },
        { id = "solo", name = "Every player for themselves" },
    },

    -- Suggested team names and the color of each team, in order. Their number is the most teams a
    -- contest can have.
    defaultTeams = {
        { name = "Crimson Vanguards", color = { r = 1.00, g = 0.25, b = 0.25 } },
        { name = "Azure Guardians", color = { r = 0.25, g = 0.55, b = 1.00 } },
        { name = "Emerald Wardens", color = { r = 0.30, g = 0.85, b = 0.35 } },
        { name = "Amber Sentinels", color = { r = 1.00, g = 0.70, b = 0.15 } },
    },
    -- The two sides of an Alliance vs Horde contest.
    factionTeams = {
        { name = "Alliance", faction = "Alliance", color = { r = 0.30, g = 0.50, b = 1.00 } },
        { name = "Horde", faction = "Horde", color = { r = 0.90, g = 0.20, b = 0.20 } },
    },
    defaultCap = 3,      -- players per team suggested when creating a contest
    defaultSoloCap = 10, -- players suggested for an every-player-for-themselves contest
    maxCap = 20,         -- most players per team, or in all in an every-player-for-themselves contest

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
