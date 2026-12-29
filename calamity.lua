-- core: lifecycle, config, packets, entities
local env = (type(getgenv) == "function") and getgenv() or _G
if env.TitanHub then env.TitanHub.unload() end
if env.Calamity then env.Calamity.unload() end

local C = { running = true, cleanup = {}, values = {} }
local function svc(n) return game:GetService(n) end
local Players, RS, Http, Tags = svc("Players"), svc("ReplicatedStorage"), svc("HttpService"), svc("CollectionService")
C.me = Players.LocalPlayer
C.GAME_PLACE, C.MENU_PLACE = 92364864530407, 113191753203169 -- paired in Titan sources
local PACKET_INPUT = 0x03 -- captured on PlaceVersion 1341
local CFG = "calamity_config.json"

function C.give(x) C.cleanup[#C.cleanup + 1] = x return x end
function C.connect(sig, fn) return C.give(sig:Connect(fn)) end
function C.loop(interval, step)
    C.give(task.spawn(function()
        while C.running do
            local ok, err = pcall(step)
            if not ok then warn("[calamity] " .. tostring(err)) end
            task.wait(interval)
        end
    end))
end

if type(isfile) == "function" and isfile(CFG) then
    local ok, data = pcall(function() return Http:JSONDecode(readfile(CFG)) end)
    if ok and type(data) == "table" then C.values = data end
end
local pending = false
function C.set(id, v)
    C.values[id] = v
    if pending or type(writefile) ~= "function" then return end
    pending = true
    task.delay(1, function()
        pending = false
        pcall(writefile, CFG, Http:JSONEncode(C.values))
    end)
end

function C.parts()
    local c = C.me.Character
    local h = c and c:FindFirstChildOfClass("Humanoid")
    local r = c and c:FindFirstChild("HumanoidRootPart")
    if h and r and h.Health > 0 then return c, h, r end
end
function C.attr(name)
    local v = C.me:GetAttribute(name)
    if v == nil and C.me.Character then v = C.me.Character:GetAttribute(name) end
    return v
end

local function inputBytes(name, down, value)
    local head = string.char(PACKET_INPUT, #name) .. name .. string.char(down and 1 or 0)
    if value == nil then return head .. "\28\0" end
    if type(value) == "string" then return head .. "\11" .. string.char(#value) .. value end
    return head .. "\22" .. string.pack("<fff", value.X, value.Y, value.Z)
end
function C.send(name, down, value)
    local n = RS:FindFirstChild("Networking")
    n = n and n:FindFirstChild("Networker")
    n = n and n:FindFirstChild("RemoteEvent")
    if n then pcall(function() n:FireServer(buffer.fromstring(inputBytes(name, down, value))) end) end
end

function C.hostile(m)
    for _, a in ipairs({ "Curse", "CurseGrade", "CurseUserGrade", "Boss", "BossId" }) do
        local v = m:GetAttribute(a)
        if v ~= nil and v ~= false then return true end
    end
    return false
end
function C.entities()
    local out = {}
    for _, m in ipairs(Tags:GetTagged("Entity")) do
        if m:IsA("Model") and m ~= C.me.Character and m:IsDescendantOf(workspace) then
            local r, h = m:FindFirstChild("HumanoidRootPart"), m:FindFirstChildOfClass("Humanoid")
            if r and h and h.Health > 0 then
                out[#out + 1] = { model = m, root = r, player = Players:GetPlayerFromCharacter(m) }
            end
        end
    end
    return out
end

function C.unload()
    if not C.running then return end
    C.running = false
    for i = #C.cleanup, 1, -1 do
        local x = C.cleanup[i]
        local k = typeof(x)
        if k == "RBXScriptConnection" then x:Disconnect()
        elseif k == "Instance" then x:Destroy()
        elseif k == "thread" then pcall(task.cancel, x)
        else pcall(x) end
    end
    env.Calamity = nil
end
env.Calamity = C

-- ui: window, sidebar, two-column cards
-- ui: compact window, collapsible sidebar, two columns of cards, floating map
local UIS = game:GetService("UserInputService")
local rgb = Color3.fromRGB
local BG, SIDE, CARD, FIELD = rgb(15, 15, 16), rgb(17, 17, 18), rgb(22, 22, 24), rgb(31, 31, 34)
local TEXT, DIM, ACCENT = rgb(240, 240, 242), rgb(132, 132, 140), rgb(235, 235, 240)
local HOT = rgb(214, 58, 82)
local W, H, SIDE_W = 600, 420, 140
local UI = { pages = {}, toggles = {} }
local Tween = game:GetService("TweenService")
local function tween(o, p) Tween:Create(o, TweenInfo.new(0.14, Enum.EasingStyle.Quad), p):Play() end

local function new(class, props, parent)
    local o = Instance.new(class)
    for k, v in pairs(props) do o[k] = v end
    o.Parent = parent
    return o
end
local function round(o, r) new("UICorner", { CornerRadius = UDim.new(0, r or 8) }, o) return o end
local function text(parent, str, props)
    local p = { BackgroundTransparency = 1, Text = str, TextColor3 = TEXT, Font = Enum.Font.GothamMedium,
        TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, 0, 0, 18) }
    for k, v in pairs(props or {}) do p[k] = v end
    return new("TextLabel", p, parent)
end
local function btn(parent, str, props)
    local p = { Text = str, TextColor3 = TEXT, Font = Enum.Font.GothamMedium, TextSize = 12,
        BackgroundColor3 = FIELD, AutoButtonColor = true, Size = UDim2.new(1, 0, 0, 26), BorderSizePixel = 0 }
    for k, v in pairs(props or {}) do p[k] = v end
    return round(new("TextButton", p, parent), 6)
end
-- game element: skill icons from the game's own SkillBook
local book = {}
pcall(function() book = require(game:GetService("ReplicatedStorage").Titan.SkillBook).Pages or {} end)
local icons = {}
for _, page in pairs(book) do if type(page) == "table" and type(page.Icon) == "string" and page.Icon ~= "" then icons[#icons + 1] = page.Icon end end
table.sort(icons)
local function stack(o, gap) new("UIListLayout", { Padding = UDim.new(0, gap), SortOrder = Enum.SortOrder.LayoutOrder }, o) end
local function isPress(i) return i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1 end

local gui = C.give(new("ScreenGui", { Name = "Calamity", ResetOnSpawn = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, IgnoreGuiInset = true },
    (type(gethui) == "function" and gethui()) or C.me:WaitForChild("PlayerGui")))

local function draggable(handle, target)
    local drag, from, base
    handle.InputBegan:Connect(function(i)
        if isPress(i) then drag, from, base = i, i.Position, target.Position end
    end)
    C.connect(UIS.InputChanged, function(i)
        if drag and (i == drag or i.UserInputType == Enum.UserInputType.MouseMovement) then
            local d = i.Position - from
            target.Position = UDim2.new(base.X.Scale, base.X.Offset + d.X, base.Y.Scale, base.Y.Offset + d.Y)
        end
    end)
    C.connect(UIS.InputEnded, function(i) if i == drag then drag = nil end end)
end

local win = round(new("Frame", { Size = UDim2.fromOffset(W, H), Position = UDim2.fromScale(0.5, 0.5),
    AnchorPoint = Vector2.new(0.5, 0.5), BackgroundColor3 = BG, BorderSizePixel = 0 }, gui), 10)
local scale = new("UIScale", {}, win)
local function fit()
    local vp = workspace.CurrentCamera.ViewportSize
    scale.Scale = math.min(1, (vp.X - 40) / W, (vp.Y - 24) / H)
end
fit()
C.connect(workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"), fit)
local openBtn = btn(gui, "C", { Size = UDim2.fromOffset(38, 38), Position = UDim2.new(0, 10, 0.3, 0), TextSize = 17, TextColor3 = HOT })
openBtn.Activated:Connect(function() win.Visible = not win.Visible end)

local side = round(new("Frame", { Size = UDim2.new(0, SIDE_W, 1, 0), BackgroundColor3 = SIDE, BorderSizePixel = 0 }, win), 10)
text(side, "CALAMITY", { Position = UDim2.fromOffset(14, 8), Font = Enum.Font.GothamBold, TextSize = 14 })
text(side, "v2.0", { Position = UDim2.fromOffset(14, 24), TextSize = 10, TextColor3 = DIM })
local nav = new("ScrollingFrame", { Position = UDim2.fromOffset(4, 48), Size = UDim2.new(1, -8, 1, -96), BorderSizePixel = 0,
    BackgroundTransparency = 1, ScrollBarThickness = 2, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y }, side)
stack(nav, 2)
local face = round(new("ImageLabel", { Position = UDim2.new(0, 10, 1, -40), Size = UDim2.fromOffset(30, 30), BackgroundColor3 = FIELD }, side), 15)
task.spawn(function()
    local ok, img = pcall(function()
        return game:GetService("Players"):GetUserThumbnailAsync(C.me.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size100x100)
    end)
    if ok and C.running then face.Image = img end
end)
text(side, C.me.DisplayName, { Position = UDim2.new(0, 46, 1, -34), Size = UDim2.new(1, -50, 0, 18), TextTruncate = Enum.TextTruncate.AtEnd })

local main = new("Frame", { Position = UDim2.fromOffset(SIDE_W, 0), Size = UDim2.new(1, -SIDE_W, 1, 0), BackgroundTransparency = 1 }, win)
local top = new("Frame", { Size = UDim2.new(1, 0, 0, 38), BackgroundTransparency = 1, Active = true }, main)
local burger = btn(top, "=", { Size = UDim2.fromOffset(22, 22), Position = UDim2.fromOffset(6, 8), BackgroundTransparency = 1 })
burger.Activated:Connect(function()
    side.Visible = not side.Visible
    local x = side.Visible and SIDE_W or 0
    main.Position, main.Size = UDim2.fromOffset(x, 0), UDim2.new(1, -x, 1, 0)
end)
local crumb = text(top, "", { Position = UDim2.fromOffset(32, 10), Size = UDim2.fromOffset(150, 18), Font = Enum.Font.GothamBold })
local pill = round(new("Frame", { Position = UDim2.new(0.5, -52, 0, 7), Size = UDim2.fromOffset(130, 24), BackgroundColor3 = CARD, BorderSizePixel = 0 }, top), 12)
UI.water = text(pill, "", { Size = UDim2.fromScale(1, 1), TextSize = 11, TextColor3 = DIM, TextXAlignment = Enum.TextXAlignment.Center })
UI.pill = pill
local search = round(new("TextBox", { Position = UDim2.new(1, -112, 0, 7), Size = UDim2.fromOffset(104, 24), BackgroundColor3 = CARD,
    Text = "", PlaceholderText = "search...", TextColor3 = TEXT, PlaceholderColor3 = DIM, Font = Enum.Font.Gotham, TextSize = 11, ClearTextOnFocus = false }, top), 6)
draggable(top, win)

local current
local function filter()
    local q = string.lower(search.Text)
    for _, card in ipairs(current and current.cards or {}) do
        card.frame.Visible = q == "" or string.find(card.words, q, 1, true) ~= nil
    end
end
search:GetPropertyChangedSignal("Text"):Connect(filter)

-- top-down radar: you are white, players blue, hostiles red
local function radar(f, halfX, halfY)
    local dots = {}
    C.loop(0.25, function()
        local _, _, root = C.parts()
        for _, d in ipairs(dots) do d.Visible = false end
        if not root or not f.Visible then return end
        local n = 0
        local function dot(x, y, color)
            n = n + 1
            dots[n] = dots[n] or round(new("Frame", { Size = UDim2.fromOffset(6, 6), AnchorPoint = Vector2.new(0.5, 0.5), BorderSizePixel = 0 }, f), 3)
            dots[n].Position, dots[n].BackgroundColor3, dots[n].Visible = UDim2.new(0.5, x, 0.5, y), color, true
        end
        dot(0, 0, TEXT)
        for _, e in ipairs(C.entities()) do
            local d = (e.root.Position - root.Position) * 0.25 -- 4 studs per pixel
            if (e.player or C.hostile(e.model)) and math.abs(d.X) < halfX and math.abs(d.Z) < halfY then
                dot(d.X, d.Z, e.player and rgb(90, 180, 255) or HOT)
            end
        end
    end)
end

local mapPill = btn(gui, "Map  v", { Size = UDim2.fromOffset(96, 30), Position = UDim2.new(1, -112, 0.42, 0), BackgroundColor3 = CARD })
local mapBox = round(new("Frame", { Size = UDim2.fromOffset(170, 170), Position = UDim2.fromOffset(-74, 34), BackgroundColor3 = BG,
    ClipsDescendants = true, Visible = false }, mapPill), 8)
mapPill.Activated:Connect(function() mapBox.Visible = not mapBox.Visible end)
draggable(mapPill, mapPill)
radar(mapBox, 80, 80)
UI.mapPill = mapPill

local groups, groupCount, pageCount = {}, 0, 0
local function group(name)
    if groups[name] then return groups[name] end
    groupCount = groupCount + 1
    local holder = new("Frame", { Size = UDim2.new(1, -2, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, LayoutOrder = groupCount }, nav)
    stack(holder, 2)
    local head = btn(holder, "  " .. name .. "   v", { Size = UDim2.new(1, 0, 0, 22), BackgroundTransparency = 1, TextColor3 = DIM,
        TextSize = 11, TextXAlignment = Enum.TextXAlignment.Left, LayoutOrder = 0 })
    local list = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, LayoutOrder = 1 }, holder)
    stack(list, 2)
    head.Activated:Connect(function()
        list.Visible = not list.Visible
        head.Text = "  " .. name .. (list.Visible and "   v" or "   >")
    end)
    groups[name] = list
    return list
end

function UI.page(groupName, name)
    pageCount = pageCount + 1
    local page = { cards = {} }
    local holder = new("Frame", { Position = UDim2.fromOffset(4, 40), Size = UDim2.new(1, -8, 1, -44), BackgroundTransparency = 1, Visible = false }, main)
    local cols = {}
    for i = 1, 2 do
        cols[i] = new("ScrollingFrame", { Position = UDim2.new((i - 1) * 0.5, (i - 1) * 3, 0, 0), Size = UDim2.new(0.5, -3, 1, 0),
            BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 2, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y }, holder)
        stack(cols[i], 6)
    end
    local tab = btn(group(groupName), "", { BackgroundColor3 = SIDE, LayoutOrder = pageCount, Size = UDim2.new(1, 0, 0, 28) })
    if #icons > 0 then
        new("ImageLabel", { Image = icons[pageCount % #icons + 1], Size = UDim2.fromOffset(16, 16), Position = UDim2.fromOffset(10, 6), BackgroundTransparency = 1 }, tab)
    end
    text(tab, name, { Position = UDim2.fromOffset(32, 5) })
    local mark = round(new("Frame", { Size = UDim2.fromOffset(3, 16), Position = UDim2.new(0, 0, 0.5, -8), BackgroundColor3 = ACCENT, BorderSizePixel = 0, Visible = false }, tab), 2)
    function page.show()
        if current then
            current.holder.Visible, current.mark.Visible = false, false
            current.tab.BackgroundColor3 = SIDE
        end
        current, holder.Visible, mark.Visible = page, true, true
        tab.BackgroundColor3 = CARD
        holder.Position = UDim2.fromOffset(4, 48)
        tween(holder, { Position = UDim2.fromOffset(4, 40) })
        crumb.Text = groupName .. "  >  " .. name
        filter()
    end
    page.holder, page.tab, page.mark = holder, tab, mark
    tab.Activated:Connect(page.show)

    function page.card(column, title)
        local frame = round(new("Frame", { Size = UDim2.new(1, -3, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundColor3 = CARD, BorderSizePixel = 0, LayoutOrder = #page.cards }, cols[column]), 8)
        new("UIPadding", { PaddingTop = UDim.new(0, 7), PaddingBottom = UDim.new(0, 9), PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, frame)
        stack(frame, 6)
        local head = btn(frame, "", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 24) })
        local box = round(new("Frame", { Size = UDim2.fromOffset(22, 22), BackgroundColor3 = FIELD, BorderSizePixel = 0 }, head), 6)
        if #icons > 0 then
            new("ImageLabel", { Image = icons[(#page.cards * 3 + column + pageCount) % #icons + 1], Size = UDim2.fromOffset(16, 16), Position = UDim2.fromOffset(3, 3), BackgroundTransparency = 1 }, box)
        end
        text(head, title, { Position = UDim2.fromOffset(30, 3), Font = Enum.Font.GothamBold })
        local chevron = text(head, "v", { Position = UDim2.new(1, -12, 0, 3), Size = UDim2.fromOffset(12, 18), TextColor3 = DIM })
        local body = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, LayoutOrder = 1 }, frame)
        stack(body, 6)
        head.Activated:Connect(function() body.Visible = not body.Visible chevron.Text = body.Visible and "v" or ">" end)
        local info = { frame = frame, words = string.lower(title) }
        page.cards[#page.cards + 1] = info
        local card, order = {}, 0
        local function row(o, words)
            order = order + 1
            o.LayoutOrder = order
            if words then info.words = info.words .. " " .. string.lower(words) end
            return o
        end
        local function holderRow(height)
            return new("Frame", { Size = UDim2.new(1, 0, 0, height or 0), BackgroundTransparency = 1,
                AutomaticSize = height and Enum.AutomaticSize.None or Enum.AutomaticSize.Y }, body)
        end
        function card.label(str) return row(text(body, str, { TextColor3 = DIM, TextWrapped = true, AutomaticSize = Enum.AutomaticSize.Y })) end
        function card.button(str, fn)
            local b = row(btn(body, str), str)
            b.Activated:Connect(function() task.spawn(function()
                local ok, err = pcall(fn)
                if not ok then warn("[calamity] " .. str .. ": " .. tostring(err)) end
            end) end)
            return b
        end
        -- two buttons per line: { {name, fn}, ... }
        function card.buttons(list)
            local grid = row(holderRow())
            new("UIGridLayout", { CellSize = UDim2.new(0.5, -3, 0, 26), CellPadding = UDim2.fromOffset(6, 6), SortOrder = Enum.SortOrder.LayoutOrder }, grid)
            for i, item in ipairs(list) do
                info.words = info.words .. " " .. string.lower(item[1])
                btn(grid, item[1], { LayoutOrder = i }).Activated:Connect(function() pcall(item[2]) end)
            end
        end
        function card.toggle(id, str, fn)
            local b = row(btn(body, "", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 20) }), str)
            local check = round(new("TextLabel", { Size = UDim2.fromOffset(16, 16), Position = UDim2.fromOffset(0, 2), BorderSizePixel = 0,
                TextColor3 = BG, Font = Enum.Font.GothamBold, TextSize = 12 }, b), 4)
            text(b, str, { Position = UDim2.fromOffset(24, 1), Size = UDim2.new(1, -24, 0, 18) })
            local state = C.values[id] == true
            local function paint()
                tween(check, { BackgroundColor3 = state and ACCENT or FIELD })
                check.Text = state and "✓" or ""
            end
            local function set(v)
                if state == v then return end
                state = v
                C.set(id, v)
                paint()
                if fn then fn(v) end
            end
            UI.toggles[id] = set
            b.Activated:Connect(function() set(not state) end)
            paint()
            if state and fn then task.defer(fn, true) end
        end
        -- options is a list, or a function that returns one each time the list opens
        function card.dropdown(id, str, options, default, fn)
            row(text(body, str), str)
            local value = type(C.values[id]) == "string" and C.values[id] or default
            local b = row(btn(body, value .. "   v"))
            local list = row(holderRow())
            list.Visible = false
            stack(list, 2)
            b.Activated:Connect(function()
                list.Visible = not list.Visible
                if not list.Visible then return end
                for _, old in ipairs(list:GetChildren()) do if old:IsA("TextButton") then old:Destroy() end end
                for i, option in ipairs(type(options) == "function" and options() or options) do
                    btn(list, option, { LayoutOrder = i, Size = UDim2.new(1, 0, 0, 22), BackgroundColor3 = BG }).Activated:Connect(function()
                        value, b.Text, list.Visible = option, option .. "   v", false
                        C.set(id, option)
                        if fn then fn(option) end
                    end)
                end
            end)
            return function() return value end
        end
        function card.input(id, placeholder, secret)
            local box2 = row(round(new("TextBox", { Size = UDim2.new(1, 0, 0, 26), BackgroundColor3 = FIELD, BorderSizePixel = 0, ClearTextOnFocus = secret == true,
                Text = secret and "" or (C.values[id] or ""), PlaceholderText = (secret and C.values[id]) and "saved (tap to replace)" or placeholder,
                TextColor3 = TEXT, PlaceholderColor3 = DIM, Font = Enum.Font.Gotham, TextSize = 11 }, body), 6), placeholder)
            box2.FocusLost:Connect(function()
                if box2.Text == "" then return end
                C.set(id, box2.Text)
                if secret then box2.Text, box2.PlaceholderText = "", "saved (tap to replace)" end
            end)
        end
        -- returns a function that takes a list of rows, each a list with one value per header
        function card.table(headers)
            local t = row(holderRow(), table.concat(headers, " "))
            stack(t, 2)
            local lines = {}
            local function line(i)
                if lines[i] then return lines[i] end
                local f = new("Frame", { Size = UDim2.new(1, 0, 0, 18), BackgroundColor3 = FIELD, BorderSizePixel = 0,
                    BackgroundTransparency = i % 2 == 0 and 0.5 or 1, LayoutOrder = i }, t)
                local cells = {}
                for c = 1, #headers do
                    cells[c] = text(f, "", { Position = UDim2.new((c - 1) / #headers, 4, 0, 0), Size = UDim2.new(1 / #headers, -4, 1, 0),
                        TextSize = 11, TextTruncate = Enum.TextTruncate.AtEnd, TextColor3 = i == 0 and DIM or TEXT })
                end
                lines[i] = { frame = f, cells = cells }
                return lines[i]
            end
            for c, h2 in ipairs(headers) do line(0).cells[c].Text = h2 end
            return function(rows)
                for i, values in ipairs(rows) do
                    local l = line(i)
                    l.frame.Visible = true
                    for c = 1, #headers do l.cells[c].Text = tostring(values[c] or "-") end
                end
                for i = #rows + 1, #lines do lines[i].frame.Visible = false end
            end
        end
        function card.tiles(names)
            local grid = row(holderRow(), table.concat(names, " "))
            new("UIGridLayout", { CellSize = UDim2.new(0.5, -3, 0, 38), CellPadding = UDim2.fromOffset(6, 6), SortOrder = Enum.SortOrder.LayoutOrder }, grid)
            local values = {}
            for i, name in ipairs(names) do
                local t = round(new("Frame", { BackgroundColor3 = FIELD, BorderSizePixel = 0, LayoutOrder = i }, grid), 6)
                values[name] = text(t, "-", { Position = UDim2.fromOffset(7, 3), Size = UDim2.new(1, -10, 0, 18), Font = Enum.Font.GothamBold, TextTruncate = Enum.TextTruncate.AtEnd })
                text(t, name, { Position = UDim2.fromOffset(7, 20), Size = UDim2.new(1, -10, 0, 14), TextSize = 9, TextColor3 = DIM })
            end
            return function(name, v) values[name].Text = tostring(v) end
        end
        function card.slider(id, str, min, max, default)
            local v = math.clamp(tonumber(C.values[id]) or default, min, max)
            C.values[id] = v
            local cap = row(text(body, str), str)
            local val = text(cap, tostring(v), { Size = UDim2.fromScale(1, 1), TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = DIM })
            local bar = row(new("TextButton", { Text = "", Size = UDim2.new(1, 0, 0, 14), BackgroundTransparency = 1 }, body))
            local rail = round(new("Frame", { Size = UDim2.new(1, 0, 0, 4), Position = UDim2.new(0, 0, 0.5, -2), BackgroundColor3 = FIELD, BorderSizePixel = 0 }, bar), 2)
            local fill = round(new("Frame", { BackgroundColor3 = ACCENT, BorderSizePixel = 0 }, rail), 2)
            local knob = round(new("Frame", { Size = UDim2.fromOffset(10, 10), AnchorPoint = Vector2.new(0.5, 0.5), BackgroundColor3 = TEXT, BorderSizePixel = 0 }, bar), 5)
            local function paint()
                local a = (v - min) / (max - min)
                fill.Size, knob.Position, val.Text = UDim2.fromScale(a, 1), UDim2.fromScale(a, 0.5), tostring(v)
            end
            paint()
            local held
            local function at(x)
                v = math.floor(min + (max - min) * math.clamp((x - bar.AbsolutePosition.X) / bar.AbsoluteSize.X, 0, 1) + 0.5)
                paint()
                C.set(id, v)
            end
            bar.InputBegan:Connect(function(i) if isPress(i) then held = i at(i.Position.X) end end)
            C.connect(UIS.InputChanged, function(i)
                if held and (i == held or i.UserInputType == Enum.UserInputType.MouseMovement) then at(i.Position.X) end
            end)
            C.connect(UIS.InputEnded, function(i) if i == held then held = nil end end)
        end
        -- banner using the game's own models as art
        function card.banner(title2, pickModel)
            local f = row(round(new("Frame", { Size = UDim2.new(1, 0, 0, 64), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, ClipsDescendants = true }, body), 8))
            new("UIGradient", { Color = ColorSequence.new(rgb(58, 26, 36), rgb(18, 16, 18)), Rotation = 20 }, f)
            local vp = new("ViewportFrame", { Position = UDim2.fromScale(0.5, 0), Size = UDim2.fromScale(0.5, 1), BackgroundTransparency = 1, Ambient = rgb(200, 200, 210), LightColor = rgb(255, 255, 255) }, f)
            local cam = new("Camera", { FieldOfView = 30 }, vp)
            vp.CurrentCamera = cam
            text(f, title2, { Position = UDim2.fromOffset(10, 22), TextSize = 17,
                FontFace = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Heavy, Enum.FontStyle.Italic) })
            local shown
            C.loop(3, function()
                local model = pickModel()
                if not model or model == shown then return end
                local was = model.Archivable
                model.Archivable = true
                local copy = model:Clone()
                model.Archivable = was
                if not copy then return end
                for _, d in ipairs(copy:GetDescendants()) do if d:IsA("LuaSourceContainer") then d:Destroy() end end
                for _, t in ipairs(game:GetService("CollectionService"):GetTags(copy)) do game:GetService("CollectionService"):RemoveTag(copy, t) end
                for _, old in ipairs(vp:GetChildren()) do if old:IsA("Model") then old:Destroy() end end
                copy.Parent = vp
                local body = copy:FindFirstChild("HumanoidRootPart")
                local pivot = body and body.CFrame or copy:GetPivot()
                -- aim at the body, so auras and effects cannot shrink the model
                cam.CFrame = CFrame.lookAt(pivot.Position + pivot.LookVector * 10, pivot.Position)
                shown = model
            end)
        end
        function card.radar()
            radar(row(round(new("Frame", { Size = UDim2.new(1, 0, 0, 130), BackgroundColor3 = BG, ClipsDescendants = true }, body), 8)), 75, 62)
        end
        return card
    end
    return page
end

-- pages: Home, Battle, Settings
local Teleport = game:GetService("TeleportService")
local inGame = game.PlaceId == C.GAME_PLACE
local start = os.clock()

local home = UI.page("Main", "Home")
local welcome = home.card(1, "Welcome")
welcome.label("Welcome back, " .. C.me.DisplayName)
if not inGame then welcome.label("Not in the game place. Join the game from the menu, then run this again.") end

local stats = home.card(1, "Stats")
local tile = stats.tiles({ "Level", "Grade", "Technique", "Cursed Energy" })
local quick = home.card(1, "Quick actions")
quick.banner("HOME", function() return C.me.Character end)
quick.buttons({
    { "Rejoin", function() Teleport:TeleportToPlaceInstance(game.PlaceId, game.JobId, C.me) end },
    { "Server hop", function()
        local r = game:GetService("ReplicatedStorage").Titan.Remotes:FindFirstChild("Servers")
        if r then r:FireServer("quick") end
    end },
    { "Watermark", function() UI.pill.Visible = not UI.pill.Visible end },
    { "Map button", function() UI.mapPill.Visible = not UI.mapPill.Visible end },
    { "Unload", C.unload },
})

C.stats = { deaths = 0, loot = 0 }
local session = home.card(2, "This session")
session.button("Stop everything", function()
    for id, set in pairs(UI.toggles) do
        if not string.find(id, "^esp") then set(false) end
    end
end)
local sessionTable = session.table({ "What", "So far", "An hour" })
local status = home.card(2, "Status")
local statusText = status.label("")
home.card(2, "Map").radar()
local firstLevel

local frames, fps = 0, 0
C.connect(game:GetService("RunService").RenderStepped, function() frames = frames + 1 end)
C.loop(1, function()
    fps, frames = frames, 0
    local ok, ping = pcall(function() return game:GetService("Stats").Network.ServerStatsItem["Data Ping"]:GetValue() end)
    local ms = ok and math.floor(ping) or "?"
    UI.water.Text = fps .. " fps  |  " .. tostring(ms) .. " ms"
    statusText.Text = string.format("session %ds\nplayers %d\nplace version %d", math.floor(os.clock() - start),
        #game:GetService("Players"):GetPlayers(), game.PlaceVersion)
    local function s(n) local v = C.attr(n) return v == nil and "?" or tostring(v) end
    tile("Level", s("Level")) tile("Grade", s("Grade")) tile("Technique", s("Technique"))
    tile("Cursed Energy", s("CursedEnergy") .. "/" .. s("MaxCursedEnergy"))
    local hours = math.max(os.clock() - start, 60) / 3600
    local level = tonumber(C.attr("Level"))
    firstLevel = firstLevel or level
    local gained = level and level - firstLevel or 0
    sessionTable({
        { "Minutes", math.floor((os.clock() - start) / 60), "-" },
        { "Levels", gained, math.floor(gained / hours * 10) / 10 },
        { "Deaths", C.stats.deaths, math.floor(C.stats.deaths / hours * 10) / 10 },
        { "Loot taken", C.stats.loot, math.floor(C.stats.loot / hours) },
    })
end)


-- phase 3: combat, farming, priority, stats
if inGame then
    local function isBoss(m) return m:GetAttribute("Boss") ~= nil or m:GetAttribute("BossId") ~= nil end
    local FARMS = {
        boss = { name = "Boss Farm", match = isBoss },
        curseUser = { name = "Curse User Farm", match = function(m) return m:GetAttribute("CurseUserGrade") ~= nil end },
        curse = { name = "Curse Farm", match = function(m) return m:GetAttribute("Curse") == true or m:GetAttribute("CurseGrade") ~= nil end },
        mob = { name = "Mob Farm", match = function(m) return not isBoss(m) end },
    }
    local function find(range, match)
        local _, _, root = C.parts()
        if not root then return end
        local best, bestD = nil, range
        for _, e in ipairs(C.entities()) do
            if not e.player and C.hostile(e.model) and (not match or match(e.model)) then
                local d = (e.root.Position - root.Position).Magnitude
                if d < bestD then best, bestD = e, d end
            end
        end
        return best, root
    end
    local function tap(name)
        C.send(name, true)
        task.wait(0.07)
        C.send(name, false)
    end
    local swinging = false
    local function swing(e, root)
        local offset = e.root.Position - root.Position
        if swinging or C.parrying or offset.Magnitude < 0.1 then return end
        swinging = true
        C.send("M1", true, "Default")
        task.wait(0.07)
        C.send("M1", false, offset.Unit)
        swinging = false
    end
    local function farming()
        for id in pairs(FARMS) do if C.values["farm_" .. id] then return true end end
        return false
    end
    local function every(id, interval, fn)
        C.loop(interval, function() if C.values[id] then fn() end end)
    end
    local function near(range)
        return find(range or C.values.m1Range or 10)
    end

    local battle = UI.page("Main", "Battle")
    C.battle = battle
    local auto = battle.card(1, "Auto M1")
    auto.banner("BATTLE", function() local e = find(500) return e and e.model end)
    auto.toggle("autoM1", "Auto M1 (manual fights)")
    auto.slider("m1Range", "Range (studs)", 4, 20, 10)
    every("autoM1", 0.12, function()
        local e, root = near()
        if e and not farming() then swing(e, root) end
    end)

    local moves = battle.card(2, "Attacks")
    moves.toggle("autoM2", "Auto M2")
    moves.toggle("autoCrit", "Auto Critical")
    moves.toggle("autoExec", "Auto Execute")
    moves.toggle("autoCarry", "Carry knocked enemies")
    every("autoM2", 1.5, function() if near() then tap("M2") end end)
    every("autoCrit", 1.5, function() if near() then tap("Critical") end end)
    every("autoExec", 0.6, function()
        local e = near()
        if e and e.model:GetAttribute("KnockedDown") then tap("Execute") end
    end)
    local carried = setmetatable({}, { __mode = "k" })
    every("autoCarry", 0.6, function()
        local e = near(6)
        if e and e.model:GetAttribute("KnockedDown") and not carried[e.model] and not C.values.autoExec then
            carried[e.model] = true
            tap("Carry")
        end
    end)

    local support = battle.card(2, "Defense and energy")
    support.toggle("block", "Hold Block", function(v) C.send("Block", v) end)
    support.toggle("charge", "Auto Charge")
    support.toggle("draw", "Auto draw weapon")
    local charging = false
    C.loop(0.25, function()
        local now, max = tonumber(C.attr("CursedEnergy")), tonumber(C.attr("MaxCursedEnergy"))
        local want = C.values.charge == true and now ~= nil and max ~= nil and now < max * 0.95 and not near(25)
        if want ~= charging then
            charging = want
            C.send("Charge", want)
        end
    end)
    every("draw", 1.5, function()
        local c = C.parts()
        if c and c:GetAttribute("HasWeapon") ~= true then tap("Weapon") end
    end)
    C.give(function()
        C.send("Block", false)
        C.send("Charge", false)
    end)

    -- saved priority order, repaired if the config is stale
    local order, seen = {}, {}
    for _, id in ipairs(type(C.values.order) == "table" and C.values.order or {}) do
        if FARMS[id] and not seen[id] then seen[id] = true order[#order + 1] = id end
    end
    for _, id in ipairs({ "boss", "curseUser", "curse", "mob" }) do
        if not seen[id] then order[#order + 1] = id end
    end

    local function label(m)
        local h = m:FindFirstChildOfClass("Humanoid")
        local n = m:GetAttribute("BossTitle") or m:GetAttribute("CurseUserName") or m:GetAttribute("KaisenName")
        if n and n ~= "" then return tostring(n) end
        return h and h.DisplayName ~= "" and h.DisplayName or m.Name
    end

    local farm = UI.page("Farm", "Auto Farm")
    local run = farm.card(1, "Farms")
    run.banner("AUTO FARM", function() local e = find(2000) return e and e.model end)
    for _, id in ipairs({ "boss", "curseUser", "curse", "mob" }) do
        run.toggle("farm_" .. id, FARMS[id].name)
    end
    local opts = farm.card(2, "Farm settings")
    opts.slider("farmDist", "Distance behind", 2, 8, 4)
    opts.slider("farmHeight", "Height offset", -6, 6, 0)
    opts.slider("farmRange", "Search range", 100, 3000, 1000)
    opts.dropdown("farmPos", "Attack from", { "Behind", "Above", "Below" }, "Behind")
    if C.values.farmDodge == nil then C.values.farmDodge = true end
    opts.toggle("farmDodge", "Step away when an enemy attacks")
    opts.slider("farmEvade", "Step away distance", 10, 40, 18)
    local safe = farm.card(1, "Safety")
    safe.slider("farmHp", "Retreat below HP %", 0, 90, 40)
    safe.slider("farmStrong", "Skip enemies over my max HP x", 1, 20, 3)
    safe.button("Save nearby entity scan", function()
        local _, _, root = C.parts()
        if not root or type(writefile) ~= "function" then return end
        local out = {}
        for _, e in ipairs(C.entities()) do
            local d = math.floor((e.root.Position - root.Position).Magnitude)
            local h = e.model:FindFirstChildOfClass("Humanoid")
            local line = label(e.model) .. " | dist " .. d .. " | maxhp " .. math.floor(h.MaxHealth) .. " | player " .. tostring(e.player ~= nil)
            for k, v in pairs(e.model:GetAttributes()) do line = line .. " | " .. k .. "=" .. tostring(v) end
            out[#out + 1] = line
        end
        writefile("calamity_scan.txt", table.concat(out, "\n"))
    end)
    local now = farm.card(2, "Now").tiles({ "Doing", "Target" })

    local prio = farm.card(2, "Priority (tap to move up)")
    local rows = {}
    local function paint()
        for i, b in ipairs(rows) do b.Text = i .. ".  " .. FARMS[order[i]].name end
    end
    for i = 1, #order do
        rows[i] = prio.button("", function()
            if i == 1 then return end
            order[i], order[i - 1] = order[i - 1], order[i]
            C.set("order", order)
            paint()
        end)
    end
    paint()

    local lastCrit, home, retreating = 0, nil, false
    local target, targetFarm, hold -- hold() returns where to stand this frame

    -- position is applied every physics step, so gravity and knockback cannot drift you into enemies
    C.connect(game:GetService("RunService").PreSimulation, function()
        local _, _, body = C.parts()
        if not body or not hold or body.Anchored then return end
        local goal = hold()
        if goal then
            body.CFrame = goal
            body.AssemblyLinearVelocity = Vector3.zero
        end
    end)

    local function stand(e)
        if not e.root.Parent then return end
        local at, cf = e.root.Position, e.root.CFrame
        local mode, dist = C.values.farmPos or "Behind", C.values.farmDist
        local pos
        if C.values.farmDodge and os.clock() < (C.danger or 0) then
            pos = at - cf.LookVector * C.values.farmEvade + Vector3.new(0, 6, 0)
        elseif mode == "Above" then
            pos = at + Vector3.new(0, dist + 2, 0) - cf.LookVector
        elseif mode == "Below" then
            pos = at - Vector3.new(0, dist + 1, 0) - cf.LookVector
        else
            pos = (cf * CFrame.new(0, C.values.farmHeight, dist)).Position
        end
        if (pos - at).Magnitude > 0.1 then return CFrame.lookAt(pos, at) end
    end

    local function alive(e)
        local h = e and e.model.Parent and e.model:FindFirstChildOfClass("Humanoid")
        return h ~= nil and h ~= false and h.Health > 0 and e.root.Parent ~= nil
    end

    C.loop(0.1, function()
        local _, hum, body = C.parts()
        if not body then
            home, retreating, target, hold = nil, false, nil, nil
            return
        end
        if not farming() then
            home, retreating, target, hold = body.CFrame, false, nil, nil
            now("Doing", "off")
            now("Target", "-")
            return
        end
        home = home or body.CFrame
        local hp = hum.Health / hum.MaxHealth * 100
        if hp < C.values.farmHp then retreating = true end
        if retreating then
            if hp >= math.max(80, C.values.farmHp) then
                retreating = false
            else
                local spot = home + Vector3.new(0, 25, 0)
                hold, target = function() return spot end, nil
                now("Doing", "healing")
                now("Target", "-")
                return
            end
        end
        -- stay on one target until it dies, unless its farm was switched off
        if not (alive(target) and C.values["farm_" .. targetFarm]
            and (target.root.Position - body.Position).Magnitude <= C.values.farmRange) then
            target, hold = nil, nil
            local limit = hum.MaxHealth * C.values.farmStrong
            for _, id in ipairs(order) do
                if C.values["farm_" .. id] then
                    local e = find(C.values.farmRange, function(m)
                        local h = m:FindFirstChildOfClass("Humanoid")
                        return h ~= nil and h.MaxHealth <= limit and FARMS[id].match(m)
                    end)
                    if e then
                        target, targetFarm = e, id
                        break
                    end
                end
            end
        end
        if not target then
            now("Doing", "no target")
            now("Target", "-")
            return
        end
        local e = target
        hold = function() return stand(e) end
        now("Doing", FARMS[targetFarm].name)
        now("Target", label(e.model))
        if C.values.farmDodge and os.clock() < (C.danger or 0) then return end
        if e.model:GetAttribute("KnockedDown") then
            tap("Execute")
        else
            swing(e, body)
            if C.values.autoCrit and os.clock() - lastCrit > 1.5 then
                lastCrit = os.clock()
                tap("Critical")
            end
        end
    end)

    local statsPage = UI.page("Farm", "Stats")
    local st = statsPage.card(1, "Auto stats")
    st.label("Spends one point every 2s on each enabled stat.")
    for _, name in ipairs({ "Strength", "Defense", "Agility", "Intelligence", "Output" }) do
        st.toggle("stat_" .. name, name)
        every("stat_" .. name, 2, function()
            local r = game:GetService("ReplicatedStorage").Titan.Remotes:FindFirstChild("InvestStat")
            if r then r:InvokeServer(name, 1) end
        end)
    end
end

-- auto parry v2: attack detection (also drives farm dodging), block or dash, self-correcting timings
if inGame and C.battle then
    local card = C.battle.card(1, "Auto Parry")
    card.toggle("parry", "Parry NPCs")
    card.toggle("parryPlayers", "Parry players")
    card.toggle("parryDash", "Dash back instead of block")
    card.toggle("parryAny", "Treat every one-shot animation as an attack")
    card.slider("parryRange", "Parry range (studs)", 5, 30, 14)
    card.slider("parryDelay", "Unlearned delay (ms)", 0, 900, 250)
    card.slider("parryLead", "Press early by (ms)", 0, 300, 90)
    local status = card.label("No attacks seen yet.")

    local timings = type(C.values.timings) == "table" and C.values.timings or {}
    local hooked = setmetatable({}, { __mode = "k" })
    local recent, token, seen, parried = {}, 0, 0, 0
    local function report()
        local learned = 0
        for _ in pairs(timings) do learned = learned + 1 end
        status.Text = "Seen " .. seen .. " | parried " .. parried .. " | learned " .. learned
    end
    card.button("Forget learned timings", function()
        table.clear(timings)
        C.set("timings", timings)
        report()
    end)

    local ATTACK = { [Enum.AnimationPriority.Action] = true, [Enum.AnimationPriority.Action2] = true,
        [Enum.AnimationPriority.Action3] = true, [Enum.AnimationPriority.Action4] = true }

    local function distance(e)
        local _, _, root = C.parts()
        if not root or not e.root.Parent then return math.huge end
        return (e.root.Position - root.Position).Magnitude
    end

    local function defend()
        parried = parried + 1
        if C.values.parryDash then
            C.send("Dash", true, "S")
            task.wait(0.06)
            C.send("Dash", false, "S")
            return
        end
        token = token + 1
        local mine = token
        C.parrying = true
        C.send("Block", true)
        task.wait(0.3)
        if mine == token then
            C.send("Block", false)
            C.parrying = false
        end
    end

    local function onAttack(e, track)
        if track.Looped or not track.Animation then return end
        if not (C.values.parryAny or ATTACK[track.Priority]) then return end
        if not (e.player or C.hostile(e.model)) then return end
        local d = distance(e)
        if d > math.max(C.values.parryRange, 22) then return end
        if not e.player then C.danger = os.clock() + 0.7 end
        local entry = { id = track.Animation.AnimationId, at = os.clock() }
        seen = seen + 1
        recent[#recent + 1] = entry
        if #recent > 8 then table.remove(recent, 1) end
        report()
        local wanted = (e.player and C.values.parryPlayers) or (not e.player and C.values.parry)
        if not wanted or d > C.values.parryRange then return end
        local wait = math.max(0, (timings[entry.id] or C.values.parryDelay) - C.values.parryLead) / 1000
        task.delay(wait, function()
            if not C.running or not track.IsPlaying or C.values.block or distance(e) > C.values.parryRange then return end
            entry.pressed = true
            defend()
        end)
    end

    C.loop(0.3, function()
        for _, e in ipairs(C.entities()) do
            local h = e.model:FindFirstChildOfClass("Humanoid")
            local animator = h and h:FindFirstChildOfClass("Animator")
            if animator and not hooked[animator] then
                hooked[animator] = true
                C.connect(animator.AnimationPlayed, function(track) onAttack(e, track) end)
            end
        end
    end)

    local health, watched
    C.loop(0.03, function()
        local _, hum = C.parts()
        if hum ~= watched then watched, health = hum, hum and hum.Health return end
        if not hum then return end
        if hum.Health < health - 1 then
            local entry = recent[#recent]
            if entry and os.clock() - entry.at < 1.2 then
                if entry.pressed then
                    -- hit anyway: assume the block came too late
                    timings[entry.id] = math.max(0, (timings[entry.id] or C.values.parryDelay) - 40)
                else
                    local ms = math.floor((os.clock() - entry.at) * 1000)
                    local old = timings[entry.id]
                    timings[entry.id] = old and math.floor((old * 3 + ms) / 4) or ms
                end
                C.set("timings", timings)
                table.remove(recent)
                report()
            end
        end
        health = hum.Health
    end)
    C.give(function() C.send("Block", false) end)
end

-- phase 4: movement (client-side physics on your own character, Sprint over the input packet)
if inGame then
    local Run = game:GetService("RunService")
    local page = UI.page("Main", "Movement")

    local pad = new("Frame", { Size = UDim2.fromOffset(56, 180), Position = UDim2.new(1, -70, 0.3, 0), BackgroundTransparency = 1 }, gui)
    local held = { up = nil, down = nil }
    local function padButton(str, y)
        return btn(pad, str, { Size = UDim2.fromOffset(56, 52), Position = UDim2.fromOffset(0, y), Visible = false, BackgroundTransparency = 0.25 })
    end
    local upButton, downButton, jumpButton = padButton("UP", 0), padButton("DOWN", 60), padButton("JUMP", 120)
    for key, button in pairs({ up = upButton, down = downButton }) do
        button.InputBegan:Connect(function(i)
            if i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1 then held[key] = i end
        end)
    end
    C.connect(UIS.InputEnded, function(i)
        if held.up == i then held.up = nil end
        if held.down == i then held.down = nil end
    end)

    local changed = setmetatable({}, { __mode = "k" })
    local function restoreCollision()
        for part in pairs(changed) do
            if part.Parent then part.CanCollide = true end
        end
        table.clear(changed)
    end

    local function launch()
        local _, _, root = C.parts()
        if not root or root.Anchored then return end
        local v = root.AssemblyLinearVelocity
        root.AssemblyLinearVelocity = Vector3.new(v.X, C.values.jumpPower, v.Z)
    end
    local lastJump = 0
    local function airJump()
        if not C.values.infJump or C.values.fly or os.clock() - lastJump < 0.25 then return end
        lastJump = os.clock()
        launch()
    end
    C.connect(UIS.JumpRequest, airJump)
    jumpButton.Activated:Connect(airJump)

    -- never restore these two on the next run: loading already airborne or clipping is a trap
    C.values.fly, C.values.noclip = false, false

    local travel = page.card(1, "Travel")
    travel.toggle("speed", "Speed boost")
    travel.slider("speedExtra", "Extra speed (studs/s)", 4, 80, 20)
    travel.toggle("sprint", "Auto sprint")
    travel.toggle("fly", "Fly", function(v)
        upButton.Visible, downButton.Visible = v, v
        if not v then held.up, held.down = nil, nil end
    end)
    travel.slider("flySpeed", "Fly speed (studs/s)", 10, 120, 40)

    local air = page.card(2, "Jumping and walls")
    air.toggle("infJump", "Infinite jump", function(v) jumpButton.Visible = v end)
    air.toggle("jumpBoost", "Jump boost")
    air.slider("jumpPower", "Jump velocity (studs/s)", 30, 200, 70)
    air.toggle("noclip", "Noclip", function(v) if not v then restoreCollision() end end)
    air.label("All defaults are uncalibrated. Tune them in game.")

    C.connect(Run.PreSimulation, function(dt)
        local _, hum, root = C.parts()
        if not root or root.Anchored then return end
        if C.values.fly then
            local move = hum.MoveDirection * C.values.flySpeed
            local lift = ((held.up and 1 or 0) - (held.down and 1 or 0)) * C.values.flySpeed
            -- the gravity term cancels the drop applied during this physics step
            root.AssemblyLinearVelocity = Vector3.new(move.X, lift + workspace.Gravity * dt, move.Z)
        elseif C.values.speed then
            -- added on top of the game's own movement, so WalkSpeed is never overwritten
            root.CFrame = root.CFrame + hum.MoveDirection * C.values.speedExtra * dt
        end
    end)
    C.connect(Run.Stepped, function()
        local char = C.parts()
        if not C.values.noclip or not char then return end
        for _, part in ipairs(char:GetDescendants()) do
            if part:IsA("BasePart") and part.CanCollide then
                changed[part] = true
                part.CanCollide = false
            end
        end
    end)

    local hooked = setmetatable({}, { __mode = "k" })
    C.loop(0.5, function()
        local _, hum = C.parts()
        if not hum or hooked[hum] then return end
        hooked[hum] = true
        C.connect(hum.StateChanged, function(_, state)
            if state == Enum.HumanoidStateType.Jumping and C.values.jumpBoost then task.defer(launch) end
        end)
    end)

    local sprinting = false
    C.loop(0.2, function()
        local _, hum = C.parts()
        if not hum then sprinting = false return end
        local want = C.values.sprint == true and hum.MoveDirection.Magnitude > 0.1
        if want ~= sprinting then
            sprinting = want
            C.send("Sprint", want)
        end
    end)

    C.give(function()
        restoreCollision()
        if sprinting then C.send("Sprint", false) end
    end)
end

-- phase 4: ESP (7 categories)
if inGame then
    local HIGHLIGHT_LIMIT, LABEL_LIMIT = 24, 60
    local function isBoss(m) return m:GetAttribute("Boss") ~= nil or m:GetAttribute("BossId") ~= nil end
    local KINDS = {
        { id = "esp_player", name = "Players", color = rgb(90, 180, 255) },
        { id = "esp_boss", name = "Bosses", color = rgb(255, 60, 60) },
        { id = "esp_curseUser", name = "Curse users", color = rgb(255, 140, 50) },
        { id = "esp_curse", name = "Curses", color = rgb(190, 100, 255) },
        { id = "esp_loot", name = "Loot bags", color = rgb(255, 215, 70), tags = { "LootBag" } },
        { id = "esp_object", name = "Cursed objects and orbs", color = rgb(80, 240, 210), tags = { "CursedObject", "CursedOrb" } },
        { id = "esp_npc", name = "Sorcerer NPCs", color = rgb(150, 220, 160) },
        { id = "esp_shrine", name = "Shrines", color = rgb(255, 220, 120), tags = { "Shrine" } },
        { id = "esp_quest", name = "Quest people", color = rgb(255, 245, 150) },
        { id = "esp_gather", name = "Gather spots", color = rgb(140, 230, 90), tags = { "Gather" } },

        { id = "esp_health", name = "Health packs", color = rgb(90, 230, 110), tags = { "HealthPack" } },
    }

    local page = UI.page("Main", "ESP")
    local card = page.card(1, "Show")
    for _, kind in ipairs(KINDS) do card.toggle(kind.id, kind.name) end
    local opts = page.card(2, "Options")
    opts.slider("espRange", "Range (studs)", 100, 5000, 1500)
    opts.toggle("espGlow", "Highlight nearest " .. HIGHLIGHT_LIMIT)
    opts.toggle("espDetail", "Level, grade, technique, clan, CE, posture")

    local folder = C.give(new("Folder", { Name = "CalamityESP" }, gui.Parent))
    local shown = {}

    local function anchorOf(o)
        if o:IsA("BasePart") or o:IsA("Attachment") then return o end
        if o:IsA("Model") then
            return o:FindFirstChild("HumanoidRootPart") or o.PrimaryPart or o:FindFirstChildWhichIsA("BasePart", true)
        end
    end
    local function drop(o)
        local v = shown[o]
        if not v then return end
        v.bill:Destroy()
        if v.glow then v.glow:Destroy() end
        shown[o] = nil
    end

    C.loop(0.25, function()
        local _, _, root = C.parts()
        local found, taken = {}, {}
        local function add(o, kind, title)
            if not root or taken[o] or not o:IsDescendantOf(workspace) then return end
            local anchor = anchorOf(o)
            if not anchor then return end
            local position = anchor:IsA("Attachment") and anchor.WorldPosition or anchor.Position
            local dist = (position - root.Position).Magnitude
            if dist <= C.values.espRange then
                taken[o] = true
                found[#found + 1] = { o = o, anchor = anchor, kind = kind, title = title, dist = dist }
            end
        end
        local function health(m)
            local h = m:FindFirstChildOfClass("Humanoid")
            return h and ("  " .. math.floor(h.Health) .. "/" .. math.floor(h.MaxHealth)) or ""
        end

        if C.values.esp_player then
            for _, p in ipairs(Players:GetPlayers()) do
                if p ~= C.me and p.Character then add(p.Character, KINDS[1], p.DisplayName .. health(p.Character)) end
            end
        end
        for _, e in ipairs(C.entities()) do
            if not e.player and C.hostile(e.model) then
                local m = e.model
                local index = isBoss(m) and 2 or (m:GetAttribute("CurseUserGrade") ~= nil and 3 or 4)
                if C.values[KINDS[index].id] then
                    local title = m:GetAttribute("BossTitle") or m:GetAttribute("CurseUserName") or m:GetAttribute("KaisenName")
                    if not title or title == "" then title = KINDS[index].name end
                    add(m, KINDS[index], tostring(title) .. health(m))
                end
            end
        if C.values.esp_npc then
            for _, m in ipairs(workspace:GetChildren()) do
                if m:IsA("Model") and m:GetAttribute("KaisenName") and not m:GetAttribute("CurseUserGrade") then
                    add(m, KINDS[8], m:GetAttribute("KaisenName"))
                end
            end
        end
        if C.values.esp_quest then
            local story = workspace:FindFirstChild("StoryPeople")
            if story then
                for _, m in ipairs(story:GetChildren()) do add(m, KINDS[10], m.Name) end
            end
        end

        end
        for _, kind in ipairs(KINDS) do
            if kind.tags and C.values[kind.id] then
                for _, tag in ipairs(kind.tags) do
                    for _, o in ipairs(Tags:GetTagged(tag)) do add(o, kind, o.Name) end
                end
            end
        end

        table.sort(found, function(a, b) return a.dist < b.dist end)
        local keep = {}
        for i = 1, math.min(#found, LABEL_LIMIT) do
            local f = found[i]
            keep[f.o] = true
            local v = shown[f.o]
            if v and v.kind ~= f.kind then drop(f.o) v = nil end
            if not v then
                local bill = new("BillboardGui", { Size = UDim2.fromOffset(220, 46), AlwaysOnTop = true, ResetOnSpawn = false,
                    StudsOffsetWorldSpace = Vector3.new(0, 3, 0) }, folder)
                local label = text(bill, "", { Size = UDim2.fromScale(1, 1), TextSize = 11, TextColor3 = f.kind.color,
                    TextStrokeTransparency = 0.3, TextXAlignment = Enum.TextXAlignment.Center })
                v = { bill = bill, label = label, kind = f.kind }
                shown[f.o] = v
            end
            v.bill.Adornee = f.anchor
            local info = math.floor(f.dist) .. " studs"
            if C.values.espDetail and f.o:IsA("Model") then
                local owner = Players:GetPlayerFromCharacter(f.o)
                local function read(n)
                    local x = f.o:GetAttribute(n)
                    if x == nil and owner then x = owner:GetAttribute(n) end
                    return x
                end
                local parts = {}
                for _, pair in ipairs({ { "Level", "Lv " }, { "Grade", "G" }, { "Technique", "" }, { "Clan", "" }, { "CursedEnergy", "CE " }, { "Posture", "Posture " } }) do
                    local x = read(pair[1])
                    if x ~= nil and x ~= "" then parts[#parts + 1] = pair[2] .. tostring(type(x) == "number" and math.floor(x) or x) end
                end
                if #parts > 0 then info = info .. "\n" .. table.concat(parts, " | ") end
            end
            v.label.Text = f.title .. "\n" .. info
            local glow = C.values.espGlow == true and i <= HIGHLIGHT_LIMIT
            if glow and not v.glow then
                v.glow = new("Highlight", { Adornee = f.o:IsA("Attachment") and f.o.Parent or f.o, FillColor = f.kind.color,
                    OutlineColor = f.kind.color, FillTransparency = 0.75, DepthMode = Enum.HighlightDepthMode.AlwaysOnTop }, folder)
            elseif not glow and v.glow then
                v.glow:Destroy()
                v.glow = nil
            end
        end
        for o in pairs(shown) do
            if not keep[o] then drop(o) end
        end
    end)
end

-- phase 4: teleports
-- positions: GameDumpNote.lua, PlaceVersion 1339, world space in studs. The live model wins when it is loaded.
if inGame then
    local V = Vector3.new
    local function shrine(name, x, y, z) return { name, "Map/Setup/Shrines/" .. name, V(x, y, z) } end
    local SHRINES = {
        shrine("JujutsuHigh", -1145, 60, 677), shrine("Kagenuma", 62.5, 0.2, 1200), shrine("Kuchiba", -2741, 24.1, 127),
        shrine("Fuyumine", 1387.6, 44.9, -2311), shrine("Shimonuma", 850, 23.2, -1806), shrine("Tokyo", 615, 0.5, 1115),
        shrine("SouthHills", 1221.8, 24.4, 1562.2), shrine("OldTemple", 151, 24.2, -328.1),
        shrine("NorthRoad", 124.4, 24, 322.7), shrine("SouthRoad", 1059.9, 12.1, 1717.4),
        shrine("EastRoad", 1200, 0, 950), shrine("WestRoad", -658.1, 0.2, 207.2),
        shrine("NorthWoods", -1055.5, 24, -751.4), shrine("WestWoods", -2007.4, 24.5, 90.2),
        shrine("NorthTrail", 391, 40.4, -2179),
    }
    local NPCS = {
        { "Satoru Gojo", "StoryPeople/Satoru Gojo", V(-1187, 63, 640) },
        { "Tomoe", "StoryPeople/Tomoe", V(-1242, 63, 634) },
        { "Ryo Hanabusa", "StoryPeople/Ryo Hanabusa", V(-1360, 63, 681) },
    }
    local SERVICES = {
        { "Weapon shop (Jujutsu High)", "Map/Setup/Shops1129/JujutsuHighWeapons/Keeper", V(-1435, 64.8, 823.2) },
        { "Bank (Jujutsu High)", "Map/Setup/Banks/Bank_JujutsuHigh", V(-1427, 62, 822.3) },
        { "Food (Kagenuma)", "Map/Setup/FoodShops/Kagenuma", V(39.4, 8.7, 1251.1) },
        { "Food (Shimonuma)", "Map/Setup/FoodShops/Shimonuma", V(1766.5, 64.1, 1398.7) },
        { "Food (Fuyumine)", "Map/Setup/FoodShops/Fuyumine", V(3976.2, 58.2, 1574.6) },
        { "Bathhouse (Kagenuma)", "Map/Setup/Bathhouses/Bathhouse_Kagenuma", V(102, 0.8, 798.4) },
        { "Bathhouse (Shimonuma)", "Map/Setup/Bathhouses/Bathhouse_Shimonuma", V(796, 23.6, -1646) },
    }

    local page = UI.page("Main", "Teleports")
    local info = page.card(2, "Teleport status")
    local status = info.label("Ready")

    local back, anchored, ticket = nil, nil, 0
    local function release()
        if anchored and anchored.Parent then anchored.Anchored = false end
        anchored = nil
    end
    C.give(release)

    local function warp(goal, name)
        for _, id in ipairs({ "boss", "curseUser", "curse", "mob" }) do
            if C.values["farm_" .. id] then status.Text = "Turn the farms off first" return end
        end
        local _, _, root = C.parts()
        if not root then status.Text = "No character" return end
        release()
        if root.Anchored then status.Text = "The game has you anchored" return end
        back = root.CFrame
        root.AssemblyLinearVelocity = Vector3.zero
        root.CFrame = goal
        -- hold still while the area streams in, so you do not fall through missing ground
        root.Anchored, anchored = true, root
        ticket = ticket + 1
        local mine = ticket
        task.delay(1.5, function() if mine == ticket then release() end end)
        status.Text = "Went to " .. name
    end
    info.button("Return to previous spot", function()
        if back then warp(back, "previous spot") else status.Text = "Nothing to return to" end
    end)

    local function place(card, spot)
        card.button(spot[1], function()
            local o = workspace
            for part in string.gmatch(spot[2], "[^/]+") do o = o and o:FindFirstChild(part) end
            local position = o and o:IsA("Model") and o:GetPivot().Position
            if not position or position.Magnitude < 1 then position = spot[3] end
            warp(CFrame.new(position + V(4, 5, 0)), spot[1])
        end)
    end
    local shrines = page.card(1, "Shrines")
    for _, spot in ipairs(SHRINES) do place(shrines, spot) end
    local unlocking = false
    C.give(function() unlocking = false end)
    shrines.button("Unlock all shrines (tap again to stop)", function()
        if unlocking then unlocking = false return end
        if type(fireproximityprompt) ~= "function" then status.Text = "Executor has no fireproximityprompt" return end
        unlocking = true
        for _, spot in ipairs(SHRINES) do
            if not unlocking or not C.running then break end
            warp(CFrame.new(spot[3] + V(4, 5, 0)), spot[1])
            task.wait(2.5)
            local o = workspace
            for part in string.gmatch(spot[2], "[^/]+") do o = o and o:FindFirstChild(part) end
            local prompt = o and o:FindFirstChild("Kneel", true)
            if prompt and prompt:IsA("ProximityPrompt") then
                fireproximityprompt(prompt)
                task.wait(prompt.HoldDuration + 1)
            end
        end
        unlocking = false
        status.Text = "Shrine run finished"
    end)
    local npcs = page.card(1, "Story NPCs")
    for _, spot in ipairs(NPCS) do place(npcs, spot) end
    local services = page.card(1, "Shops and services")
    for _, spot in ipairs(SERVICES) do place(services, spot) end

    local people = page.card(2, "Players")
    local picked, pickButton = nil, nil
    pickButton = people.button("Pick player (tap to cycle)", function()
        local list = {}
        for _, p in ipairs(Players:GetPlayers()) do if p ~= C.me then list[#list + 1] = p end end
        if #list == 0 then picked, pickButton.Text = nil, "No other players" return end
        picked = list[((table.find(list, picked) or 0) % #list) + 1]
        pickButton.Text = picked.DisplayName
    end)
    people.button("Go to picked player", function()
        local r = picked and picked.Parent and picked.Character and picked.Character:FindFirstChild("HumanoidRootPart")
        if r then warp(r.CFrame * CFrame.new(0, 2, 5), picked.DisplayName) else status.Text = "Player not loaded near you" end
    end)

    local function isBoss(m) return m:GetAttribute("Boss") ~= nil or m:GetAttribute("BossId") ~= nil end
    local function nearest(name, candidates)
        local _, _, root = C.parts()
        if not root then return end
        local best, bestDist = nil, math.huge
        for _, o in ipairs(candidates) do
            if o:IsDescendantOf(workspace) and (o:IsA("Model") or o:IsA("BasePart")) then
                local position = o:IsA("Model") and o:GetPivot().Position or o.Position
                local dist = (position - root.Position).Magnitude
                if dist < bestDist then best, bestDist = position, dist end
            end
        end
        if best then warp(CFrame.new(best + V(0, 5, 4)), name) else status.Text = "No " .. name .. " loaded" end
    end
    local function entities(match)
        local out = {}
        for _, e in ipairs(C.entities()) do
            if not e.player and C.hostile(e.model) and match(e.model) then out[#out + 1] = e.model end
        end
        return out
    end
    local near = page.card(2, "Nearest")
    near.button("Boss", function() nearest("boss", entities(isBoss)) end)
    near.button("Curse user", function()
        nearest("curse user", entities(function(m) return m:GetAttribute("CurseUserGrade") ~= nil end))
    end)
    near.button("Curse", function()
        nearest("curse", entities(function(m) return not isBoss(m) and m:GetAttribute("CurseUserGrade") == nil end))
    end)
    near.button("Loot bag", function() nearest("loot bag", Tags:GetTagged("LootBag")) end)
    near.button("Cursed object", function() nearest("cursed object", Tags:GetTagged("CursedObject")) end)
    near.button("Health pack", function() nearest("health pack", Tags:GetTagged("HealthPack")) end)
end

-- automation whose protocol is visible in the game's own client scripts (src.zip)
if inGame then
    local Remotes = game:GetService("ReplicatedStorage"):WaitForChild("Titan"):WaitForChild("Remotes")
    local function remote(name) return Remotes:FindFirstChild(name) end
    local page = UI.page("Farm", "Automation")

    local loot = page.card(1, "Loot and curses")
    loot.toggle("autoLoot", "Auto loot my bags in reach")
    loot.toggle("autoAbsorb", "Auto absorb curses")
    loot.label("Absorb only does something with the technique that can absorb.")
    local taken = setmetatable({}, { __mode = "k" })
    C.loop(0.5, function()
        local _, _, root = C.parts()
        if not C.values.autoLoot or not root or type(fireproximityprompt) ~= "function" then return end
        local mine = C.me:GetAttribute("MissionWith")
        if type(mine) ~= "number" then mine = C.me.UserId end
        for _, bag in ipairs(Tags:GetTagged("LootBag")) do
            if bag:IsA("Model") and bag:GetAttribute("For") == mine then
                for _, p in ipairs(bag:GetDescendants()) do
                    local at = p:IsA("ProximityPrompt") and p:GetAttribute("LootPrompt") and p.Enabled and p.Parent
                    local position = at and (at:IsA("Attachment") and at.WorldPosition or at:IsA("BasePart") and at.Position)
                    if position and (position - root.Position).Magnitude <= p.MaxActivationDistance then
                        fireproximityprompt(p)
                        if not taken[bag] then taken[bag] = true C.stats.loot = C.stats.loot + 1 end
                    end
                end
            end
        end
    end)
    -- reach 10 studs and gap 1.2 s come from ReplicatedStorage.Titan.CurseFeast
    C.loop(1.2, function()
        local _, _, root = C.parts()
        local r = remote("CurseFeast")
        if not C.values.autoAbsorb or not root or not r then return end
        for _, e in ipairs(C.entities()) do
            if e.model:GetAttribute("Curse") == true and (e.root.Position - root.Position).Magnitude <= 10 then
                r:FireServer("absorb", e.model)
                return
            end
        end
    end)

    local life = page.card(2, "Life and party")
    life.toggle("autoRespawn", "Auto respawn")
    life.toggle("autoParty", "Auto accept party invites")
    local death = remote("DeathCard")
    if death then
        C.connect(death.OnClientEvent, function(kind)
            if kind ~= "Fell" then return end
            C.stats.deaths = C.stats.deaths + 1
            if C.notify then C.notify("Died", "The character fell.") end
            task.delay(4, function()
                if C.running and C.values.autoRespawn then death:FireServer("continue") end
            end)
        end)
    end
    local party = remote("Party")
    if party then
        C.connect(party.OnClientEvent, function(kind, from)
            if kind == "Invited" and type(from) == "number" and C.values.autoParty then party:FireServer("Accept", from) end
        end)
    end

    local money = page.card(2, "Black market")
    local reply = money.label("The server may require you to stand at the vendor.")
    local function sell()
        local r = remote("BlackMarket")
        if not r then reply.Text = "BlackMarket remote missing" return end
        local a, b = r:InvokeServer("sellheads")
        reply.Text = "Server said: " .. tostring(a) .. " " .. tostring(b or "")
    end
    money.button("Sell heads now", sell)
    money.toggle("autoSell", "Auto sell heads (every 60 s)")
    C.loop(60, function() if C.values.autoSell then sell() end end)

    local rest = page.card(1, "Breaks")
    rest.toggle("breaks", "Automatic farm breaks")
    rest.slider("breakEvery", "Farm for (minutes)", 5, 90, 30)
    rest.slider("breakFor", "Rest for (minutes)", 1, 20, 3)
    local since, resting = os.clock(), nil
    C.loop(1, function()
        if resting then
            if os.clock() >= resting.untilTime or not C.values.breaks then
                for _, id in ipairs(resting.ids) do UI.toggles[id](true) end
                since, resting = os.clock(), nil
            end
            return
        end
        local ids = {}
        for _, id in ipairs({ "farm_boss", "farm_curseUser", "farm_curse", "farm_mob" }) do
            if C.values[id] then ids[#ids + 1] = id end
        end
        if not C.values.breaks or #ids == 0 then since = os.clock() return end
        if os.clock() - since >= C.values.breakEvery * 60 then
            for _, id in ipairs(ids) do UI.toggles[id](false) end
            resting = { ids = ids, untilTime = os.clock() + C.values.breakFor * 60 }
        end
    end)
end

-- utility: world visuals, camera, safety, webhook
do
    local Lighting = game:GetService("Lighting")
    local Run = game:GetService("RunService")
    local Http = game:GetService("HttpService")
    local page = UI.page("System", "Utility")

    local see = page.card(1, "World")
    local saved
    local LIGHT = { Brightness = 2, Ambient = rgb(180, 180, 180), OutdoorAmbient = rgb(180, 180, 180), GlobalShadows = false, FogEnd = 1e6 }
    local function unlight()
        if not saved then return end
        for k, v in pairs(saved) do Lighting[k] = v end
        saved = nil
    end
    see.toggle("fullbright", "Fullbright", function(v) if not v then unlight() end end)
    C.loop(0.5, function()
        if not C.values.fullbright then return end
        if not saved then
            saved = {}
            for k in pairs(LIGHT) do saved[k] = Lighting[k] end
        end
        for k, v in pairs(LIGHT) do Lighting[k] = v end
    end)

    local muted = {}
    local function unmute()
        for o in pairs(muted) do o.Enabled = true end
        table.clear(muted)
    end
    see.toggle("fpsBoost", "FPS boost (hide particles)", function(v) if not v then unmute() end end)
    C.loop(5, function()
        if not C.values.fpsBoost then return end
        for _, o in ipairs(workspace:GetDescendants()) do
            if (o:IsA("ParticleEmitter") or o:IsA("Trail") or o:IsA("Beam")) and o.Enabled then
                muted[o] = true
                o.Enabled = false
            end
        end
    end)

    local open = {}
    local function close()
        for p in pairs(open) do p.CanCollide = true end
        table.clear(open)
    end
    see.toggle("veils", "Walk through veils", function(v) if not v then close() end end)
    C.loop(0.5, function()
        if not C.values.veils then return end
        for _, wall in ipairs(Tags:GetTagged("VeilWall")) do
            local list = wall:GetDescendants()
            list[#list + 1] = wall
            for _, p in ipairs(list) do
                if p:IsA("BasePart") and p.CanCollide then open[p] = true p.CanCollide = false end
            end
        end
    end)

    local cam = page.card(1, "Camera")
    cam.toggle("lockOn", "Lock on nearest enemy")
    cam.slider("lockRange", "Lock range (studs)", 10, 200, 60)
    local BIND = "CalamityLockOn"
    Run:BindToRenderStep(BIND, Enum.RenderPriority.Camera.Value + 1, function()
        local _, _, root = C.parts()
        if not C.values.lockOn or not root then return end
        local best, bestD = nil, C.values.lockRange
        for _, e in ipairs(C.entities()) do
            local d = (e.root.Position - root.Position).Magnitude
            if d < bestD and (e.player or C.hostile(e.model)) then best, bestD = e, d end
        end
        local camera = workspace.CurrentCamera
        if best and (best.root.Position - camera.CFrame.Position).Magnitude > 0.1 then
            camera.CFrame = camera.CFrame:Lerp(CFrame.lookAt(camera.CFrame.Position, best.root.Position), 0.25)
        end
    end)
    local watching
    local function stopWatching()
        watching = nil
        local _, hum = C.parts()
        if hum then workspace.CurrentCamera.CameraSubject = hum end
    end
    cam.dropdown("spectatePick", "Spectate", function()
        local list = { "Off" }
        for _, p in ipairs(Players:GetPlayers()) do if p ~= C.me then list[#list + 1] = p.Name end end
        return list
    end, "Off", function(name)
        if name == "Off" then stopWatching() return end
        local p = Players:FindFirstChild(name)
        local h = p and p.Character and p.Character:FindFirstChildOfClass("Humanoid")
        if h then watching = h workspace.CurrentCamera.CameraSubject = h end
    end)
    C.values.spectatePick = nil

    local safety = page.card(2, "Safety")
    safety.toggle("antiAfk", "Anti AFK")
    C.connect(C.me.Idled, function()
        if not C.values.antiAfk then return end
        local user = game:GetService("VirtualUser")
        user:CaptureController()
        user:ClickButton2(Vector2.new())
    end)
    safety.toggle("staffAlert", "Staff alert: stop everything")
    safety.slider("staffRank", "Treat group rank at or above", 2, 255, 200)
    local seen = safety.label("Rank is a guess at who is staff.")
    local function check(p)
        task.spawn(function()
            if p == C.me or not C.values.staffAlert or game.CreatorType ~= Enum.CreatorType.Group then return end
            local ok, rank = pcall(p.GetRankInGroup, p, game.CreatorId)
            if ok and C.running and rank >= C.values.staffRank then
                seen.Text = "Possible staff: " .. p.Name .. " (rank " .. rank .. ")"
                for id, set in pairs(UI.toggles) do
                    if string.find(id, "^farm_") or id == "fly" or id == "noclip" or id == "speed" or string.find(id, "^auto") then set(false) end
                end
            end
        end)
    end
    C.connect(Players.PlayerAdded, check)
    C.loop(30, function() for _, p in ipairs(Players:GetPlayers()) do check(p) end end)

    local hook = page.card(2, "Discord webhook")
    hook.input("webhook", "webhook URL", true)
    local hookStatus = hook.label("Stored in calamity_config.json. Do not share that file.")
    local lastSend = 0
    local function post(title, body)
        local url = C.values.webhook
        local send = (type(request) == "function" and request) or (type(http_request) == "function" and http_request)
        if type(url) ~= "string" or not string.find(url, "^https://[%w%.]*discord%.com/api/webhooks/") then return end
        if not send then hookStatus.Text = "Executor has no HTTP request function" return end
        if os.clock() < lastSend then return end
        lastSend = os.clock() + 5
        task.spawn(function()
            local ok, res = pcall(send, { Url = url, Method = "POST", Headers = { ["Content-Type"] = "application/json" },
                Body = Http:JSONEncode({ username = "CALAMITY", embeds = { { title = title, description = body, color = 14039634 } } }) })
            local code = ok and res and res.StatusCode
            if code == 429 then lastSend = os.clock() + 60 end
            hookStatus.Text = (code and code < 300) and ("Sent: " .. title) or ("Send failed (" .. tostring(code) .. ")")
        end)
    end
    C.notify = function(title, body) if C.values.hookEvents then post(title, body) end end
    hook.toggle("hookEvents", "Level ups, grade ups, deaths")
    hook.toggle("hookReport", "Session report every 15 min")
    hook.button("Send test", function() post("Test", "Webhook works.") end)
    local level, grade
    C.loop(6, function()
        local l, g = C.attr("Level"), C.attr("Grade")
        if level ~= nil and l ~= level then C.notify("Level up", "Level " .. tostring(l)) end
        if grade ~= nil and g ~= grade then C.notify("Grade change", "Grade " .. tostring(g)) end
        level, grade = l, g
    end)
    local reportAt = os.clock() + 900
    C.loop(10, function()
        if os.clock() < reportAt then return end
        reportAt = os.clock() + 900
        if C.values.hookReport then
            post("Session report", "Level " .. tostring(C.attr("Level")) .. "\nDeaths " .. (C.stats.deaths) .. "\nLoot " .. C.stats.loot)
        end
    end)

    C.give(function()
        Run:UnbindFromRenderStep(BIND)
        unlight() unmute() close()
        if watching then stopWatching() end
    end)
end

-- chant, clash, clan work, gathering, quick use, x-ray, alerts, rejoin
if inGame then
    local Remotes = game:GetService("ReplicatedStorage"):WaitForChild("Titan"):WaitForChild("Remotes")
    local page = UI.page("Farm", "Tasks")

    local chant = page.card(1, "Chants")
    chant.toggle("autoChant", "Auto chant (veil)")
    chant.toggle("autoClash", "Auto clash")
    chant.slider("chantPerKey", "Time per key (ms)", 80, 600, 220)
    -- argument order comes from PlayerScripts.CursedVeil
    local function hook(name, id, isClash)
        task.spawn(function()
            local r = Remotes:WaitForChild(name, 60)
            if not r or not C.running then return end
            C.connect(r.OnClientEvent, function(token, keys, limit)
                if not C.values[id] or type(token) ~= "string" or type(keys) ~= "table" or type(limit) ~= "number" then return end
                task.delay(#keys * C.values.chantPerKey / 1000, function()
                    if not C.running then return end
                    if isClash then r:FireServer(token, true, table.concat(keys))
                    else r:FireServer(token, true) end
                end)
            end)
        end)
    end
    hook("VeilChant", "autoChant", false)
    hook("ClashChant", "autoClash", true)

    local work = page.card(2, "Work and gathering")
    work.toggle("autoClan", "Auto take clan work in reach")
    work.toggle("autoGather", "Auto gather in reach")
    local prompts = setmetatable({}, { __mode = "k" })
    local function track(o) if o:IsA("ProximityPrompt") then prompts[o] = true end end
    for _, o in ipairs(workspace:GetDescendants()) do track(o) end
    C.connect(workspace.DescendantAdded, track)
    C.loop(0.6, function()
        local _, _, root = C.parts()
        if not root or type(fireproximityprompt) ~= "function" then return end
        for p in pairs(prompts) do
            local at = p.Parent
            local pos = at and (at:IsA("Attachment") and at.WorldPosition or at:IsA("BasePart") and at.Position)
            if pos and p.Enabled and (pos - root.Position).Magnitude <= p.MaxActivationDistance then
                local words = string.lower(p.ActionText .. " " .. p.ObjectText)
                local clan = C.values.autoClan and p:GetAttribute("ClanWorkPrompt") == true
                local gather = C.values.autoGather and (string.find(words, "gather") or string.find(words, "pick "))
                if clan or gather then
                    fireproximityprompt(p)
                    task.wait(p.HoldDuration + 0.5)
                end
            end
        end
    end)

    local food = page.card(1, "Quick use")
    food.toggle("autoEat", "Use quick slot when low")
    food.slider("eatSlot", "Quick slot", 1, 4, 1)
    food.slider("eatHp", "Use below HP %", 10, 90, 55)
    C.loop(2, function()
        local _, hum = C.parts()
        local r = Remotes:FindFirstChild("QuickUse")
        if C.values.autoEat and hum and r and hum.Health / hum.MaxHealth * 100 < C.values.eatHp then
            r:FireServer("use", C.values.eatSlot)
        end
    end)

    local watch = page.card(2, "Watch")
    local near = watch.label("Nobody close.")
    watch.toggle("hunted", "Warn when a player gets close")
    watch.slider("huntedRange", "Warn range (studs)", 20, 300, 80)
    C.loop(1, function()
        local _, _, root = C.parts()
        if not C.values.hunted or not root then near.Text = "Nobody close." return end
        local names = {}
        for _, e in ipairs(C.entities()) do
            if e.player and (e.root.Position - root.Position).Magnitude <= C.values.huntedRange then
                names[#names + 1] = e.player.DisplayName
            end
        end
        near.Text = #names > 0 and ("CLOSE: " .. table.concat(names, ", ")) or "Nobody close."
    end)

    local faded = {}
    local function unfade()
        for p in pairs(faded) do p.LocalTransparencyModifier = 0 end
        table.clear(faded)
    end
    watch.toggle("xray", "X-ray the map", function(v)
    local extra = UI.page("Farm", "Extra")
    local util = extra.card(1, "Utility")
    util.toggle("endlessStamina", "Endless stamina")
    local kill = extra.card(1, "Kill")
    kill.toggle("instaKill", "Instant kill")
    kill.slider("instaRange", "Range (studs)", 5, 30, 15)

    local prog = extra.card(2, "Progression")
    prog.toggle("autoTree", "Auto skill tree")
    prog.toggle("autoCraft", "Auto craft")
    prog.toggle("autoCodex", "Auto codex claim")

    util.button("Teleport to nearest shrine", Extra.shrineTp)
    util.toggle("autoQuest", "Auto quest")

        if not v then unfade() return end
        local map = workspace:FindFirstChild("Map")
        for _, p in ipairs(map and map:GetDescendants() or {}) do
    parry.toggle("autoParry", "Auto parry")
    parry.slider("parryHold", "Parry hold (s)", 0.1, 0.5, 0.25)
    parry.toggle("autoDodge", "Auto dodge")

            if p:IsA("BasePart") and p.Transparency < 0.5 then
                faded[p] = true
                p.LocalTransparencyModifier = 0.7
            end
        end
    end)
    watch.toggle("autoRejoin", "Rejoin after a disconnect")
    C.connect(game:GetService("GuiService").ErrorMessageChanged, function(message)
        if C.values.autoRejoin and message ~= "" then
            task.wait(5)
            game:GetService("TeleportService"):Teleport(game.PlaceId, C.me)
        end
    end)
    C.give(unfade)
end

    local aura = UI.page("Farm", "Aura")
    local kill = aura.card(1, "Kill Aura")
    kill.toggle("killAura", "Kill aura")
    kill.slider("auraRange", "Range (studs)", 4, 20, 8)

-- Defense, Farm, Errands pages
do
    local def = UI.page("Farm", "Defense")
    local parry = def.card(1, "Parry")
    parry.toggle("parryOn", "Auto parry timed attacks")
    parry.button("Export timings", function() Defense.export() end)
    parry.button("Import timings", function() Defense.import(game:GetService("GuiService"):GetClipboard() or "") end)
    local status = parry.label("No timings loaded")
    C.loop(2, function()
        local n = 0 for _ in pairs(Defense.attacks) do n = n + 1 end
        status.Text = n > 0 and (n .. " attack timings loaded") or "No timings loaded"
    end)

    local err = UI.page("Farm", "Errands")
    local quest = err.card(1, "Quest")
    quest.button("Talk to nearest NPC", function()
        local nearest, bestD
        for _, e in ipairs(C.entities()) do
            if not e.player then
                local d = (e.root.Position - (C.parts() and select(3, C.parts()).Position or Vector3.zero)).Magnitude
                if not bestD or d < bestD then nearest, bestD = e.model, d end
            end
        end
        if nearest then
            local ok, ending = Errands.talkTo(nearest.Name)
            quest.label(ok and ("Accepted: " .. tostring(ending)) or tostring(ending))
        end
    end)
    local phone = err.card(2, "Phone")
    phone.button("Check job info", function()
        local info = Errands.phoneInfo()
        phone.label(info and Http:JSONEncode(info) or "No job info")
    end)
    phone.label(Errands.onJob() and "On a job" or "Not on a job")
end

-- settings page, loaded last
do
local settings = UI.page("System", "Settings")
local cfg = settings.card(1, "Config")
cfg.label("Toggles and sliders save to calamity_config.json and restore on next run.")
cfg.button("Unload", C.unload)
home.show()
end
-- farm positioning from deobfuscated source
local Farm = {}
function Farm.stand(mode, cf, from, dist, side, up)
    local look = (from - cf.Position).Unit
    local right = look:Cross(Vector3.yAxis).Unit
    if mode == "behind" then return cf * CFrame.new(0, up or 0, dist or 8)
    elseif mode == "side" then return cf * CFrame.new(side or 6, up or 0, 0)
    else return cf * CFrame.new(0, up or 0, -(dist or 8)) end
end
function Farm.stride(dist, step, now, hopAt)
    if now < hopAt then return step, hopAt end
    return math.min(step * 1.4, dist), now + 0.35
end
function Farm.goTo(pos, reach, alive)
    local _, _, root = C.parts()
    if not root then return end
    local d = (pos - root.Position).Magnitude
    if d <= reach then return true end
    root.CFrame = CFrame.new(root.Position:Lerp(pos, math.min(1, 12 / d)))
    return false
end
function Farm.safeSpot()
    local zones = workspace:FindFirstChild("SafeZones")
    if not zones then return end
    local _, _, root = C.parts()
    if not root then return end
    local best, bestD
    for _, z in ipairs(zones:GetChildren()) do
        local p = z:IsA("BasePart") and z.Position
        if p then
            local d = (p - root.Position).Magnitude
            if not bestD or d < bestD then best, bestD = p, d end
        end
    end
    return best
end

-- Defense: parry timing from deobfuscated source
local Defense = { attacks = {}, blacklist = {}, whitelist = {} }
local DB_FILE = "calamity_parry.json"
local FIELDS = { frac = "number", delayMs = "number", name = "string", enabled = "boolean", minDist = "number", maxDist = "number", samples = "number" }
function Defense.clean(raw)
    local out = {}
    for id, info in pairs(type(raw) == "table" and raw or {}) do
        if type(info) == "table" and type(info.frac) == "number" then
            out[tostring(id)] = { frac = math.clamp(info.frac, 0.02, 0.98), delayMs = tonumber(info.delayMs) or 0, name = tostring(info.name or id), enabled = info.enabled ~= false }
        end
    end
    return out
end
function Defense.save()
    pcall(function()
        if type(writefile) == "function" then writefile(DB_FILE, Http:JSONEncode({ v = 2, attacks = Defense.attacks })) end
    end)
end
pcall(function()
    if type(isfile) == "function" and isfile(DB_FILE) then
        local ok, data = pcall(Http.JSONDecode, Http, readfile(DB_FILE))
        if ok and type(data) == "table" then Defense.attacks = Defense.clean(data.attacks) end
    end
end)
function Defense.export()
    local ok = pcall(function() setclipboard(Http:JSONEncode({ v = 2, attacks = Defense.attacks })) end)
    return ok
end
function Defense.import(text)
    local ok, data = pcall(Http.JSONDecode, Http, tostring(text))
    if ok and type(data) == "table" and type(data.attacks) == "table" then
        Defense.attacks = Defense.clean(data.attacks)
        Defense.save()
        return true
    end
end
local STRONG = { Hit = true, Hit1 = true, HitFrame = true, FinalHit = true, DelayedHit = true, AttackFrame = true }
function Defense.hitsFrom(marks)
    local out = {}
    for _, m in ipairs(marks) do if STRONG[m[2]] then out[#out + 1] = m[1] end end
    table.sort(out)
    return out
end
function Defense.isTimed(id) return Defense.attacks[tostring(id)] ~= nil end
function Defense.guarding(m)
    local t = Defense.attacks[tostring(m:GetAttribute("AttackId") or "")]
    if not t or not t.enabled then return false end
    local _, _, root = C.parts()
    if not root then return false end
    local d = (m:GetPivot().Position - root.Position).Magnitude
    return (not t.minDist or d >= t.minDist) and (not t.maxDist or d <= t.maxDist)
end

-- Errands: quest and phone from deobfuscated source
local Errands = {}
local job = {}
function Errands.questEnding(talk)
    local nodes = type(talk) == "table" and type(talk.extra) == "table" and talk.extra.nodes
    if type(nodes) ~= "table" then return nil end
    local queue, seen = { talk.node }, {}
    while #queue > 0 do
        local name = table.remove(queue, 1)
        local n = nodes[name]
        if n and not seen[name] then
            seen[name] = true
            local ending = type(n.Then) == "string" and string.match(n.Then, "^quest:(.+)$")
            if ending then return ending end
            for _, c in ipairs(n.Choices or {}) do
                if c.Key ~= "Q" and c.Go then table.insert(queue, c.Go) end
            end
        end
    end
    return nil
end
function Errands.talkTo(who)
    local Remotes = game:GetService("ReplicatedStorage"):FindFirstChild("Titan")
    Remotes = Remotes and Remotes:FindFirstChild("Remotes")
    local story = Remotes and Remotes:FindFirstChild("StoryAct")
    if not story then return nil, "no StoryAct remote" end
    for _ = 1, 3 do
        task.wait(0.5)
        local ok, talk = pcall(story.InvokeServer, story, "talk", who)
        if ok and type(talk) == "table" then
            local ending = Errands.questEnding(talk)
            if ending then
                local ok2 = pcall(story.InvokeServer, story, "quest", who .. "|" .. ending)
                return ok2, ending
            end
        end
    end
    return nil, tostring(who) .. " has nothing"
end
function Errands.phoneInfo()
    local Remotes = game:GetService("ReplicatedStorage"):FindFirstChild("Titan")
    Remotes = Remotes and Remotes:FindFirstChild("Remotes")
    local jobRemote = Remotes and Remotes:FindFirstChild("Job")
    if not jobRemote then return nil end
    local ok, info = pcall(jobRemote.InvokeServer, jobRemote, "Info")
    return ok and info or nil
end
function Errands.onJob()
    return C.me:GetAttribute("MissionWith") ~= nil
end
function Errands.jobFoe(m)
    local theirs, own = m:GetAttribute("Mission"), C.me:GetAttribute("MissionCallId")
    return theirs ~= nil and (own == nil or theirs == own) and m:GetAttribute("Faction") ~= "Civilian"
end

-- Kill Aura and Charge from deobfuscated source
local Aura = {}
function Aura.hostile(m)
    return C.hostile(m) and not m:GetAttribute("KnockedDown")
end
function Aura.pick(range)
    local _, _, root = C.parts()
    if not root then return end
    local best, bestD
    for _, e in ipairs(C.entities()) do
        if Aura.hostile(e.model) then
            local d = (e.root.Position - root.Position).Magnitude
            if d <= range and (not bestD or d < bestD) then best, bestD = e, d end
        end
    end
    return best
end
function Aura.swing(target)
    local _, _, root = C.parts()
    if not root or not target then return end
    local at = target.root.Position
    local look = Vector3.new(at.X, root.Position.Y, at.Z)
    if (look - root.Position).Magnitude > 0.1 then root.CFrame = CFrame.lookAt(root.Position, look) end
    C.send("Attack", true)
    task.wait(0.1)
    C.send("Attack", false)
end
C.loop(0.15, function()
    if not C.values.killAura then return end
    local target = Aura.pick(C.values.auraRange or 8)
    if target then Aura.swing(target) end
end)

-- Auto parry and dodge from deobfuscated source
local Parry = { lastBlock = 0, lastDodge = 0 }
local DIRECTION = { Back = "S", Left = "A", Right = "D", Forward = "W" }
function Parry.press(hold)
    C.send("Block", true, {})
    task.delay(hold or 0.25, function() C.send("Block", false, {}) end)
end
function Parry.dodge(dir)
    local key = DIRECTION[dir] or "S"
    C.send("Dash", true, key)
    task.delay(0.05, function() C.send("Dash", false, key) end)
end
C.loop(0.1, function()
    if not C.values.autoParry then return end
    local _, _, root = C.parts()
    if not root then return end
    for _, e in ipairs(C.entities()) do
        if C.hostile(e.model) and Defense.guarding(e.model) then
            if os.clock() - Parry.lastBlock > 1.5 then
                Parry.lastBlock = os.clock()
                Parry.press(C.values.parryHold or 0.25)
            end
            break
        end
    end
end)
C.loop(0.1, function()
    if not C.values.autoDodge then return end
    local _, _, root = C.parts()
    if not root then return end
    for _, e in ipairs(C.entities()) do
        if C.hostile(e.model) then
            local d = (e.root.Position - root.Position).Magnitude
            if d < 8 and os.clock() - Parry.lastDodge > 1.2 then
                Parry.lastDodge = os.clock()
                Parry.dodge("Back")
                break
            end
        end
    end
end)

-- Additional features from deobfuscated source
local Extra = {}
function Extra.stamina()
    if not C.values.endlessStamina then return end
    local hum = C.parts()
    if hum then hum:SetAttribute("Stamina", 100) end
end
C.loop(0.5, Extra.stamina)
function Extra.shrineTp()
    local shrines = Tags:GetTagged("Shrine")
    if #shrines == 0 then return end
    local _, _, root = C.parts()
    if not root then return end
    local nearest, bestD
    for _, s in ipairs(shrines) do
        local part = s:FindFirstChildWhichIsA("BasePart", true)
        if part then
            local d = (part.Position - root.Position).Magnitude
            if not bestD or d < bestD then nearest, bestD = part, d end
        end
    end
    if nearest then root.CFrame = nearest.CFrame + Vector3.new(0, 3, 0) end
end
function Extra.questAuto()
    if not C.values.autoQuest then return end
    local story = workspace:FindFirstChild("StoryPeople")
    if not story then return end
    for _, m in ipairs(story:GetChildren()) do
        local ok, ending = Errands.talkTo(m.Name)
        if ok then break end
    end
end
C.loop(5, Extra.questAuto)

-- Tree, Craft, Codex from deobfuscated source
local Prog = {}
function Prog.treeBuy()
    if not C.values.autoTree then return end
    local Remotes = game:GetService("ReplicatedStorage"):FindFirstChild("Titan")
    Remotes = Remotes and Remotes:FindFirstChild("Remotes")
    local tree = Remotes and Remotes:FindFirstChild("TreeBuy")
    if not tree then return end
    pcall(tree.InvokeServer, tree, "any")
end
function Prog.craft()
    if not C.values.autoCraft then return end
    local Remotes = game:GetService("ReplicatedStorage"):FindFirstChild("Titan")
    Remotes = Remotes and Remotes:FindFirstChild("Remotes")
    local craft = Remotes and Remotes:FindFirstChild("Crafting")
    if not craft then return end
    pcall(craft.InvokeServer, craft, "make", "any", 1)
end
function Prog.codex()
    if not C.values.autoCodex then return end
    local Remotes = game:GetService("ReplicatedStorage"):FindFirstChild("Titan")
    Remotes = Remotes and Remotes:FindFirstChild("Remotes")
    local journal = Remotes and Remotes:FindFirstChild("Journal")
    if not journal then return end
    pcall(journal.FireServer, journal, "claimall")
end
C.loop(10, Prog.treeBuy)
C.loop(15, Prog.craft)
C.loop(60, Prog.codex)

-- Instant kill
local Kill = {}
function Kill.insta(m)
    local hum = m:FindFirstChildOfClass("Humanoid")
    if hum and hum.Health > 0 then
        pcall(function() hum.Health = 0 end)
        pcall(function() hum:TakeDamage(hum.MaxHealth) end)
    end
end
C.loop(0.1, function()
    if not C.values.instaKill then return end
    local _, _, root = C.parts()
    if not root then return end
    for _, e in ipairs(C.entities()) do
        if C.hostile(e.model) then
            local d = (e.root.Position - root.Position).Magnitude
            if d <= (C.values.instaRange or 15) then Kill.insta(e.model) end
        end
    end
end)
