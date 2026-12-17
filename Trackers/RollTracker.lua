-- Trackers/RollTracker.lua
-- Need rolls on group loot, from the loot chat: rolling 100 or 1, and winning or losing by 1.
local _, ns = ...

local Tracker = ns:NewModule("RollTracker")

local MAX_TRACKED_ITEMS = 50

function Tracker:OnEnable()
    self.rolls = {} -- [item link] = { [roller] = roll }
    ns.Events:On("CHAT_MSG_LOOT", self, self.OnLoot)
end

-- The roll messages name the player either "You" or by name.
local function IsMe(who)
    if who == "You" or who == YOU then return true end
    local first = UnitName("player")
    return who == first or who == ns.Player.name
end

function Tracker:OnLoot(_, text)
    local roll, link, who = ns.ChatParse.NeedRoll(text)
    if roll then
        if ns.Util.Count(self.rolls) > MAX_TRACKED_ITEMS then self.rolls = {} end
        self.rolls[link] = self.rolls[link] or {}
        local me = IsMe(who)
        self.rolls[link][me and "You" or who] = roll
        if me and roll == 100 then ns.Player:RecordFlag("need100") end
        if me and roll == 1 then ns.Player:RecordFlag("need1") end
        return
    end

    local winner, item = ns.ChatParse.RollWinner(text)
    local rolls = item and self.rolls[item]
    if not rolls then return end
    self.rolls[item] = nil
    local mine = rolls.You
    if not mine then return end
    if IsMe(winner) then
        local best
        for roller, value in pairs(rolls) do
            if roller ~= "You" and (not best or value > best) then best = value end
        end
        if best and mine - best == 1 then ns.Player:RecordFlag("needWinByOne") end
    else
        local theirs = rolls[winner]
        if theirs and theirs - mine == 1 then ns.Player:RecordFlag("needLoseByOne") end
    end
end
