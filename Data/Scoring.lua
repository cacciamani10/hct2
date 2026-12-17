-- Data/Scoring.lua
-- The contest's points rules. Every number the UI shows comes from here, so team totals and
-- per-character breakdowns can never disagree.
--
--   level points        per Contest.scoring.levelBrackets
--   achievement points  sum of completed achievements
--   bounty points       for each tracked bounty: points x floor(counter / every)
--   feat points         a feat scores only for the first character in the contest to complete it
-- A dead character keeps Contest.scoring.deathPenalty of its level, achievement and bounty points,
-- rounded down per category. Feat points are never reduced.
local _, ns = ...

local Scoring = {}
ns.Scoring = Scoring

function Scoring.LevelPoints(level)
    level = tonumber(level) or 0
    local points, previous = 0, 0
    for _, bracket in ipairs(ns.Rules.scoring.levelBrackets) do
        if level <= previous then break end
        points = points + (math.min(level, bracket.upTo) - previous) * bracket.points
        previous = bracket.upTo
    end
    return points
end

-- Times a bounty has been earned from a counter value.
function Scoring.BountyCount(def, counters)
    local c = def.criteria
    if not c or c.type ~= "counter" or not counters then return 0 end
    return math.floor((tonumber(counters[c.counter]) or 0) / c.every)
end

-- { [featId] = guid } of the first completion of each feat across all characters.
function Scoring.FeatWinners(characters)
    local winners, best = {}, {}
    for guid, char in pairs(characters) do
        for id, ts in pairs(char.completions or {}) do
            local def = ns.Definitions.byId[id]
            if def and def.kind == ns.Definitions.KIND.FEAT then
                local current = best[id]
                if not current or ts < current or (ts == current and guid < winners[id]) then
                    best[id], winners[id] = ts, guid
                end
            end
        end
    end
    return winners
end

-- Points breakdown for one character. `featWinners` comes from Scoring.FeatWinners.
function Scoring.Character(char, featWinners)
    local KIND = ns.Definitions.KIND
    local raw = { level = Scoring.LevelPoints(char.level), achievements = 0, bounties = 0, feats = 0 }

    for id in pairs(char.completions or {}) do
        local def = ns.Definitions.byId[id]
        if def and def.kind == KIND.ACHIEVEMENT then
            raw.achievements = raw.achievements + def.points
        elseif def and def.kind == KIND.FEAT and featWinners and featWinners[id] == char.guid then
            raw.feats = raw.feats + def.points
        end
    end
    for _, def in ipairs(ns.Definitions.list) do
        if def.kind == KIND.BOUNTY then
            raw.bounties = raw.bounties + Scoring.BountyCount(def, char.counters) * def.points
        end
    end

    local factor = char.isDead and ns.Rules.scoring.deathPenalty or 1
    local result = {
        level = math.floor(raw.level * factor),
        achievements = math.floor(raw.achievements * factor),
        bounties = math.floor(raw.bounties * factor),
        feats = raw.feats,
        raw = raw,
    }
    result.total = result.level + result.achievements + result.bounties + result.feats
    result.lost = (raw.level + raw.achievements + raw.bounties + raw.feats) - result.total
    return result
end

-- Full standings, cached until the store changes:
--   characters[guid] = breakdown
--   users[tag]       = { battleTag, team, points, characters, alive }   -- contest members only
--   teams[index]     = { index, points, members = { tag, ... } }   -- members sorted by points
local cache

function Scoring.Invalidate()
    cache = nil
end

function Scoring.Standings()
    if cache then return cache end
    -- Only members of the contest count: data of someone who left is kept but scores nothing.
    local contest = ns.Store:Contest()
    local members = contest and contest.members or {}
    local characters = {}
    for guid, char in pairs(ns.Store:Characters()) do
        if char.owner and members[char.owner] then characters[guid] = char end
    end
    local winners = Scoring.FeatWinners(characters)
    local result = { characters = {}, users = {}, teams = {}, featWinners = winners }

    for index = 1, ns.Teams:Count() do
        result.teams[index] = { index = index, points = 0, members = ns.Teams:Members(index) }
    end
    for tag, member in pairs(members) do
        result.users[tag] = { battleTag = tag, team = member.team, points = 0, characters = 0, alive = 0 }
    end

    for guid, char in pairs(characters) do
        local breakdown = Scoring.Character(char, winners)
        result.characters[guid] = breakdown
        local u = result.users[char.owner]
        u.points = u.points + breakdown.total
        u.characters = u.characters + 1
        if not char.isDead then u.alive = u.alive + 1 end
    end

    for _, u in pairs(result.users) do
        local team = result.teams[u.team]
        if team then team.points = team.points + u.points end
    end
    for _, team in ipairs(result.teams) do
        table.sort(team.members, function(a, b)
            local pa, pb = result.users[a].points, result.users[b].points
            if pa ~= pb then return pa > pb end
            return a:lower() < b:lower()
        end)
    end

    cache = result
    return result
end

ns.Events:Subscribe(ns.MSG.DATA_CHANGED, Scoring, Scoring.Invalidate)
