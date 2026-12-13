-- Integrated Friends Join by Bases
local CoreGui = game:GetService("CoreGui")
local Players = game:GetService("Players")
local TS = game:GetService("TeleportService")
local GS = game:GetService("GuiService")
local UIS = game:GetService("UserInputService")

local player = Players.LocalPlayer
local KEY = Enum.KeyCode.F

local button, credit
local building, joining = false, false

local NAVY      = Color3.fromRGB(22, 38, 104)
local NAVY_HOVER = Color3.fromRGB(32, 52, 130)
local ROW       = Color3.fromRGB(22, 22, 24)
local TEXT      = Color3.fromRGB(235, 235, 235)
local SUB       = Color3.fromRGB(160, 160, 165)
local GREEN     = Color3.fromRGB(80, 200, 120)

local function create(class, parent, props)
    local o = Instance.new(class)
    for k, v in pairs(props) do o[k] = v end
    o.Parent = parent
    return o
end

local function font(bold)
    local ok, f = pcall(function()
        return bold and Enum.Font.BuilderSansBold or Enum.Font.BuilderSansMedium
    end)
    return ok and f or (bold and Enum.Font.GothamBold or Enum.Font.GothamMedium)
end

--------------------------------------------------------------------------------
-- Friends data
--------------------------------------------------------------------------------

-- LocationType: 0 mobile site, 1 mobile game, 2 website, 3 Studio, 4 in game, 5 Xbox, 6 Team Create
local IN_GAME = { [1] = true, [4] = true, [5] = true }

local function getOnlineFriends()
    local ok, list = pcall(function() return player:GetFriendsOnline(200) end)
    if not ok or type(list) ~= "table" then return nil end

    local result = {}
    for _, f in ipairs(list) do
        local inGame = IN_GAME[f.LocationType] == true
        result[#result+1] = {
            userId   = f.VisitorId,
            name     = f.UserName or "?",
            display  = f.DisplayName or f.UserName or "?",
            location = f.LastLocation or (inGame and "In a game" or "Online"),
            placeId  = f.PlaceId,
            jobId    = f.GameId,
            inGame   = inGame,
            -- can only join if Roblox tells us which server they're in
            joinable = inGame and f.PlaceId ~= nil and f.GameId ~= nil and f.GameId ~= "",
            sameServer = f.GameId == game.JobId,
        }
    end

    -- joinable first, then in-game, then everyone else; alphabetical inside
    table.sort(result, function(a, b)
        local ra = (a.joinable and 0) or (a.inGame and 1) or 2
        local rb = (b.joinable and 0) or (b.inGame and 1) or 2
        if ra ~= rb then return ra < rb end
        return a.display:lower() < b.display:lower()
    end)
    return result
end

--------------------------------------------------------------------------------
-- Join with retries
--------------------------------------------------------------------------------

local setStatus
local token = 0

local function joinFriend(f)
    if joining then return end
    joining = true
    token = token + 1
    local my = token

    task.spawn(function()
        for try = 1, 3 do
            if not joining or my ~= token then return end
            if setStatus then
                setStatus("Joining " .. f.display .. "..." .. (try > 1 and " (" .. try .. ")" or ""))
            end
            local ok, err = pcall(TS.TeleportToPlaceInstance, TS, f.placeId, f.jobId, player)
            if ok then
                -- give it time; TeleportInitFailed below will tell us if it failed
                task.wait(10)
                if not joining or my ~= token then return end
            else
                warn("[Friends] teleport error:", err)
                task.wait(1.5)
            end
        end
        joining = false
        if setStatus then setStatus("Couldn't join " .. f.display .. ". Their server may be full or private.") end
    end)
end

TS.TeleportInitFailed:Connect(function(p, result, message)
    if p ~= player or not joining then return end
    warn("[Friends] teleport failed:", tostring(result), tostring(message))
    joining = false
    token = token + 1
    if setStatus then setStatus("Join failed: " .. tostring(message or result)) end
end)

--------------------------------------------------------------------------------
-- Friends page
--------------------------------------------------------------------------------

local pageGui, pageOpen = nil, false
local fakeEscape = false

local function closeEscMenu()
    if not GS.MenuIsOpen then return end
    local ok = pcall(function() GS:SetMenuIsOpen(false) end)
    if ok and not GS.MenuIsOpen then return end
    fakeEscape = true
    task.delay(0.3, function() fakeEscape = false end)
    pcall(function()
        local vim = game:GetService("VirtualInputManager")
        vim:SendKeyEvent(true, Enum.KeyCode.Escape, false, game)
        task.wait()
        vim:SendKeyEvent(false, Enum.KeyCode.Escape, false, game)
    end)
end

local function closePage()
    pageOpen = false
    setStatus = nil
    if pageGui then pageGui:Destroy(); pageGui = nil end
end

local function blueButton(parent, text, size, pos, onClick)
    local b = create("TextButton", parent, {
        Text = text, Font = font(false), TextSize = 15, TextColor3 = Color3.new(1, 1, 1),
        AutoButtonColor = false, BackgroundColor3 = NAVY, BorderSizePixel = 0,
        Size = size, Position = pos or UDim2.new(),
    })
    create("UICorner", b, { CornerRadius = UDim.new(0, 7) })
    local st = create("UIStroke", b, {
        Color = Color3.new(1, 1, 1), Thickness = 1, Transparency = 0.15,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    })
    b.MouseEnter:Connect(function() b.BackgroundColor3 = NAVY_HOVER; st.Thickness = 2 end)
    b.MouseLeave:Connect(function() b.BackgroundColor3 = NAVY; st.Thickness = 1 end)
    if onClick then b.Activated:Connect(onClick) end
    return b
end

local function darkButton(parent, text, size, pos, onClick)
    local b = create("TextButton", parent, {
        Text = text, Font = font(false), TextSize = 16, TextColor3 = Color3.new(1, 1, 1),
        AutoButtonColor = false, BackgroundColor3 = Color3.new(0, 0, 0), BorderSizePixel = 0,
        Size = size, Position = pos or UDim2.new(),
    })
    create("UICorner", b, { CornerRadius = UDim.new(0, 8) })
    local st = create("UIStroke", b, {
        Color = Color3.new(1, 1, 1), Thickness = 1, Transparency = 0.15,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    })
    b.MouseEnter:Connect(function() b.BackgroundColor3 = Color3.fromRGB(30, 30, 30); st.Thickness = 2 end)
    b.MouseLeave:Connect(function() b.BackgroundColor3 = Color3.new(0, 0, 0); st.Thickness = 1 end)
    if onClick then b.Activated:Connect(onClick) end
    return b
end

local thumbCache = {}

local fillList -- forward

local function openPage()
    if pageOpen then return end
    pageOpen = true
    closeEscMenu()

    pageGui = create("ScreenGui", (gethui and gethui()) or CoreGui, {
        Name = "FriendsJoinPage", IgnoreGuiInset = true, ResetOnSpawn = false,
        DisplayOrder = 2147483000, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
    })

    create("Frame", pageGui, {
        Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0),
        BackgroundTransparency = 0.45, BorderSizePixel = 0,
    })
    create("TextButton", pageGui, {          -- frees the mouse (shift lock)
        Text = "", Modal = true, BackgroundTransparency = 1, Size = UDim2.fromOffset(1, 1),
    })

    local panel = create("Frame", pageGui, {
        AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromOffset(520, 520), BackgroundColor3 = Color3.new(0, 0, 0),
        BorderSizePixel = 0,
    })
    create("UICorner", panel, { CornerRadius = UDim.new(0, 10) })

    create("TextLabel", panel, {
        Text = "Friends", Font = font(true), TextSize = 26, TextColor3 = TEXT,
        BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 26),
        Size = UDim2.new(1, 0, 0, 30),
    })

    local countLbl = create("TextLabel", panel, {
        Text = "", Font = font(false), TextSize = 14, TextColor3 = SUB,
        BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 58),
        Size = UDim2.new(1, 0, 0, 18),
    })

    local list = create("ScrollingFrame", panel, {
        BackgroundTransparency = 1, BorderSizePixel = 0,
        Position = UDim2.fromOffset(24, 90), Size = UDim2.new(1, -48, 1, -200),
        CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollBarThickness = 4, ScrollBarImageColor3 = Color3.fromRGB(90, 90, 100),
    })
    create("UIListLayout", list, { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder })
    create("UIPadding", list, { PaddingRight = UDim.new(0, 8) })

    local statusLbl = create("TextLabel", panel, {
        Text = "", Font = font(false), TextSize = 14, TextColor3 = SUB,
        BackgroundTransparency = 1, Position = UDim2.new(0, 0, 1, -100),
        Size = UDim2.new(1, 0, 0, 20), TextTruncate = Enum.TextTruncate.AtEnd,
    })
    setStatus = function(t) if statusLbl.Parent then statusLbl.Text = t end end

    darkButton(panel, "Refresh", UDim2.fromOffset(150, 44), UDim2.new(0.5, -158, 1, -68),
        function() fillList(list, countLbl) end)
    darkButton(panel, "Close", UDim2.fromOffset(150, 44), UDim2.new(0.5, 8, 1, -68),
        function()
            joining = false
            token = token + 1
            closePage()
        end)

    fillList(list, countLbl)
end

function fillList(list, countLbl)
    for _, c in ipairs(list:GetChildren()) do
        if c:IsA("Frame") then c:Destroy() end
    end
    countLbl.Text = "Loading..."

    task.spawn(function()
        local friends = getOnlineFriends()
        if not list.Parent then return end

        if not friends then
            countLbl.Text = "Couldn't load friends"
            return
        end

        local joinable = 0
        for _, f in ipairs(friends) do if f.joinable then joinable = joinable + 1 end end
        countLbl.Text = #friends .. " online  ·  " .. joinable .. " joinable"

        if #friends == 0 then
            create("Frame", list, { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 40) })
            return
        end

        for i, f in ipairs(friends) do
            local row = create("Frame", list, {
                LayoutOrder = i, Size = UDim2.new(1, 0, 0, 64),
                BackgroundColor3 = ROW, BorderSizePixel = 0,
            })
            create("UICorner", row, { CornerRadius = UDim.new(0, 8) })

            -- avatar
            local avatar = create("ImageLabel", row, {
                BackgroundColor3 = Color3.fromRGB(40, 40, 44), BorderSizePixel = 0,
                Position = UDim2.fromOffset(10, 10), Size = UDim2.fromOffset(44, 44),
                Image = thumbCache[f.userId] or "",
            })
            create("UICorner", avatar, { CornerRadius = UDim.new(1, 0) })
            if not thumbCache[f.userId] then
                task.spawn(function()
                    local ok, img = pcall(Players.GetUserThumbnailAsync, Players, f.userId,
                        Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size48x48)
                    if ok and img then
                        thumbCache[f.userId] = img
                        if avatar.Parent then avatar.Image = img end
                    end
                end)
            end

            -- online dot
            local dot = create("Frame", row, {
                BackgroundColor3 = f.inGame and GREEN or Color3.fromRGB(70, 140, 230),
                BorderSizePixel = 0, Position = UDim2.fromOffset(42, 42), Size = UDim2.fromOffset(12, 12),
            })
            create("UICorner", dot, { CornerRadius = UDim.new(1, 0) })
            create("UIStroke", dot, { Color = ROW, Thickness = 2 })

            create("TextLabel", row, {
                Text = f.display .. "  <font color='#8a8a90'>@" .. f.name .. "</font>",
                RichText = true, Font = font(true), TextSize = 16, TextColor3 = TEXT,
                TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
                BackgroundTransparency = 1, Position = UDim2.fromOffset(66, 12),
                Size = UDim2.new(1, -180, 0, 20),
            })
            create("TextLabel", row, {
                Text = f.sameServer and "In your server" or f.location,
                Font = font(false), TextSize = 14,
                TextColor3 = f.inGame and GREEN or SUB,
                TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
                BackgroundTransparency = 1, Position = UDim2.fromOffset(66, 34),
                Size = UDim2.new(1, -180, 0, 18),
            })

            if f.joinable and not f.sameServer then
                blueButton(row, "Join", UDim2.fromOffset(90, 38), UDim2.new(1, -100, 0.5, -19),
                    function() joinFriend(f) end)
            end
        end
    end)
end

--------------------------------------------------------------------------------
-- Esc menu button (self-healing, like the Server Hop / Rejoin ones)
--------------------------------------------------------------------------------

local function buildUnsafe()
    if building or (button and button.Parent) then return end
    building = true

    local shield = CoreGui:FindFirstChild("SettingsShield", true)
    local frame = shield and shield:FindFirstChild("MenuButtons", true)
    if not frame then building = false return end

    local template = frame:FindFirstChild("MenuButtonContainer1")
        or frame:FindFirstChild("MenuButtonContainer2")
    if not template then building = false return end

    local dup = frame:FindFirstChild("IntegratedFriendsButton")
    if dup then dup:Destroy() end

    button = template:Clone()
    button.Name = "IntegratedFriendsButton"
    button.LayoutOrder = 5           -- Leave 1, Respawn 2, Rejoin 3, Server Hop 4, Friends 5, Resume 6

    local label = button:FindFirstChildWhichIsA("TextLabel", true)
    if label then label.Text = "Friends" end

    -- key hint: show the letter
    local hint = button:FindFirstChild("Hint", true)
    if hint and (hint:IsA("ImageLabel") or hint:IsA("ImageButton")) then
        hint.ImageTransparency = 1
        hint.BackgroundTransparency = 1
        local cap = create("Frame", hint, {
            Name = "CustomKeycap", Size = UDim2.fromScale(1, 1),
            BackgroundTransparency = 1, ZIndex = hint.ZIndex + 1,
        })
        create("UIStroke", cap, { Color = Color3.new(1, 1, 1), Thickness = 1.8,
            ApplyStrokeMode = Enum.ApplyStrokeMode.Border })
        create("UICorner", cap, { CornerRadius = UDim.new(0, 1) })
        create("TextLabel", cap, {
            Text = KEY.Name, Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1,
            TextColor3 = Color3.new(1, 1, 1), Font = Enum.Font.GothamMedium, TextSize = 14,
            ZIndex = cap.ZIndex + 1,
        })
    end

    local click = button:FindFirstChild("MenuButton", true)
        or button:FindFirstChildWhichIsA("GuiButton", true)
    if click and click:IsA("GuiButton") then
        click.Activated:Connect(openPage)
        click.MouseEnter:Connect(function() click.BackgroundTransparency = 0.81 end)
        click.MouseLeave:Connect(function() click.BackgroundTransparency = 0.88 end)
    end

    local channel = shield:FindFirstChild("ServerChannelLabel", true)
    if channel and not (credit and credit.Parent) then
        credit = channel:Clone()
        credit.Name = "IntegratedFriendsCreditLabel"
        credit.Text = "Integrated Friends by <b><font color='#69aee5'>Bases</font></b>"
        credit.RichText = true
        credit.Size = UDim2.fromOffset(170, 26)
        credit.LayoutOrder = 9
        credit.Parent = channel.Parent
    end

    button.Parent = frame
    building = false
end

local function build()
    local ok, err = pcall(buildUnsafe)
    if not ok then
        building = false
        if button and not button.Parent then button = nil end
        warn("[Friends] button build failed:", err)
    end
end

local watching = false
local function watchMenu()
    if watching then return end
    watching = true
    task.spawn(function()
        while GS.MenuIsOpen do
            if not (button and button.Parent) then
                button = nil
                build()
            end
            -- keep Resume last even if another script moved it
            if button and button.Parent then
                local resume = button.Parent:FindFirstChild("MenuButtonContainer3")
                if resume and resume.LayoutOrder ~= 6 then resume.LayoutOrder = 6 end
            end
            task.wait(0.4)
        end
        watching = false
    end)
end

GS.MenuOpened:Connect(watchMenu)
GS.MenuClosed:Connect(function()
    if button then button:Destroy(); button = nil end
    if credit then credit:Destroy(); credit = nil end
end)
if GS.MenuIsOpen then watchMenu() end

--------------------------------------------------------------------------------
-- F key: open from the Esc menu, F / Esc again closes
--------------------------------------------------------------------------------

UIS.InputBegan:Connect(function(input)
    if UIS:GetFocusedTextBox() then return end
    if input.KeyCode == KEY then
        if pageOpen then
            closePage()
        elseif GS.MenuIsOpen then
            openPage()
        end
    elseif input.KeyCode == Enum.KeyCode.Escape and pageOpen and not fakeEscape then
        closePage()
    end
end)
