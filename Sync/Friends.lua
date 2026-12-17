-- Sync/Friends.lua
-- The player's Battle.net friends who are online in the same WoW client right now. Their game
-- account IDs are how Sync/Transport.lua sends them data, and the friends list is how a message's
-- sender is known: Battle.net names the sending account, so a BattleTag from it can't be faked.
local _, ns = ...

local Friends = ns:NewModule("Friends")
ns.Friends = Friends

function Friends:OnInitialize()
    self.byTag, self.byAccount, self.stale = {}, {}, true
end

function Friends:OnEnable()
    local function Stale() self.stale = true end
    for _, event in ipairs({ "BN_FRIEND_INFO_CHANGED", "BN_FRIEND_ACCOUNT_ONLINE", "BN_FRIEND_ACCOUNT_OFFLINE",
        "BN_CONNECTED", "BN_DISCONNECTED", "BN_FRIEND_LIST_SIZE_CHANGED" }) do
        ns.Events:On(event, self, Stale)
    end
end

-- A friend's game account if they are in this same game client (same WoW flavor and region).
local function SameGame(info)
    if type(info) ~= "table" or not info.isOnline or not info.gameAccountID then return false end
    if info.clientProgram ~= (BNET_CLIENT_WOW or "WoW") then return false end
    if info.wowProjectID and WOW_PROJECT_ID and info.wowProjectID ~= WOW_PROJECT_ID then return false end
    return info.isInCurrentRegion ~= false
end

function Friends:Refresh()
    self.byTag, self.byAccount, self.stale = {}, {}, false
    if not (BNGetNumFriends and C_BattleNet and C_BattleNet.GetFriendAccountInfo) then return end
    local total = BNGetNumFriends() or 0
    for i = 1, total do
        local account = C_BattleNet.GetFriendAccountInfo(i)
        local tag = account and ns.Compat.ReadableString(account.battleTag)
        if tag then
            local games = C_BattleNet.GetFriendNumGameAccounts and C_BattleNet.GetFriendNumGameAccounts(i) or 0
            for j = 1, games do
                local info = C_BattleNet.GetFriendGameAccountInfo(i, j)
                if SameGame(info) then
                    local entry = {
                        battleTag = tag,
                        gameAccountID = info.gameAccountID,
                        character = ns.Compat.ReadableString(info.characterName),
                    }
                    self.byTag[tag] = entry
                    self.byAccount[info.gameAccountID] = entry
                end
            end
        end
    end
end

local function Fresh(self)
    if self.stale then self:Refresh() end
    return self
end

-- { { battleTag, gameAccountID, character }, ... }, sorted by BattleTag.
function Friends:Online()
    local list = {}
    for _, entry in pairs(Fresh(self).byTag) do list[#list + 1] = entry end
    table.sort(list, function(a, b) return a.battleTag:lower() < b.battleTag:lower() end)
    return list
end

function Friends:Get(battleTag)
    return Fresh(self).byTag[battleTag]
end

-- The BattleTag behind a game account that sent us data, or nil if it isn't a friend's.
function Friends:BattleTagFor(gameAccountID)
    local entry = Fresh(self).byAccount[gameAccountID]
    if not entry then
        self:Refresh() -- they may have just come online
        entry = self.byAccount[gameAccountID]
    end
    return entry and entry.battleTag or nil
end
