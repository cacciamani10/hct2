-- UI/Pages/Contest.lua
-- The lobby and active dashboard share a tab. Drafts survive presence and contest updates.
local _, ns = ...
local W, Util, A = ns.Widgets, ns.Util, ns.Atlas
local C = A.C
local Page = { key="contest", title="Contest", order=5, tick=true }

local FACTION_ITEMS = {
    { value = "either", text = "Either faction" },
    { value = "Alliance", text = "Alliance only" },
    { value = "Horde", text = "Horde only" },
}

local FORMAT_ITEMS = {}
for i, format in ipairs(ns.Rules.formats) do FORMAT_ITEMS[i] = { value = format.id, text = format.name } end

local FORMAT_HELP = {
    teams = "Players pick a team. Every character they play counts for their team.",
    factions = "Players pick the Alliance or the Horde. Only their characters of that faction count.",
    solo = "No teams: every player is ranked on their own points.",
}

local function InContest()
    return ns.Store:Contest() ~= nil and ns.Player:IsMember()
end

-- The dashboard shows every kind of change; the lobby lists only depend on contests and presence.
function Page:ShouldRefresh(changes)
    if InContest() then return true end
    for _, change in ipairs(changes) do
        if change.kind == "all" or change.kind == "presence" then return true end
    end
    return false
end


local function Join(contest, team)
    local ok, reason = ns.Lobby:RequestJoin(contest, team)
    if not ok then ns.Print("Couldn't join: %s.", reason) end
    ns.MainWindow:Refresh()
end


local function NewForm()
    local first = (ns.Player.name or "My"):match("^(%S+)") or "My"
    local names = {}
    for i, team in ipairs(ns.Rules.defaultTeams) do names[i] = team.name end
    return { name = first .. "'s Hardcore Challenge", format = "teams", teamCount = 2, names = names, team = 1,
        side = ns.Teams:OwnFactionSide(), cap = ns.Rules.defaultCap, soloCap = ns.Rules.defaultSoloCap, faction = "either" }
end

local function PlayerItems(from)
    local items = {}
    for n = from, ns.Rules.maxCap do items[#items + 1] = { value = n, text = n .. Util.Plural(n, " player") } end
    return items
end

-- The Lobby:Create options for the form (a field of the page so tests can check it).
function Page.CreateOptions(form)
    local opts = { name = form.name, format = form.format, faction = form.faction ~= "either" and form.faction or nil }
    if form.format == "teams" then
        opts.cap, opts.team, opts.teams = form.cap, form.team, {}
        for i = 1, form.teamCount do opts.teams[i] = form.names[i] or "" end
    elseif form.format == "factions" then
        opts.cap, opts.team, opts.faction = form.cap, form.side, nil
    else
        opts.cap = form.soloCap
    end
    return opts
end


local function Input(a, index, x, y, w, values, key, limit)
    a:Art(x,y,w,41,"Panels",12,639,1524,755,-2)
    local edit = Page.boxes[index]
    if not edit then
        edit = CreateFrame("EditBox", nil, a.root)
        edit:SetAutoFocus(false)
        edit:SetFont(ns.Compat.BodyFont(), 20, "")
        edit:SetTextColor(1,.96,.83,1)
        edit:SetScript("OnEditFocusGained",function() Page.state.mode = "create" end)
        edit:SetScript("OnTextChanged",function(e)
            e.values[e.key] = e:GetText()
            local pick = Page.teamSelector
            if pick and e.values == Page.state.form.names and pick.items[e.key] then
                pick.items[e.key].text = e:GetText()
                pick:SetItems(pick.items, pick.value)
            end
        end)
        edit:SetScript("OnEnterPressed",function(e) e:ClearFocus() end)
        edit:SetScript("OnEscapePressed",function(e) e:ClearFocus() end)
        Page.boxes[index] = edit
    end
    edit.values, edit.key = values, key
    edit:SetMaxLetters(limit)
    if edit:GetText() ~= values[key] then edit:SetText(values[key]) end
    A.Place(edit, a.root, x+13, y+1, w-26, 39)
    edit:Show()
end

local function Create(a, form, x, y, w, h)
    a:Panel(x,y,w,h,"Create a contest","flag")
    local left, width = x+30, (w-82)/2
    local right = left+width+22
    local function Choice(label, key, choices, cx, cy)
        a:Text(cx,cy,width,28,label,18,C.light)
        return a:Select(cx,cy+31,width,choices,form[key],function(value)
            form[key] = value
            if key == "teamCount" and form.team > value then form.team = 1 end
            ns.MainWindow:Refresh()
        end)
    end
    a:Text(left,y+67,width,28,"Contest name",18,C.light)
    Input(a,1,left,y+98,width,form,"name",48)
    Choice("Format","format",FORMAT_ITEMS,right,y+67)
    a:Text(left,y+147,w-60,45,FORMAT_HELP[form.format],19,C.muted,"LEFT",true)
    local counts, names = {}, {}
    if form.format == "teams" then
        for i=2,#ns.Rules.defaultTeams do counts[#counts+1]={value=i,text=i.." teams"} end
        Choice("Teams","teamCount",counts,left,y+202)
        Choice("Players per team","cap",PlayerItems(1),right,y+202)
        for i=1,form.teamCount do
            local tx, ty = i%2 == 1 and left or right, y+288+math.floor((i-1)/2)*81
            a:Text(tx,ty,width,28,"Team "..i,18,C.light)
            Input(a,i+1,tx,ty+30,width,form.names,i,32)
            names[i] = {value=i,text=form.names[i]}
        end
        Choice("Characters","faction",FACTION_ITEMS,left,y+451)
        Page.teamSelector=Choice("Your team","team",names,right,y+451)
    elseif form.format == "factions" then
        for i,side in ipairs(ns.Rules.factionTeams) do names[i]={value=i,text=side.name} end
        Choice("Players per side","cap",PlayerItems(1),left,y+202)
        Choice("Your side","side",names,right,y+202)
    else
        Choice("Players","soloCap",PlayerItems(2),left,y+202)
        Choice("Characters","faction",FACTION_ITEMS,right,y+202)
    end
    a:Button(x+w-274,y+h-74,244,51,"Create contest",function()
        local ok, reason = ns.Lobby:Create(Page.CreateOptions(form))
        if not ok then ns.Print("Couldn't create: %s.",reason) end
        ns.MainWindow:Refresh()
    end)
end

local function Browse(a, x, y, w, h, list)
    a:Panel(x,y,w,h,"Join a friend’s contest","group")
    a:Button(x+w-187,y+9,163,39,"Look again",function() ns.Sync:SendHello(true) end)
    if #list == 0 then
        a:Empty("No contests found yet. Online friends and guildmates can invite you, or you can create a contest.",
            x+90,y+70,w-180,h-183)
        a:Button(x+w/2-125,y+h/2+26,250,49,"Create a contest",function()
            Page.state.mode = "create"
            ns.MainWindow:Refresh()
        end)
    end
    local pending = ns.Lobby:PendingJoin()
    a:List(Page.state,"joinOffset",x+16,y+63,w-32,h-80,164,#list,function(i,ry,width)
        local entry, cx = list[i], x+30
        local contest = entry.contest
        a:Text(cx,ry,width-30,41,contest.name,24,C.gold)
        local by = entry.invitedBy and ("Invited by "..entry.invitedBy.."   ·   ") or ""
        a:Text(cx,ry+41,width-30,55,by..W.DescribeContest(contest),18,C.white,"LEFT",true)
        if pending and pending.id == contest.id then
            a:Text(cx,ry+102,width-30,42,"Asking "..contest.host.." for a seat…",19,C.light)
        else
            local solo = ns.Teams:IsSolo(contest)
            local bw = math.min(305,(width-28)/math.max(1,#contest.teams))
            for j=1,math.max(1,#contest.teams) do
                local team = not solo and j or nil
                local size = ns.Teams:Size(contest,team)
                local label = (solo and "Join" or contest.teams[j].name).."  ("..size.."/"..contest.cap..")"
                a:Button(cx+(j-1)*bw,ry+103,bw-6,44,label,
                    size < contest.cap and function() Join(contest,team) end or nil, label)
            end
        end
    end)
end

function Page:Render(a, contest)
    self.boxes = self.boxes or {}
    local s = self.state
    self.teamSelector = nil
    local active = InContest()
    local used = 0
    if active then
        ns.Dashboard:Render(a,contest)
    else
        local list = ns.Lobby:Joinable()
        s.form = s.form or NewForm()
        local mode = s.mode or (#list > 0 and "browse" or "create")
        a:Sidebar("Contest")
        for _,item in ipairs({{"browse","Join contest","group"},{"create","Create contest","flag"}}) do
            local label = item[1]=="browse" and #list>0 and ("Join contest ("..#list..")") or item[2]
            a:Option(label,item[3],mode==item[1],function() s.mode=item[1] ns.MainWindow:Refresh() end)
        end
        a:Art(296,0,a.w-296,144,"Panels",12,15,1524,186,-5)
        a:Text(320,28,a.w-344,50,"Compete with friends",38,C.gold,"CENTER")
        a:Text(320,80,a.w-344,37,"Play in teams, face the opposing faction or race individually.",21,C.white,"CENTER")
        if mode == "create" then
            used = 1 + (s.form.format == "teams" and s.form.teamCount or 0)
            Create(a,s.form,296,155,a.w-296,a.h-155)
        else
            Browse(a,296,155,a.w-296,a.h-155,list)
        end
    end
    for i=used+1,#self.boxes do self.boxes[i]:Hide() end
end

ns.MainWindow:RegisterPage(Page)
