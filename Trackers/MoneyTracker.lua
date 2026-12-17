-- Trackers/MoneyTracker.lua
-- Money earned over the character's life (gold milestones). Earned, not held: gains while a mailbox,
-- trade or guild bank window is open (and for a moment after it closes) are ignored, so gold passed
-- between players or alts never counts. Money the character already had when tracking began counts.
local _, ns = ...

local Tracker = ns:NewModule("MoneyTracker")

local GRACE = 2 -- seconds after a window closes during which gains still count as transfers

-- Retail-engine clients announce windows through the interaction manager.
local function TransferInteraction(kind)
    local types = Enum and Enum.PlayerInteractionType
    if not types then return nil end
    if kind == types.MailInfo then return "mail" end
    if kind == types.TradePartner then return "trade" end
    if kind == types.GuildBanker then return "guildbank" end
end

function Tracker:OnEnable()
    self.open, self.graceUntil = {}, 0
    ns.Events:On("PLAYER_MONEY", self, self.OnMoney)
    ns.Events:Subscribe(ns.MSG.TRACKING_STARTED, self, self.Baseline)

    local function Opened(name) return function() self.open[name] = true end end
    local function Closed(name)
        return function()
            self.open[name] = nil
            self.graceUntil = GetTime() + GRACE
        end
    end
    ns.Events:On("MAIL_SHOW", self, Opened("mail"))
    ns.Events:On("MAIL_CLOSED", self, Closed("mail"))
    ns.Events:On("TRADE_SHOW", self, Opened("trade"))
    ns.Events:On("TRADE_CLOSED", self, Closed("trade"))
    ns.Events:On("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", self, function(_, _, kind)
        local name = TransferInteraction(kind)
        if name then Opened(name)() end
    end)
    ns.Events:On("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", self, function(_, _, kind)
        local name = TransferInteraction(kind)
        if name then Closed(name)() end
    end)
end

function Tracker:Baseline()
    self.last = ns.Compat.Readable(GetMoney())
    local char = ns.Player:Character()
    if char and char.counters.moneyEarned == nil and self.last then
        ns.Player:SetCounterAtLeast("moneyEarned", self.last)
    end
end

function Tracker:IsTransfer()
    return next(self.open) ~= nil or GetTime() < self.graceUntil
end

function Tracker:OnMoney()
    local now = ns.Compat.Readable(GetMoney())
    if type(now) ~= "number" then return end
    local gained = now - (self.last or now)
    self.last = now
    if gained <= 0 then return end
    if self:IsTransfer() then
        ns.Log:Debug("Ignored %d copper received by mail, trade or guild bank.", gained)
        return
    end
    ns.Player:AddToCounter("moneyEarned", gained)
end
