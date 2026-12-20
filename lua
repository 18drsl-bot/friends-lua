-- Integrated Friends Join by Bases
if not game:IsLoaded() then game.Loaded:Wait() end

local env = getgenv and getgenv() or _G
if env.__FriendsJoinLoaded then return end
env.__FriendsJoinLoaded = true

local CoreGui = game:GetService("CoreGui")
local Players = game:GetService("Players")
local TS = game:GetService("TeleportService")
local GS = game:GetService("GuiService")
local UIS = game:GetService("UserInputService")
local MPS = game:GetService("MarketplaceService")
local HS = game:GetService("HttpService")

local player = Players.LocalPlayer
while not player do
    Players:GetPropertyChangedSignal("LocalPlayer"):Wait()
    player = Players.LocalPlayer
end

local KEY = Enum.KeyCode.F
local req = request or http_request or (syn and syn.request)

local NAVY, NAVY_HOVER = Color3.fromRGB(22, 38, 104), Color3.fromRGB(32, 52, 130)
local BLACK, BLACK_HOVER = Color3.new(0, 0, 0), Color3.fromRGB(30, 30, 30)
local ROW, TEXT = Color3.fromRGB(22, 22, 24), Color3.fromRGB(235, 235, 235)
local SUB, GREEN = Color3.fromRGB(160, 160, 165), Color3.fromRGB(80, 200, 120)
local FONT, FONT_BOLD = Enum.Font.BuilderSansMedium, Enum.Font.BuilderSansBold

local button, credit, pageGui, setStatus, onUpdate, target
local watching, joining, pageOpen, fakeEscape = false, false, false, false

local function create(class, parent, props)
    local o = Instance.new(class)
    for k, v in pairs(props) do o[k] = v end
    o.Parent = parent
    return o
end

local function round(o, full)
    create("UICorner", o, { CornerRadius = full and UDim.new(1, 0) or UDim.new(0, 8) })
end

--------------------------------------------------------------------------------
-- Loading friends: three ways run at once, first one with results wins
--------------------------------------------------------------------------------

local IN_GAME = { [1] = true, [4] = true, [5] = true }

local function post(url, body)
    local res = req({ Url = url, Method = body and "POST" or "GET",
        Headers = { ["Content-Type"] = "application/json" }, Body = body and HS:JSONEncode(body) })
    assert(res.StatusCode == 200, "status " .. tostring(res.StatusCode))
    return HS:JSONDecode(res.Body)
end

local ways = {
    -- Roblox's built-in call
    function()
        local out = {}
        for _, f in ipairs(player:GetFriendsOnline(200)) do
            out[#out + 1] = { userId = f.VisitorId, name = f.UserName, display = f.DisplayName,
                inGame = IN_GAME[f.LocationType] == true, location = f.LastLocation,
                placeId = f.PlaceId, jobId = f.GameId }
        end
        return out
    end,
    -- Roblox's online-friends web data
    function()
        local out = {}
        for _, f in ipairs(post("https://friends.roblox.com/v1/users/" .. player.UserId .. "/friends/online").data) do
            local p = f.userPresence or {}
            out[#out + 1] = { userId = f.id, name = f.name, display = f.displayName,
                inGame = p.UserPresenceType == "InGame", location = p.lastLocation,
                placeId = p.placeId or p.rootPlaceId, jobId = p.gameInstanceId }
        end
        return out
    end,
    -- full friend list + online status
    function()
        local all, ids, out = {}, {}, {}
        local pages = Players:GetFriendsAsync(player.UserId)
        repeat
            for _, f in ipairs(pages:GetCurrentPage()) do
                all[f.Id] = { userId = f.Id, name = f.Username, display = f.DisplayName }
                ids[#ids + 1] = f.Id
            end
        until pages.IsFinished or not pcall(pages.AdvanceToNextPageAsync, pages)
        for i = 1, #ids, 100 do
            local data = post("https://presence.roblox.com/v1/presence/users",
                { userIds = { table.unpack(ids, i, math.min(i + 99, #ids)) } })
            for _, p in ipairs(data.userPresences) do
                local f = all[p.userId]
                if f and p.userPresenceType >= 1 then
                    f.inGame, f.location = p.userPresenceType == 2, p.lastLocation
                    f.placeId, f.jobId = p.placeId or p.rootPlaceId, p.gameId
                    out[#out + 1] = f
                end
            end
        end
        return out
    end,
}

local placeNames = {}
local function gameName(placeId)
    if placeNames[placeId] == nil then
        local ok, info = pcall(MPS.GetProductInfo, MPS, placeId)
        placeNames[placeId] = ok and info.Name or false
    end
    return placeNames[placeId] or nil
end

local function loadFriends()
    local list, empty, done = nil, nil, 0
    for i, way in ipairs(ways) do
        task.spawn(function()
            local ok, result = pcall(way)
            done += 1
            if not ok then
                warn("[Friends] way " .. i .. " failed:", result)
            elseif #result > 0 then
                list = list or result
            else
                empty = empty or result
            end
        end)
    end
    local t0 = os.clock()
    while not list and done < #ways and os.clock() - t0 < 10 do task.wait(0.1) end
    list = list or empty
    if not list then return nil end

    for _, f in ipairs(list) do
        f.name = f.name or "?"
        f.display = f.display or f.name
        if f.location == "" then f.location = nil end
        f.location = f.location or (f.inGame and "In a game" or "Online")
        f.joinable = f.inGame and f.placeId and f.jobId and f.jobId ~= ""
        f.sameServer = f.jobId == game.JobId
    end
    table.sort(list, function(a, b)
        local ra = a.joinable and 0 or a.inGame and 1 or 2
        local rb = b.joinable and 0 or b.inGame and 1 or 2
        if ra ~= rb then return ra < rb end
        return a.display:lower() < b.display:lower()
    end)
    return list
end

-- cache so the page opens instantly; refreshed in the background
local cache, cacheTime, fetching = nil, 0, false

local function refresh(force)
    if fetching or (not force and cache and os.clock() - cacheTime < 15) then return end
    fetching = true
    task.spawn(function()
        local ok, list = pcall(loadFriends)
        fetching = false
        if ok and list then cache, cacheTime = list, os.clock() end
        if onUpdate then pcall(onUpdate) end
        -- fill in real game names afterwards
        if ok and list then
            for _, f in ipairs(list) do
                if f.inGame and f.placeId then f.location = gameName(f.placeId) or f.location end
            end
            if onUpdate then pcall(onUpdate) end
        end
    end)
end

task.spawn(function()
    while true do refresh(true); task.wait(30) end
end)

--------------------------------------------------------------------------------
-- Joining
--------------------------------------------------------------------------------

local function status(t) if setStatus then setStatus(t) end end

-- teleport blocked? copy a link that opens Roblox straight into their server
local function offerLink(f, reason)
    local link = ("roblox://experiences/start?placeId=%s&gameInstanceId=%s"):format(f.placeId, f.jobId)
    print("[Friends] join link for " .. f.display .. ": " .. link)
    local copied = setclipboard and pcall(setclipboard, link)
    status(reason .. " · " .. (copied and "Join link copied: paste it in your browser" or "Join from the Roblox app"))
end

local function join(f)
    if joining then return end
    joining, target = true, f
    status("Joining " .. f.display .. "...")
    local ok = pcall(TS.TeleportToPlaceInstance, TS, f.placeId, f.jobId, player)
    task.delay(ok and 12 or 0, function()
        if joining and target == f then
            joining = false
            offerLink(f, "Couldn't join " .. f.display)
        end
    end)
end

TS.TeleportInitFailed:Connect(function(p, result, message)
    if p ~= player or not joining then return end
    joining = false
    local m = tostring(message or result):lower()
    if m:find("full") then
        status("Their server is full")
    elseif m:find("ended") or m:find("not found") then
        status("Their server closed")
    else
        offerLink(target, (m:find("restrict") or m:find("third") or tostring(result):find("Unauthorized"))
            and "This game blocks teleports to other games" or "Join failed")
    end
end)

--------------------------------------------------------------------------------
-- Friends page
--------------------------------------------------------------------------------

local function closeEscMenu()
    if not GS.MenuIsOpen then return end
    if pcall(GS.SetMenuIsOpen, GS, false) and not GS.MenuIsOpen then return end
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
    pageOpen, joining, setStatus, onUpdate = false, false, nil, nil
    if pageGui then pageGui:Destroy(); pageGui = nil end
end

local function makeButton(parent, text, color, hover, size, pos, onClick)
    local b = create("TextButton", parent, {
        Text = text, Font = FONT, TextSize = 15, TextColor3 = Color3.new(1, 1, 1),
        AutoButtonColor = false, BackgroundColor3 = color, BorderSizePixel = 0, Size = size, Position = pos,
    })
    round(b)
    local st = create("UIStroke", b, { Color = Color3.new(1, 1, 1), Transparency = 0.15,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border })
    b.MouseEnter:Connect(function() b.BackgroundColor3 = hover; st.Thickness = 2 end)
    b.MouseLeave:Connect(function() b.BackgroundColor3 = color; st.Thickness = 1 end)
    b.Activated:Connect(onClick)
end

local function label(parent, props)
    props.BackgroundTransparency = 1
    props.Font = props.Font or FONT
    return create("TextLabel", parent, props)
end

local function drawRows(list, countLbl)
    for _, c in ipairs(list:GetChildren()) do
        if c:IsA("Frame") then c:Destroy() end
    end
    if not cache then
        countLbl.Text = fetching and "Loading friends..." or "Couldn't load friends, retrying..."
        if not fetching then task.delay(4, function() if list.Parent then refresh(true) end end) end
        return
    end

    local inGame, joinable = 0, 0
    for _, f in ipairs(cache) do
        if f.inGame then inGame += 1 end
        if f.joinable then joinable += 1 end
    end
    countLbl.Text = #cache == 0 and "No friends online right now"
        or (#cache .. " online  ·  " .. inGame .. " in game  ·  " .. joinable .. " joinable")

    local order, onlineShown = 0, false
    local function header(text)
        order += 1
        local h = create("Frame", list, { LayoutOrder = order, BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 22) })
        label(h, { Text = text, Font = FONT_BOLD, TextSize = 13, TextColor3 = SUB,
            Size = UDim2.fromScale(1, 1), TextXAlignment = Enum.TextXAlignment.Left })
    end
    if inGame > 0 then header("IN GAME  (" .. inGame .. ")") end

    for _, f in ipairs(cache) do
        if not f.inGame and not onlineShown then
            onlineShown = true
            header("ONLINE  (" .. (#cache - inGame) .. ")")
        end
        order += 1
        local row = create("Frame", list, { LayoutOrder = order, Size = UDim2.new(1, 0, 0, 64),
            BackgroundColor3 = ROW, BorderSizePixel = 0 })
        round(row)

        round(create("ImageLabel", row, {
            BackgroundColor3 = Color3.fromRGB(40, 40, 44), BorderSizePixel = 0,
            Position = UDim2.fromOffset(10, 10), Size = UDim2.fromOffset(44, 44),
            Image = "rbxthumb://type=AvatarHeadShot&id=" .. f.userId .. "&w=48&h=48",
        }), true)

        local dot = create("Frame", row, {
            BackgroundColor3 = f.inGame and GREEN or Color3.fromRGB(70, 140, 230), BorderSizePixel = 0,
            Position = UDim2.fromOffset(42, 42), Size = UDim2.fromOffset(12, 12),
        })
        round(dot, true)
        create("UIStroke", dot, { Color = ROW, Thickness = 2 })

        label(row, {
            Text = f.display .. "  <font color='#8a8a90'>@" .. f.name .. "</font>", RichText = true,
            Font = FONT_BOLD, TextSize = 16, TextColor3 = TEXT,
            TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
            Position = UDim2.fromOffset(66, 12), Size = UDim2.new(1, -180, 0, 20),
        })
        label(row, {
            Text = f.sameServer and "In your server" or f.location,
            TextSize = 14, TextColor3 = f.inGame and GREEN or SUB,
            TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
            Position = UDim2.fromOffset(66, 34), Size = UDim2.new(1, -180, 0, 18),
        })

        if f.joinable and not f.sameServer then
            makeButton(row, "Join", NAVY, NAVY_HOVER, UDim2.fromOffset(90, 38),
                UDim2.new(1, -100, 0.5, -19), function() join(f) end)
        end
    end
end

local function openPage()
    if pageOpen then return end
    pageOpen = true
    closeEscMenu()

    -- parented straight to CoreGui (gethui only as a fallback if CoreGui is blocked)
    pageGui = Instance.new("ScreenGui")
    pageGui.Name, pageGui.IgnoreGuiInset, pageGui.ResetOnSpawn = "FriendsJoinPage", true, false
    pageGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    pageGui.DisplayOrder = 999
    local ok = pcall(function() pageGui.Parent = CoreGui end)
    if not ok and gethui then ok = pcall(function() pageGui.Parent = gethui() end) end
    if not ok then pageOpen = false; pageGui:Destroy(); pageGui = nil; return end
    create("Frame", pageGui, { Size = UDim2.fromScale(1, 1), BackgroundColor3 = BLACK,
        BackgroundTransparency = 0.45, BorderSizePixel = 0 })
    create("TextButton", pageGui, { Text = "", Modal = true, BackgroundTransparency = 1 }) -- frees the mouse

    local panel = create("Frame", pageGui, {
        AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromOffset(520, 520), BackgroundColor3 = BLACK, BorderSizePixel = 0,
    })
    round(panel)

    label(panel, { Text = "Friends", Font = FONT_BOLD, TextSize = 26, TextColor3 = TEXT,
        Position = UDim2.fromOffset(0, 26), Size = UDim2.new(1, 0, 0, 30) })
    local countLbl = label(panel, { Text = "", TextSize = 14, TextColor3 = SUB,
        Position = UDim2.fromOffset(0, 58), Size = UDim2.new(1, 0, 0, 18) })
    local statusLbl = label(panel, { Text = "", TextSize = 14, TextColor3 = SUB, TextWrapped = true,
        Position = UDim2.new(0, 20, 1, -110), Size = UDim2.new(1, -40, 0, 36) })
    setStatus = function(t) statusLbl.Text = t end

    local list = create("ScrollingFrame", panel, {
        BackgroundTransparency = 1, BorderSizePixel = 0,
        Position = UDim2.fromOffset(24, 90), Size = UDim2.new(1, -48, 1, -200),
        AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(),
        ScrollBarThickness = 4, ScrollBarImageColor3 = Color3.fromRGB(90, 90, 100),
    })
    create("UIListLayout", list, { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder })
    create("UIPadding", list, { PaddingRight = UDim.new(0, 8) })

    makeButton(panel, "Refresh", NAVY, NAVY_HOVER, UDim2.fromOffset(150, 44),
        UDim2.new(0.5, -158, 1, -68), function() refresh(true); drawRows(list, countLbl) end)
    makeButton(panel, "Close", BLACK, BLACK_HOVER, UDim2.fromOffset(150, 44),
        UDim2.new(0.5, 8, 1, -68), closePage)

    onUpdate = function()
        local y = list.CanvasPosition.Y
        drawRows(list, countLbl)
        list.CanvasPosition = Vector2.new(0, y)
    end
    drawRows(list, countLbl)
    refresh(false)
end

--------------------------------------------------------------------------------
-- Esc menu button (re-added if Roblox rebuilds the menu)
--------------------------------------------------------------------------------

local function build()
    local shield = CoreGui:FindFirstChild("SettingsShield", true)
    local frame = shield and shield:FindFirstChild("MenuButtons", true)
    local template = frame and (frame:FindFirstChild("MenuButtonContainer1") or frame:FindFirstChild("MenuButtonContainer2"))
    if not template then return end

    local old = frame:FindFirstChild("IntegratedFriendsButton")
    if old then old:Destroy() end

    button = template:Clone()
    button.Name = "IntegratedFriendsButton"
    button.LayoutOrder = 5  -- Leave 1, Respawn 2, Rejoin 3, Server Hop 4, Friends 5, Resume 6

    local text = button:FindFirstChildWhichIsA("TextLabel", true)
    if text then text.Text = "Friends" end

    local hint = button:FindFirstChild("Hint", true)
    if hint and (hint:IsA("ImageLabel") or hint:IsA("ImageButton")) then
        hint.ImageTransparency = 1
        local cap = create("Frame", hint, { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 })
        create("UIStroke", cap, { Color = Color3.new(1, 1, 1), Thickness = 1.8 })
        create("TextLabel", cap, { Text = KEY.Name, Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1,
            TextColor3 = Color3.new(1, 1, 1), Font = Enum.Font.GothamMedium, TextSize = 14 })
    end

    local click = button:FindFirstChild("MenuButton", true) or button:FindFirstChildWhichIsA("GuiButton", true)
    if click then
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
end

local function watchMenu()
    if watching then return end
    watching = true
    task.spawn(function()
        while GS.MenuIsOpen do
            if not (button and button.Parent) then
                local ok, err = pcall(build)
                if not ok then warn("[Friends] button build failed:", err) end
            end
            local resume = button and button.Parent and button.Parent:FindFirstChild("MenuButtonContainer3")
            if resume then resume.LayoutOrder = 6 end
            task.wait(0.4)
        end
        watching = false
    end)
end

GS.MenuOpened:Connect(function() refresh(false); watchMenu() end)
GS.MenuClosed:Connect(function()
    if button then button:Destroy(); button = nil end
    if credit then credit:Destroy(); credit = nil end
end)
if GS.MenuIsOpen then watchMenu() end

UIS.InputBegan:Connect(function(input)
    if UIS:GetFocusedTextBox() then return end
    if input.KeyCode == KEY then
        if pageOpen then closePage() elseif GS.MenuIsOpen then openPage() end
    elseif input.KeyCode == Enum.KeyCode.Escape and pageOpen and not fakeEscape then
        closePage()
    end
end)
