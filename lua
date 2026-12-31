-- Integrated Friends Join by Bases
if not game:IsLoaded() then game.Loaded:Wait() end

local env = getgenv and getgenv() or _G
local VERSION = "v5"
if env.__FriendsJoinLoaded then
    local running = env.__FriendsJoinLoaded
    local msg = running == VERSION and VERSION .. " is already running."
        or "An older version is still running. Remove it from your executor's autoexec folder, then rejoin."
    warn("[Friends] " .. msg)
    pcall(function()
        game:GetService("StarterGui"):SetCore("SendNotification",
            { Title = "Friends " .. VERSION .. " didn't start", Text = msg, Duration = 12 })
    end)
    return
end
env.__FriendsJoinLoaded = VERSION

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
-- Loading friends
--   roster  = every friend you have (changes rarely, reloaded every 5 minutes)
--   web     = live status from Roblox's presence data (checked every few seconds)
--   builtin = Roblox's own online-friends call (slower, fills in what web hides)
--------------------------------------------------------------------------------

local PAGE_OPEN_EVERY = 5   -- seconds between updates while the Friends page is open
local MENU_OPEN_EVERY = 10  -- while only the Esc menu is open
local IDLE_EVERY = 30       -- while you're just playing
local ROSTER_EVERY = 300    -- full friend list reload

local OFFLINE, ONLINE, IN_GAME = 0, 1, 2
local BUILTIN_IN_GAME = { [1] = true, [4] = true, [5] = true }

local roster, rosterCount, rosterDone, rosterTry, rosterLoading = {}, 0, false, -math.huge, false
local web, webLoading, webWait, webRetryAt = {}, false, 0, 0
local builtin, builtinTime, builtinTry = {}, -math.huge, -math.huge
local cache, cacheTime, fetching = nil, -math.huge, false

local warned = {}
local function warnOnce(what, err)
    if warned[what] then return end
    warned[what] = true
    warn("[Friends] " .. what .. " failed:", err)
end

local function post(url, body)
    local res = req({ Url = url, Method = body and "POST" or "GET",
        Headers = { ["Content-Type"] = "application/json" }, Body = body and HS:JSONEncode(body) })
    assert(res.StatusCode == 200, "status " .. tostring(res.StatusCode))
    return HS:JSONDecode(res.Body)
end

-- runs every function at once, returns when all finish (or after the timeout)
local function together(fns, timeout)
    local left, t0 = #fns, os.clock()
    for _, fn in ipairs(fns) do
        task.spawn(function()
            local ok, err = pcall(fn)
            if not ok then warnOnce("update", err) end
            left -= 1
        end)
    end
    while left > 0 and os.clock() - t0 < timeout do task.wait(0.05) end
end

local placeNames, namePending = {}, {}
local publish

local function lookupGameName(placeId)
    if placeNames[placeId] ~= nil or namePending[placeId] then return end
    namePending[placeId] = true
    task.spawn(function()
        local ok, info = pcall(MPS.GetProductInfo, MPS, placeId)
        placeNames[placeId] = ok and info.Name or false
        namePending[placeId] = nil
        if ok then publish() end
    end)
end

-- best known status for one friend
local function statusOf(id, now)
    local w, b = web[id], builtin[id]
    if w and now - w.at > 90 then w = nil end
    if now - builtinTime > 90 then b = nil end
    if not (w and b) then return w or b end
    if b.kind > w.kind then return b end -- web data can hide friends, trust the built-in call
    if w.kind == IN_GAME and b.kind == IN_GAME and not w.jobId and (not w.placeId or w.placeId == b.placeId) then
        return b
    end
    return w
end

-- merges everything into one sorted list and redraws the page
function publish()
    if not next(roster) and not rosterDone then return end
    local list, now = {}, os.clock()
    for id, r in pairs(roster) do
        local s = statusOf(id, now)
        local kind = s and s.kind or OFFLINE
        local f = { userId = id, name = r.name, display = r.display,
            inGame = kind == IN_GAME, online = kind ~= OFFLINE }
        if f.inGame then
            f.placeId, f.jobId = s.placeId, s.jobId
            if f.placeId then lookupGameName(f.placeId) end
            f.location = f.placeId and placeNames[f.placeId] or s.location or "In a game"
        else
            f.location = f.online and (s.location or "Online") or "Offline"
        end
        f.joinable = f.inGame and f.placeId and f.jobId and true or false
        f.sameServer = f.jobId ~= nil and f.jobId == game.JobId
        f.rank = f.joinable and 0 or f.inGame and 1 or f.online and 2 or 3
        f.sortName = f.display:lower()
        list[#list + 1] = f
    end
    table.sort(list, function(a, b)
        if a.rank ~= b.rank then return a.rank < b.rank end
        if a.sortName ~= b.sortName then return a.sortName < b.sortName end
        return a.userId < b.userId
    end)
    cache = list
    if onUpdate then task.spawn(onUpdate) end
end

local function text(s) return s ~= nil and s ~= "" and s or nil end

local function addToRoster(into, id, name, display)
    if into[id] then return end
    name = text(name) or "?"
    into[id] = { name = name, display = text(display) or name }
end

local function loadBuiltin()
    if os.clock() - builtinTry < 10 then return end
    builtinTry = os.clock()
    local ok, result = pcall(player.GetFriendsOnline, player, 200)
    if not ok then return warnOnce("built-in online friends", result) end
    local new = {}
    for _, f in ipairs(result) do
        new[f.VisitorId] = { kind = BUILTIN_IN_GAME[f.LocationType] and IN_GAME or ONLINE,
            placeId = f.PlaceId, jobId = text(f.GameId), location = text(f.LastLocation) }
        if not roster[f.VisitorId] then
            addToRoster(roster, f.VisitorId, f.UserName, f.DisplayName)
            rosterCount += 1
        end
    end
    builtin, builtinTime = new, os.clock()
    publish()
end

local function loadWeb()
    if webLoading or rosterCount == 0 or os.clock() < webRetryAt then return end
    webLoading = true
    local ids, jobs, failed = {}, {}, nil
    for id in pairs(roster) do ids[#ids + 1] = id end
    for i = 1, #ids, 100 do
        jobs[#jobs + 1] = function()
            local ok, data = pcall(post, "https://presence.roblox.com/v1/presence/users",
                { userIds = { table.unpack(ids, i, math.min(i + 99, #ids)) } })
            if not ok then failed = data; return end
            for _, p in ipairs(data.userPresences or {}) do
                local t = p.userPresenceType
                web[p.userId] = { at = os.clock(),
                    kind = t == 2 and IN_GAME or (t == 1 or t == 3) and ONLINE or OFFLINE,
                    placeId = p.placeId or p.rootPlaceId, jobId = text(p.gameId), location = text(p.lastLocation) }
            end
        end
    end
    together(jobs, 10)
    webLoading = false
    if failed then -- Roblox is limiting us (or it's blocked): slow down, keep the last known status
        warnOnce("live status", failed)
        webWait = math.clamp(webWait * 2, 10, 60)
        webRetryAt = os.clock() + webWait
    else
        webWait = 0
    end
    publish()
end

local function loadRoster()
    if rosterLoading or os.clock() - rosterTry < (rosterDone and ROSTER_EVERY or 20) then return end
    rosterLoading, rosterTry = true, os.clock()
    local new, finished = {}, false
    local ok, err = pcall(function()
        local pages = Players:GetFriendsAsync(player.UserId)
        while true do
            for _, f in ipairs(pages:GetCurrentPage()) do
                addToRoster(new, f.Id, f.Username, f.DisplayName)
            end
            if pages.IsFinished then finished = true; return end
            local moved, why
            for try = 1, 3 do
                moved, why = pcall(pages.AdvanceToNextPageAsync, pages)
                if moved then break end
                task.wait(try)
            end
            if not moved then error(why, 0) end
        end
    end)
    if not ok then warnOnce("full friend list", err) end

    -- look up any names Roblox left out
    local missing = {}
    for id, r in pairs(new) do
        if r.name == "?" then missing[#missing + 1] = id end
    end
    for i = 1, #missing, 100 do
        pcall(function()
            local infos = game:GetService("UserService"):GetUserInfosByUserIdsAsync(
                { table.unpack(missing, i, math.min(i + 99, #missing)) })
            for _, u in ipairs(infos) do
                new[u.Id] = { name = u.Username, display = text(u.DisplayName) or u.Username }
            end
        end)
    end

    if finished then
        roster, rosterDone = new, true
    else -- only got part of it: add what we have, try again soon
        for id, r in pairs(new) do roster[id] = r end
    end
    rosterCount = 0
    for _ in pairs(roster) do rosterCount += 1 end
    rosterLoading = false
    publish()
    loadWeb()
end

local function refresh(force)
    if fetching or (not force and cache and os.clock() - cacheTime < 3) then return end
    fetching = true
    task.spawn(function()
        together({ loadBuiltin, loadRoster, loadWeb }, 12)
        fetching, cacheTime = false, os.clock()
        if not cache and onUpdate then task.spawn(onUpdate) end
    end)
end

local function updateEvery()
    if pageOpen then -- big friend lists need more requests, so ease off a little
        return math.max(PAGE_OPEN_EVERY, math.ceil(rosterCount / 100) * 2.5)
    end
    return GS.MenuIsOpen and MENU_OPEN_EVERY or IDLE_EVERY
end

task.spawn(function()
    while true do
        refresh(true)
        local t0 = os.clock()
        repeat task.wait(0.25) until os.clock() - t0 >= updateEvery()
    end
end)

--------------------------------------------------------------------------------
-- Joining
--------------------------------------------------------------------------------

local function status(t) if setStatus then setStatus(t) end end

local function serverLink(f)
    return ("roblox://experiences/start?placeId=%s&gameInstanceId=%s"):format(f.placeId, f.jobId)
end

-- teleport blocked? copy a link that opens Roblox straight into their server
local function offerLink(f, reason)
    local link = serverLink(f)
    print("[Friends] join link for " .. f.display .. ": " .. link)
    local copied = setclipboard and pcall(setclipboard, link)
    status(reason .. " · " .. (copied and "Join link copied: paste it in your browser" or "Join from the Roblox app"))
end

-- copies a link and shows "Copied!" on the button for a moment
local function copyLink(link, what, b, normalText)
    local copy = setclipboard or toclipboard
    if copy and pcall(copy, link) then
        status("Copied " .. what)
        b.Text = "Copied!"
        task.delay(1.5, function() b.Text = normalText end)
    else
        status(link) -- no clipboard support, so show it instead
    end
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

local rows, headers, drawId = {}, {}, 0 -- rows are reused, so updates don't flicker or lag

local function closePage()
    drawId += 1 -- stops any drawing still in progress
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
    return b
end

local function label(parent, props)
    props.BackgroundTransparency = 1
    props.Font = props.Font or FONT
    return create("TextLabel", parent, props)
end

local BLUE, GRAY = Color3.fromRGB(70, 140, 230), Color3.fromRGB(95, 95, 100)
local SECTIONS = { "IN GAME", "ONLINE", "OFFLINE" }

local function escape(s)
    return (s:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
end

local function newRow(list, f)
    local r = { friend = f }
    r.frame = create("Frame", nil, { Size = UDim2.new(1, 0, 0, 64), BackgroundColor3 = ROW, BorderSizePixel = 0 })
    round(r.frame)

    r.avatar = create("ImageLabel", r.frame, {
        BackgroundColor3 = Color3.fromRGB(40, 40, 44), BorderSizePixel = 0,
        Position = UDim2.fromOffset(10, 10), Size = UDim2.fromOffset(44, 44),
        Image = "rbxthumb://type=AvatarHeadShot&id=" .. f.userId .. "&w=48&h=48",
    })
    round(r.avatar, true)

    r.dot = create("Frame", r.frame, { BorderSizePixel = 0,
        Position = UDim2.fromOffset(42, 42), Size = UDim2.fromOffset(12, 12) })
    round(r.dot, true)
    create("UIStroke", r.dot, { Color = ROW, Thickness = 2 })

    r.name = label(r.frame, {
        Text = escape(f.display) .. "  <font color='#8a8a90'>@" .. escape(f.name) .. "</font>", RichText = true,
        Font = FONT_BOLD, TextSize = 16, TextColor3 = TEXT,
        TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
        Position = UDim2.fromOffset(66, 12), Size = UDim2.new(1, -180, 0, 20),
    })
    r.place = label(r.frame, {
        TextSize = 14, TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
        Position = UDim2.fromOffset(66, 34), Size = UDim2.new(1, -180, 0, 18),
    })
    r.join = makeButton(r.frame, "Play", NAVY, NAVY_HOVER, UDim2.fromOffset(90, 38),
        UDim2.new(1, -100, 0.5, -19), function() if r.friend.joinable then join(r.friend) end end)
    r.game = makeButton(r.frame, "Copy link", BLACK, BLACK_HOVER, UDim2.fromOffset(90, 38),
        UDim2.new(1, -198, 0.5, -19), function()
            local now = r.friend
            if now.placeId then
                copyLink("https://www.roblox.com/games/" .. now.placeId, "link to " .. now.location, r.game, "Copy link")
            end
        end)
    r.frame.Parent = list
    return r
end

local function updateRow(r, f, order)
    r.friend = f
    r.frame.LayoutOrder = order
    r.dot.BackgroundColor3 = f.inGame and GREEN or f.online and BLUE or GRAY
    r.place.Text = f.sameServer and "In your server" or f.location
    r.place.TextColor3 = f.inGame and GREEN or SUB
    r.name.TextTransparency = f.online and 0 or 0.35
    r.avatar.ImageTransparency = f.online and 0 or 0.35
    r.join.Visible = f.joinable and not f.sameServer
    r.game.Visible = f.placeId ~= nil
    -- line the visible buttons up from the right; text uses whatever space is left
    local taken = 0
    for _, b in ipairs({ r.join, r.game }) do
        if b.Visible then
            taken += 98
            b.Position = UDim2.new(1, -taken - 2, 0.5, -19)
        end
    end
    taken += 76
    r.name.Size, r.place.Size = UDim2.new(1, -taken, 0, 20), UDim2.new(1, -taken, 0, 18)
end

local function drawRows(list, countLbl)
    drawId += 1
    local id = drawId
    if not cache then
        countLbl.Text = fetching and "Loading friends..." or "Couldn't load friends, retrying..."
        return
    end

    local counts, joinable, seen = { 0, 0, 0 }, 0, {}
    for _, f in ipairs(cache) do
        local s = f.inGame and 1 or f.online and 2 or 3
        counts[s] += 1
        if f.joinable then joinable += 1 end
        seen[f.userId] = true
    end
    countLbl.Text = #cache == 0 and "No friends to show"
        or (#cache .. " friends  ·  " .. (counts[1] + counts[2]) .. " online  ·  "
            .. counts[1] .. " in game  ·  " .. joinable .. " joinable")

    for s, title in ipairs(SECTIONS) do
        if not headers[s] then
            local h = create("Frame", list, { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 22),
                LayoutOrder = s * 10000 })
            headers[s] = { frame = h, label = label(h, { Font = FONT_BOLD, TextSize = 13, TextColor3 = SUB,
                Size = UDim2.fromScale(1, 1), TextXAlignment = Enum.TextXAlignment.Left }) }
        end
        headers[s].frame.Visible = counts[s] > 0
        headers[s].label.Text = title .. "  (" .. counts[s] .. ")"
    end

    for userId, r in pairs(rows) do
        if not seen[userId] then r.frame:Destroy(); rows[userId] = nil end
    end

    local made = 0
    for i, f in ipairs(cache) do
        local r = rows[f.userId]
        if not r then
            r = newRow(list, f)
            rows[f.userId] = r
            made += 1
        end
        updateRow(r, f, (f.inGame and 1 or f.online and 2 or 3) * 10000 + i)
        if made >= 30 then -- spread big lists over a few frames
            made = 0
            task.wait()
            if id ~= drawId then return end -- a newer update took over, or the page closed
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
        Size = UDim2.fromOffset(600, 520), BackgroundColor3 = BLACK, BorderSizePixel = 0,
    })
    round(panel)

    label(panel, { Text = "Friends  <font size='14' color='#8a8a90'>" .. VERSION .. "</font>", RichText = true, Font = FONT_BOLD, TextSize = 26, TextColor3 = TEXT,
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
        UDim2.new(0.5, -158, 1, -68), function() refresh(true) end)
    makeButton(panel, "Close", BLACK, BLACK_HOVER, UDim2.fromOffset(150, 44),
        UDim2.new(0.5, 8, 1, -68), closePage)

    rows, headers = {}, {}
    onUpdate = function() drawRows(list, countLbl) end
    refresh(false)
    task.spawn(onUpdate)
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
