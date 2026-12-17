-- Trackers/SpellTracker.lua
-- Spells the character knows, for spell feats such as Ocean Man (Aquatic Form).
local _, ns = ...

local Tracker = ns:NewModule("SpellTracker")

function Tracker:OnEnable()
    self.scan = ns.Util.Debounce(1, function()
        ns.SafeCall("SpellTracker:Scan", self.Scan, self)
    end)
    local function Schedule() self.scan() end
    ns.Events:On("SPELLS_CHANGED", self, Schedule)
    ns.Events:On("PLAYER_LEVEL_UP", self, Schedule)
    ns.Events:Subscribe(ns.MSG.TRACKING_STARTED, self, Schedule)
end

function Tracker:Scan()
    local char = ns.Player:Character()
    if not char then return end
    for _, def in ipairs(ns.Definitions.list) do
        local c = def.criteria
        if c and c.type == "spell" and not char.completions[def.id] and (not c.class or c.class == char.class) then
            for _, spellID in ipairs(c.spells) do
                if ns.Compat.KnowsSpell(spellID) then
                    ns.Player:RecordFlag(ns.Achievements.FlagFor(def))
                    break
                end
            end
        end
    end
end
