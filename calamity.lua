-- wrapped for error capture
local ok, err = pcall(function()
-- core: lifecycle, config, packets, entities
local env = (type(getgenv) == "function") and getgenv() or _G
if env.TitanHub and type(env.TitanHub.unload) == "function" then env.TitanHub.unload() end
if env.Calamity and type(env.Calamity.unload) == "function" then env.Calamity.unload() end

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

-- Feature modules from deobfuscated source
local Core = {}
Core.Players = game:GetService("Players")
Core.RS = game:GetService("ReplicatedStorage")
Core.LP = Core.Players.LocalPlayer
function Core.remote(name)
    local titan = Core.RS:FindFirstChild("Titan")
    local remotes = titan and titan:FindFirstChild("Remotes")
    return remotes and remotes:FindFirstChild(name)
end
function Core.fire(name, ...)
    local r = Core.remote(name)
    if r and r:IsA("RemoteEvent") then pcall(r.FireServer, r, ...) return true end
    return false
end
function Core.invoke(name, timeout, ...)
    local r = Core.remote(name)
    if not (r and r:IsA("RemoteFunction")) then return nil end
    local args, done, result = table.pack(...), false, { n = 0 }
    task.spawn(function()
        local res = table.pack(pcall(r.InvokeServer, r, table.unpack(args, 1, args.n)))
        if res[1] then result = table.pack(table.unpack(res, 2, res.n)) end
        done = true
    end)
    local t0 = os.clock()
    while not done and os.clock() - t0 < (timeout or 5) do task.wait(0.05) end
    return table.unpack(result, 1, result.n)
end
function Core.hrp()
    local ch = Core.LP.Character
    return ch and ch:FindFirstChild("HumanoidRootPart")
end
function Core.humanoid()
    local ch = Core.LP.Character
    return ch and ch:FindFirstChildOfClass("Humanoid")
end

local Farm = {}
function Farm.stand(target, offset)
    local hrp = Core.hrp()
    if not hrp or not target then return end
    local at = target:GetPivot().Position
    hrp.CFrame = CFrame.lookAt(at + Vector3.new(offset or 4, 0, 0), at)
end
function Farm.safeSpot()
    local hrp = Core.hrp()
    if hrp then hrp.CFrame = hrp.CFrame + Vector3.new(0, 20, 0) end
end

local Defense = { attacks = {} }
function Defense.guarding(m)
    local t = Defense.attacks[tostring(m:GetAttribute("AttackId") or "")]
    if not t then return false end
    local hrp = Core.hrp()
    if not hrp then return false end
    local d = (m:GetPivot().Position - hrp.Position).Magnitude
    return d < 15
end
function Defense.press(hold)
    Core.fire("Input", "Block", true, {})
    task.delay(hold or 0.25, function() Core.fire("Input", "Block", false, {}) end)
end
function Defense.dodge(dir)
    local key = ({ Back = "S", Left = "A", Right = "D", Forward = "W" })[dir] or "S"
    Core.fire("Input", "Dash", true, key)
    task.delay(0.05, function() Core.fire("Input", "Dash", false, key) end)
end

local Errands = {}
function Errands.talkTo(who)
    local talk = Core.invoke("StoryAct", 6, "talk", who)
    if type(talk) == "table" and type(talk.extra) == "table" then
        local nodes = talk.extra.nodes
        if type(nodes) == "table" then
            for name, n in pairs(nodes) do
                if type(n.Then) == "string" and string.match(n.Then, "^quest:") then
                    Core.invoke("StoryAct", 6, "quest", who .. "|" .. string.match(n.Then, "^quest:(.+)$"))
                    return true
                end
            end
        end
    end
    return false
end
function Errands.phoneInfo()
    return Core.invoke("Job", 5, "Info")
end

-- Pages
local farmPage = UI.page("Farm", "Farm")
local farmCard = farmPage.card(1, "Positioning")
farmCard.button("Stand off target", function()
    for _, m in ipairs(workspace:GetChildren()) do
        if m:IsA("Model") and m:GetAttribute("Curse") then Farm.stand(m, 4) break end
    end
end)
farmCard.button("Safe spot", Farm.safeSpot)

local defPage = UI.page("Farm", "Defense")
local parryCard = defPage.card(1, "Parry")
parryCard.toggle("autoParry", "Auto parry")
parryCard.slider("parryHold", "Hold (s)", 0.1, 0.5, 0.25)
parryCard.toggle("autoDodge", "Auto dodge")

local errPage = UI.page("Farm", "Errands")
local questCard = errPage.card(1, "Quest")
questCard.button("Talk to nearest", function()
    local hrp = Core.hrp()
    if not hrp then return end
    local nearest, bestD
    for _, m in ipairs(workspace:GetChildren()) do
        if m:IsA("Model") and m:GetAttribute("KaisenName") then
            local d = (m:GetPivot().Position - hrp.Position).Magnitude
            if not bestD or d < bestD then nearest, bestD = m, d end
        end
    end
    if nearest then Errands.talkTo(nearest.Name) end
end)
local phoneCard = errPage.card(2, "Phone")
phoneCard.button("Check job", function()
    local info = Errands.phoneInfo()
    phoneCard.label(info and "Job active" or "No job")
end)

local extraPage = UI.page("Farm", "Extra")
local killCard = extraPage.card(1, "Kill")
killCard.toggle("instaKill", "Instant kill")
killCard.slider("instaRange", "Range", 5, 30, 15)
local utilCard = extraPage.card(2, "Utility")
utilCard.toggle("endlessStamina", "Endless stamina")

-- Loops
local lastBlock, lastDodge = 0, 0
game:GetService("RunService").Heartbeat:Connect(function()
    local hrp = Core.hrp()
    if not hrp then return end
    if C.values.autoParry and os.clock() - lastBlock > 1.5 then
        for _, m in ipairs(workspace:GetChildren()) do
            if m:IsA("Model") and Defense.guarding(m) then
                lastBlock = os.clock()
                Defense.press(C.values.parryHold or 0.25)
                break
            end
        end
    end
    if C.values.autoDodge and os.clock() - lastDodge > 1.2 then
        for _, m in ipairs(workspace:GetChildren()) do
            if m:IsA("Model") and m:GetAttribute("Curse") and (m:GetPivot().Position - hrp.Position).Magnitude < 8 then
                lastDodge = os.clock()
                Defense.dodge("Back")
                break
            end
        end
    end
    if C.values.instaKill then
        for _, m in ipairs(workspace:GetChildren()) do
            if m:IsA("Model") and m:GetAttribute("Curse") and (m:GetPivot().Position - hrp.Position).Magnitude <= (C.values.instaRange or 15) then
                local hum = m:FindFirstChildOfClass("Humanoid")
                if hum then pcall(function() hum.Health = 0 end) end
            end
        end
    end
    if C.values.endlessStamina then
        local hum = Core.humanoid()
        if hum then hum:SetAttribute("Stamina", 100) end
    end
end)

print("[calamity] hybrid loaded")
end)
if not ok then warn("[calamity] " .. tostring(err)) end
