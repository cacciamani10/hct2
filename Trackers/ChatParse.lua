-- Trackers/ChatParse.lua
-- Parses combat/loot chat messages using the client's own GlobalStrings, so the patterns follow
-- the client's wording instead of hard-coded English.
local _, ns = ...

local ChatParse = {}
ns.ChatParse = ChatParse

local function Patterns(...)
    local list = {}
    for i = 1, select("#", ...) do
        local fmt = select(i, ...)
        local pattern = ns.Util.FormatToPattern(fmt)
        if pattern then list[#list + 1] = pattern end
    end
    return list
end

-- "%s dies, you gain %d experience." and its rested/group/raid variants.
local XP_KILL = Patterns(
    COMBATLOG_XPGAIN_FIRSTPERSON,
    COMBATLOG_XPGAIN_FIRSTPERSON_GROUP,
    COMBATLOG_XPGAIN_FIRSTPERSON_RAID,
    COMBATLOG_XPGAIN_EXHAUSTION1, COMBATLOG_XPGAIN_EXHAUSTION1_GROUP, COMBATLOG_XPGAIN_EXHAUSTION1_RAID,
    COMBATLOG_XPGAIN_EXHAUSTION2, COMBATLOG_XPGAIN_EXHAUSTION2_GROUP, COMBATLOG_XPGAIN_EXHAUSTION2_RAID,
    COMBATLOG_XPGAIN_EXHAUSTION4, COMBATLOG_XPGAIN_EXHAUSTION4_GROUP, COMBATLOG_XPGAIN_EXHAUSTION4_RAID,
    COMBATLOG_XPGAIN_EXHAUSTION5, COMBATLOG_XPGAIN_EXHAUSTION5_GROUP, COMBATLOG_XPGAIN_EXHAUSTION5_RAID
)

local LOOT_SINGLE = Patterns(LOOT_ITEM_SELF)
local LOOT_MULTIPLE = Patterns(LOOT_ITEM_SELF_MULTIPLE)

local function FirstMatch(patterns, text)
    for _, pattern in ipairs(patterns) do
        local a, b = text:match(pattern)
        if a then return a, b end
    end
end

-- Name of the mob in an "X dies, you gain N experience" message, or nil.
function ChatParse.KilledMob(text)
    text = ns.Compat.ReadableString(text)
    if not text then return nil end
    return (FirstMatch(XP_KILL, text))
end

local function ItemMessage(single, multiple, text)
    text = ns.Compat.ReadableString(text)
    if not text then return nil end
    local link, quantity = FirstMatch(multiple, text)
    if not link then
        link = FirstMatch(single, text)
        quantity = 1
    end
    local itemID = link and tonumber(link:match("|Hitem:(%d+)"))
    if not itemID then return nil end
    return itemID, tonumber(quantity) or 1, link
end

-- itemID, quantity, link of an item the player looted ("You receive loot: [Item]x3."), or nil.
function ChatParse.SelfLoot(text)
    return ItemMessage(LOOT_SINGLE, LOOT_MULTIPLE, text)
end

local CREATED_SINGLE = Patterns(LOOT_ITEM_CREATED_SELF)
local CREATED_MULTIPLE = Patterns(LOOT_ITEM_CREATED_SELF_MULTIPLE)

-- itemID, quantity, link of an item the player crafted ("You create: [Item]."), or nil.
function ChatParse.SelfCreated(text)
    return ItemMessage(CREATED_SINGLE, CREATED_MULTIPLE, text)
end

local NEED_ROLL = Patterns(LOOT_ROLL_ROLLED_NEED_ROLE_BONUS, LOOT_ROLL_ROLLED_NEED)
local YOU_WON = Patterns(LOOT_ROLL_YOU_WON)
local SOMEONE_WON = Patterns(LOOT_ROLL_WON)

-- roll, item link, roller of a need roll ("Need Roll - 57 for [Item] by Name"), or nil.
function ChatParse.NeedRoll(text)
    text = ns.Compat.ReadableString(text)
    if not text then return nil end
    for _, pattern in ipairs(NEED_ROLL) do
        local roll, link, who = text:match(pattern)
        if roll then return tonumber(roll), link, who end
    end
end

-- winner ("You" for the player), item link of a roll result, or nil.
function ChatParse.RollWinner(text)
    text = ns.Compat.ReadableString(text)
    if not text then return nil end
    local link = FirstMatch(YOU_WON, text)
    if link then return "You", link end
    for _, pattern in ipairs(SOMEONE_WON) do
        local who, item = text:match(pattern)
        if who then return who, item end
    end
end
