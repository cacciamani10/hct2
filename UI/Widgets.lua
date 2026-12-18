-- UI/Widgets.lua
-- Thin helpers over AceGUI so pages read as layout, not boilerplate.
local _, ns = ...

local AceGUI = LibStub("AceGUI-3.0")

local W = {}
ns.Widgets = W

W.COLORS = {
    gold = "ffd100",
    achievement = "ffd700",
    feat = "32cd32",
    bounty = "00bfff",
    done = "40ff40",
    muted = "808080",
    description = "c8c8c8",
    dead = "ff4040",
    white = "ffffff",
}

---------------------------------------------------------------------------------------------------
-- Batched layout. AceGUI lays a container out again after every child added, so building a page
-- child by child costs O(n^2). While a batch is open (MainWindow does this around every page draw),
-- containers made by these helpers start paused and are laid out once when the batch ends.
---------------------------------------------------------------------------------------------------

local batch

function W.BeginBatch()
    batch = {}
end

function W.EndBatch()
    local paused = batch or {}
    batch = nil
    for i = #paused, 1, -1 do paused[i]:ResumeLayout() end
    for i = #paused, 1, -1 do paused[i]:DoLayout() end -- innermost (created last) first
end

local function Batched(container)
    if batch then
        container:PauseLayout()
        batch[#batch + 1] = container
    end
    return container
end

function W.Label(parent, text, font)
    local label = AceGUI:Create("Label")
    label:SetFullWidth(true)
    label:SetText(text or "")
    if font then label:SetFontObject(font) end
    parent:AddChild(label)
    return label
end

function W.Heading(parent, text)
    local heading = AceGUI:Create("Heading")
    heading:SetFullWidth(true)
    heading:SetText(text or "")
    parent:AddChild(heading)
    return heading
end

function W.Spacer(parent)
    return W.Label(parent, " ")
end

-- A full-width row for buttons, dropdowns and checkboxes.
function W.Toolbar(parent)
    local group = Batched(AceGUI:Create("SimpleGroup"))
    group:SetLayout("Flow")
    group:SetFullWidth(true)
    parent:AddChild(group)
    return group
end

-- A scroll area that fills the rest of a Flow container. Pass a table to keep the scroll position
-- across redraws.
function W.ScrollArea(parent, status)
    local scroll = Batched(AceGUI:Create("ScrollFrame"))
    scroll:SetLayout("Flow")
    scroll:SetFullWidth(true)
    scroll:SetFullHeight(true)
    if status then scroll:SetStatusTable(status) end
    parent:AddChild(scroll)
    return scroll
end

function W.Section(parent, title)
    local group = Batched(AceGUI:Create("InlineGroup"))
    group:SetLayout("Flow")
    group:SetFullWidth(true)
    group:SetTitle(title or "")
    parent:AddChild(group)
    return group
end

-- Dropdown. `items` is { { value = v, text = t }, ... } in display order.
function W.Dropdown(parent, label, items, value, width, onChange)
    local list, order = {}, {}
    for i, item in ipairs(items) do
        list[item.value] = item.text
        order[i] = item.value
    end
    local dropdown = AceGUI:Create("Dropdown")
    dropdown:SetLabel(label)
    dropdown:SetList(list, order)
    dropdown:SetValue(value)
    dropdown:SetWidth(width or 200)
    dropdown:SetCallback("OnValueChanged", function(_, _, newValue)
        ns.SafeCall("dropdown " .. tostring(label), onChange, newValue)
    end)
    parent:AddChild(dropdown)
    return dropdown
end

function W.CheckBox(parent, label, value, onChange)
    local box = AceGUI:Create("CheckBox")
    box:SetLabel(label)
    box:SetValue(value)
    box:SetCallback("OnValueChanged", function(_, _, newValue)
        ns.SafeCall("checkbox " .. tostring(label), onChange, newValue)
    end)
    parent:AddChild(box)
    return box
end

function W.Button(parent, text, width, onClick, disabled)
    local button = AceGUI:Create("Button")
    button:SetText(text)
    if width then button:SetWidth(width) end
    button:SetDisabled(disabled == true)
    button:SetCallback("OnClick", function()
        ns.SafeCall("button " .. tostring(text), onClick)
    end)
    parent:AddChild(button)
    return button
end

-- A text box whose text is kept in state[key] as the player types, so a redraw doesn't lose it.
function W.EditBox(parent, label, state, key, width)
    local box = AceGUI:Create("EditBox")
    box:SetLabel(label)
    box:SetText(state[key] or "")
    box:DisableButton(true)
    if width then box:SetWidth(width) else box:SetFullWidth(true) end
    box:SetCallback("OnTextChanged", function(_, _, text) state[key] = text end)
    box:SetCallback("OnEnterPressed", function(widget, _, text)
        state[key] = text
        widget:ClearFocus()
    end)
    parent:AddChild(box)
    return box
end

-- "Created by X  -  3 teams of up to 4  -  either faction  -  waiting to start"
function W.DescribeContest(contest)
    local format, parts = ns.Teams:Format(contest), { "Created by " .. contest.host }
    if format == "solo" then
        parts[#parts + 1] = string.format("every player for themselves, up to %d players", contest.cap)
    elseif format == "factions" then
        parts[#parts + 1] = string.format("Alliance vs Horde, up to %d per side", contest.cap)
    else
        parts[#parts + 1] = string.format("%d teams of up to %d", #contest.teams, contest.cap)
    end
    if format ~= "factions" then
        parts[#parts + 1] = contest.faction and (contest.faction .. " characters only") or "either faction"
    end
    parts[#parts + 1] = contest.state == "lobby" and "waiting to start" or ("started " .. ns.Util.FormatDate(contest.startedAt))
    return table.concat(parts, "  -  ")
end

-- "Name" in class color, red and marked when dead.
function W.CharacterName(char)
    local name = char.name or "?"
    if char.isDead then
        return ns.Util.Colorize(W.COLORS.dead, name .. " (dead)")
    end
    return ns.Util.ClassColored(char.class, name)
end

-- Dropdown items for every known character, the local player's first.
function W.CharacterItems(includeAll)
    local items = {}
    if includeAll then items[1] = { value = "all", text = "All characters" } end
    local mine, others = {}, {}
    for guid, char in pairs(ns.Store:Characters()) do
        local entry = { value = guid, text = string.format("%s (%d)%s", char.name or "?", char.level or 0, char.isDead and " - dead" or "") }
        if char.owner == ns.Player.battleTag then mine[#mine + 1] = entry else others[#others + 1] = entry end
    end
    local function ByText(a, b) return a.text:lower() < b.text:lower() end
    table.sort(mine, ByText)
    table.sort(others, ByText)
    for _, e in ipairs(mine) do items[#items + 1] = e end
    for _, e in ipairs(others) do items[#items + 1] = e end
    return items
end
