local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local LocalPlayer = Players.LocalPlayer
local Camera = workspace.CurrentCamera

--
--  REMOTE
-- ============================================================
local Block = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Block")

--
--  CONFIGURAÇÕES PADRÃO

local Config = {
    Enabled = false,
    Debug = false,
    
    DetectionRange = 14,
    PredictionTime = 0.12,
    HoldTime = 0.10,
    ReactionDelay = 0.02,
    Cooldown = 0.45,
    
    Weight = {
        FacingPlayer = 30,
        CloseRange = 25,
        Approaching = 20,
        AttackAnim = 40,
        HighSpeed = 15,
        HitboxDetected = 50,
        TrailDetected = 20,
        SoundDetected = 20,
        StateChange = 15,
    },
    
    ThreatThreshold = 55,
}


--  ESTADO INTERNO

local State = {
    LastParryTime = 0,
    IsBlocking = false,
    CurrentTarget = nil,
}

--  UTILITÁRIOS


local function getChar()
    return LocalPlayer.Character
end

local function getRootPart(char)
    return char and char:FindFirstChild("HumanoidRootPart")
end

local function getHumanoid(char)
    return char and char:FindFirstChildOfClass("Humanoid")
end

local function isAlive(char)
    local hum = getHumanoid(char)
    return hum and hum.Health > 0
end


--  PARRY

local function fireParry(reason)
    local now = tick()
    if State.IsBlocking then return end
    if (now - State.LastParryTime) < Config.Cooldown then return end
    
    State.LastParryTime = now
    State.IsBlocking = true
    
    if Config.Debug then
        DebugUpdate("PARRY TRIGGER: " .. reason)
    end
    
    -- Reaction delay
    if Config.ReactionDelay > 0 then
        wait(Config.ReactionDelay)
    end
    
    -- Fire block
    pcall(function()
        Block:FireServer(true)
    end)
    
    -- Hold
    wait(Config.HoldTime)
    
    -- Release
    pcall(function()
        Block:FireServer(false)
    end)
    
    State.IsBlocking = false
end

--  ANÁLISE DE ANIMAÇÕES


local ATTACK_KEYWORDS = {
    "attack", "swing", "slash", "hit", "strike", "punch",
    "combo", "cast", "throw", "kick", "smash", "stab",
    "ataque", "golpe", "corte",
}

local function isAttackAnimPlaying(char)
    local hum = getHumanoid(char)
    if not hum then return false end
    
    local animator = hum:FindFirstChildOfClass("Animator")
    if not animator then return false end
    
    for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
        local name = track.Name:lower()
        for _, kw in ipairs(ATTACK_KEYWORDS) do
            if name:find(kw) then
                return true
            end
        end
    end
    return false
end



--  DETECÇÕES AVANÇADAS


local HITBOX_KEYWORDS = {"hitbox", "hurtbox", "damagepart", "attackbox", "sword_dmg"}

local function hasActiveHitbox(char)
    for _, v in ipairs(char:GetDescendants()) do
        if v:IsA("BasePart") then
            local name = v.Name:lower()
            for _, kw in ipairs(HITBOX_KEYWORDS) do
                if name:find(kw) then return true end
            end
        end
    end
    return false
end

local function hasActiveTrail(char)
    for _, v in ipairs(char:GetDescendants()) do
        if (v:IsA("Trail") or v:IsA("ParticleEmitter") or v:IsA("Beam")) and v.Enabled then
            return true
        end
    end
    return false
end

local ATTACK_SOUND_KEYWORDS = {"swing", "slash", "attack", "whoosh", "hit", "sword"}

local function hasAttackSound(char)
    for _, v in ipairs(char:GetDescendants()) do
        if v:IsA("Sound") and v.IsPlaying then
            local name = v.Name:lower()
            for _, kw in ipairs(ATTACK_SOUND_KEYWORDS) do
                if name:find(kw) then return true end
            end
        end
    end
    return false
end


--  AVALIAÇÃO DE AMEAÇA


local function evaluateThreat(targetChar)
    local myChar = getChar()
    if not myChar or not isAlive(myChar) then return 0, {} end
    
    local myRoot = getRootPart(myChar)
    local tRoot = getRootPart(targetChar)
    if not myRoot or not tRoot then return 0, {} end
    
    local dist = (myRoot.Position - tRoot.Position).Magnitude
    if dist > Config.DetectionRange then return 0, {} end
    
    local score = 0
    local signals = {}
    
    -- Proximidade
    local proximity = 1 - (dist / Config.DetectionRange)
    local closeScore = math.floor(proximity * Config.Weight.CloseRange)
    score = score + closeScore
    if closeScore > 5 then
        table.insert(signals, "Dist " .. string.format("%.1f", dist) .. "s")
    end
    
    -- Olhando para mim?
    local toMe = (myRoot.Position - tRoot.Position).Unit
    local lookVec = tRoot.CFrame.LookVector
    local dot = lookVec:Dot(toMe)
    if dot > 0.5 then
        score = score + Config.Weight.FacingPlayer
        table.insert(signals, "Olhando")
    end
    
    -- Aproximando?
    local velocity = tRoot.AssemblyLinearVelocity
    local approachDot = velocity.Unit:Dot(toMe)
    if approachDot > 0.3 and velocity.Magnitude > 2 then
        score = score + Config.Weight.Approaching
        table.insert(signals, "Aprox " .. string.format("%.1f", velocity.Magnitude))
    end
    
    -- Alta velocidade
    if velocity.Magnitude > 18 then
        score = score + Config.Weight.HighSpeed
        table.insert(signals, "Velo")
    end
    
    -- Animação de ataque
    if isAttackAnimPlaying(targetChar) then
        score = score + Config.Weight.AttackAnim
        table.insert(signals, "Anim")
    end
    
    -- Hitbox
    if hasActiveHitbox(targetChar) then
        score = score + Config.Weight.HitboxDetected
        table.insert(signals, "Hitbox")
    end
    
      -- Trail/Particle
    if hasActiveTrail(targetChar) then
        score = score + Config.Weight.TrailDetected
        table.insert(signals, "Trail")
    end
    
    -- Som
    if hasAttackSound(targetChar) then
        score = score + Config.Weight.SoundDetected
        table.insert(signals, "Som")
    end
    
    -- Previsão temporal
    if velocity.Magnitude > 1 then
        local timeToReach = dist / velocity.Magnitude
        if timeToReach < Config.PredictionTime + 0.2 then
            score = score + 10
            table.insert(signals, "ETA " .. string.format("%.2f", timeToReach))
        end
    end
    
    return score, signals
end

-- ============================================================
--  SCAN DE AMEAÇAS
-- ============================================================
local function scanThreats()
    local myChar = getChar()
    if not myChar or not isAlive(myChar) then return end
    
    local bestScore = 0
    local bestTarget = nil
    local bestSignals = {}
    
    -- Characters na workspace
    for _, model in ipairs(workspace:GetChildren()) do
        if model ~= myChar and model:IsA("Model") then
            local hum = getHumanoid(model)
            if hum and hum.Health > 0 then
                local score, signals = evaluateThreat(model)
                if score > bestScore then
                    bestScore = score
                    bestTarget = model
                    bestSignals = signals
                end
            end
        end
    end
    
    -- Players
    for _, player in ipairs(Players:GetPlayers()) do
        if player ~= LocalPlayer then
            local char = player.Character
            if char and isAlive(char) then
                local score, signals = evaluateThreat(char)
                if score > bestScore then
                    bestScore = score
                    bestTarget = char
                    bestSignals = signals
                end
            end
        end
    end
    
    State.CurrentTarget = bestTarget
    
    if bestScore >= Config.ThreatThreshold then
        local reason = table.concat(bestSignals, " | ")
        fireParry(reason)
    end
    
    -- Update debug
    if Config.Debug then
        if bestTarget then
            local myRoot = getRootPart(myChar)
            local tRoot = getRootPart(bestTarget)
            if myRoot and tRoot then
                local dist = (myRoot.Position - tRoot.Position).Magnitude
                local cd = math.max(0, Config.Cooldown - (tick() - State.LastParryTime))
                DebugUpdate(string.format(
                    "Alvo: %s\nDist: %.1f studs\nScore: %d\nSinais: %s\nCooldown: %.2fs",
                    bestTarget.Name,
                    dist,
                    bestScore,
                    table.concat(bestSignals, ", "),
                    cd
                ))
            end
        else
            DebugUpdate("Nenhuma ameaça")
        end
    end
end

--

--  GUI MOBILE
-- ============================================================
local ScreenGui = Instance.new("ScreenGui")
local MainFrame = Instance.new("Frame")
local HeaderFrame = Instance.new("Frame")
local TitleText = Instance.new("TextLabel")
local MinimizeButton = Instance.new("TextButton")
local BodyFrame = Instance.new("ScrollingFrame")
local DebugFrame = Instance.new("Frame")
local DebugText = Instance.new("TextLabel")

function DebugUpdate(msg)
    DebugText.Text = msg
end

local function CreateGUI()
    ScreenGui = Instance.new("ScreenGui")
    ScreenGui.Name = "AutoParryGUI"
    ScreenGui.ResetOnSpawn = false
    ScreenGui.Parent = LocalPlayer:FindFirstChild("PlayerGui") or game.CoreGui
    
    -- Main Frame
    MainFrame = Instance.new("Frame")
    MainFrame.Name = "MainFrame"
    MainFrame.Size = UDim2.new(0, 330, 0, 440)
    MainFrame.Position = UDim2.new(0.5, -165, 0.5, -220)
    MainFrame.BackgroundColor3 = Color3.fromRGB(20, 20, 30)
    MainFrame.BorderSizePixel = 0
    MainFrame.Active = true
    MainFrame.Draggable = true
    MainFrame.Parent = ScreenGui
    
    local Corner = Instance.new("UICorner")
    Corner.CornerRadius = UDim.new(0, 12)
    Corner.Parent = MainFrame
    
    -- Header
    HeaderFrame = Instance.new("Frame")
    HeaderFrame.Name = "Header"
    HeaderFrame.Size = UDim2.new(1, 0, 0, 50)
    HeaderFrame.BackgroundColor3 = Color3.fromRGB(30, 30, 45)
    HeaderFrame.BorderSizePixel = 0
    HeaderFrame.Parent = MainFrame
    
    local HeaderCorner = Instance.new("UICorner")
    HeaderCorner.CornerRadius = UDim.new(0, 12)
    HeaderCorner.Parent = HeaderFrame
    
    -- Title
    TitleText = Instance.new("TextLabel")
    TitleText.Size = UDim2.new(1, -60, 1, 0)
    TitleText.Position = UDim2.new(0, 15, 0, 0)
    TitleText.BackgroundTransparency = 1
    TitleText.Text = "⚔ AUTO PARRY"
    TitleText.TextColor3 = Color3.fromRGB(255, 255, 255)
    TitleText.TextSize = 22
    TitleText.Font = Enum.Font.GothamBold
    TitleText.TextXAlignment = Enum.TextXAlignment.Left
    TitleText.Parent = HeaderFrame
    
    -- Minimize Button
    MinimizeButton = Instance.new("TextButton")
    MinimizeButton.Size = UDim2.new(0, 40, 0, 40)
    MinimizeButton.Position = UDim2.new(1, -50, 0, 5)
    MinimizeButton.BackgroundColor3 = Color3.fromRGB(60, 60, 80)
    MinimizeButton.Text = "−"
    MinimizeButton.TextColor3 = Color3.fromRGB(255, 255, 255)
    MinimizeButton.TextSize = 30
    MinimizeButton.Font = Enum.Font.GothamBold
    MinimizeButton.BorderSizePixel = 0
    MinimizeButton.Parent = HeaderFrame
    
    local MinCorner = Instance.new("UICorner")
    MinCorner.CornerRadius = UDim.new(0, 8)
    MinCorner.Parent = MinimizeButton
    
        
    -- Body (Scrolling)
    BodyFrame = Instance.new("ScrollingFrame")
    BodyFrame.Size = UDim2.new(1, 0, 1, -50)
    BodyFrame.Position = UDim2.new(0, 0, 0, 50)
    BodyFrame.BackgroundTransparency = 1
    BodyFrame.BorderSizePixel = 0
    BodyFrame.ScrollBarThickness = 8
    BodyFrame.ScrollBarImageColor3 = Color3.fromRGB(80, 80, 100)
    BodyFrame.CanvasSize = UDim2.new(0, 0, 0, 900)
    BodyFrame.Parent = MainFrame
    
    local UIListLayout = Instance.new("UIListLayout")
    UIListLayout.Padding = UDim.new(0, 8)
    UIListLayout.FillDirection = Enum.FillDirection.Vertical
    UIListLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
    UIListLayout.Parent = BodyFrame
    
    -- Debug Frame
    DebugFrame = Instance.new("Frame")
    DebugFrame.Name = "DebugFrame"
    DebugFrame.Size = UDim2.new(0.92, 0, 0, 120)
    DebugFrame.BackgroundColor3 = Color3.fromRGB(10, 10, 18)
    DebugFrame.BorderSizePixel = 0
    DebugFrame.Visible = false
    DebugFrame.Parent = BodyFrame
    
    local DebugCorner = Instance.new("UICorner")
    DebugCorner.CornerRadius = UDim.new(0, 8)
    DebugCorner.Parent = DebugFrame
    
    DebugText = Instance.new("TextLabel")
    DebugText.Size = UDim2.new(1, -16, 1, -12)
    DebugText.Position = UDim2.new(0, 8, 0, 6)
    DebugText.BackgroundTransparency = 1
    DebugText.Text = ""
    DebugText.TextColor3 = Color3.fromRGB(0, 255, 100)
    DebugText.TextSize = 13
    DebugText.Font = Enum.Font.Code
    DebugText.TextXAlignment = Enum.TextXAlignment.Left
    DebugText.TextYAlignment = Enum.TextYAlignment.Top
    DebugText.TextWrapped = true
    DebugText.Parent = DebugFrame
end

local function CreateSection(text)
    local Section = Instance.new("TextLabel")
    Section.Size = UDim2.new(0.85, 0, 0, 24)
    Section.BackgroundTransparency = 1
    Section.Text = text
    Section.TextColor3 = Color3.fromRGB(150, 150, 180)
    Section.TextSize = 13
    Section.Font = Enum.Font.GothamBold
    Section.TextXAlignment = Enum.TextXAlignment.Left
    Section.Parent = BodyFrame
    return Section
end

local function CreateToggle(text, default, callback)
    local Frame = Instance.new("Frame")
    Frame.Size = UDim2.new(0.92, 0, 0, 55)
    Frame.BackgroundColor3 = Color3.fromRGB(30, 30, 45)
    Frame.BorderSizePixel = 0
    Frame.Parent = BodyFrame
    
    local Corner = Instance.new("UICorner")
    Corner.CornerRadius = UDim.new(0, 10)
    Corner.Parent = Frame
    
    local Label = Instance.new("TextLabel")
    Label.Size = UDim2.new(0.7, 0, 1, 0)
    Label.Position = UDim2.new(0, 15, 0, 0)
    Label.BackgroundTransparency = 1
    Label.Text = text
    Label.TextColor3 = Color3.fromRGB(255, 255, 255)
    Label.TextSize = 16
    Label.Font = Enum.Font.Gotham
    Label.TextXAlignment = Enum.TextXAlignment.Left
    Label.Parent = Frame
    
    local Track = Instance.new("Frame")
    Track.Size = UDim2.new(0, 50, 0, 28)
    Track.Position = UDim2.new(1, -65, 0.5, -14)
    Track.BackgroundColor3 = default and Color3.fromRGB(0, 200, 100) or Color3.fromRGB(60, 60, 80)
    Track.BorderSizePixel = 0
    Track.Parent = Frame
    
     local TrackCorner = Instance.new("UICorner")
    TrackCorner.CornerRadius = UDim.new(0, 14)
    TrackCorner.Parent = Track
    
    local Knob = Instance.new("Frame")
    Knob.Size = UDim2.new(0, 22, 0, 22)
    Knob.Position = default and UDim2.new(1, -25, 0.5, -11) or UDim2.new(0, 3, 0.5, -11)
    Knob.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
    Knob.BorderSizePixel = 0
    Knob.Parent = Track
    
    local KnobCorner = Instance.new("UICorner")
    KnobCorner.CornerRadius = UDim.new(0, 11)
    KnobCorner.Parent = Knob
    
    local value = default
    
    local Button = Instance.new("TextButton")
    Button.Size = UDim2.new(1, 0, 1, 0)
    Button.BackgroundTransparency = 1
    Button.Text = ""
    Button.Parent = Frame
    
    Button.MouseButton1Click:Connect(function()
        value = not value
        local bgColor = value and Color3.fromRGB(0, 200, 100) or Color3.fromRGB(60, 60, 80)
        local pos = value and UDim2.new(1, -25, 0.5, -11) or UDim2.new(0, 3, 0.5, -11)
        Track.BackgroundColor3 = bgColor
        Knob.Position = pos
        callback(value)
    end)
    
    return Frame
end

local function CreateSlider(text, min, max, default, decimals, callback)
    local Frame = Instance.new("Frame")
    Frame.Size = UDim2.new(0.92, 0, 0, 80)
    Frame.BackgroundColor3 = Color3.fromRGB(30, 30, 45)
    Frame.BorderSizePixel = 0
    Frame.Parent = BodyFrame
    
    local Corner = Instance.new("UICorner")
    Corner.CornerRadius = UDim.new(0, 10)
    Corner.Parent = Frame
    
    local Label = Instance.new("TextLabel")
    Label.Size = UDim2.new(0.55, 0, 0, 26)
    Label.Position = UDim2.new(0, 15, 0, 6)
    Label.BackgroundTransparency = 1
    Label.Text = text
    Label.TextColor3 = Color3.fromRGB(255, 255, 255)
    Label.TextSize = 14
    Label.Font = Enum.Font.Gotham
    Label.TextXAlignment = Enum.TextXAlignment.Left
    Label.Parent = Frame
    
    local ValueLabel = Instance.new("TextLabel")
    ValueLabel.Size = UDim2.new(0.35, 0, 0, 26)
    ValueLabel.Position = UDim2.new(0.6, 0, 0, 6)
    ValueLabel.BackgroundTransparency = 1
    ValueLabel.Text = string.format("%." .. decimals .. "f", default)
    ValueLabel.TextColor3 = Color3.fromRGB(100, 200, 255)
    ValueLabel.TextSize = 14
    ValueLabel.Font = Enum.Font.GothamBold
    ValueLabel.TextXAlignment = Enum.TextXAlignment.Right
    ValueLabel.Parent = Frame
    
    local TrackBg = Instance.new("Frame")
    TrackBg.Size = UDim2.new(0.9, 0, 0, 12)
    TrackBg.Position = UDim2.new(0.05, 0, 0, 44)
    TrackBg.BackgroundColor3 = Color3.fromRGB(40, 40, 55)
    TrackBg.BorderSizePixel = 0
    TrackBg.Parent = Frame
    
    local TrackCorner = Instance.new("UICorner")
    TrackCorner.CornerRadius = UDim.new(0, 6)
    TrackCorner.Parent = TrackBg
    
    local Fill = Instance.new("Frame")
    local pct = (default - min) / (max - min)
    Fill.Size = UDim2.new(pct, 0, 1, 0)
    Fill.BackgroundColor3 = Color3.fromRGB(100, 200, 255)
    Fill.BorderSizePixel = 0
    Fill.Parent = TrackBg
    
    local FillCorner = Instance.new("UICorner")
    FillCorner.CornerRadius = UDim.new(0, 6)
    FillCorner.Parent = Fill
    
    local dragging = false
    
    local function updateSlider(inputX)
        local absX = TrackBg.AbsolutePosition.X
        local width = TrackBg.AbsoluteSize.X
        local pct = math.clamp((inputX - absX) / width, 0, 1)
        local val = min + (max - min) * pct
        -- Round to decimals
        local mult = 10 ^ decimals
        val = math.floor(val * mult + 0.5) / mult
        
        Fill.Size = UDim2.new(pct, 0, 1, 0)
        ValueLabel.Text = string.format("%." .. decimals .. "f", val)
        callback(val)
    end
    
    -- Touch/Mouse input
    local HitArea = Instance.new("TextButton")
    HitArea.Size = UDim2.new(0.9, 0, 0, 50)
    HitArea.Position = UDim2.new(0.05, 0, 0, 30)
    HitArea.BackgroundTransparency = 1
    HitArea.Text = ""
    HitArea.Parent = Frame
    
    HitArea.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = true
            updateSlider(input.Position.X)
        end
    end)
    
    HitArea.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = false
        end
    end)
    
    UserInputService.InputChanged:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseMovement) then
            updateSlider(input.Position.X)
        end
    end)
    
    return Frame
end

--

--  BUILD GUI COMPONENTS
-- ============================================================
local function BuildAllComponents()
    CreateSection("── CONTROLES ──")
    
    CreateToggle("Auto Parry", Config.Enabled, function(v)
        Config.Enabled = v
    end)
    
    CreateToggle("Debug", Config.Debug, function(v)
        Config.Debug = v
        DebugFrame.Visible = v
    end)
    
    CreateSection("── TIMING ──")
    
    CreateSlider("Prediction Time", 0.02, 0.30, Config.PredictionTime, 2, function(v)
        Config.PredictionTime = v
    end)
    
    CreateSlider("Hold Time", 0.05, 0.25, Config.HoldTime, 2, function(v)
        Config.HoldTime = v
    end)
    
    CreateSlider("Reaction Delay", 0, 0.08, Config.ReactionDelay, 2, function(v)
        Config.ReactionDelay = v
    end)
    
    CreateSlider("Cooldown", 0.20, 1.00, Config.Cooldown, 2, function(v)
        Config.Cooldown = v
    end)
    
    CreateSection("── DETECÇÃO ──")
    
    CreateSlider("Range (studs)", 5, 30, Config.DetectionRange, 0, function(v)
        Config.DetectionRange = v
    end)
end

--
--  MINIMIZE

local minimized = false

local function SetupMinimize()
    MinimizeButton.MouseButton1Click:Connect(function()
        minimized = not minimized
        MinimizeButton.Text = minimized and "+" or "−"
        BodyFrame.Visible = not minimized
        
        if minimized then
            MainFrame.Size = UDim2.new(0, 330, 0, 50)
        else
            MainFrame.Size = UDim2.new(0, 330, 0, 440)
        end
    end)
end

--
--  INIT

CreateGUI()
BuildAllComponents()
SetupMinimize()

-- Update canvas size for scrolling
BodyFrame.CanvasSize = UDim2.new(0, 0, 0, BodyFrame.UIListLayout.AbsoluteContentSize.Y + 20)

--
--  MAIN LOOP (executor-safe)

spawn(function()
    while true do
        if Config.Enabled then
            pcall(function()
                scanThreats()
            end)
        end
        wait(0.033) -- ~30 checks per second
    end
end)

-- Safety: unbind on script removal
game:BindToClose(function()
    pcall(function()
        Block:FireServer(false)
    end)
end)