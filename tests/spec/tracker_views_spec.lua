-- Interaction tests exercise the actual scripts attached to the custom controls.
local function Scene(opts)
    local w = T.World.New()
    local a = T.Client(w, { name="Ava", battleTag="Ava#1000", level=31, guild="Guild", class="DRUID", race="NightElf" })
    local b = T.Client(w, { name="Ben", battleTag="Ben#1001", level=24, guild="Guild", faction="Horde" })
    T.Contest(w,a,{{b,2}},opts)
    w:Advance(20)
    return a.ns, a, b, w
end

local function Click(button)
    T.truthy(button:IsShown(),"button visible")
    button:GetScript("OnClick")(button)
end

local function Hover(button)
    button:GetScript("OnEnter")(button)
    button:GetScript("OnLeave")(button)
end

T.describe("tracker views", {
    { "characters select, sort, group, filter and retain the full score after a death", function()
        local ns, a, b, world = Scene()
        b.state.dead=true
        b:Fire("PLAYER_DEAD")
        world:Advance(8)
        local win = ns.MainWindow
        win:Show("characters")
        local page = win.current
        T.eq(#page.groups,2)
        T.eq(page.groups[1].team,2,"named teams use consistent blue then red")
        Hover(page.groups[1].rows[1])
        Click(page.groups[2].rows[1])
        T.eq(page.selected.guid,a.state.guid)
        Click(page.sortButtons.level)
        T.eq(page.state.sort,"level")
        Click(page.groupToggle)
        T.eq(#page.groups,1)
        T.eq(page.groups[1].list[1].guid,a.state.guid)
        Click(page.breakdownToggle)
        T.falsy(page.state.breakdown)
        Click(page.filters[2])
        T.eq(page.selected.guid,b.state.guid)
        local score = ns.Scoring.Standings().teams[2].points
        Click(page.deadToggle)
        T.eq(page.selected,nil,"filtered selection clears")
        T.eq(#page.groups[1].list,0)
        T.eq(ns.Scoring.Standings().teams[2].points,score)
        Click(page.filters.all)
        T.eq(page.selected.guid,a.state.guid)
        Click(page.deadToggle)
        Click(page.sortButtons.status)
        T.eq(page.groups[1].list[1].guid,a.state.guid)
        Click(page.sortButtons.name)
        T.eq(page.groups[1].list[2].guid,b.state.guid)
    end },

    { "wheel, slider and selection are independent for each team and survive live refresh", function()
        local ns,a,b=Scene()
        for i=1,26 do
            ns.Store:EnsureCharacter("Player-1-"..i,a.state.battleTag,{ name="Alt "..i, class="MAGE",race="Human",level=i })
        end
        local win=ns.MainWindow
        win:Show("characters")
        local page=win.current
        local function Row() return page.groups[2].rows[1] end
        Row():GetScript("OnMouseWheel")(Row(),-1)
        T.truthy(page.state.offsets[1]>0)
        T.eq(page.state.offsets[2],0)
        local slider=page.ui.pools.slider.items[1]
        slider:GetScript("OnValueChanged")(slider,9)
        T.eq(page.state.offsets[1],9)
        local guid=Row().guid
        Click(Row())
        win:Refresh({{kind="character",key=b.state.guid}})
        T.eq(page.selected.guid,guid)
        T.eq(Row().guid,guid)
        Row():GetScript("OnMouseWheel")(Row(),-100)
        T.eq(page.state.offsets[1],#page.groups[2].list-page.groups[2].viewport.visible)
        Click(page.filters[2])
        T.falsy(slider:IsShown(),"unused slider retired")
    end },

    { "scope selectors, categories and pages show the same underlying character", function()
        local ns,a,b=Scene()
        local win=ns.MainWindow
        win:Show("achievements")
        local p=win.current
        T.truthy(p.report.included[a.state.guid] and p.report.included[b.state.guid])
        T.eq(p.report.points,ns.Scoring.Standings().totals.achievements)
        Click(p.selector)
        Click(p.selector.menu.rows[2])
        T.eq(p.state.character,a.state.guid)
        T.falsy(p.report.included[b.state.guid])
        Click(p.menu.category)
        Click(p.categorySelector)
        Click(p.categorySelector.menu.rows[2])
        T.eq(p.state.category,"level")
        for _,section in ipairs({"feat","bounty","recent","overview"}) do
            Click(p.menu[section])
            T.eq(p.state.section,section)
        end
        Click(win.tabs[5])
        T.eq(win.current.key,"rules")
        local rules=win.current
        for _,key in ipairs({"level","achievement","bounty","feat","death","settings","overview"}) do
            Click(rules.menu[key])
            T.eq(rules.state.section,key)
        end
        Click(win.tabs[4])
        T.eq(p.state.character,a.state.guid)
    end },

    { "empty states, the lobby form, and a four-team window resize", function()
        local w=T.World.New()
        local a=T.Client(w,{name="Ava",battleTag="Ava#1000"})
        local win=a.ns.MainWindow
        for _,key in ipairs({"teams","characters","achievements","rules","contest"}) do win:Show(key) end
        local p=win.current
        p.state.form.teamCount=4
        win:Refresh()
        T.eq(#p.boxes,5)
        p.boxes[2]:SetText("Fire")
        p.boxes[2]:GetScript("OnTextChanged")(p.boxes[2])
        T.eq(p.teamSelector.text:GetText(),"Fire")
        T.truthy(a.ns.Lobby:Create(p.CreateOptions(p.state.form)))
        win:Refresh()
        T.falsy(p.boxes[1]:IsShown())
        Click(a.ns.Dashboard.cards.list[3])
        T.eq(win.current.key,"teams")
        for _,mode in ipairs({"switch","progress","invites","overview"}) do
            win.current.state.section=mode
            win:Refresh()
        end
        for _,size in ipairs({{860,580},{1140,600},{890,950}}) do
            win.frame.GetWidth=function() return size[1] end
            win.frame.GetHeight=function() return size[2] end
            win.frame:GetScript("OnSizeChanged")(win.frame)
            win:OnUpdate(.1)
            for _,tab in ipairs(win.pages) do
                win:Show(tab.key)
                T.truthy(win.w>=1379 and win.h>=777)
                T.truthy(win.view:IsShown())
                T.eq(win.current,tab)
            end
        end
        win:Show("characters")
        T.eq(#win.current.groups,4)
        T.truthy(win.current.ui.menuY<win.h-20,"last filter fits above parchment edge")
    end },

    { "excluded characters remain inspectable without contributing points", function()
        local ns,a,b=Scene({faction="Alliance"})
        local char=ns.Store:EnsureCharacter("Player-1-Z",a.state.battleTag,
            {name="Outsider",race="Orc",class="ROGUE",level=41,faction="Horde"})
        local win=ns.MainWindow
        win:Show("characters")
        Click(win.current.filters[1])
        local group=win.current.groups[1]
        Click(group.rows[#group.rows])
        T.eq(win.current.selected.guid,char.guid)
        T.falsy(win.current.selected.score)
        T.truthy(ns.Atlas.CharacterTip(win.current.selected):find("Excluded",1,true))
        ns.Atlas.OpenAchievements(char.guid)
        T.eq(win.current.state.character,char.guid)
        T.eq(win.current.state.section,"category")
        Click(win.current.menu.overview)
        T.eq(win.current.report.points,0)
    end },
})