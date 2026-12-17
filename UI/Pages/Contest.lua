-- UI/Pages/Contest.lua
-- The lobby: join a contest your friends are in, create one, pick and switch sides, invite friends,
-- and (for the creator) start it.
local _, ns = ...

local W = ns.Widgets
local Util = ns.Util

local Page = { key = "contest", title = "Contest", order = 5, autoRefresh = true }

local FACTION_ITEMS = {
    { value = "either", text = "Either faction" },
    { value = "Alliance", text = "Alliance only" },
    { value = "Horde", text = "Horde only" },
}

function Page:ShouldRefresh(changes)
    for _, change in ipairs(changes) do
        if change.kind == "all" or change.kind == "presence" then return true end
    end
    return false
end

function Page:Status()
    local contest = ns.Store:Contest()
    if not contest then return "Join a friend's contest, or create one and invite your friends." end
    if contest.state == "lobby" then return "Pick your side. The contest's creator starts it when everyone is in." end
    return "Started " .. Util.FormatDate(contest.startedAt) .. ". Sides are locked."
end

local function Describe(contest)
    local faction = contest.faction and (contest.faction .. " characters only") or "either faction"
    local state = contest.state == "lobby" and "waiting to start" or ("started " .. Util.FormatDate(contest.startedAt))
    return string.format("Created by %s  -  %s  -  up to %d per side  -  %s", contest.host, faction, contest.cap, state)
end

---------------------------------------------------------------------------------------------------
-- Not in a contest
---------------------------------------------------------------------------------------------------

local function DrawJoinable(scroll)
    W.Heading(scroll, "Join a friend's contest")
    local list = ns.Lobby:Joinable()
    local pending = ns.Lobby:PendingJoin()
    if #list == 0 then
        W.Label(scroll, Util.Colorize(W.COLORS.muted, "No contests found yet. Contests your online Battle.net friends and guildmates are in show up here, or ask the creator to invite you."))
        W.Button(scroll, "Look again", 140, function() ns.Sync:SendHello(true) end)
        return
    end
    for _, entry in ipairs(list) do
        local contest = entry.contest
        local section = W.Section(scroll, contest.name)
        local invited = entry.invitedBy and Util.Colorize(W.COLORS.gold, "Invited by " .. entry.invitedBy .. ".  ") or ""
        W.Label(section, invited .. Describe(contest))
        if pending and pending.id == contest.id then
            W.Label(section, Util.Colorize(W.COLORS.muted, "Asking " .. contest.host .. " for a seat..."))
        else
            for index, team in ipairs(contest.teams) do
                local size = ns.Teams:Size(contest, index)
                local full = size >= contest.cap
                W.Button(section, string.format("Join %s (%d/%d)", team.name, size, contest.cap), 260, function()
                    local ok, reason = ns.Lobby:RequestJoin(contest, index)
                    if not ok then ns.Print("Couldn't join: %s.", reason) end
                    ns.MainWindow:Refresh()
                end, full)
            end
        end
    end
end

local function DrawCreate(scroll, state)
    W.Heading(scroll, "Or start your own")
    local form = state.form
    if not form then
        local first = (ns.Player.name or "My"):match("^(%S+)") or "My"
        form = { name = first .. "'s Hardcore Challenge", team1 = ns.Rules.defaultTeams[1].name,
            team2 = ns.Rules.defaultTeams[2].name, cap = ns.Rules.defaultCap, faction = "either", team = 1 }
        state.form = form
    end
    W.EditBox(scroll, "Contest name", form, "name")
    local row = W.Toolbar(scroll)
    W.EditBox(row, "Side 1", form, "team1", 260)
    W.EditBox(row, "Side 2", form, "team2", 260)
    row = W.Toolbar(scroll)
    local caps = {}
    for n = 1, ns.Rules.maxCap do caps[n] = { value = n, text = n .. Util.Plural(n, " player") } end
    W.Dropdown(row, "Players per side", caps, form.cap, 150, function(v) form.cap = v end)
    W.Dropdown(row, "Characters", FACTION_ITEMS, form.faction, 160, function(v) form.faction = v end)
    W.Dropdown(row, "Your side", { { value = 1, text = "Side 1" }, { value = 2, text = "Side 2" } }, form.team, 120,
        function(v) form.team = v end)
    W.Button(scroll, "Create contest", 200, function()
        local ok, reason = ns.Lobby:Create({
            name = form.name, cap = form.cap, team = form.team, teams = { form.team1, form.team2 },
            faction = form.faction ~= "either" and form.faction or nil,
        })
        if not ok then ns.Print("Couldn't create the contest: %s.", reason) end
        ns.MainWindow:Refresh()
    end)
end

---------------------------------------------------------------------------------------------------
-- In a contest
---------------------------------------------------------------------------------------------------

local function DrawSides(scroll, contest)
    local me = ns.Player.battleTag
    local myTeam = ns.Teams:ForBattleTag(me)
    local pending = ns.Lobby:PendingJoin()
    for index, team in ipairs(contest.teams) do
        local size = ns.Teams:Size(contest, index)
        local section = W.Section(scroll, "")
        W.Label(section, string.format("%s  %s", ns.Teams:Colored(index, team.name),
            Util.Colorize(W.COLORS.muted, string.format("(%d/%d)", size, contest.cap))), GameFontNormalLarge)
        local lines = {}
        for _, tag in ipairs(ns.Teams:Members(index)) do
            local notes = {}
            if tag == contest.host then notes[#notes + 1] = "creator" end
            if tag == me then notes[#notes + 1] = "you" end
            lines[#lines + 1] = tag .. (#notes > 0 and Util.Colorize(W.COLORS.gold, " (" .. table.concat(notes, ", ") .. ")") or "")
        end
        for _ = size + 1, contest.cap do lines[#lines + 1] = Util.Colorize(W.COLORS.muted, "open seat") end
        W.Label(section, table.concat(lines, "\n"), GameFontHighlight)
        if contest.state == "lobby" and myTeam ~= index then
            if pending and pending.id == contest.id and pending.team == index then
                W.Label(section, Util.Colorize(W.COLORS.muted, "Asking " .. contest.host .. "..."))
            else
                W.Button(section, "Switch to this side", 200, function()
                    local ok, reason = ns.Lobby:RequestJoin(contest, index)
                    if not ok then ns.Print("Couldn't switch: %s.", reason) end
                    ns.MainWindow:Refresh()
                end, size >= contest.cap)
            end
        end
    end
end

local function DrawInvites(scroll)
    W.Heading(scroll, "Invite friends")
    local list = ns.Lobby:Invitable()
    if #list == 0 then
        W.Label(scroll, Util.Colorize(W.COLORS.muted, "None of your Battle.net friends are online in WoW Forever right now."))
        return
    end
    for _, entry in ipairs(list) do
        local row = W.Toolbar(scroll)
        local who = entry.battleTag .. (entry.character and Util.Colorize(W.COLORS.muted, "  (" .. entry.character .. ")") or "")
        if entry.hasAddon then
            W.Button(row, entry.invited and "Invite again" or "Invite", 120, function()
                local ok, reason = ns.Lobby:Invite(entry.battleTag)
                if not ok then ns.Print("Couldn't invite %s: %s.", entry.battleTag, reason) end
            end)
            local label = W.Label(row, who)
            label:SetFullWidth(false)
            label:SetWidth(400)
        else
            W.Label(row, who .. Util.Colorize(W.COLORS.muted, "  - doesn't have the addon (yet)"))
        end
    end
end

local function DrawContest(scroll, contest)
    W.Label(scroll, contest.name, GameFontNormalLarge)
    W.Label(scroll, Describe(contest))
    W.Spacer(scroll)
    DrawSides(scroll, contest)

    local actions = W.Toolbar(scroll)
    if ns.Lobby:IsHost() and contest.state == "lobby" then
        W.Button(actions, "Start contest", 160, function() StaticPopup_Show("HCT_CONFIRM_START", contest.name) end)
    end
    local alone = Util.Count(contest.members) <= 1
    if not ns.Lobby:IsHost() or alone then
        W.Button(actions, "Leave contest", 160, function() StaticPopup_Show("HCT_CONFIRM_LEAVE", contest.name) end)
    end
    if ns.Lobby:IsHost() and not alone then
        W.Label(scroll, Util.Colorize(W.COLORS.muted, "You created this contest, so it needs you online while players join."))
    end
    DrawInvites(scroll)
end

function Page:Draw(container)
    local state = self.state
    state.scroll = state.scroll or {}
    container:SetLayout("Flow")
    local scroll = W.ScrollArea(container, state.scroll)
    local contest = ns.Store:Contest()
    if contest and ns.Player:IsMember() then
        DrawContest(scroll, contest)
    else
        DrawJoinable(scroll)
        W.Spacer(scroll)
        DrawCreate(scroll, state)
    end
end

StaticPopupDialogs.HCT_CONFIRM_START = {
    text = "Start \"%s\" now?\n\nSides lock and can't be changed afterwards. Players can still join a side with room.",
    button1 = "Start",
    button2 = CANCEL,
    OnAccept = function() ns.Lobby:Start() end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
}

StaticPopupDialogs.HCT_CONFIRM_LEAVE = {
    text = "Leave \"%s\"?\n\nYour points stop counting for your side.",
    button1 = "Leave",
    button2 = CANCEL,
    OnAccept = function()
        local ok, reason = ns.Lobby:Leave()
        if not ok then ns.Print("Couldn't leave: %s.", reason) end
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
}

ns.MainWindow:RegisterPage(Page)
