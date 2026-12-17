-- Trackers/ItemTracker.lua
-- Items the character owns (item feats such as Spin to Win, attunement keys) and rare crafts
-- (Blue Ribbon Artisan).
-- Owned items are read from bags and equipment, which also catches quest rewards and items picked
-- up while the addon was off; the level restriction then applies to the level it was first seen at.
local _, ns = ...

local Tracker = ns:NewModule("ItemTracker")

local RARE = 3

function Tracker:OnEnable()
    self.scan = ns.Util.Debounce(2, function()
        ns.SafeCall("ItemTracker:Scan", self.Scan, self)
    end)
    local function Schedule() self.scan() end
    ns.Events:On("BAG_UPDATE_DELAYED", self, Schedule)
    ns.Events:On("PLAYER_EQUIPMENT_CHANGED", self, Schedule)
    ns.Events:On("CHAT_MSG_LOOT", self, Schedule) -- quest rewards and keys
    ns.Events:Subscribe(ns.MSG.TRACKING_STARTED, self, Schedule)
    ns.Events:On("CHAT_MSG_LOOT", self, self.OnLoot)
end

-- Item goals this character could still earn: { { def, ids = set, names = set }, ... }.
local function OpenItemFeats(char)
    local open = {}
    for _, def in ipairs(ns.Definitions.list) do
        local c = def.criteria
        if c and (c.items or c.names) and not char.completions[def.id] and (not c.class or c.class == char.class) then
            local entry = { def = def, ids = {}, names = {} }
            for _, id in ipairs(c.items or {}) do entry.ids[id] = true end
            for _, name in ipairs(c.names or {}) do entry.names[name] = true end
            open[#open + 1] = entry
        end
    end
    return open
end

function Tracker:Scan()
    local char = ns.Player:Character()
    if not char then return end
    local open = OpenItemFeats(char)
    if #open == 0 then return end
    for _, item in ipairs(ns.Compat.OwnedItems()) do
        for _, entry in ipairs(open) do
            if entry.ids[item.id] or (item.name and entry.names[item.name]) then
                ns.Player:RecordFlag(ns.Achievements.FlagFor(entry.def))
            end
        end
    end
end

function Tracker:OnLoot(_, text)
    local itemID, _, link = ns.ChatParse.SelfCreated(text)
    if itemID and (ns.Compat.ItemQuality(link, itemID) or 0) >= RARE then
        ns.Player:RecordFlag("craftedRare")
    end
end
