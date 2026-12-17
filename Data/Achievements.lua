-- Data/Achievements.lua
-- Decides when the local player's character has met an achievement's or feat's criteria and
-- records it. (Bounties need no recording: their points are computed from counters.)
--
-- Criteria evaluators are a strategy table keyed by criteria.type, so supporting a new kind of
-- goal means adding one entry here and a tracker that feeds it data.
local _, ns = ...

local Achievements = ns:NewModule("Achievements")
ns.Achievements = Achievements

-- The key under which trackers record that an item or spell feat's condition was seen.
function Achievements.FlagFor(def)
    return "def:" .. def.id
end

-- class / minLevel / maxLevel restrictions, checked against the level a fact was recorded at.
local function Allowed(c, char, level)
    if c.class and char.class ~= c.class then return false end
    if c.minLevel and (level or 0) < c.minLevel then return false end
    if c.maxLevel and (level == nil or level > c.maxLevel) then return false end
    return true
end

local function FlagMet(c, char, progress, flag)
    local level = progress and progress.flags[flag]
    return level ~= nil and Allowed(c, char, level)
end

-- evaluator(criteria, char, progress, def) -> met (boolean), current (number|nil), target (number|nil)
-- `progress` is local tracker state and only exists for the local player's own characters.
local Evaluators = {
    level = function(c, char)
        local level = char.level or 0
        return level >= c.level, level, c.level
    end,
    profession = function(c, _, progress)
        local rank = progress and progress.professions[c.profession]
        return (rank or 0) >= c.rank, rank, c.rank
    end,
    dungeon = function(c, _, progress)
        local kills = progress and progress.dungeonKills[c.dungeon] or 0
        return kills > 0, kills, 1
    end,
    raid = function(_, _, progress, def)
        local kills = progress and progress.raidKills[def.id] or 0
        return kills > 0, kills, 1
    end,
    -- Lifetime money earned (a synced counter in copper), compared in whole gold.
    money = function(c, char)
        local gold = math.floor(((char.counters or {}).moneyEarned or 0) / 10000)
        return gold >= c.gold, gold, c.gold
    end,
    flag = function(c, char, progress)
        return FlagMet(c, char, progress, c.flag)
    end,
    count = function(c, char)
        local value = (char.counters or {})[c.counter] or 0
        return value >= c.count and Allowed(c, char, char.level), value, c.count
    end,
    item = function(c, char, progress, def)
        return FlagMet(c, char, progress, Achievements.FlagFor(def))
    end,
    spell = function(c, char, progress, def)
        return FlagMet(c, char, progress, Achievements.FlagFor(def))
    end,
    attunement = function(c, char, progress, def)
        return FlagMet(c, char, progress, Achievements.FlagFor(def))
    end,
}
Achievements.Evaluators = Evaluators

-- Evaluates one definition for a character. Returns met, current, target (nil when untracked).
function Achievements:Evaluate(def, char, progress)
    local evaluator = def.criteria and Evaluators[def.criteria.type]
    if not evaluator then return false end
    return evaluator(def.criteria, char, progress, def)
end

local RECORDED_KINDS = {
    [ns.Definitions.KIND.ACHIEVEMENT] = true,
    [ns.Definitions.KIND.FEAT] = true,
}

-- Records every achievement and feat the given (own) character now qualifies for.
function Achievements:Check(guid)
    local char = ns.Store:GetCharacter(guid)
    if not char then return end
    local progress = ns.Store:Progress(guid)
    local earned = {}
    for _, def in ipairs(ns.Definitions.list) do
        if RECORDED_KINDS[def.kind] and not char.completions[def.id] and self:Evaluate(def, char, progress) then
            earned[#earned + 1] = def
        end
    end
    if #earned == 0 then return end

    -- Who held each feat before this completion, to tell the player whether it still scores.
    local claimedBy = ns.Scoring.FeatWinners(ns.Store:Characters())
    local now = ns.Compat.Now()
    ns.Store:MutateCharacter(guid, function(c)
        for _, def in ipairs(earned) do c.completions[def.id] = now end
        return true
    end, true)
    for _, def in ipairs(earned) do
        local points = string.format("+%d %s", def.points, ns.Util.Plural(def.points, "point"))
        if def.kind == ns.Definitions.KIND.FEAT then
            local holder = claimedBy[def.id] and ns.Store:GetCharacter(claimedBy[def.id])
            if holder then
                ns.Print("Feat completed: |cff32cd32%s|r, but %s claimed it first (no points).", def.name, holder.name or "someone")
            else
                ns.Print("Feat completed: |cff32cd32%s|r (%s, first in the contest!)", def.name, points)
            end
        else
            ns.Print("Achievement earned: |cffffd100%s|r (%s)", def.name, points)
        end
        ns.Log:Info("Completed %d %s on %s", def.id, def.name, guid)
    end
end

function Achievements:OnProgressChanged(guid)
    self:Check(guid)
end

function Achievements:OnInitialize()
    ns.Events:Subscribe(ns.MSG.PROGRESS_CHANGED, self, self.OnProgressChanged)
end
