-- UI/Pages/Teams.lua
-- Team scores, rosters, and lobby actions. One row per player, including players without characters.
local _, ns = ...
local A, Util = ns.Atlas, ns.Util
local C, Num = A.C, Util.FormatNumber
local Page = { key="teams", title="Teams", order=10 }
function Page:Title() return ns.Teams:IsSolo() and "Players" or "Teams" end

local function Roster(a, contest, standings, best, index, x, y, w, h)
    local tags = index and standings.teams[index].members or standings.ranking
    local name = index and ns.Teams:Name(index) or "Players"
    a:Panel(x,y,w,h)
    if index then
        a:Band(x+3,y+3,w-6,57,index)
    else
        a:Icon("crown",x+17,y+11,39)
    end
    a:Text(x+68,y+4,w-191,53,name,26,C.light)
    a:Text(x+w-119,y+4,92,53,#tags.." / "..contest.cap,21,C.white,"RIGHT")
    local tx = x+15
    local function Row(ry, width, tag)
        local user = tag and standings.users[tag]
        local top = tag and best[tag]
        local char = top and top.char
        local tw = width-238
        local color = user and C.white or C.muted
        if user then
            local notes = tag == contest.host and "  (creator)" or ""
            if tag == ns.Player.battleTag then notes = notes.."  (you)" end
            local tip = tag..notes.."\n"..Num(user.points).." points across "..user.characters.." characters"
            if char then
                a:Icon(char.class,tx+3,ry+4,27)
                tip = tip.."\nTop character: "..(char.name or "?").."\nClick to inspect this character."
            else
                a:Icon("person",tx+3,ry+5,25)
            end
            local who = tag:match("^[^#]+") or tag
            local label = char and Util.ClassColored(char.class,char.name or "?") or who
            if user.characters>1 then
                label = who.."  ("..user.characters.." chars)"
            elseif width > 650 and char and who~=char.name then
                label = who.."   ·   "..label
            end
            a:Text(tx+37,ry,tw-42,35,label,20)
            if tag == ns.Player.battleTag then a:Fill(tx-3,ry+2,3,31,C.gold) end
            a:Hit(tx,ry,width,35,top and function()
                local state = ns.MainWindow:GetPage("characters").state
                state.selected, state.team, state.showDead = top.guid, index or "all", true
                state.reveal = true
                ns.MainWindow:Show("characters")
            end or nil,tip)
        else
            a:Text(tx+5,ry,tw-5,35,"Player / character",18,color)
        end
        a:Text(tx+tw,ry,52,35,user and (char and char.level or "–") or "Lvl",18,color,"CENTER")
        local fallen = char and user.alive==0
        local status = user and (not char and "No data" or fallen and "Fallen" or "Alive") or "Status"
        if user and user.characters>1 then status=user.alive.." alive" end
        if char then a:Icon(fallen and "skull" or "alive",tx+tw+58,ry+7,21) end
        a:Text(tx+tw+83,ry,79,35,status,18,fallen and C.red or color)
        a:Text(tx+width-77,ry,70,35,user and Num(user.points) or "Points",19,color,"RIGHT")
    end
    local list = a:List(Page.state,"roster"..(index or 0),tx,y+98,w-30,h-116,35,#tags,function(i,ry,width)
        Row(ry,width,tags[i])
    end)
    Row(y+60,w-30-(#tags > list.visible and 15 or 0))
    a:Fill(tx,y+95,w-30,1,C.line)
    if #tags == 0 then a:Empty("No players yet",x,y+95,w,h-100) end
end

local function Overview(a,contest,s,x,w)
    local solo = ns.Teams:IsSolo()
    local best = {}
    for _,e in ipairs(A.Entries(s)) do best[e.char.owner] = best[e.char.owner] or e end
    if solo then return Roster(a,contest,s,best,nil,x,0,w,a.h) end
    a:Scores(x,0,w,121,s)
    local order, total = A.Order(), s.totals.points
    local pos = x+6
    a:Art(x,125,w,40,"Panels",12,964,1524,1006,-4)
    a:Fill(x+5,129,w-10,32,{.04,.03,.03},-3)
    for _,i in ipairs(order) do
        local _, color = A.Team(i)
        local part = total > 0 and s.teams[i].points/total or 1/#order
        local width = (w-12)*part
        if width > 1 then
            local bar=a:Art(pos,130,width-1,28,"Panels",55,970,1480,1000,-2)
            bar:SetDesaturated(true)
            bar:SetVertexColor(color[1]*.85,color[2]*.85,color[3]*.85,1)
            a:Fill(pos,130,width-1,2,color,-1)
            if width > 72 and total > 0 then
                a:Text(pos,130,width,28,string.format("%.1f%%",100*part),19,C.white,"CENTER")
            end
        end
        pos = pos+width
    end
    if total == 0 then a:Text(x,130,w,28,"No points scored yet",18,C.white,"CENTER") end
    local height = #order > 2 and (a.h-184)/2 or a.h-172
    local width = (w-10)/2
    for n,i in ipairs(order) do
        local bx, by = x+((n-1)%2)*(width+10), 172+math.floor((n-1)/2)*(height+11)
        Roster(a,contest,s,best,i,bx,by,n==3 and #order==3 and w or width,height)
    end
end

local stats = {
    {"level","Level points","level"}, {"achievements","Achievements","trophy"}, {"bounties","Bounties","bounty"},
    {"feats","Feats","star"}, {"deaths","Deaths","skull"}, {"lost","Points lost","death"},
}
local function Progress(a,contest,s,x,w)
    local sums, order = {}, A.Order()
    for _,i in ipairs(order) do sums[i]={level=0,achievements=0,bounties=0,feats=0,deaths=0,lost=0} end
    for _,e in ipairs(A.Entries(s)) do
        local sum = sums[e.team]
        for key in pairs(sum) do sum[key] = sum[key]+(e.score[key] or 0) end
        if e.char.isDead then sum.deaths=sum.deaths+1 end
    end
    a:Panel(x,0,w,a.h,"Team progress","chart")
    local cw = (w-290)/#order
    for j,i in ipairs(order) do
        local cx = x+270+(j-1)*cw
        local icon,color = A.Team(i)
        a:Icon(icon,cx+cw/2-25,68,50,57)
        a:Text(cx+6,126,cw-12,38,ns.Teams:Name(i),22,color,"CENTER")
    end
    for k,item in ipairs(stats) do
        local ry = 177+(k-1)*90
        a:Fill(x+20,ry,w-40,1,C.line)
        a:Icon(item[3],x+27,ry+22,42)
        a:Text(x+83,ry,179,86,item[2],22,C.light)
        for j,i in ipairs(order) do
            local cx = x+270+(j-1)*cw
            local value = sums[i][item[1]]
            a:Text(cx,ry+6,cw,42,Num(value),25,C.white,"CENTER")
            a:Progress(cx+15,ry+52,cw-30,15,value,s.totals[item[1]])
        end
    end
end

local function Switch(a, contest, x, w)
    a:Panel(x,0,w,a.h,"Switch teams","group")
    local mine, pending = ns.Teams:ForBattleTag(ns.Player.battleTag), ns.Lobby:PendingJoin()
    a:Text(x+30,65,w-60,51,"You can change sides until the contest starts.",21,C.muted)
    for n,i in ipairs(A.Order()) do
        local size, y = ns.Teams:Size(contest,i), 137+(n-1)*121
        a:Band(x+21,y,w-42,104,i)
        a:Text(x+137,y+7,w-416,47,ns.Teams:Name(i),28,C.light)
        a:Text(x+137,y+50,w-416,42,size.." / "..contest.cap.." players",20)
        local label = i==mine and "Your team" or pending and pending.id==contest.id and pending.team==i and "Requested"
            or size>=contest.cap and "Full"
        if label then
            a:Text(x+w-244,y+24,201,56,label,21,C.white,"CENTER")
        else
            a:Button(x+w-244,y+24,201,56,"Switch team",function()
                local ok, reason = ns.Lobby:RequestJoin(contest,i)
                if not ok then ns.Print("Couldn't switch: %s.",reason) end
                ns.MainWindow:Refresh()
            end)
        end
    end
end

local function Invites(a, x, w)
    local list = ns.Lobby:Invitable()
    a:Panel(x,0,w,a.h,"Invite friends","mail")
    if #list == 0 then a:Empty("No Battle.net friends available to invite right now.",x,60,w,a.h-74) end
    a:List(Page.state,"inviteOffset",x+21,65,w-42,a.h-83,64,#list,function(i,y,width)
        local entry = list[i]
        a:Text(x+37,y,width*.38,64,entry.battleTag,22,C.light)
        a:Text(x+42+width*.38,y,width*.34,64,entry.character or "",20)
        if entry.hasAddon then
            a:Button(x+width-182,y+9,193,46,entry.invited and "Invite again" or "Invite",function()
                local ok, reason = ns.Lobby:Invite(entry.battleTag)
                if not ok then ns.Print("Couldn't invite: %s.",reason) end
                ns.MainWindow:Refresh()
            end)
        else
            a:Text(x+width-211,y,220,64,"Add-on not detected",18,C.muted,"RIGHT")
        end
    end)
end

function Page:Render(a, contest)
    if not ns.Player:IsMember() then return a:JoinPrompt(self:Title()) end
    local solo = ns.Teams:IsSolo()
    local state = self.state
    local canSwitch = not solo and contest.state == "lobby"
    if not state.section or (state.section=="switch" and not canSwitch) or (state.section=="progress" and solo) then
        state.section = "overview"
    end
    a:Sidebar(self:Title())
    local function Menu(id,label,icon)
        a:Option(label,icon,state.section==id,function() state.section=id ns.MainWindow:Refresh() end)
    end
    Menu("overview","Overview","flag")
    if not solo then Menu("progress","Team progress","chart") end
    if canSwitch then Menu("switch","Switch teams","group") end
    Menu("invites","Invite friends","mail")
    a:Subheading("Contest")
    local host = ns.Lobby:IsHost()
    if host and contest.state=="lobby" then
        a:Option("Start contest","swords",false,function() StaticPopup_Show("HCT_CONFIRM_START",contest.name) end)
    end
    if not host or Util.Count(contest.members)<=1 then
        a:Option("Leave contest","scroll",false,function() StaticPopup_Show("HCT_CONFIRM_LEAVE",contest.name) end)
    else
        a:Text(31,a.menuY+6,222,77,"Stay online so new players can join.",19,C.ink,"LEFT",true)
    end
    local s, x, w = ns.Scoring.Standings(), 296, a.w-296
    if state.section=="invites" then Invites(a,x,w)
    elseif state.section=="switch" then Switch(a,contest,x,w)
    elseif state.section=="progress" then Progress(a,contest,s,x,w)
    else Overview(a,contest,s,x,w) end
end

StaticPopupDialogs.HCT_CONFIRM_START = {
    text = "Start \"%s\" now?\n\nPlayers can't switch teams afterwards, but can still join while there's room.",
    button1 = "Start",
    button2 = CANCEL,
    OnAccept = function() ns.Lobby:Start() end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
}

StaticPopupDialogs.HCT_CONFIRM_LEAVE = {
    text = "Leave \"%s\"?\n\nYour points stop counting.",
    button1 = "Leave",
    button2 = CANCEL,
    OnAccept = function()
        local ok, reason = ns.Lobby:Leave()
        if not ok then ns.Print("Couldn't leave: %s.", reason) end
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
}

ns.MainWindow:RegisterPage(Page)

