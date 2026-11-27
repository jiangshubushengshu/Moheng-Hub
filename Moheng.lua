-- MoHeng VX Alien Gun Assist v1.7 (ASCII source, Chinese UI, violet active theme, experimental)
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

-- MoHeng v1.7 visual palette. This replaces ONLY the overlay, not the steal/shot logic.
-- All Chinese UI text below is converted to ASCII-safe byte escapes when saved.
local TweenService = game:GetService("TweenService")
local gui = Instance.new("ScreenGui")
gui.Name = "MoHeng_VX_GunAssist"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Global
local parent = lp:WaitForChild("PlayerGui")
if type(gethui) == "function" then
    local ok, value = pcall(gethui)
    if ok and value then parent = value end
end
local attached = pcall(function() gui.Parent = parent end)
if not attached then gui.Parent = lp:WaitForChild("PlayerGui") end

local COL = {
    black = Color3.fromRGB(9, 12, 22),
    panel = Color3.fromRGB(17, 22, 38),
    card = Color3.fromRGB(25, 32, 52),
    card2 = Color3.fromRGB(29, 39, 62),
    stroke = Color3.fromRGB(62, 78, 105),
    white = Color3.fromRGB(243, 249, 255),
    muted = Color3.fromRGB(157, 177, 200),
    cyan = Color3.fromRGB(64, 224, 242),
    purple = Color3.fromRGB(162, 108, 255),
    active = Color3.fromRGB(141, 107, 255), -- violet, replaces neon green
    activeBg = Color3.fromRGB(60, 42, 114), -- subtle violet button on
    red = Color3.fromRGB(238, 111, 130),
}
local function corner(obj, radius)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, radius)
    c.Parent = obj
    return c
end
local function stroke(obj, color, thickness, transparency)
    local s = Instance.new("UIStroke")
    s.Color = color
    s.Thickness = thickness or 1
    s.Transparency = transparency or 0
    s.Parent = obj
    return s
end
local function label(parentObj, content, pos, size, font, fontSize, color)
    local l = Instance.new("TextLabel")
    l.BackgroundTransparency = 1
    l.Position = pos
    l.Size = size
    l.Text = content
    l.TextColor3 = color
    l.Font = font
    l.TextSize = fontSize
    l.TextXAlignment = Enum.TextXAlignment.Left
    l.TextYAlignment = Enum.TextYAlignment.Center
    l.BorderSizePixel = 0
    l.ZIndex = 5
    l.Parent = parentObj
    return l
end
local function createButton(parentObj, name, content, pos, size, bg)
    local b = Instance.new("TextButton")
    b.Name = name
    b.Position = pos
    b.Size = size
    b.BackgroundColor3 = bg
    b.Text = content
    b.TextColor3 = COL.white
    b.Font = Enum.Font.GothamBold
    b.TextSize = 13
    b.AutoButtonColor = false
    b.BorderSizePixel = 0
    b.ZIndex = 8
    b.Parent = parentObj
    corner(b, 10)
    return b
end
local function tint(b, color)
    pcall(function()
        TweenService:Create(b, TweenInfo.new(0.17, Enum.EasingStyle.Quad,
            Enum.EasingDirection.Out), {BackgroundColor3 = color}):Play()
    end)
end

local shadow = Instance.new("Frame")
shadow.Name = "SoftShadow"
shadow.Size = UDim2.fromOffset(310, 226)
shadow.Position = UDim2.fromOffset(22, 205)
shadow.BackgroundColor3 = COL.black
shadow.BackgroundTransparency = 0.30
shadow.BorderSizePixel = 0
shadow.ZIndex = 1
shadow.Parent = gui
corner(shadow, 17)

local frame = Instance.new("Frame")
frame.Name = "Panel"
frame.Size = UDim2.fromOffset(310, 226)
frame.Position = UDim2.fromOffset(17, math.floor(
    ((workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize.Y) or 450) * 0.30))
frame.BackgroundColor3 = COL.panel
frame.BorderSizePixel = 0
frame.ZIndex = 3
frame.Parent = gui
corner(frame, 17)
stroke(frame, COL.stroke, 1, 0.24)

local accent = Instance.new("Frame")
accent.Name = "NeonLine"
accent.Position = UDim2.fromOffset(17, 0)
accent.Size = UDim2.fromOffset(276, 3)
accent.BackgroundColor3 = COL.cyan
accent.BorderSizePixel = 0
accent.ZIndex = 4
accent.Parent = frame
corner(accent, 3)
local gradient = Instance.new("UIGradient")
gradient.Color = ColorSequence.new({
    ColorSequenceKeypoint.new(0, COL.cyan),
    ColorSequenceKeypoint.new(0.50, COL.purple),
    ColorSequenceKeypoint.new(1, COL.cyan),
})
gradient.Parent = accent

local emblem = Instance.new("Frame")
emblem.Name = "BrandEmblem"
emblem.Position = UDim2.fromOffset(15, 16)
emblem.Size = UDim2.fromOffset(44, 44)
emblem.BackgroundColor3 = COL.card2
emblem.BorderSizePixel = 0
emblem.ZIndex = 4
emblem.Parent = frame
corner(emblem, 12)
stroke(emblem, COL.cyan, 1.3, 0.14)
local emblemText = label(emblem, "\229\162\168", UDim2.fromScale(0, 0),
    UDim2.fromScale(1, 1), Enum.Font.GothamBold, 25, COL.cyan)
emblemText.TextXAlignment = Enum.TextXAlignment.Center

label(frame, "MOHENG  /  VX", UDim2.fromOffset(70, 18),
    UDim2.fromOffset(158, 19), Enum.Font.GothamBold, 16, COL.white)
label(frame, "ALIEN GUN  \226\128\162  V1.7", UDim2.fromOffset(70, 39),
    UDim2.fromOffset(158, 16), Enum.Font.Gotham, 10, COL.muted)

local shrink = createButton(frame, "Minimize", "\226\136\146",
    UDim2.fromOffset(243, 18), UDim2.fromOffset(24, 27), COL.card2)
shrink.TextSize = 21
local close = createButton(frame, "Close", "\195\151",
    UDim2.fromOffset(274, 18), UDim2.fromOffset(24, 27), COL.card2)
close.TextSize = 20

local line = Instance.new("Frame")
line.Size = UDim2.fromOffset(280, 1)
line.Position = UDim2.fromOffset(15, 73)
line.BackgroundColor3 = COL.stroke
line.BackgroundTransparency = 0.54
line.BorderSizePixel = 0
line.ZIndex = 4
line.Parent = frame

local card = Instance.new("Frame")
card.Name = "StatusCard"
card.Position = UDim2.fromOffset(15, 85)
card.Size = UDim2.fromOffset(280, 60)
card.BackgroundColor3 = COL.card
card.BorderSizePixel = 0
card.ZIndex = 4
card.Parent = frame
corner(card, 11)
stroke(card, COL.stroke, 1, 0.66)

local dot = Instance.new("Frame")
dot.Name = "StatusDot"
dot.Position = UDim2.fromOffset(13, 12)
dot.Size = UDim2.fromOffset(8, 8)
dot.BackgroundColor3 = COL.muted
dot.BorderSizePixel = 0
dot.ZIndex = 6
dot.Parent = card
corner(dot, 8)
label(card, "\232\191\144\232\161\140\231\138\182\230\128\129  /  STATUS", UDim2.fromOffset(27, 8),
    UDim2.fromOffset(225, 17), Enum.Font.GothamBold, 10, COL.muted)
local statusLabel = label(card, app.status, UDim2.fromOffset(13, 25),
    UDim2.fromOffset(255, 31), Enum.Font.Gotham, 11, COL.white)
statusLabel.TextWrapped = true
statusLabel.TextYAlignment = Enum.TextYAlignment.Top
statusLabel.TextTruncate = Enum.TextTruncate.AtEnd

local toggle = createButton(frame, "AutoTaser", "\231\148\181\229\135\187  /  OFF",
    UDim2.fromOffset(15, 155), UDim2.fromOffset(166, 42), COL.card2)
stroke(toggle, COL.stroke, 1, 0.40)
local mode = createButton(frame, "Mode", "\226\154\161 \231\158\172\231\167\187",
    UDim2.fromOffset(188, 155), UDim2.fromOffset(107, 42), COL.card2)
stroke(mode, COL.purple, 1, 0.47)

local footer = label(frame, "VX \232\129\148\229\138\168  \226\128\162  \228\187\133\232\190\133\229\138\169\232\176\131\231\148\168\231\148\181\229\135\187\230\158\170", UDim2.fromOffset(16, 202),
    UDim2.fromOffset(275, 16), Enum.Font.Gotham, 10, COL.muted)
footer.TextTransparency = 0.07

-- A tiny draggable launcher which is still available while the panel is hidden.
local mini = createButton(gui, "MiniMo", "\229\162\168", frame.Position,
    UDim2.fromOffset(53, 53), COL.panel)
mini.Font = Enum.Font.GothamBold
mini.TextSize = 27
mini.TextColor3 = COL.cyan
mini.ZIndex = 20
mini.Visible = false
local miniCorner = mini:FindFirstChildOfClass("UICorner")
if miniCorner then miniCorner.CornerRadius = UDim.new(0, 14) end
local miniBorder = stroke(mini, COL.cyan, 1.9, 0.10)
local miniDot = Instance.new("Frame")
miniDot.Size = UDim2.fromOffset(7, 7)
miniDot.Position = UDim2.fromOffset(40, 6)
miniDot.BackgroundColor3 = COL.muted
miniDot.BorderSizePixel = 0
miniDot.ZIndex = 21
miniDot.Parent = mini
corner(miniDot, 7)

local function paintMini()
    miniBorder.Color = app.enabled and COL.active or COL.cyan
    miniDot.BackgroundColor3 = app.enabled and COL.active or COL.muted
    mini.TextColor3 = app.enabled and COL.active or COL.cyan
    dot.BackgroundColor3 = app.enabled and COL.active or COL.muted
end
local function syncShadow()
    shadow.Position = UDim2.new(frame.Position.X.Scale, frame.Position.X.Offset + 4,
        frame.Position.Y.Scale, frame.Position.Y.Offset + 5)
end
syncShadow()
local function clampPosition(pos, width, height)
    local camera = workspace.CurrentCamera
    local viewport = camera and camera.ViewportSize or Vector2.new(800, 450)
    local x = math.clamp(pos.X.Offset, 6, math.max(6, viewport.X - width - 6))
    local y = math.clamp(pos.Y.Offset, 6, math.max(6, viewport.Y - height - 6))
    return UDim2.fromOffset(x, y)
end
local function collapsePanel()
    if not app.active then return end
    mini.Position = frame.Position
    paintMini()
    mini.Visible = true
    frame.Visible = false
    shadow.Visible = false
end
local function expandPanel()
    if not app.active then return end
    frame.Position = clampPosition(mini.Position, 310, 226)
    syncShadow()
    frame.Visible = true
    shadow.Visible = true
    mini.Visible = false
end

local function paintControls()
    toggle.Text = app.enabled and "\231\148\181\229\135\187  /  ON" or "\231\148\181\229\135\187  /  OFF"
    tint(toggle, app.enabled and COL.activeBg or COL.card2)
    mode.Text = app.tpOnly and "\231\158\172\231\167\187\230\168\161\229\188\143" or "\233\153\132\232\191\145\230\168\161\229\188\143"
    dot.BackgroundColor3 = app.enabled and COL.active or COL.muted
    paintMini()
end
paintControls()

connections[#connections+1] = toggle.MouseButton1Click:Connect(function()
    app.enabled = not app.enabled
    app.status = app.enabled and "\230\173\163\229\156\168\231\155\145\229\144\172 VX \230\139\166\230\136\170..." or "\229\183\178\230\154\130\229\129\156"
    paintControls()
end)
connections[#connections+1] = mode.MouseButton1Click:Connect(function()
    app.tpOnly = not app.tpOnly
    app.status = app.tpOnly and "\228\187\133\229\156\168 VX \231\158\172\231\167\187\229\144\142\230\163\128\230\181\139\230\140\129\232\155\139\231\142\169\229\174\182" or "\233\153\132\232\191\145\230\140\129\232\155\139\231\142\169\229\174\182\232\191\155\229\133\165\232\140\131\229\155\180\229\141\179\229\176\157\232\175\149"
    paintControls()
end)
function app.Stop()
    app.active = false
    app.enabled = false
    for _, c in ipairs(connections) do
        pcall(function() c:Disconnect() end)
    end
    pcall(function() gui:Destroy() end)
    if env.MoHengVXGun == app then env.MoHengVXGun = nil end
end
connections[#connections+1] = close.MouseButton1Click:Connect(app.Stop)
connections[#connections+1] = shrink.MouseButton1Click:Connect(collapsePanel)

-- Keep iOS touch drag and separate moving from tapping the collapsed icon.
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
            mini.Position = clampPosition(UDim2.new(miniStartFrame.X.Scale,
                miniStartFrame.X.Offset + delta.X, miniStartFrame.Y.Scale,
                miniStartFrame.Y.Offset + delta.Y), 53, 53)
        end
    end
end)
connections[#connections+1] = UserInputService.InputEnded:Connect(function(input)
    if input == miniDragInput then miniDragging = false end
end)

-- Header drag zone, with minimize/close buttons left unobstructed.
local dragZone = createButton(frame, "DragHeader", "",
    UDim2.fromOffset(10, 9), UDim2.fromOffset(222, 58), COL.panel)
dragZone.BackgroundTransparency = 1
dragZone.ZIndex = 7
local dragging, dragInput, startInput, startFrame = false, nil, nil, nil
connections[#connections+1] = dragZone.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.Touch
        or input.UserInputType == Enum.UserInputType.MouseButton1 then
        dragging, dragInput = true, input
        startInput, startFrame = input.Position, frame.Position
    end
end)
connections[#connections+1] = UserInputService.InputChanged:Connect(function(input)
    if dragging and (input == dragInput or input.UserInputType == Enum.UserInputType.MouseMovement) then
        local delta = input.Position - startInput
        frame.Position = clampPosition(UDim2.new(startFrame.X.Scale,
            startFrame.X.Offset + delta.X, startFrame.Y.Scale,
            startFrame.Y.Offset + delta.Y), 310, 226)
        syncShadow()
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

print("[MoHeng VX v1.6] loaded: VX teleports and steals; this addon only tries Alien Gun activation")
