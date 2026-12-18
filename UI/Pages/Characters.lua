-- UI/Pages/Characters.lua
-- Inspect one character above the standings. Filtering changes the rows, never the contest totals.
local _, ns = ...
local A, Util = ns.Atlas, ns.Util
local C, Num = A.C, Util.FormatNumber
local Page = { key="characters", title="Characters", order=20,
    state={ team="all", showDead=true, breakdown=true, grouped=true, sort="points", offsets={} } }
local categories = { {"level","Level"}, {"achievements","Achievements"}, {"bounties","Bounties"}, {"feats","Feats"} }

local function Class(char)
    return char.class and char.class:lower():gsub("^%l",string.upper) or "Unknown"
end

local function Profile(a, entry, x, w)
    a:Panel(x,0,w,190)
    if not entry then
        a:Empty("Select a character to see their points here.",x,0,w,190)
        return
    end
    local char, b = entry.char, entry.score
    local tx, endX = x+186,x+w-523
    a:Portrait(char,x+24,21,143)
    a:Icon("badge",x+119,124,54,54,4)
    a:Text(x+124,129,44,44,char.level or "?",24,C.gold,"CENTER")
    a:Text(tx,10,endX-tx-15,45,char.name or "?",32,C.gold)
    local who = entry.team and ns.Teams:Colored(entry.team).."   ·   " or ""
    a:Text(tx,55,endX-tx-15,32,who..char.owner,21,C.white)
    a:Icon(char.class,tx,92,34)
    local race = char.race=="NightElf" and "Night Elf" or char.race=="Scourge" and "Undead" or char.race or ""
    a:Text(tx+40,90,endX-tx-163,37,race.." "..Class(char),20)
    a:Icon(char.isDead and "skull" or "alive",endX-115,95,26)
    a:Text(endX-82,90,75,37,char.isDead and "Dead" or "Alive",21,char.isDead and C.red or C.green)
    local note = not b and "Excluded by faction rule" or char.isDead and
        ("Died at level "..(char.diedLevel or char.level or "?").."  ·  "..Util.FormatDay(char.diedAt)) or nil
    if note then a:Text(tx,133,endX-tx-12,36,note,18,C.red) end
    a:Fill(endX,20,1,150,C.line)
    a:Fill(endX+218,20,1,150,C.line)
    a:Text(endX+10,23,198,33,"Total Points",22,C.white,"CENTER")
    a:Text(endX+10,57,198,51,b and Num(b.total) or "–",42,C.gold,"CENTER")
    a:Button(endX+16,119,186,43,"Achievements",function() A.OpenAchievements(entry.guid) end)
    for i,category in ipairs(categories) do
        local ry = 16+(i-1)*31
        a:Text(endX+243,ry,159,30,category[2],19)
        a:Text(endX+407,ry,88,30,b and Num(b[category[1]]) or "–",20,C.white,"RIGHT")
        a:Fill(endX+236,ry+30,261,1,C.line)
    end
    a:Icon("skull",endX+240,143,25)
    a:Text(endX+271,140,143,30,"Points lost",19,C.muted)
    a:Text(endX+410,140,85,30,b and Num(b.lost) or "–",20,b and b.lost>0 and C.red or C.white,"RIGHT")
end

local function Compare(mode)
    return function(a,b)
        local ac, bc = a.char, b.char
        if mode=="status" and (not ac.isDead)~=(not bc.isDead) then return not ac.isDead end
        if mode=="level" and (ac.level or 0)~=(bc.level or 0) then return (ac.level or 0)>(bc.level or 0) end
        if mode~="name" and a.points~=b.points then return a.points>b.points end
        local an,bn = (ac.name or ""):lower(),(bc.name or ""):lower()
        if an~=bn then return an<bn end
        return a.guid<b.guid
    end
end

local function Change(key,value)
    local s = Page.state
    s[key]=value
    s.offsets={}
    s.reveal=true
    ns.MainWindow:Refresh()
end

local function Sidebar(a, s, counts, order)
    a:Sidebar("Characters")
    Page.filters = { all=a:Option("All Characters","person",s.team=="all",function() Change("team","all") end) }
    for _,i in ipairs(order) do
        local team = ns.Teams:Name(i)
        Page.filters[i] = a:Option(team.." ("..counts[i]..")",A.Team(i),s.team==i,function()
            Change("team",i)
        end,team.."  ·  "..counts[i].." characters",#order>2 and 49 or 60)
    end
    a:Subheading("View Options")
    Page.deadToggle = a:Toggle("Show dead characters",s.showDead,function() Change("showDead",not s.showDead) end)
    Page.breakdownToggle = a:Toggle("Point breakdown",s.breakdown,function() Change("breakdown",not s.breakdown) end)
    if #order>1 and s.team=="all" then
        Page.groupToggle = a:Toggle("Group by team",s.grouped,function() Change("grouped",not s.grouped) end)
    end
    a:Subheading("Sort by")
    Page.sortButtons = {}
    for _,mode in ipairs({"points","level","name","status"}) do
        Page.sortButtons[mode]=a:Toggle(mode:gsub("^%l",string.upper),s.sort==mode,function() Change("sort",mode) end,true)
    end
end

-- Use the same widths for column headers and every team, even when only one section scrolls.
local function Line(a,s,x,y,w,entry,i)
    local char = entry and entry.char
    local b = entry and entry.score
    local h = char and 34 or 45
    local function Cell(width, label, value, sort, align, color, icon)
        local pad = icon and 32 or 6
        local active = not char and s.sort==sort
        if icon then a:Icon(icon,x+4,y+5,24) end
        a:Text(x+pad,y,width-pad-(active and 23 or 6),h,char and value or label,
            char and 20 or 18,color or C.white,align or "CENTER")
        if not char then
            a:Fill(x,y+7,1,h-14,C.line)
            if active then
                local flip = sort=="name" or sort=="status"
                a:Art(x+width-22,y+15,17,15,"Icons",382,flip and 1181 or 1006,585,flip and 1006 or 1181,3)
            end
            if sort then a:Hit(x,y,width,h,function() Change("sort",sort) end,"Sort by "..sort) end
        end
        x=x+width
    end
    -- Keep the name column generous without leaving all extra width there in a wide window.
    local extra = math.max(0, w-1044)*.55
    local base = s.breakdown and 1+extra/810 or 1.3+extra/322
    Cell(45,"#",i)
    Cell(w-(s.breakdown and 855 or 704)-extra,"Character",char and Util.ClassColored(char.class,char.name or "?"),"name","LEFT")
    Cell(72*base,"Lvl",char and (char.level or "?"),"level")
    Cell(139*base,"Class",char and Class(char),nil,"LEFT",nil,char and char.class)
    Cell(111*base,"Status",char and (char.isDead and "Dead" or "Alive"),"status","LEFT",
        char and char.isDead and C.red or C.white,char and (char.isDead and "skull" or "alive"))
    if not s.breakdown then
        Cell(90,"Lost",b and Num(b.lost) or "–")
        Cell(150,"Total Pts",b and Num(b.total) or "–","points","CENTER",C.gold)
    else
        Cell(113*base,"Total Pts",b and Num(b.total) or "–","points","CENTER",C.light)
        Cell(97*base,"Level Pts",b and Num(b.level) or "–")
        Cell(97*base,"Achv Pts",b and Num(b.achievements) or "–")
        Cell(98*base,"Bounty",b and Num(b.bounties) or "–")
        Cell(83*base,"Feats",b and Num(b.feats) or "–")
    end
end

function Page:Render(a, contest)
    local s, standings = self.state, ns.Scoring.Standings()
    if s.team~="all" and not standings.teams[s.team] then s.team="all" end
    if not ns.Player:IsMember() then return a:JoinPrompt("Characters") end
    local order, counts, groups, byTeam = A.Order(), {}, {}, {}
    local function Add(team)
        local group={team=team,list={}}
        groups[#groups+1]=group
        byTeam[team or "all"]=group
    end
    local grouped = #order>0 and (s.grouped or s.team~="all")
    for _,i in ipairs(order) do
        counts[i]=0
        if grouped and (s.team=="all" or s.team==i) then Add(i) end
    end
    if not grouped then Add(nil) end
    local selected
    for _,entry in ipairs(A.Entries(standings,true)) do
        if entry.team then counts[entry.team]=counts[entry.team]+1 end
        if (s.team=="all" or entry.team==s.team) and (s.showDead or not entry.char.isDead) then
            local list = byTeam[grouped and entry.team or "all"].list
            list[#list+1]=entry
            if entry.guid==s.selected then selected=entry end
        end
    end
    local first
    for _,group in ipairs(groups) do
        table.sort(group.list,Compare(s.sort))
        first=first or group.list[1]
    end
    selected=selected or first
    s.selected=selected and selected.guid
    self.groups, self.selected = groups, selected
    Sidebar(a,s,counts,order)
    local x,w=296,a.w-296
    Profile(a,selected,x,w)
    a:Panel(x,199,w,a.h-199)
    Line(a,s,x+12,203,w-40)
    local gy, gh=249,(a.h-261)/#groups
    for _,group in ipairs(groups) do
        local team, list=group.team,group.list
        local head = team and 51 or 0
        if team then
            a:Band(x+6,gy,w-12,head,team)
            a:Text(x+65,gy,w-300,head,ns.Teams:Name(team).."  ("..#list..")",25,C.light)
            a:Text(x+w-220,gy,194,head,Num(standings.teams[team].points),26,C.light,"RIGHT")
        end
        local ry, height=gy+head, gh-head-2
        local key=team or "all"
        if s.reveal and selected then
            for i,e in ipairs(list) do
                if e==selected then s.offsets[key]=math.max(0,i-math.floor(height/34)) end
            end
        end
        group.rows={}
        group.viewport=a:List(s.offsets,key,x+10,ry,w-20,height,34,#list,function(i,top,_,slot)
            local e = list[i]
            if e==selected then a:Selected(x+7,top-1,w-29,36) end
            Line(a,s,x+12,top,w-40,e,i)
            local button = a:Hit(x+10,top,w-34,34,function()
                s.selected=e.guid
                ns.MainWindow:Refresh()
            end,A.CharacterTip(e).."\nClick to inspect.")
            button.guid=e.guid
            group.rows[slot]=button
        end)
        if #list==0 then
            a:Empty(s.showDead and "No characters yet." or "No living characters.",x,ry,w,height)
        end
        gy=gy+gh
    end
    s.reveal=false
end

ns.MainWindow:RegisterPage(Page)
