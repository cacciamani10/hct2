-- Data/Activity.lua
-- The contest's recent events, for the dashboard. Derived from the stored records, so every player
-- sees the same list and nothing extra is stored or sent: achievements and feats completed (their
-- completion times), deaths (diedAt) and characters joining (createdAt). Level-ups and bounties
-- carry no time; level checkpoints stand in for level-ups, and bounties are not listed.
local _, ns = ...

local Activity = {}
ns.Activity = Activity

-- Events at the same second list deaths first, then completions (best first), then joins.
local ORDER = { death = 1, completion = 2, joined = 3 }

local function Newer(a, b)
    if a.time ~= b.time then return a.time > b.time end
    if a.kind ~= b.kind then return ORDER[a.kind] < ORDER[b.kind] end
    local ida, idb = a.def and a.def.id or 0, b.def and b.def.id or 0
    if ida ~= idb then return ida > idb end
    return a.guid < b.guid
end

-- Up to `limit` events, newest first, of characters that count in the contest:
--   { kind = "completion", time, guid, char, def, points }  an achievement, or a feat it won
--   { kind = "death", time, guid, char, level, points }     points: what the death took away
--   { kind = "joined", time, guid, char }
function Activity.Recent(limit)
    local standings = ns.Scoring.Standings()
    local KIND = ns.Definitions.KIND
    local events = {}
    for guid, breakdown in pairs(standings.characters) do
        local char = ns.Store:GetCharacter(guid)
        if char then
            for id, at in pairs(char.completions or {}) do
                local def = ns.Definitions.byId[id]
                local counts = def and (def.kind == KIND.ACHIEVEMENT
                    or (def.kind == KIND.FEAT and standings.featWinners[id] == guid))
                if counts then
                    events[#events + 1] = { kind = "completion", time = tonumber(at) or 0, guid = guid, char = char,
                        def = def, points = def.points }
                end
            end
            if char.isDead then
                events[#events + 1] = { kind = "death", time = tonumber(char.diedAt) or 0, guid = guid, char = char,
                    level = char.diedLevel or char.level, points = breakdown.lost }
            end
            if char.createdAt then
                events[#events + 1] = { kind = "joined", time = tonumber(char.createdAt) or 0, guid = guid, char = char }
            end
        end
    end
    table.sort(events, Newer)
    for i = #events, (limit or #events) + 1, -1 do events[i] = nil end
    return events
end
