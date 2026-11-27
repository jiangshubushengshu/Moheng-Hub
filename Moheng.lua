-- MoHeng VX Alien Gun Assist v1.5 (ASCII source, Chinese UI, compact mode, experimental)
-- Steal An Egg | run alongside Venyx/VX | Delta iOS
-- VX alone controls teleport/intercept/steal. This ONLY activates your real Alien Gun.
-- No Venyx private integration: TP mode uses movement to infer an interception.
-- Targets only players confirmed carrying field eggs via EggState. Fails CLOSED.
-- Never attempts to fire while YOU are carrying an egg.

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local lp = Players.LocalPlayer
local env = (type(getgenv) == "function" and getgenv()) or _G

if env.MoHengVXGun and type(env.MoHengVXGun.Stop) == "function" then
    pcall(env.MoHengVXGun.Stop)
end
-- Close the older assistant script if still active.
if env.MoHengAutoRay and type(env.MoHengAutoRay.Stop) == "function" then
    pcall(env.MoHengAutoRay.Stop)
end

local CFG = {
    scanInterval = 0.15,
    maxDistance = 13,       -- ESTIMATE; Alien Gun area-of-effect range unverified
    cooldown = 5,
    teleportThreshold = 22, -- studs moved suddenly between checks
    teleportWindow = 3.5,   -- seconds after a detected VX teleport
}

local app = {
    active = true,
    enabled = false,
    tpOnly = true,          -- default: only during recent teleport/interception
    firing = false,
    lastShot = -math.huge,
    tpUntil = 0,
    status = "\229\190\133\229\145\189\239\188\154\232\175\183\229\133\136\229\188\128\229\144\175\032\086\088\032\232\135\170\229\138\168\230\138\162\232\155\139",
}
env.MoHengVXGun = app
local connections = {}

local function rootOf(player)
    local c = player.Character
    local h = c and c:FindFirstChildOfClass("Humanoid")
    local r = c and c:FindFirstChild("HumanoidRootPart")
    if c and h and h.Health > 0 and r then return r, h end
    return nil
end

local function isEggTool(inst)
    if not inst:IsA("Tool") then return false end
    local t = inst:GetAttribute("ItemType")
    if t == "Egg" or t == "AssetEgg" then return true end
    if inst:GetAttribute("EggUid") ~= nil then return true end
    -- Some versions put the carried field egg in an equipped Tool.
    return inst.Name:lower():find("egg", 1, true) ~= nil
end

local function selfHasEggTool()
    local char = lp.Character
    if not char then return true end -- fail closed while respawning
    for _, obj in ipairs(char:GetChildren()) do
        if isEggTool(obj) then return true end
    end
    return false
end

local function findGun()
    local containers = {lp.Character, lp:FindFirstChildOfClass("Backpack")}
    for _, c in ipairs(containers) do
        if c then
            for _, tool in ipairs(c:GetChildren()) do
                if tool:IsA("Tool") then
                    local n = tool.Name:lower():gsub("[%s_%-]", "")
                    if n:find("aliengun", 1, true) or n:find("raygun", 1, true)
                        or n:find("taser", 1, true) or n:find("stungun", 1, true)
                        or n:find(string.char(231,148,181,229,135,187,230,158,170), 1, true) then
                        return tool
                    end
                end
            end
        end
    end
    return nil
end

local EggState = nil
local lastResolve = -math.huge
local function resolveEggState()
    if EggState and type(EggState.ReadFieldEggs) == "function" then return true end
    if os.clock() - lastResolve < 5 then return false end
    lastResolve = os.clock()
    local ok, mod = pcall(function()
        local client = RS:FindFirstChild("Client")
        local module = client and client:FindFirstChild("EggState")
        if not (module and module:IsA("ModuleScript")) then return nil end
        return require(module)
    end)
    if ok and type(mod) == "table" and type(mod.ReadFieldEggs) == "function" then
        EggState = mod
        return true
    end
    return false
end

-- Only trust a known carrier user ID from the game client EggState snapshot.
-- No guessing from distance, player movement, or a nearby floor egg.
local function carriedUserIds()
    if not resolveEggState() then return nil end
    local ok, snap = pcall(EggState.ReadFieldEggs)
    if not ok or type(snap) ~= "table" then return nil end
    local records = snap.Records
    if type(records) ~= "table" then return nil end
    local result = {}
    for _, data in pairs(records) do
        if type(data) == "table" then
            local raw = data.CarrierUserId or data.Carrier
            local uid = tonumber(raw)
            if uid and uid > 0 then
                local state = data.State
                -- If State is exposed, only accept carried field eggs.
                if state == nil or state == "Carried" or state == 2 then
                    result[uid] = true
                end
            end
        end
    end
    return result
end

local function closestCarrier(myPos, carriers)
    local best, distance = nil, CFG.maxDistance
    for _, player in ipairs(Players:GetPlayers()) do
        if player ~= lp and carriers[player.UserId] then
            local root = rootOf(player)
            if root then
                local d = (root.Position - myPos).Magnitude
                if d <= distance then
                    best, distance = player, d
                end
            end
        end
    end
    return best
end

local function fireOnce(target)
    if app.firing or not app.enabled or not app.active then return end
    local myRoot, humanoid = rootOf(lp)
    local enemyRoot = rootOf(target)
    if not myRoot or not enemyRoot or not humanoid then return end
    if (myRoot.Position - enemyRoot.Position).Magnitude > CFG.maxDistance then return end
    if selfHasEggTool() then app.status = "\228\189\160\230\173\163\229\156\168\230\139\191\232\155\139\239\188\154\229\183\178\231\166\129\230\173\162\231\148\181\229\135\187"; return end
    local before = carriedUserIds()
    if not before or before[lp.UserId] or not before[target.UserId] then
        app.status = "\230\140\129\232\155\139\231\142\169\229\174\182\229\183\178\229\143\152\229\140\150\239\188\154\229\143\150\230\182\136\231\148\181\229\135\187"
        return
    end
    local gun = findGun()
    if not gun then app.status = "\232\131\140\229\140\133\228\184\173\230\156\170\230\137\190\229\136\176\229\164\150\230\152\159\231\148\181\229\135\187\230\158\170"; return end

    app.firing = true
    local char = lp.Character
    local oldTool = char and char:FindFirstChildOfClass("Tool")
    local ok, err = pcall(function()
        if gun.Parent ~= char then
            humanoid:EquipTool(gun)
            task.wait(0.13)
        end
        if not app.active or not app.enabled then error("\231\148\181\229\135\187\229\183\178\229\133\179\233\151\173") end
        if gun.Parent ~= char then error("\229\164\150\230\152\159\231\148\181\229\135\187\230\158\170\232\163\133\229\164\135\229\164\177\232\180\165") end
        if selfHasEggTool() then error("\228\189\160\230\173\163\229\156\168\230\139\191\232\155\139") end
        local fresh = carriedUserIds()
        local newRoot = rootOf(target)
        if not fresh or fresh[lp.UserId] or not fresh[target.UserId] or not newRoot then
            error("\230\140\129\232\155\139\231\142\169\229\174\182\229\183\178\229\143\152\229\140\150\239\188\154\228\184\141\231\148\181\229\135\187")
        end
        if (myRoot.Position - newRoot.Position).Magnitude > CFG.maxDistance then
            error("\231\155\174\230\160\135\229\183\178\231\187\143\232\182\133\229\135\186\232\183\157\231\166\187")
        end
        -- Alien Gun appears to be an area stun: no camera/aim hooks needed.
        app.lastShot = os.clock()
        gun:Activate()
        task.wait(0.12)
        gun:Deactivate()
    end)

    -- Don't undo a gear change that VX may have done during this shot.
    pcall(function()
        if gun.Parent == char and app.active then
            if oldTool and oldTool ~= gun and oldTool.Parent then
                humanoid:EquipTool(oldTool)
            elseif not oldTool then
                humanoid:UnequipTools()
            end
        end
    end)
    app.status = ok and ("\229\183\178\229\176\157\232\175\149\231\148\181\229\135\187\239\188\154" .. target.Name .. "\239\188\136\230\152\175\229\144\166\229\145\189\228\184\173\229\190\133\233\170\140\232\175\129\239\188\137")
        or ("\230\156\172\230\172\161\230\156\170\231\148\181\229\135\187\239\188\154" .. tostring(err):sub(1, 45))
    app.firing = false
end

-- Touch-friendly overlay: ON/OFF, strict VX-teleport mode, and stop.
local gui = Instance.new("ScreenGui")
gui.Name = "MoHeng_VX_GunAssist"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
local parent = lp:WaitForChild("PlayerGui")
if type(gethui) == "function" then
    local ok, value = pcall(gethui)
    if ok and value then parent = value end
end
local attached = pcall(function() gui.Parent = parent end)
if not attached then gui.Parent = lp:WaitForChild("PlayerGui") end

local frame = Instance.new("Frame")
frame.Size = UDim2.fromOffset(274, 139)
frame.Position = UDim2.new(0, 15, 0.38, 0)
frame.BackgroundColor3 = Color3.fromRGB(25, 29, 39)
frame.BorderSizePixel = 0
frame.Parent = gui
Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 9)

local title = Instance.new("TextLabel")
title.Position = UDim2.fromOffset(8, 2)
title.Size = UDim2.fromOffset(224, 27)
title.BackgroundTransparency = 1
title.Text = "\229\162\168\232\161\161\032\194\183\032\086\088\032\231\148\181\229\135\187\229\141\143\229\138\169\032\086\049\046\053"
title.TextColor3 = Color3.new(1, 1, 1)
title.TextSize = 14
title.Font = Enum.Font.GothamBold
title.Parent = frame

-- Tap the minus button to hide the big panel. The small square keeps running.
local shrink = Instance.new("TextButton")
shrink.Name = "Minimize"
shrink.Position = UDim2.fromOffset(242, 4)
shrink.Size = UDim2.fromOffset(25, 24)
shrink.Text = "-"
shrink.TextSize = 20
shrink.Font = Enum.Font.GothamBold
shrink.TextColor3 = Color3.new(1, 1, 1)
shrink.BackgroundColor3 = Color3.fromRGB(57, 64, 82)
shrink.ZIndex = 5
shrink.Parent = frame
Instance.new("UICorner", shrink).CornerRadius = UDim.new(0, 6)

-- Mini icon: a 48x48 square displaying the Chinese character Mo.
local mini = Instance.new("TextButton")
mini.Name = "MiniMo"
mini.Position = frame.Position
mini.Size = UDim2.fromOffset(48, 48)
mini.Text = "\229\162\168"
mini.Font = Enum.Font.GothamBold
mini.TextSize = 25
mini.TextColor3 = Color3.new(1, 1, 1)
mini.BackgroundColor3 = Color3.fromRGB(57, 64, 82)
mini.BorderSizePixel = 0
mini.Visible = false
mini.ZIndex = 10
mini.Parent = gui
Instance.new("UICorner", mini).CornerRadius = UDim.new(0, 10)

local function paintMini()
    mini.BackgroundColor3 = app.enabled and Color3.fromRGB(30, 133, 86)
        or Color3.fromRGB(57, 64, 82)
end

local function collapsePanel()
    if not app.active then return end
    mini.Position = frame.Position
    paintMini()
    mini.Visible = true
    frame.Visible = false
end

local function expandPanel()
    if not app.active then return end
    frame.Position = mini.Position
    frame.Visible = true
    mini.Visible = false
end

local function button(text, x, width)
    local b = Instance.new("TextButton")
    b.Position = UDim2.fromOffset(x, 35)
    b.Size = UDim2.fromOffset(width, 31)
    b.Text = text
    b.TextSize = 12
    b.Font = Enum.Font.GothamBold
    b.TextColor3 = Color3.new(1,1,1)
    b.BackgroundColor3 = Color3.fromRGB(64,68,85)
    b.Parent = frame
    Instance.new("UICorner", b).CornerRadius = UDim.new(0, 6)
    return b
end
local toggle = button("\231\148\181\229\135\187\239\188\154\229\133\179\233\151\173", 8, 91)
local mode = button("\230\168\161\229\188\143\239\188\154\231\158\172\231\167\187", 105, 94)
local close = button("\229\133\179\233\151\173\232\132\154\230\156\172", 205, 61)

local statusLabel = Instance.new("TextLabel")
statusLabel.Position = UDim2.fromOffset(8, 72)
statusLabel.Size = UDim2.fromOffset(257, 59)
statusLabel.BackgroundTransparency = 1
statusLabel.TextWrapped = true
statusLabel.TextXAlignment = Enum.TextXAlignment.Left
statusLabel.TextYAlignment = Enum.TextYAlignment.Top
statusLabel.TextSize = 12
statusLabel.Font = Enum.Font.Gotham
statusLabel.TextColor3 = Color3.fromRGB(200, 215, 228)
statusLabel.Text = app.status
statusLabel.Parent = frame

connections[#connections+1] = toggle.MouseButton1Click:Connect(function()
    app.enabled = not app.enabled
    toggle.Text = app.enabled and "\231\148\181\229\135\187\239\188\154\229\188\128\229\144\175" or "\231\148\181\229\135\187\239\188\154\229\133\179\233\151\173"
    toggle.BackgroundColor3 = app.enabled and Color3.fromRGB(30, 133, 86) or Color3.fromRGB(125, 53, 53)
    app.status = app.enabled and "\230\173\163\229\156\168\231\155\145\229\144\172\032\086\088\032\230\139\166\230\136\170\046\046\046" or "\229\183\178\230\154\130\229\129\156"
    paintMini()
end)
connections[#connections+1] = mode.MouseButton1Click:Connect(function()
    app.tpOnly = not app.tpOnly
    mode.Text = app.tpOnly and "\230\168\161\229\188\143\239\188\154\231\158\172\231\167\187" or "\230\168\161\229\188\143\239\188\154\233\153\132\232\191\145"
    app.status = app.tpOnly and "\231\158\172\231\167\187\230\168\161\229\188\143\239\188\154\230\163\128\230\181\139\231\158\172\231\167\187\229\144\142\230\137\141\229\176\157\232\175\149\231\148\181\229\135\187" or "\233\153\132\232\191\145\230\168\161\229\188\143\239\188\154\230\163\128\230\181\139\233\157\160\232\191\145\231\154\132\230\140\129\232\155\139\231\142\169\229\174\182"
end)

function app.Stop()
    app.active = false
    app.enabled = false
    for _, c in ipairs(connections) do pcall(function() c:Disconnect() end) end
    pcall(function() gui:Destroy() end)
    if env.MoHengVXGun == app then env.MoHengVXGun = nil end
end
connections[#connections+1] = close.MouseButton1Click:Connect(app.Stop)

connections[#connections+1] = shrink.MouseButton1Click:Connect(collapsePanel)
-- Allow dragging the mini icon, but distinguish a drag from a tap to reopen.
local miniDragging, miniDragInput, miniStartInput, miniStartFrame = false, nil, nil, nil
local miniMoved = false
connections[#connections+1] = mini.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.Touch
        or input.UserInputType == Enum.UserInputType.MouseButton1 then
        miniDragging, miniDragInput = true, input
        miniStartInput, miniStartFrame = input.Position, mini.Position
        miniMoved = false
    end
end)
connections[#connections+1] = mini.MouseButton1Click:Connect(function()
    if miniMoved then
        miniMoved = false
        return
    end
    expandPanel()
end)
connections[#connections+1] = UserInputService.InputChanged:Connect(function(input)
    if miniDragging and (input == miniDragInput
        or input.UserInputType == Enum.UserInputType.MouseMovement) then
        local delta = input.Position - miniStartInput
        if delta.Magnitude > 9 then miniMoved = true end
        if miniMoved then
            mini.Position = UDim2.new(miniStartFrame.X.Scale, miniStartFrame.X.Offset + delta.X,
                miniStartFrame.Y.Scale, miniStartFrame.Y.Offset + delta.Y)
        end
    end
end)
connections[#connections+1] = UserInputService.InputEnded:Connect(function(input)
    if input == miniDragInput then miniDragging = false end
end)

local dragging, dragInput, startInput, startFrame = false, nil, nil, nil
connections[#connections+1] = title.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.Touch
        or input.UserInputType == Enum.UserInputType.MouseButton1 then
        dragging, dragInput = true, input
        startInput, startFrame = input.Position, frame.Position
    end
end)
connections[#connections+1] = UserInputService.InputChanged:Connect(function(input)
    if dragging and (input == dragInput or input.UserInputType == Enum.UserInputType.MouseMovement) then
        local delta = input.Position - startInput
        frame.Position = UDim2.new(startFrame.X.Scale, startFrame.X.Offset + delta.X,
            startFrame.Y.Scale, startFrame.Y.Offset + delta.Y)
    end
end)
connections[#connections+1] = UserInputService.InputEnded:Connect(function(input)
    if input == dragInput then dragging = false end
end)

local lastPosition, lastSampleTime = nil, nil
local lastChar = nil
-- VX owns all movement. This loop only watches proximity + carried-egg state.
task.spawn(function()
    while app.active do
        local ok, err = pcall(function()
            local root = rootOf(lp)
            local now = os.clock()
            local char = lp.Character
            if char ~= lastChar then
                lastChar, lastPosition, lastSampleTime = char, nil, nil
                app.tpUntil = 0
            end
            if root then
                if lastPosition and lastSampleTime and now - lastSampleTime < 0.6 then
                    if (root.Position - lastPosition).Magnitude >= CFG.teleportThreshold then
                        app.tpUntil = now + CFG.teleportWindow
                    end
                end
                lastPosition, lastSampleTime = root.Position, now
            else
                lastPosition, lastSampleTime = nil, nil
            end

            if not app.enabled or app.firing then return end
            if not root then app.status = "\231\173\137\229\190\133\232\167\146\232\137\178\229\138\160\232\189\189"; return end
            if selfHasEggTool() then app.status = "\228\189\160\230\173\163\229\156\168\230\139\191\232\155\139\239\188\154\230\154\130\229\129\156\231\148\181\229\135\187"; return end
            if not findGun() then app.status = "\230\156\170\230\137\190\229\136\176\229\164\150\230\152\159\231\148\181\229\135\187\230\158\170"; return end
            if app.tpOnly and now > app.tpUntil then
                app.status = "\231\173\137\229\190\133\032\086\088\032\231\158\172\231\167\187\230\139\166\230\136\170"
                return
            end
            local carriers = carriedUserIds()
            if not carriers then
                app.status = "\230\151\160\230\179\149\232\175\187\229\143\150\230\140\129\232\155\139\231\138\182\230\128\129\239\188\154\229\174\137\229\133\168\230\154\130\229\129\156\231\148\181\229\135\187"
                return
            end
            if carriers[lp.UserId] then app.status = "\228\189\160\230\173\163\229\156\168\230\139\191\232\155\139\239\188\154\230\154\130\229\129\156\231\148\181\229\135\187"; return end
            local target = closestCarrier(root.Position, carriers)
            if not target then
                app.status = "\231\173\137\229\190\133\233\157\160\232\191\145\230\173\163\229\156\168\230\139\191\232\155\139\231\154\132\231\142\169\229\174\182"
                return
            end
            if now - app.lastShot < CFG.cooldown then
                app.status = "\229\143\145\231\142\176\231\155\174\230\160\135\239\188\154" .. target.Name .. "\239\188\136\229\134\183\229\141\180\228\184\173\239\188\137"
                return
            end
            fireOnce(target)
        end)
        if not ok then app.status = "\230\163\128\230\181\139\229\188\130\229\184\184\239\188\154" .. tostring(err):sub(1, 52) end
        if app.active then pcall(function() statusLabel.Text = app.status end) end
        task.wait(CFG.scanInterval)
    end
end)

print("[MoHeng VX v1.5] loaded: VX teleports and steals; this addon only tries Alien Gun activation")
