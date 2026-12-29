-- core: lifecycle, config, packets, entities
local env = (type(getgenv) == "function") and getgenv() or _G
if env.TitanHub then env.TitanHub.unload() end
if env.Calamity then env.Calamity.unload() end

local C = { running = true, cleanup = {}, values = {} }
local function svc(n) return game:GetService(n) end
local Players, RS, Http, Tags = svc("Players"), svc("ReplicatedStorage"), svc("HttpService"), svc("CollectionService")
C.me = Players.LocalPlayer
C.GAME_PLACE, C.MENU_PLACE = 92364864530407, 113191753203169
local PACKET_INPUT = 0x03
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
