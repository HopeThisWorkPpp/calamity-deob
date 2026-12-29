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

-- Core from deobfuscated source
local Core = {}
Core.Players = game:GetService("Players")
Core.RunService = game:GetService("RunService")
Core.RS = game:GetService("ReplicatedStorage")
Core.LP = Core.Players.LocalPlayer
Core.H = {}
Core.G = { unloaded = false }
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
function Core.num(name)
    local v = tonumber(Core.LP:GetAttribute(name))
    return (v and v == v) and v or 0
end
function Core.inventory()
    local inv = Core.LP:FindFirstChild("Inventory")
    local out = {}
    if inv then
        for id, n in pairs(inv:GetAttributes()) do
            n = tonumber(n)
            if n and n > 0 then out[id] = n end
        end
    end
    return out
end
function Core.humanoid()
    local ch = Core.LP.Character
    return ch and ch:FindFirstChildOfClass("Humanoid")
end
function Core.hrp()
    local ch = Core.LP.Character
    return ch and ch:FindFirstChild("HumanoidRootPart")
end

-- Farm from deobfuscated source
local Farm = {}
function Farm.stand(target, offset)
    local hrp = Core.hrp()
    if not hrp or not target then return end
    local at = target:GetPivot().Position
    local side = Vector3.new(offset or 4, 0, 0)
    hrp.CFrame = CFrame.lookAt(at + side, at)
end
function Farm.stride(dist, step, hopAt)
    local hrp = Core.hrp()
    if not hrp then return end
    local hum = Core.humanoid()
    if hum then hum:MoveTo(hrp.Position + hrp.CFrame.LookVector * (step or 4)) end
    if hopAt and dist > hopAt then
        hrp.AssemblyLinearVelocity = Vector3.new(0, 40, 0)
    end
end
function Farm.goTo(pos, reach)
    local hrp = Core.hrp()
    if not hrp then return false end
    local hum = Core.humanoid()
    if hum then hum:MoveTo(pos) end
    local t0 = os.clock()
    while (hrp.Position - pos).Magnitude > (reach or 4) and os.clock() - t0 < 10 do
        task.wait(0.1)
    end
    return (hrp.Position - pos).Magnitude <= (reach or 4)
end
function Farm.safeSpot()
    local hrp = Core.hrp()
    if not hrp then return end
    hrp.CFrame = hrp.CFrame + Vector3.new(0, 20, 0)
end

-- Defense from deobfuscated source
local Defense = { attacks = {} }
function Defense.clean(raw)
    local out = {}
    for id, info in pairs(type(raw) == "table" and raw or {}) do
        if type(info) == "table" and type(info.frac) == "number" then
            out[tostring(id)] = { frac = math.clamp(info.frac, 0.02, 0.98), delayMs = tonumber(info.delayMs) or 0, enabled = info.enabled ~= false }
        end
    end
    return out
end
function Defense.guarding(m)
    local t = Defense.attacks[tostring(m:GetAttribute("AttackId") or "")]
    if not t or not t.enabled then return false end
    local hrp = Core.hrp()
    if not hrp then return false end
    local d = (m:GetPivot().Position - hrp.Position).Magnitude
    return (not t.minDist or d >= t.minDist) and (not t.maxDist or d <= t.maxDist)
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

-- Errands from deobfuscated source
local Errands = {}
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
    for _ = 1, 3 do
        task.wait(0.5)
        local talk = Core.invoke("StoryAct", 6, "talk", who)
        if type(talk) == "table" then
            local ending = Errands.questEnding(talk)
            if ending then
                Core.invoke("StoryAct", 6, "quest", who .. "|" .. ending)
                return true, ending
            end
        end
    end
    return false, tostring(who) .. " has nothing"
end
function Errands.phoneInfo()
    return Core.invoke("Job", 5, "Info")
end
function Errands.onJob()
    return Core.LP:GetAttribute("MissionWith") ~= nil
end

-- UI pages wired to features
local farmPage = UI.page("Farm", "Farm")
local farmCard = farmPage.card(1, "Positioning")
farmCard.button("Stand off target", function()
    local hrp = Core.hrp()
    if not hrp then return end
    for _, m in ipairs(workspace:GetChildren()) do
        if m:IsA("Model") and m:GetAttribute("Curse") then
            Farm.stand(m, 4)
            break
        end
    end
end)
farmCard.button("Go up (safe spot)", Farm.safeSpot)

local defPage = UI.page("Farm", "Defense")
local parryCard = defPage.card(1, "Parry")
parryCard.toggle("autoParry", "Auto parry")
parryCard.slider("parryHold", "Hold (s)", 0.1, 0.5, 0.25)
parryCard.toggle("autoDodge", "Auto dodge")

local errPage = UI.page("Farm", "Errands")
local questCard = errPage.card(1, "Quest")
questCard.button("Talk to nearest NPC", function()
    local hrp = Core.hrp()
    if not hrp then return end
    local nearest, bestD
    for _, m in ipairs(workspace:GetChildren()) do
        if m:IsA("Model") and m:GetAttribute("KaisenName") then
            local d = (m:GetPivot().Position - hrp.Position).Magnitude
            if not bestD or d < bestD then nearest, bestD = m, d end
        end
    end
    if nearest then
        local ok, ending = Errands.talkTo(nearest.Name)
        questCard.label(ok and ("Accepted: " .. tostring(ending)) or tostring(ending))
    end
end)
local phoneCard = errPage.card(2, "Phone")
phoneCard.button("Check job info", function()
    local info = Errands.phoneInfo()
    phoneCard.label(info and game:GetService("HttpService"):JSONEncode(info) or "No job")
end)

local extraPage = UI.page("Farm", "Extra")
local killCard = extraPage.card(1, "Kill")
killCard.toggle("instaKill", "Instant kill")
killCard.slider("instaRange", "Range", 5, 30, 15)
local utilCard = extraPage.card(2, "Utility")
utilCard.toggle("endlessStamina", "Endless stamina")
utilCard.button("Teleport to shrine", function()
    local shrines = game:GetService("CollectionService"):GetTagged("Shrine")
    local hrp = Core.hrp()
    if not hrp or #shrines == 0 then return end
    local nearest, bestD
    for _, s in ipairs(shrines) do
        local part = s:FindFirstChildWhichIsA("BasePart", true)
        if part then
            local d = (part.Position - hrp.Position).Magnitude
            if not bestD or d < bestD then nearest, bestD = part, d end
        end
    end
    if nearest then hrp.CFrame = nearest.CFrame + Vector3.new(0, 3, 0) end
end)
utilCard.toggle("autoQuest", "Auto quest")
utilCard.toggle("autoTree", "Auto skill tree")
utilCard.toggle("autoCraft", "Auto craft")
utilCard.toggle("autoCodex", "Auto codex")

-- Loops
local lastBlock, lastDodge = 0, 0
game:GetService("RunService").Heartbeat:Connect(function()
    if C.values.autoParry and os.clock() - lastBlock > 1.5 then
        local hrp = Core.hrp()
        if hrp then
            for _, m in ipairs(workspace:GetChildren()) do
                if m:IsA("Model") and Defense.guarding(m) then
                    lastBlock = os.clock()
                    Defense.press(C.values.parryHold or 0.25)
                    break
                end
            end
        end
    end
    if C.values.autoDodge and os.clock() - lastDodge > 1.2 then
        local hrp = Core.hrp()
        if hrp then
            for _, m in ipairs(workspace:GetChildren()) do
                if m:IsA("Model") and m:GetAttribute("Curse") then
                    if (m:GetPivot().Position - hrp.Position).Magnitude < 8 then
                        lastDodge = os.clock()
                        Defense.dodge("Back")
                        break
                    end
                end
            end
        end
    end
    if C.values.instaKill then
        local hrp = Core.hrp()
        if hrp then
            for _, m in ipairs(workspace:GetChildren()) do
                if m:IsA("Model") and m:GetAttribute("Curse") then
                    local d = (m:GetPivot().Position - hrp.Position).Magnitude
                    if d <= (C.values.instaRange or 15) then
                        local hum = m:FindFirstChildOfClass("Humanoid")
                        if hum then pcall(function() hum.Health = 0 end) end
                    end
                end
            end
        end
    end
    if C.values.endlessStamina then
        local hum = Core.humanoid()
        if hum then hum:SetAttribute("Stamina", 100) end
    end
    if C.values.autoTree then Core.fire("TreeBuy", "any") end
    if C.values.autoCraft then Core.invoke("Crafting", 5, "make", "any", 1) end
    if C.values.autoCodex then Core.fire("Journal", "claimall") end
end)

print("Hybrid loaded — your UI, deobfuscated features")
