--[[
	Combat Hub UI  (Delta / mobile friendly)
	Channels: Combat | Support | Train | Teleport | Esp
	Combat  : Auto Attack (+ range ring + slider), Auto Health (+ stop slider), x2 Combo (+ tool dropdown)
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local StarterGui = game:GetService("StarterGui")
local HttpService = game:GetService("HttpService")
local Debris = game:GetService("Debris")
local LP = Players.LocalPlayer

local env = (getgenv and getgenv()) or _G
if env.CombatHubUnload then pcall(env.CombatHubUnload) end

--================== CONFIG ==================
local UI_NAME   = "CombatHubUI"
local TITLE     = "Hub"
local SUBTITLE  = "[FREE]"
local MENU_NAME = "COMBAT GAME"

local HEALTH_TRIGGER   = 50          -- % HP bat dau heal
local COMBO_RANGE      = 10          -- studs cho x2 combo
local BASE_TOOL        = "Knife"     -- tool chinh
local HEAL_TOOL_1      = "Bloxiade"
local HEAL_TOOL_2      = "Bloxy Cola"
local HEAL_GAP         = 0.2         -- giay giua Bloxiade va Bloxy Cola
local COMBO_FIRST_WAIT = 1.2         -- giay doi sau khi swing Knife roi moi equip tool tiep theo
local COMBO_RETURN     = 1.2         -- giay doi sau khi swing tool thu 2 roi moi equip lai Knife
local COMBO_COOLDOWN   = 2           -- giay nghi sau khi ve lai Knife roi moi combo tiep

local HITBOX_DEFAULT = 20            -- kich thuoc hitbox mac dinh (slider 4 -> 22)
local DASH_SPEED     = 56            -- studs/giay
local DASH_TIME      = 0.2           -- giay tween ve phia truoc
local DASH_COOLDOWN  = 3             -- giay
--============================================

-- Punch
local PUNCH_TOOL          = "Punch"
local LIMITED_DAMAGE      = 15     -- Punch dame 10-15: trung 15 = Limited Dame
local LIMITED_RANGE       = 30     -- nguoi gan nhat phai nam trong bay nhieu studs
local LIMITED_SIZE        = 20     -- studs hieu ung phong to
local LIMITED_GROW        = 0.35   -- giay phong to
local LIMITED_HOLD        = 1      -- giay giu lai roi bien mat
local PUNCH_FX_HUE        = 0.6    -- mau hieu ung tren Punch (0.6 = xanh duong, 0.33 = xanh la)
local SKILL_DASH_DISTANCE = 24     -- studs
local SKILL_DASH_TIME     = 0.3    -- giay
local SKILL_DASH_COOLDOWN = 2      -- giay

local Running = true
local Conns = {}
local function connect(sig, fn)
	local c = sig:Connect(fn)
	table.insert(Conns, c)
	return c
end

local function notify(text)
	pcall(function()
		StarterGui:SetCore("SendNotification", {Title = TITLE, Text = text, Duration = 3})
	end)
end

local function fire(cb, ...)
	if not cb then return end
	local args = table.pack(...)
	task.spawn(function()
		local ok, err = pcall(cb, table.unpack(args, 1, args.n))
		if not ok then warn("[Hub] " .. tostring(err)) end
	end)
end

--================== AUTO SAVE ==================
local SAVE_FILE = "CombatHub_" .. tostring(game.PlaceId) .. ".json"
local CAN_FILE = type(writefile) == "function" and type(readfile) == "function" and type(isfile) == "function"
local Saved = {}
if CAN_FILE then
	local ok, data = pcall(function()
		if isfile(SAVE_FILE) then return HttpService:JSONDecode(readfile(SAVE_FILE)) end
		return nil
	end)
	if ok and type(data) == "table" then Saved = data end
end
local saveQueued = false
local function saveGet(key) return Saved[key] end
local function savePut(key, value)
	Saved[key] = value
	if not CAN_FILE or saveQueued then return end
	saveQueued = true
	task.delay(0.6, function()
		saveQueued = false
		pcall(function() writefile(SAVE_FILE, HttpService:JSONEncode(Saved)) end)
	end)
end

--================== STATE ==================
local State = {
	AutoAttack = false, AttackRange = 9,
	AutoHealth = false, StopHealth = 20,
	Combo = false, ComboTool = nil,
	Hitbox = false, HitboxSize = HITBOX_DEFAULT,
	HitboxColor = Color3.fromRGB(255, 70, 70), HitboxTransparency = 0.8,
	Dash = false, DashLast = 0,
	LoopSpeed = false, SpeedValue = 32, OrigSpeed = nil,
	HealWarned = false,
	ComboCooldownUntil = 0,
	CrucibleFX = false, CrucibleWarned = false,
	KnifeTime = COMBO_FIRST_WAIT,
	DashDistance = DASH_SPEED * DASH_TIME,
	Punch = false, PunchWarned = false, SkillDashLast = 0,
	DashKey = Enum.KeyCode.C,
	SwingDelay = 0.2,
	AutoPickup = false, PickupWarned = false, NoJumpCD = false,
	GetShards = false, HitboxMobs = false, AutoAttackNPC = false,
	Healing = false, ComboBusy = false, HealBlockUntil = 0,
}

--================== GAME HELPERS ==================
local function getChar() return LP.Character end
local function getHum()
	local c = LP.Character
	return c and c:FindFirstChildOfClass("Humanoid")
end
local function getRoot()
	local c = LP.Character
	return c and c:FindFirstChild("HumanoidRootPart")
end
local function equippedTool()
	local c = LP.Character
	return c and c:FindFirstChildOfClass("Tool")
end
local function findTool(name)
	local c = LP.Character
	local bp = LP:FindFirstChildOfClass("Backpack")
	local t = (c and c:FindFirstChild(name)) or (bp and bp:FindFirstChild(name))
	if t and t:IsA("Tool") then return t end
	return nil
end
local function equipTool(name)
	local hum = getHum()
	if not hum or hum.Health <= 0 then return nil end
	local tool = findTool(name)
	if not tool then return nil end
	if tool.Parent ~= LP.Character then
		hum:EquipTool(tool)
		local n = 0
		repeat task.wait() n = n + 1 until tool.Parent == LP.Character or n > 15
	end
	if tool.Parent == LP.Character then return tool end
	return nil
end
local function swing()
	local t = equippedTool()
	if t then t:Activate() return true end
	return false
end
local function equipAndSwing(name, delay)
	local before = findTool(name)
	local fresh = not (before and before.Parent == LP.Character)
	local t = equipTool(name)
	if not t then return false end
	if fresh and delay and delay > 0 then task.wait(delay) end
	if t.Parent == LP.Character then
		t:Activate()
		return true
	end
	return false
end
local function isEnemy(plr)
	if plr == LP then return false end
	return plr.Team ~= LP.Team -- neu game khong co team thi se khong co "nguoi khac team"
end
local function enemyNear(range)
	local root = getRoot()
	if not root then return false end
	for _, plr in ipairs(Players:GetPlayers()) do
		if isEnemy(plr) then
			local ch = plr.Character
			local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
			local hum = ch and ch:FindFirstChildOfClass("Humanoid")
			if hrp and hum and hum.Health > 0 and (hrp.Position - root.Position).Magnitude <= range then
				return true
			end
		end
	end
	return false
end
local function getToolNames()
	local names, seen = {}, {}
	local function scan(container)
		if not container then return end
		for _, v in ipairs(container:GetChildren()) do
			if v:IsA("Tool") and not seen[v.Name] then
				seen[v.Name] = true
				table.insert(names, v.Name)
			end
		end
	end
	scan(LP:FindFirstChildOfClass("Backpack"))
	scan(LP.Character)
	return names
end

--================== RANGE RING ==================
local ring = Instance.new("Part")
ring.Name = "AutoAttackRing"
ring.Shape = Enum.PartType.Cylinder
ring.Anchored = true
ring.CanCollide = false
ring.CanQuery = false
ring.CanTouch = false
ring.CastShadow = false
ring.Material = Enum.Material.Neon
ring.Color = Color3.fromRGB(255, 70, 70)
ring.Transparency = 0.65

connect(RunService.RenderStepped, function()
	local root, hum = getRoot(), getHum()
	if not State.AutoAttack or not root or not hum then
		if ring.Parent then ring.Parent = nil end
		return
	end
	local r = State.AttackRange
	local off = (hum.RigType == Enum.HumanoidRigType.R6) and 3 or (root.Size.Y / 2 + hum.HipHeight)
	ring.Size = Vector3.new(0.2, r * 2, r * 2)
	ring.CFrame = CFrame.new(root.Position - Vector3.new(0, off - 0.1, 0)) * CFrame.Angles(0, 0, math.rad(90))
	if ring.Parent ~= workspace then ring.Parent = workspace end
end)

--================== UI ==================
local C = {
	Bg = Color3.fromRGB(24, 24, 27), Header = Color3.fromRGB(30, 30, 34), Side = Color3.fromRGB(30, 30, 34),
	Card = Color3.fromRGB(34, 34, 39), Input = Color3.fromRGB(20, 20, 23), Stroke = Color3.fromRGB(58, 58, 66),
	Accent = Color3.fromRGB(140, 170, 235), Text = Color3.fromRGB(235, 235, 240), Sub = Color3.fromRGB(160, 160, 172),
	Sel = Color3.fromRGB(59, 73, 110), On = Color3.fromRGB(95, 140, 240), Off = Color3.fromRGB(20, 20, 23),
}

local function getGuiParent()
	local ok, p = pcall(function() return (gethui and gethui()) or game:GetService("CoreGui") end)
	if ok and p then return p end
	return LP:WaitForChild("PlayerGui")
end
local GuiParent = getGuiParent()
local old = GuiParent:FindFirstChild(UI_NAME)
if old then old:Destroy() end

local function new(class, props)
	local o = Instance.new(class)
	local parent
	for k, v in pairs(props) do
		if k == "Parent" then parent = v else o[k] = v end
	end
	o.Parent = parent
	return o
end
local function corner(o, r) new("UICorner", {CornerRadius = UDim.new(0, r or 6), Parent = o}) end
local function stroke(o, col, th)
	new("UIStroke", {Color = col or C.Stroke, Thickness = th or 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = o})
end
local function padding(o, l, t, r, b)
	new("UIPadding", {
		PaddingLeft = UDim.new(0, l), PaddingTop = UDim.new(0, t),
		PaddingRight = UDim.new(0, r or l), PaddingBottom = UDim.new(0, b or t), Parent = o,
	})
end
local function label(props)
	props.BackgroundTransparency = props.BackgroundTransparency or 1
	props.Font = props.Font or Enum.Font.Gotham
	props.TextSize = props.TextSize or 13
	props.TextColor3 = props.TextColor3 or C.Text
	props.TextXAlignment = props.TextXAlignment or Enum.TextXAlignment.Left
	return new("TextLabel", props)
end

local cam = workspace.CurrentCamera
local vp = cam and cam.ViewportSize or Vector2.new(800, 600)
local W = math.min(520, vp.X - 20)
local H = math.min(300, vp.Y - 20)

local Screen = new("ScreenGui", {
	Name = UI_NAME, ResetOnSpawn = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	IgnoreGuiInset = true, DisplayOrder = 999, Parent = GuiParent,
})
local Main = new("Frame", {
	Name = "Main", Size = UDim2.fromOffset(W, H),
	Position = UDim2.fromOffset(math.floor((vp.X - W) / 2), math.floor((vp.Y - H) / 2)),
	BackgroundColor3 = C.Bg, BorderSizePixel = 0, Active = true, ClipsDescendants = true, Parent = Screen,
})
corner(Main, 8)
stroke(Main)

-- drag helper
local function makeDraggable(handle, target)
	local dragging, dragStart, startPos = false, nil, nil
	local info = {moved = false}
	handle.InputBegan:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			info.moved = false
			dragStart = i.Position
			startPos = target.Position
		end
	end)
	connect(UIS.InputChanged, function(i)
		if dragging and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
			local d = i.Position - dragStart
			if d.Magnitude > 6 then info.moved = true end
			target.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
		end
	end)
	connect(UIS.InputEnded, function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
			dragging = false
		end
	end)
	return info
end

-- header
local Header = new("Frame", {Size = UDim2.new(1, 0, 0, 34), BackgroundColor3 = C.Header, BorderSizePixel = 0, Active = true, Parent = Main})
label({
	Position = UDim2.fromOffset(10, 0), Size = UDim2.fromOffset(150, 34), Font = Enum.Font.GothamBold, RichText = true,
	Text = '<font color="rgb(140,170,235)">' .. TITLE .. '</font> <font color="rgb(150,150,160)">' .. SUBTITLE .. '</font>',
	Parent = Header,
})
local MinBtn = new("TextButton", {
	Text = "-", Font = Enum.Font.GothamBold, TextSize = 18, TextColor3 = C.Text, BackgroundColor3 = C.Input,
	AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -38, 0.5, 0), Size = UDim2.fromOffset(26, 26), Parent = Header,
})
corner(MinBtn, 5)
local XBtn = new("TextButton", {
	Text = "X", Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = Color3.fromRGB(255, 110, 110), BackgroundColor3 = C.Input,
	AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -6, 0.5, 0), Size = UDim2.fromOffset(26, 26), Parent = Header,
})
corner(XBtn, 5)
local SearchWrap = new("Frame", {
	BackgroundColor3 = C.Input, Position = UDim2.fromOffset(170, 5), Size = UDim2.new(1, -240, 1, -10), Parent = Header,
})
corner(SearchWrap, 5)
label({Text = "🔍", TextSize = 12, Position = UDim2.fromOffset(6, 0), Size = UDim2.fromOffset(18, 24), Parent = SearchWrap})
local SearchBox = new("TextBox", {
	BackgroundTransparency = 1, Position = UDim2.fromOffset(26, 0), Size = UDim2.new(1, -30, 1, 0),
	Font = Enum.Font.Gotham, TextSize = 12, TextColor3 = C.Text, PlaceholderText = "Search titles, descriptions, or aliases...",
	PlaceholderColor3 = C.Sub, Text = "", ClearTextOnFocus = false, TextXAlignment = Enum.TextXAlignment.Left, Parent = SearchWrap,
})
makeDraggable(Header, Main)

-- sidebar
local Side = new("Frame", {
	BackgroundColor3 = C.Side, Position = UDim2.fromOffset(6, 40), Size = UDim2.new(0, 132, 1, -46), BorderSizePixel = 0, Parent = Main,
})
corner(Side, 6)
label({
	Text = MENU_NAME, Font = Enum.Font.GothamBold, TextSize = 11, Position = UDim2.fromOffset(8, 2),
	Size = UDim2.new(1, -8, 0, 22), Parent = Side,
})
local TabList = new("ScrollingFrame", {
	BackgroundTransparency = 1, BorderSizePixel = 0, Position = UDim2.fromOffset(4, 26), Size = UDim2.new(1, -8, 1, -64),
	CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 2, Parent = Side,
})
new("UIListLayout", {Padding = UDim.new(0, 3), SortOrder = Enum.SortOrder.LayoutOrder, Parent = TabList})

-- content
local Content = new("Frame", {
	BackgroundTransparency = 1, Position = UDim2.fromOffset(144, 40), Size = UDim2.new(1, -150, 1, -46), Parent = Main,
})
local PageTitle = label({Text = "", Font = Enum.Font.GothamBold, TextSize = 14, Size = UDim2.new(1, 0, 0, 24), Parent = Content})
local PageHolder = new("Frame", {BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 26), Size = UDim2.new(1, 0, 1, -26), Parent = Content})

-- resize grip
local Grip = new("TextButton", {
	Text = "◢", TextSize = 14, TextColor3 = C.Sub, BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 1),
	Position = UDim2.new(1, -2, 1, -2), Size = UDim2.fromOffset(22, 22), ZIndex = 10, Parent = Main,
})
do
	local resizing, startPos, startSize = false, nil, nil
	Grip.InputBegan:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
			resizing = true
			startPos = i.Position
			startSize = Main.AbsoluteSize
		end
	end)
	connect(UIS.InputChanged, function(i)
		if resizing and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
			local d = i.Position - startPos
			Main.Size = UDim2.fromOffset(math.clamp(startSize.X + d.X, 400, 900), math.clamp(startSize.Y + d.Y, 230, 600))
		end
	end)
	connect(UIS.InputEnded, function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
			resizing = false
		end
	end)
end

-- minimized = rainbow (7 colors) square
local RAINBOW = ColorSequence.new({
	ColorSequenceKeypoint.new(0.00, Color3.fromRGB(255, 0, 0)),
	ColorSequenceKeypoint.new(0.17, Color3.fromRGB(255, 140, 0)),
	ColorSequenceKeypoint.new(0.33, Color3.fromRGB(255, 240, 0)),
	ColorSequenceKeypoint.new(0.50, Color3.fromRGB(0, 220, 60)),
	ColorSequenceKeypoint.new(0.67, Color3.fromRGB(0, 160, 255)),
	ColorSequenceKeypoint.new(0.83, Color3.fromRGB(90, 40, 255)),
	ColorSequenceKeypoint.new(1.00, Color3.fromRGB(190, 40, 255)),
})
local Float = new("TextButton", {
	Text = "", AutoButtonColor = false, BackgroundColor3 = Color3.new(1, 1, 1),
	Size = UDim2.fromOffset(42, 42), Visible = false, ZIndex = 20, Parent = Screen,
})
corner(Float, 6)
stroke(Float, Color3.new(1, 1, 1), 2)
local FloatGrad = new("UIGradient", {Color = RAINBOW, Parent = Float})
connect(RunService.RenderStepped, function()
	if Float.Visible then FloatGrad.Rotation = (os.clock() * 90) % 360 end
end)
local floatDrag = makeDraggable(Float, Float)
Float.MouseButton1Click:Connect(function()
	if floatDrag.moved then return end
	Main.Visible = true
	Float.Visible = false
end)
MinBtn.MouseButton1Click:Connect(function()
	Float.Position = UDim2.fromOffset(Main.AbsolutePosition.X, Main.AbsolutePosition.Y)
	Main.Visible = false
	Float.Visible = true
end)

-- delete confirmation
local Confirm = new("Frame", {
	BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.45, Size = UDim2.fromScale(1, 1),
	Active = true, Visible = false, ZIndex = 30, Parent = Main,
})
corner(Confirm, 8)
local ConfirmBox = new("Frame", {
	BackgroundColor3 = C.Header, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromOffset(250, 112), ZIndex = 31, Parent = Confirm,
})
corner(ConfirmBox, 8)
stroke(ConfirmBox)
label({
	Text = "Are you sure you want to delete the UI?", TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Center,
	Font = Enum.Font.GothamBold, TextSize = 13, Position = UDim2.fromOffset(12, 10), Size = UDim2.new(1, -24, 0, 44),
	ZIndex = 32, Parent = ConfirmBox,
})
local function confirmButton(text, color, pos)
	local b = new("TextButton", {
		Text = text, Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = Color3.new(1, 1, 1), BackgroundColor3 = color,
		Size = UDim2.fromOffset(100, 28), Position = pos, ZIndex = 32, Parent = ConfirmBox,
	})
	corner(b, 5)
	return b
end
local YesBtn = confirmButton("Yes", Color3.fromRGB(200, 60, 60), UDim2.new(0, 16, 1, -40))
local NoBtn = confirmButton("No", Color3.fromRGB(70, 70, 80), UDim2.new(1, -116, 1, -40))
NoBtn.MouseButton1Click:Connect(function() Confirm.Visible = false end)
YesBtn.MouseButton1Click:Connect(function()
	if env.CombatHubUnload then env.CombatHubUnload() end
end)
XBtn.MouseButton1Click:Connect(function() Confirm.Visible = true end)

--================== PAGES & COMPONENTS ==================
local Pages, TabButtons, Items = {}, {}, {}
local CurrentPage, SearchPage
local PageMethods = {}
PageMethods.__index = PageMethods

local function createPage(name)
	local sf = new("ScrollingFrame", {
		Name = name, BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.fromScale(1, 1),
		CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 3,
		ScrollBarImageColor3 = C.Stroke, ScrollingDirection = Enum.ScrollingDirection.Y, Visible = false, Parent = PageHolder,
	})
	new("UIListLayout", {Padding = UDim.new(0, 5), SortOrder = Enum.SortOrder.LayoutOrder, Parent = sf})
	new("UIPadding", {PaddingRight = UDim.new(0, 6), PaddingBottom = UDim.new(0, 24), Parent = sf})
	local page = setmetatable({Name = name, Frame = sf, order = 0}, PageMethods)
	table.insert(Pages, page)
	return page
end

local function showPage(page)
	for _, p in ipairs(Pages) do p.Frame.Visible = (p == page) end
end

local SearchActive = false
local function applySearch(q)
	q = string.lower(q or "")
	if q == "" then
		SearchActive = false
		for _, it in ipairs(Items) do
			it.card.Parent = it.page.Frame
			it.card.Visible = true
		end
		showPage(CurrentPage)
		PageTitle.Text = CurrentPage.Name
		return
	end
	SearchActive = true
	for _, it in ipairs(Items) do
		local hay = string.lower(it.title .. " " .. it.desc .. " " .. it.alias .. " " .. it.page.Name)
		if string.find(hay, q, 1, true) then
			it.card.Parent = SearchPage.Frame
			it.card.Visible = true
		else
			it.card.Parent = it.page.Frame
			it.card.Visible = false
		end
	end
	showPage(SearchPage)
	PageTitle.Text = "Search results"
end

local function selectTab(page)
	CurrentPage = page
	if SearchBox.Text ~= "" then SearchBox.Text = "" end
	showPage(page)
	PageTitle.Text = page.Name
	for pg, b in pairs(TabButtons) do
		local on = (pg == page)
		b.BackgroundTransparency = on and 0 or 1
		b.TextColor3 = on and Color3.new(1, 1, 1) or C.Sub
	end
end

local function makeTabButton(page, props)
	props.Text = props.Text or page.Name
	props.Font = Enum.Font.GothamMedium
	props.TextSize = 13
	props.TextColor3 = C.Sub
	props.TextXAlignment = Enum.TextXAlignment.Left
	props.AutoButtonColor = false
	props.BackgroundColor3 = C.Sel
	props.BackgroundTransparency = 1
	local b = new("TextButton", props)
	corner(b, 5)
	padding(b, 8, 0, 4, 0)
	TabButtons[page] = b
	b.MouseButton1Click:Connect(function() selectTab(page) end)
	return b
end

local function baseCard(page, o, rightPad)
	page.order = page.order + 1
	local card = new("Frame", {
		BackgroundColor3 = C.Card, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = page.order, Parent = page.Frame,
	})
	corner(card, 6)
	local body = new("Frame", {
		BackgroundTransparency = 1, Size = UDim2.new(1, -(rightPad or 0), 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Parent = card,
	})
	padding(body, 10, 8, 10, 8)
	new("UIListLayout", {Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder, Parent = body})
	label({Text = o.Title or "", Font = Enum.Font.GothamBold, TextSize = 13, Size = UDim2.new(1, 0, 0, 16), LayoutOrder = 1, Parent = body})
	if o.Desc and o.Desc ~= "" then
		label({
			Text = o.Desc, TextSize = 11, TextColor3 = C.Sub, TextWrapped = true, Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y, TextYAlignment = Enum.TextYAlignment.Top, LayoutOrder = 2, Parent = body,
		})
	end
	table.insert(Items, {card = card, page = page, title = o.Title or "", desc = o.Desc or "", alias = o.Alias or ""})
	return card, body
end

function PageMethods:Section(name)
	self.order = self.order + 1
	local f = new("Frame", {BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 20), LayoutOrder = self.order, Parent = self.Frame})
	new("Frame", {BackgroundColor3 = C.Stroke, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 1), Position = UDim2.fromScale(0, 0.5), Parent = f})
	label({
		Text = "- " .. name .. "  ", Font = Enum.Font.GothamBold, TextSize = 12, TextColor3 = C.Accent,
		BackgroundTransparency = 0, BackgroundColor3 = C.Bg, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.new(0, 0, 1, 0), Parent = f,
	})
end

function PageMethods:Note(text)
	self.order = self.order + 1
	label({Text = text, TextColor3 = C.Sub, TextSize = 12, Size = UDim2.new(1, 0, 0, 22), LayoutOrder = self.order, Parent = self.Frame})
end

function PageMethods:Toggle(o)
	local key = o.Key or (self.Name .. "/" .. (o.Title or ""))
	local card = baseCard(self, o, 62)
	local sw = new("TextButton", {
		Text = "", AutoButtonColor = false, Size = UDim2.fromOffset(44, 22), AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -10, 0.5, 0), BackgroundColor3 = C.Off, Parent = card,
	})
	corner(sw, 11)
	stroke(sw)
	local knob = new("Frame", {Size = UDim2.fromOffset(16, 16), Position = UDim2.fromOffset(3, 3), BackgroundColor3 = Color3.new(1, 1, 1), Parent = sw})
	corner(knob, 8)
	local default = o.Default or false
	local state = default
	local saved = saveGet(key)
	if type(saved) == "boolean" then state = saved end
	local function render(anim)
		local pos = state and UDim2.fromOffset(25, 3) or UDim2.fromOffset(3, 3)
		local col = state and C.On or C.Off
		if anim then
			local ti = TweenInfo.new(0.15, Enum.EasingStyle.Quad)
			TweenService:Create(knob, ti, {Position = pos}):Play()
			TweenService:Create(sw, ti, {BackgroundColor3 = col}):Play()
		else
			knob.Position = pos
			sw.BackgroundColor3 = col
		end
	end
	sw.MouseButton1Click:Connect(function()
		state = not state
		render(true)
		savePut(key, state)
		fire(o.Callback, state)
	end)
	render(false)
	if state then fire(o.Callback, state) end
	return {
		Set = function(v)
			state = v
			render(true)
			savePut(key, state)
			fire(o.Callback, state)
		end,
	}
end

function PageMethods:Button(o)
	local card = baseCard(self, o, 96)
	local b = new("TextButton", {
		Text = o.Text or "Click", Font = Enum.Font.GothamMedium, TextSize = 12, TextColor3 = Color3.new(1, 1, 1),
		BackgroundColor3 = C.On, Size = UDim2.fromOffset(80, 24), AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -10, 0.5, 0), Parent = card,
	})
	corner(b, 5)
	b.MouseButton1Click:Connect(function() fire(o.Callback) end)
end

function PageMethods:Slider(o)
	local key = o.Key or (self.Name .. "/" .. (o.Title or ""))
	local card, body = baseCard(self, o, 0)
	local min, max, step = o.Min or 0, o.Max or 100, o.Step or 1
	local default = o.Default or min
	local value = default
	local saved = saveGet(key)
	if type(saved) == "number" then value = saved end
	local row = new("Frame", {BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 28), LayoutOrder = 3, Parent = body})
	local hit = new("Frame", {BackgroundTransparency = 1, Active = true, Position = UDim2.fromOffset(7, 0), Size = UDim2.new(1, -121, 1, 0), Parent = row})
	local track = new("Frame", {
		BackgroundColor3 = C.Input, Size = UDim2.new(1, 0, 0, 6), AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.fromScale(0, 0.5), Parent = hit,
	})
	corner(track, 3)
	local fill = new("Frame", {BackgroundColor3 = C.On, BorderSizePixel = 0, Size = UDim2.fromScale(0, 1), Parent = track})
	corner(fill, 3)
	local knob = new("Frame", {
		BackgroundColor3 = Color3.new(1, 1, 1), Size = UDim2.fromOffset(14, 14), AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0, 0.5), Parent = track,
	})
	corner(knob, 7)

	local function mkBtn(txt, pos)
		local b = new("TextButton", {
			Text = txt, Font = Enum.Font.GothamBold, TextSize = 14, TextColor3 = C.Text, BackgroundColor3 = C.Input,
			Size = UDim2.fromOffset(24, 24), AnchorPoint = Vector2.new(1, 0.5), Position = pos, Parent = row,
		})
		corner(b, 5)
		stroke(b)
		return b
	end
	local plus = mkBtn("+", UDim2.new(1, 0, 0.5, 0))
	local minus = mkBtn("-", UDim2.new(1, -78, 0.5, 0))
	local box = new("TextBox", {
		Text = "", Font = Enum.Font.Gotham, TextSize = 12, TextColor3 = C.Text, BackgroundColor3 = C.Input,
		Size = UDim2.fromOffset(46, 24), AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -28, 0.5, 0),
		ClearTextOnFocus = false, Parent = row,
	})
	corner(box, 5)
	stroke(box)

	local function set(v, silent)
		v = math.clamp(math.floor(v / step + 0.5) * step, min, max)
		local changed = (v ~= value)
		value = v
		local a = (max == min) and 0 or (v - min) / (max - min)
		fill.Size = UDim2.fromScale(a, 1)
		knob.Position = UDim2.fromScale(a, 0.5)
		box.Text = string.format("%g", v)
		if changed and not silent then
			savePut(key, v)
			fire(o.Callback, v)
		end
	end
	set(value, true)
	if type(saved) == "number" and value ~= default then fire(o.Callback, value) end

	local dragging = false
	local function fromX(x)
		local rel = math.clamp((x - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1), 0, 1)
		set(min + (max - min) * rel)
	end
	local function lockScroll(lock)
		local sc = card.Parent
		if sc and sc:IsA("ScrollingFrame") then sc.ScrollingEnabled = not lock end
	end
	hit.InputBegan:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			lockScroll(true)
			fromX(i.Position.X)
		end
	end)
	connect(UIS.InputChanged, function(i)
		if dragging and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
			fromX(i.Position.X)
		end
	end)
	connect(UIS.InputEnded, function(i)
		if dragging and (i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch) then
			dragging = false
			lockScroll(false)
		end
	end)
	plus.MouseButton1Click:Connect(function() set(value + step) end)
	minus.MouseButton1Click:Connect(function() set(value - step) end)
	box.FocusLost:Connect(function()
		local n = tonumber(box.Text)
		if n then set(n) else box.Text = string.format("%g", value) end
	end)
	return {Set = set}
end

function PageMethods:Dropdown(o)
	local key = o.Key or (self.Name .. "/" .. (o.Title or ""))
	local card, body = baseCard(self, o, 0)
	local value = nil
	local head = new("TextButton", {
		Text = "", AutoButtonColor = false, BackgroundColor3 = C.Input, Size = UDim2.new(1, 0, 0, 28), LayoutOrder = 3, Parent = body,
	})
	corner(head, 5)
	stroke(head)
	local sel = label({
		Text = o.Placeholder or "Select...", Position = UDim2.fromOffset(8, 0), Size = UDim2.new(1, -30, 1, 0),
		TextTruncate = Enum.TextTruncate.AtEnd, Parent = head,
	})
	local arrow = label({
		Text = "▼", TextSize = 10, TextColor3 = C.Sub, Position = UDim2.new(1, -24, 0, 0), Size = UDim2.fromOffset(20, 28),
		TextXAlignment = Enum.TextXAlignment.Center, Parent = head,
	})
	local list = new("Frame", {
		BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Visible = false, LayoutOrder = 4, Parent = body,
	})
	new("UIListLayout", {Padding = UDim.new(0, 3), SortOrder = Enum.SortOrder.LayoutOrder, Parent = list})

	local saved = saveGet(key)
	if type(saved) == "string" then
		value = saved
		sel.Text = saved
		fire(o.Callback, saved)
	end

	local function close()
		list.Visible = false
		arrow.Text = "▼"
	end
	local function refresh()
		for _, c in ipairs(list:GetChildren()) do
			if c:IsA("GuiObject") then c:Destroy() end
		end
		local opts = type(o.Options) == "function" and o.Options() or o.Options or {}
		if #opts == 0 then
			label({Text = "(empty)", TextColor3 = C.Sub, TextSize = 12, Size = UDim2.new(1, 0, 0, 22), Parent = list})
			return
		end
		for i, name in ipairs(opts) do
			local b = new("TextButton", {
				Text = name, Font = Enum.Font.Gotham, TextSize = 12, TextColor3 = (name == value) and C.Accent or C.Text,
				BackgroundColor3 = C.Input, Size = UDim2.new(1, 0, 0, 24), LayoutOrder = i, Parent = list,
			})
			corner(b, 5)
			b.MouseButton1Click:Connect(function()
				value = name
				sel.Text = name
				close()
				savePut(key, name)
				fire(o.Callback, name)
			end)
		end
	end
	head.MouseButton1Click:Connect(function()
		if list.Visible then
			close()
		else
			refresh()
			list.Visible = true
			arrow.Text = "▲"
		end
	end)
	return {Get = function() return value end}
end

function PageMethods:TextInput(o)
	local key = o.Key or (self.Name .. "/" .. (o.Title or ""))
	local card, body = baseCard(self, o, 0)
	local default = o.Default or ""
	local value = default
	local saved = saveGet(key)
	if type(saved) == "string" then value = saved end
	local box = new("TextBox", {
		Text = value, PlaceholderText = o.Placeholder or "", PlaceholderColor3 = C.Sub, Font = Enum.Font.Gotham,
		TextSize = 13, TextColor3 = C.Text, BackgroundColor3 = C.Input, ClearTextOnFocus = false,
		TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, 0, 0, 28), LayoutOrder = 3, Parent = body,
	})
	corner(box, 5)
	stroke(box)
	padding(box, 8, 0, 8, 0)
	local function commit(txt)
		txt = tostring(txt or "")
		local ok = (o.Validate == nil) or o.Validate(txt)
		if ok then
			value = txt
			box.Text = txt
			savePut(key, txt)
			fire(o.Callback, txt)
		else
			box.Text = value
			if o.OnInvalid then fire(o.OnInvalid, txt) end
		end
	end
	box.FocusLost:Connect(function() commit(box.Text) end)
	if value ~= default then fire(o.Callback, value) end
	return {Set = commit}
end

local function gradientBar(parent, order, frac, onChange)
	local row = new("Frame", {BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 22), LayoutOrder = order, Parent = parent})
	local hit = new("Frame", {BackgroundTransparency = 1, Active = true, Position = UDim2.fromOffset(8, 0), Size = UDim2.new(1, -16, 1, 0), Parent = row})
	local track = new("Frame", {
		BackgroundColor3 = Color3.new(1, 1, 1), Size = UDim2.new(1, 0, 0, 10), AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, 0.5), Parent = hit,
	})
	corner(track, 5)
	local grad = new("UIGradient", {Parent = track})
	local knob = new("Frame", {
		BackgroundColor3 = Color3.new(1, 1, 1), Size = UDim2.fromOffset(16, 16), AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(frac, 0.5), Parent = track,
	})
	corner(knob, 8)
	stroke(knob, Color3.new(0, 0, 0), 1)
	local dragging = false
	local function set(f)
		f = math.clamp(f, 0, 1)
		knob.Position = UDim2.fromScale(f, 0.5)
		onChange(f)
	end
	local function fromX(x)
		set((x - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1))
	end
	local function lock(l)
		local sc = row:FindFirstAncestorOfClass("ScrollingFrame")
		if sc then sc.ScrollingEnabled = not l end
	end
	hit.InputBegan:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			lock(true)
			fromX(i.Position.X)
		end
	end)
	connect(UIS.InputChanged, function(i)
		if dragging and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
			fromX(i.Position.X)
		end
	end)
	connect(UIS.InputEnded, function(i)
		if dragging and (i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch) then
			dragging = false
			lock(false)
		end
	end)
	return {Gradient = grad}
end

local function shadeColor(h, s)
	if s < 0.5 then return Color3.fromHSV(h, 1, s * 2) end
	return Color3.fromHSV(h, 1 - (s - 0.5) * 2, 1)
end

-- 2 bars: top = hue, bottom = dark <-> color <-> light
function PageMethods:ColorPicker(o)
	local key = o.Key or (self.Name .. "/" .. (o.Title or ""))
	local card, body = baseCard(self, o, 0)
	local def = o.Default or Color3.fromRGB(255, 70, 70)
	local h, sv, v = def:ToHSV()
	local shade = (v < 1) and (v / 2) or (0.5 + (1 - sv) / 2)
	local fireInit = false
	local saved = saveGet(key)
	if type(saved) == "table" and type(saved[1]) == "number" and type(saved[2]) == "number" then
		h = math.clamp(saved[1], 0, 1)
		shade = math.clamp(saved[2], 0, 1)
		fireInit = true
	end
	local swatch = new("Frame", {
		BackgroundColor3 = def, Size = UDim2.fromOffset(44, 16), AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -10, 0, 8), Parent = card,
	})
	corner(swatch, 5)
	stroke(swatch)
	local hueBar, shadeBar
	local function apply(doFire)
		local col = shadeColor(h, shade)
		swatch.BackgroundColor3 = col
		shadeBar.Gradient.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.new(0, 0, 0)),
			ColorSequenceKeypoint.new(0.5, Color3.fromHSV(h, 1, 1)),
			ColorSequenceKeypoint.new(1, Color3.new(1, 1, 1)),
		})
		if doFire then fire(o.Callback, col) end
	end
	hueBar = gradientBar(body, 3, h, function(f)
		h = f
		savePut(key, {h, shade})
		apply(true)
	end)
	shadeBar = gradientBar(body, 4, shade, function(f)
		shade = f
		savePut(key, {h, shade})
		apply(true)
	end)
	local keys = {}
	for i = 0, 6 do
		table.insert(keys, ColorSequenceKeypoint.new(i / 6, Color3.fromHSV((i / 6) % 1, 1, 1)))
	end
	hueBar.Gradient.Color = ColorSequence.new(keys)
	apply(fireInit)
	return {}
end

--================== CREATE PAGES ==================
SearchPage = createPage("Search results")

local TabNames = {"Combat", "Support", "Event", "Teleport", "Esp"}
local TabPages = {}
for i, name in ipairs(TabNames) do
	local pg = createPage(name)
	makeTabButton(pg, {Size = UDim2.new(1, 0, 0, 28), LayoutOrder = i, Parent = TabList})
	TabPages[name] = pg
end

local SettingPage = createPage("UI Setting")
makeTabButton(SettingPage, {
	Text = "⚙ UI Setting", Size = UDim2.new(1, -8, 0, 28), Position = UDim2.new(0, 4, 1, -32), Parent = Side,
})

--================== COMBAT LOGIC ==================
local function doHeal()
	State.Healing = true
	local ok, err = pcall(function()
		local prev = equippedTool()
		local prevName = prev and prev.Name
		local stopAt = math.min(100, HEALTH_TRIGGER * (1 + State.StopHealth / 100))
		while Running and State.AutoHealth do
			local hum = getHum()
			if not hum or hum.Health <= 0 then return end
			if hum.Health / hum.MaxHealth * 100 >= stopAt then break end
			local a = equipAndSwing(HEAL_TOOL_1)
			task.wait(HEAL_GAP)
			local b = equipAndSwing(HEAL_TOOL_2)
			task.wait(HEAL_GAP)
			if not a and not b then
				State.HealBlockUntil = os.clock() + 3
				break
			end
		end
		if prevName and prevName ~= HEAL_TOOL_1 and prevName ~= HEAL_TOOL_2 then
			equipTool(prevName)
		else
			equipTool(BASE_TOOL)
		end
	end)
	if not ok then warn("[Hub] heal: " .. tostring(err)) end
	State.Healing = false
end

local function runCombo()
	State.ComboBusy = true
	local ok, err = pcall(function()
		local hum = getHum()
		if not hum or hum.Health <= 0 then return end
		equipAndSwing(BASE_TOOL, State.SwingDelay)
		task.wait(State.KnifeTime)
		if State.Healing or not State.Combo then return end
		hum = getHum()
		if not hum or hum.Health <= 0 then return end
		hum:UnequipTools()
		task.wait(0.05)
		equipAndSwing(State.ComboTool, State.SwingDelay)
		task.wait(COMBO_RETURN)
		if not State.Healing then equipTool(BASE_TOOL) end
	end)
	if not ok then warn("[Hub] combo: " .. tostring(err)) end
	State.ComboCooldownUntil = os.clock() + COMBO_COOLDOWN
	State.ComboBusy = false
end

task.spawn(function() -- auto attack
	while Running do
		task.wait(0.1)
		if State.AutoAttack and not State.Healing and not State.ComboBusy and enemyNear(State.AttackRange) then
			swing()
		end
	end
end)

task.spawn(function() -- auto health
	while Running do
		task.wait(0.1)
		if State.AutoHealth and not State.Healing and os.clock() >= State.HealBlockUntil then
			local hum = getHum()
			if hum and hum.Health > 0 and hum.Health / hum.MaxHealth * 100 < HEALTH_TRIGGER then
				if findTool(HEAL_TOOL_1) or findTool(HEAL_TOOL_2) then
					State.HealWarned = false
					doHeal()
				elseif not State.HealWarned then
					State.HealWarned = true -- chi bao 1 lan, khong spam
					notify("Khong thay " .. HEAL_TOOL_1 .. " / " .. HEAL_TOOL_2 .. " trong Backpack")
				end
			end
		end
	end
end)

task.spawn(function() -- x2 combo
	while Running do
		task.wait(0.1)
		if State.Combo and State.ComboTool and not State.Healing and not State.ComboBusy and not State.GetShards
			and os.clock() >= State.ComboCooldownUntil and enemyNear(COMBO_RANGE) then
			runCombo()
		end
	end
end)

--================== HITBOX ==================
local HitboxOrig = setmetatable({}, {__mode = "k"})
local function restoreHitbox(part)
	local o = HitboxOrig[part]
	HitboxOrig[part] = nil
	if o and part and part.Parent then
		part.Size = o.Size
		part.Transparency = o.Transparency
		part.CanCollide = o.CanCollide
		part.Color = o.Color
		part.Material = o.Material
	end
end
local function restoreAllHitboxes()
	for part in pairs(HitboxOrig) do restoreHitbox(part) end
end

connect(RunService.Heartbeat, function()
	if not State.Hitbox then
		if next(HitboxOrig) then restoreAllHitboxes() end
		return
	end
	local s = State.HitboxSize
	local size = Vector3.new(s, s, s)
	local seen = {}
	for _, plr in ipairs(Players:GetPlayers()) do
		if isEnemy(plr) then
			local ch = plr.Character
			local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
			if hrp then
				seen[hrp] = true
				if not HitboxOrig[hrp] then
					HitboxOrig[hrp] = {
						Size = hrp.Size, Transparency = hrp.Transparency, CanCollide = hrp.CanCollide,
						Color = hrp.Color, Material = hrp.Material,
					}
				end
				if hrp.Size ~= size then hrp.Size = size end
				if hrp.Transparency ~= State.HitboxTransparency then hrp.Transparency = State.HitboxTransparency end
				if hrp.Color ~= State.HitboxColor then hrp.Color = State.HitboxColor end
				if hrp.Material ~= Enum.Material.Neon then hrp.Material = Enum.Material.Neon end
				hrp.CanCollide = false
			end
		end
	end
	for part in pairs(HitboxOrig) do
		if not seen[part] then restoreHitbox(part) end
	end
end)

--================== DASH ATTACK ==================
local function dashForward()
	if not State.Dash or State.Healing then return end
	if os.clock() - State.DashLast < DASH_COOLDOWN then return end
	local root, hum = getRoot(), getHum()
	if not root or not hum or hum.Health <= 0 then return end
	local look = root.CFrame.LookVector
	local dir = Vector3.new(look.X, 0, look.Z)
	if dir.Magnitude < 0.01 then return end
	State.DashLast = os.clock()
	local dist = State.DashDistance
	TweenService:Create(root, TweenInfo.new(DASH_TIME, Enum.EasingStyle.Linear), {
		CFrame = root.CFrame + dir.Unit * dist,
	}):Play()
end

-- Tool.Activated fires for manual taps AND for script swings (tool:Activate())
local hookedTools = setmetatable({}, {__mode = "k"})
local function hookTool(tool)
	if not tool:IsA("Tool") or hookedTools[tool] then return end
	hookedTools[tool] = true
	connect(tool.Activated, function()
		if tool.Name == HEAL_TOOL_1 or tool.Name == HEAL_TOOL_2 then return end
		dashForward()
	end)
end
local function hookChar(char)
	for _, c in ipairs(char:GetChildren()) do hookTool(c) end
	connect(char.ChildAdded, hookTool)
end
if LP.Character then hookChar(LP.Character) end
connect(LP.CharacterAdded, hookChar)

--================== LOOPSPEED ==================
connect(RunService.Heartbeat, function()
	if not State.LoopSpeed then return end
	local hum = getHum()
	if hum and hum.WalkSpeed ~= State.SpeedValue then hum.WalkSpeed = State.SpeedValue end
end)

--================== CRUCIBLE WEAPON EFFECTS ==================
local CRUCIBLE_ATTR = "HubCrucibleFX"
local FX_CLASSES = {
	ParticleEmitter = true, Trail = true, Beam = true, Fire = true, Smoke = true,
	Sparkles = true, PointLight = true, SpotLight = true, SurfaceLight = true,
}

local function getCrucible()
	local f = workspace:FindFirstChild("Features")
	local p = f and f:FindFirstChild("PickItem")
	return p and p:FindFirstChild("Crucible")
end

local function toolHandle(tool)
	return tool:FindFirstChild("Handle") or tool:FindFirstChildWhichIsA("BasePart")
end

-- every effect inside the Crucible + the attachments those effects need
local function scanCrucible(src)
	local effects, needed = {}, {}
	for _, d in ipairs(src:GetDescendants()) do
		if FX_CLASSES[d.ClassName] then
			table.insert(effects, d)
			if d.Parent and d.Parent:IsA("Attachment") then needed[d.Parent] = true end
			if d:IsA("Trail") or d:IsA("Beam") then
				if d.Attachment0 and d.Attachment0:IsDescendantOf(src) then needed[d.Attachment0] = true end
				if d.Attachment1 and d.Attachment1:IsDescendantOf(src) then needed[d.Attachment1] = true end
			end
		end
	end
	return effects, needed
end

local PUNCH_ATTR = "HubPunchFX"
local LIMITED_ATTR = "HubLimitedFX"

-- recolor an effect to blue (hue = PUNCH_FX_HUE), keeps brightness shape
local function tintBlue(inst)
	local function blue(c)
		local _, sat, val = c:ToHSV()
		return Color3.fromHSV(PUNCH_FX_HUE, math.max(sat, 0.65), math.max(val, 0.6))
	end
	local function seq(cs)
		local keys = {}
		for _, k in ipairs(cs.Keypoints) do
			table.insert(keys, ColorSequenceKeypoint.new(k.Time, blue(k.Value)))
		end
		return ColorSequence.new(keys)
	end
	pcall(function()
		if inst:IsA("ParticleEmitter") or inst:IsA("Trail") or inst:IsA("Beam") then
			inst.Color = seq(inst.Color)
		elseif inst:IsA("Fire") then
			inst.Color = blue(inst.Color)
			inst.SecondaryColor = blue(inst.SecondaryColor)
		elseif inst:IsA("Smoke") then
			inst.Color = blue(inst.Color)
		elseif inst:IsA("Sparkles") then
			inst.SparkleColor = blue(inst.SparkleColor)
		elseif inst:IsA("PointLight") or inst:IsA("SpotLight") or inst:IsA("SurfaceLight") then
			inst.Color = blue(inst.Color)
		end
	end)
end

-- clone the effects (+ the attachments they need) onto `target`
local function cloneEffects(target, effects, needed, attr, tint, onClone)
	local map = {}
	for att in pairs(needed) do
		local a = att:Clone()
		if a then
			a:ClearAllChildren()
			a:SetAttribute(attr, true)
			a.Parent = target
			map[att] = a
		end
	end
	for _, e in ipairs(effects) do
		local parent = e.Parent
		local dest = target
		if parent and parent:IsA("Attachment") then dest = map[parent] end
		if dest then
			local c = e:Clone()
			if c then
				if c:IsA("Trail") or c:IsA("Beam") then
					if e.Attachment0 and map[e.Attachment0] then c.Attachment0 = map[e.Attachment0] end
					if e.Attachment1 and map[e.Attachment1] then c.Attachment1 = map[e.Attachment1] end
				end
				if tint then tint(c) end
				c:SetAttribute(attr, true)
				if onClone then onClone(c, dest == target) end
				c.Parent = dest
			end
		end
	end
end

local function applyToolFX(tool, effects, needed, attr, tint)
	local handle = toolHandle(tool)
	if not handle then return false end
	cloneEffects(handle, effects, needed, attr, tint, nil)
	tool:SetAttribute(attr, true)
	return true
end

local function applyCrucible(tool, effects, needed)
	return applyToolFX(tool, effects, needed, CRUCIBLE_ATTR, nil)
end

local function removeToolFX(tool, attr)
	for _, d in ipairs(tool:GetDescendants()) do
		if d:GetAttribute(attr) then d:Destroy() end
	end
	tool:SetAttribute(attr, nil)
end

local function removeAllFX(attr)
	local function clean(container)
		if not container then return end
		for _, tool in ipairs(container:GetChildren()) do
			if tool:IsA("Tool") then removeToolFX(tool, attr) end
		end
	end
	clean(LP:FindFirstChildOfClass("Backpack"))
	clean(LP.Character)
end

local function removeCrucibleFX() removeAllFX(CRUCIBLE_ATTR) end
local function removePunchFX() removeAllFX(PUNCH_ATTR) end

local function collectTools(list, container)
	if not container then return end
	for _, tool in ipairs(container:GetChildren()) do
		if tool:IsA("Tool") and not tool:GetAttribute(CRUCIBLE_ATTR) and not (State.Punch and tool.Name == PUNCH_TOOL) then
			table.insert(list, tool)
		end
	end
end

task.spawn(function() -- keeps new / respawned tools covered while the toggle is on
	while Running do
		task.wait(1)
		if State.CrucibleFX then
			local ok, err = pcall(function()
				local src = getCrucible()
				if not src then
					if not State.CrucibleWarned then
						State.CrucibleWarned = true
						notify("Khong thay workspace.Features.PickItem.Crucible")
					end
					return
				end
				local todo = {}
				collectTools(todo, LP:FindFirstChildOfClass("Backpack"))
				collectTools(todo, LP.Character)
				if #todo == 0 then return end
				local effects, needed = scanCrucible(src)
				if #effects == 0 then
					if not State.CrucibleWarned then
						State.CrucibleWarned = true
						notify("Crucible khong co hieu ung nao")
					end
					return
				end
				State.CrucibleWarned = false
				for _, tool in ipairs(todo) do applyCrucible(tool, effects, needed) end
			end)
			if not ok then warn("[Hub] crucible: " .. tostring(err)) end
		end
	end
end)

--================== PUNCH ==================
local function punchEquipped()
	local t = equippedTool()
	return t ~= nil and t.Name == PUNCH_TOOL
end

-- (1) blue Crucible effects on the Punch tool while it is equipped
task.spawn(function()
	while Running do
		task.wait(0.5)
		if State.Punch then
			local ok, err = pcall(function()
				local ch = LP.Character
				local tool = ch and ch:FindFirstChild(PUNCH_TOOL)
				if not tool or not tool:IsA("Tool") or tool:GetAttribute(PUNCH_ATTR) then return end
				local src = getCrucible()
				if not src then
					if not State.PunchWarned then
						State.PunchWarned = true
						notify("Khong thay workspace.Features.PickItem.Crucible")
					end
					return
				end
				local effects, needed = scanCrucible(src)
				if #effects == 0 then
					if not State.PunchWarned then
						State.PunchWarned = true
						notify("Crucible khong co hieu ung nao")
					end
					return
				end
				State.PunchWarned = false
				removeToolFX(tool, CRUCIBLE_ATTR) -- no original-color copy on Punch
				applyToolFX(tool, effects, needed, PUNCH_ATTR, tintBlue)
			end)
			if not ok then warn("[Hub] punch fx: " .. tostring(err)) end
		end
	end
end)

-- (2) Limited Dame
local function nearestEnemy()
	local root = getRoot()
	if not root then return nil, nil end
	local best, bestD = nil, nil
	for _, plr in ipairs(Players:GetPlayers()) do
		if isEnemy(plr) then
			local ch = plr.Character
			local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
			if hrp then
				local d = (hrp.Position - root.Position).Magnitude
				if not bestD or d < bestD then
					best, bestD = plr, d
				end
			end
		end
	end
	return best, bestD
end

local function spawnLimitedDame(plr)
	local ch = plr.Character
	local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
	if not hrp then return end
	local head = ch:FindFirstChild("Head") or hrp

	-- floating text
	local bb = new("BillboardGui", {
		Adornee = head, AlwaysOnTop = true, Size = UDim2.fromOffset(220, 44),
		StudsOffset = Vector3.new(0, 3.5, 0), Parent = head,
	})
	local txt = label({
		Text = "Limited Dame", Font = Enum.Font.GothamBlack, TextSize = 26, TextColor3 = Color3.fromRGB(255, 215, 60),
		TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.fromScale(1, 1),
		TextStrokeTransparency = 0, TextStrokeColor3 = Color3.fromRGB(200, 30, 30), Parent = bb,
	})
	TweenService:Create(bb, TweenInfo.new(1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		StudsOffset = Vector3.new(0, 6.5, 0),
	}):Play()
	TweenService:Create(txt, TweenInfo.new(0.4, Enum.EasingStyle.Linear, Enum.EasingDirection.Out, 0, false, 0.6), {
		TextTransparency = 1, TextStrokeTransparency = 1,
	}):Play()
	Debris:AddItem(bb, 1.2)

	-- Crucible effects on the player, growing to LIMITED_SIZE studs
	local fx = Instance.new("Part")
	fx.Name = "LimitedDameFX"
	fx.Shape = Enum.PartType.Ball
	fx.Anchored = true
	fx.CanCollide = false
	fx.CanQuery = false
	fx.CanTouch = false
	fx.CastShadow = false
	fx.Material = Enum.Material.Neon
	fx.Color = Color3.fromRGB(255, 200, 80)
	fx.Transparency = 0.8
	fx.Size = Vector3.new(2, 2, 2)
	fx.CFrame = CFrame.new(hrp.Position)
	fx.Parent = workspace

	local src = getCrucible()
	if src then
		local effects, needed = scanCrucible(src)
		cloneEffects(fx, effects, needed, LIMITED_ATTR, nil, function(c, onPart)
			if c:IsA("ParticleEmitter") then
				local k = LIMITED_SIZE / 6
				pcall(function()
					if onPart then
						c.Shape = Enum.ParticleEmitterShape.Sphere
						c.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
						c.ShapeInOut = Enum.ParticleEmitterShapeInOut.Outward
					end
					local keys = {}
					for _, kp in ipairs(c.Size.Keypoints) do
						table.insert(keys, NumberSequenceKeypoint.new(kp.Time, kp.Value * k, kp.Envelope * k))
					end
					c.Size = NumberSequence.new(keys)
					c.Speed = NumberRange.new(c.Speed.Min * k, c.Speed.Max * k)
				end)
			elseif c:IsA("PointLight") or c:IsA("SpotLight") or c:IsA("SurfaceLight") then
				pcall(function() c.Range = LIMITED_SIZE end)
			end
		end)
	end

	TweenService:Create(fx, TweenInfo.new(LIMITED_GROW, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(LIMITED_SIZE, LIMITED_SIZE, LIMITED_SIZE),
	}):Play()
	local follow = RunService.Heartbeat:Connect(function()
		local r = ch and ch:FindFirstChild("HumanoidRootPart")
		if r and fx.Parent then fx.CFrame = CFrame.new(r.Position) end
	end)
	task.delay(LIMITED_GROW + LIMITED_HOLD, function()
		follow:Disconnect()
		fx:Destroy()
	end)
end

local lastHP = setmetatable({}, {__mode = "k"})
local lastLimited = setmetatable({}, {__mode = "k"})
local function hookHealth(plr, hum)
	if lastHP[hum] ~= nil then return end
	lastHP[hum] = hum.Health
	local conn
	conn = hum.HealthChanged:Connect(function(new)
		local prev = lastHP[hum]
		lastHP[hum] = new
		if not Running or not State.Punch or prev == nil then return end
		if math.abs((prev - new) - LIMITED_DAMAGE) > 0.05 then return end
		if not isEnemy(plr) or not punchEquipped() then return end
		local near, dist = nearestEnemy()
		if near ~= plr or not dist or dist > LIMITED_RANGE then return end
		if os.clock() - (lastLimited[hum] or 0) < 0.3 then return end
		lastLimited[hum] = os.clock()
		local ok, err = pcall(spawnLimitedDame, plr)
		if not ok then warn("[Hub] limited dame: " .. tostring(err)) end
	end)
	hum.Destroying:Connect(function()
		if conn then conn:Disconnect() end
	end)
end

task.spawn(function() -- hook every other player's Humanoid
	while Running do
		task.wait(0.5)
		if State.Punch then
			for _, plr in ipairs(Players:GetPlayers()) do
				if plr ~= LP then
					local ch = plr.Character
					local hum = ch and ch:FindFirstChildOfClass("Humanoid")
					if hum then hookHealth(plr, hum) end
				end
			end
		end
	end
end)

-- (3) Dash skill button (only while Punch is equipped)
local DashBtn = new("TextButton", {
	Text = "", AutoButtonColor = false, BackgroundColor3 = Color3.new(1, 1, 1),
	AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.86, 0.5), Size = UDim2.fromOffset(62, 62),
	Visible = false, ZIndex = 15, Parent = Screen,
})
corner(DashBtn, 31)
stroke(DashBtn, Color3.new(1, 1, 1), 2)
local DashGrad = new("UIGradient", {Color = RAINBOW, Parent = DashBtn})
local DashLbl = label({
	Text = "Dash", Font = Enum.Font.GothamBlack, TextSize = 15, TextXAlignment = Enum.TextXAlignment.Center,
	Size = UDim2.fromScale(1, 1), TextStrokeTransparency = 0, ZIndex = 16, Parent = DashBtn,
})

connect(RunService.RenderStepped, function()
	local show = State.Punch and punchEquipped()
	if DashBtn.Visible ~= show then DashBtn.Visible = show end
	if not show then return end
	DashGrad.Rotation = (os.clock() * 120) % 360
	local left = SKILL_DASH_COOLDOWN - (os.clock() - State.SkillDashLast)
	DashLbl.Text = (left > 0) and string.format("%.1f", left) or "Dash"
end)

-- body animation: tween the Motor6D joints (works on R6 and R15)
local function poseDash(ch, root)
	local function joint(...)
		for _, n in ipairs({...}) do
			local m = ch:FindFirstChild(n, true)
			if m and m:IsA("Motor6D") then return m end
		end
		return nil
	end
	local rad = math.rad
	local plan = {
		{m = joint("Waist", "RootJoint"), r = CFrame.Angles(rad(-32), 0, 0)},          -- lean forward
		{m = joint("Neck"), r = CFrame.Angles(rad(22), 0, 0)},                          -- head stays up
		{m = joint("RightShoulder", "Right Shoulder"), r = CFrame.Angles(rad(-75), 0, 0)}, -- arms swept back
		{m = joint("LeftShoulder", "Left Shoulder"), r = CFrame.Angles(rad(-75), 0, 0)},
		{m = joint("RightHip", "Right Hip"), r = CFrame.Angles(rad(38), 0, 0)},         -- front leg
		{m = joint("LeftHip", "Left Hip"), r = CFrame.Angles(rad(-32), 0, 0)},          -- back leg
	}
	local rootCF = root.CFrame
	local originals = {}
	for _, p in ipairs(plan) do
		local m = p.m
		if m and m.Part0 then
			local F = m.Part0.CFrame * m.C0
			local Q = rootCF:ToObjectSpace(F).Rotation
			local RF = Q:Inverse() * p.r * Q
			originals[m] = m.C0
			TweenService:Create(m, TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {C0 = m.C0 * RF}):Play()
		end
	end
	task.delay(SKILL_DASH_TIME + 0.1, function()
		for m, c0 in pairs(originals) do
			if m.Parent then
				TweenService:Create(m, TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {C0 = c0}):Play()
			end
		end
	end)
end

-- extra effects made for the dash: speed trail, spark burst, ground shockwave, after-images
local function dashEffects(root)
	local blue = Color3.fromRGB(80, 170, 255)

	local a0 = new("Attachment", {Position = Vector3.new(0, 1.4, 0.6), Parent = root})
	local a1 = new("Attachment", {Position = Vector3.new(0, -1.4, 0.6), Parent = root})
	local trail = new("Trail", {
		Attachment0 = a0, Attachment1 = a1, Lifetime = 0.45, LightEmission = 1, FaceCamera = true,
		Color = ColorSequence.new(Color3.new(1, 1, 1), blue),
		Transparency = NumberSequence.new({NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(1, 1)}),
		WidthScale = NumberSequence.new({NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 0)}),
		Parent = root,
	})
	local att = new("Attachment", {Parent = root})
	local burst = new("ParticleEmitter", {
		Rate = 0, Lifetime = NumberRange.new(0.3, 0.6), Speed = NumberRange.new(18, 34), SpreadAngle = Vector2.new(180, 180),
		LightEmission = 1, Color = ColorSequence.new(Color3.new(1, 1, 1), blue),
		Size = NumberSequence.new({NumberSequenceKeypoint.new(0, 1.6), NumberSequenceKeypoint.new(1, 0)}),
		Transparency = NumberSequence.new({NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(1, 1)}),
		Parent = att,
	})
	burst:Emit(36)
	task.delay(SKILL_DASH_TIME, function() trail.Enabled = false end)
	Debris:AddItem(trail, SKILL_DASH_TIME + 0.8)
	Debris:AddItem(a0, SKILL_DASH_TIME + 0.8)
	Debris:AddItem(a1, SKILL_DASH_TIME + 0.8)
	Debris:AddItem(att, 1.5)

	local hum = getHum()
	local off = 3
	if hum and hum.RigType ~= Enum.HumanoidRigType.R6 then off = root.Size.Y / 2 + hum.HipHeight end
	local ring = Instance.new("Part")
	ring.Shape = Enum.PartType.Cylinder
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanQuery = false
	ring.CanTouch = false
	ring.CastShadow = false
	ring.Material = Enum.Material.Neon
	ring.Color = blue
	ring.Transparency = 0.2
	ring.Size = Vector3.new(0.3, 2, 2)
	ring.CFrame = CFrame.new(root.Position - Vector3.new(0, off - 0.2, 0)) * CFrame.Angles(0, 0, math.rad(90))
	ring.Parent = workspace
	TweenService:Create(ring, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(0.3, 18, 18), Transparency = 1,
	}):Play()
	Debris:AddItem(ring, 0.6)

	task.spawn(function()
		for _ = 1, 6 do
			local g = Instance.new("Part")
			g.Anchored = true
			g.CanCollide = false
			g.CanQuery = false
			g.CanTouch = false
			g.CastShadow = false
			g.Material = Enum.Material.Neon
			g.Color = blue
			g.Transparency = 0.45
			g.Size = Vector3.new(2, 4, 1)
			g.CFrame = root.CFrame
			g.Parent = workspace
			TweenService:Create(g, TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Transparency = 1, Size = Vector3.new(0.6, 3, 0.4),
			}):Play()
			Debris:AddItem(g, 0.5)
			task.wait(SKILL_DASH_TIME / 6)
		end
	end)
end

local function skillDash()
	if not State.Punch or not punchEquipped() then return end
	if os.clock() - State.SkillDashLast < SKILL_DASH_COOLDOWN then return end
	local ch, root, hum = LP.Character, getRoot(), getHum()
	if not ch or not root or not hum or hum.Health <= 0 then return end
	local look = root.CFrame.LookVector
	local dir = Vector3.new(look.X, 0, look.Z)
	if dir.Magnitude < 0.01 then return end
	State.SkillDashLast = os.clock()
	dir = dir.Unit
	pcall(poseDash, ch, root)
	pcall(dashEffects, root)
	TweenService:Create(root, TweenInfo.new(SKILL_DASH_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		CFrame = root.CFrame + dir * SKILL_DASH_DISTANCE,
	}):Play()
end

DashBtn.MouseButton1Click:Connect(function() skillDash() end)

-- keyboard key for the Dash skill (typed in the "Dash key" box)
local DIGIT_NAMES = {
	["0"] = "Zero", ["1"] = "One", ["2"] = "Two", ["3"] = "Three", ["4"] = "Four",
	["5"] = "Five", ["6"] = "Six", ["7"] = "Seven", ["8"] = "Eight", ["9"] = "Nine",
}
local function parseKeyCode(txt)
	txt = (tostring(txt or ""):gsub("%s+", ""))
	if txt == "" then return nil end
	local candidates = {
		txt, string.upper(txt),
		string.upper(string.sub(txt, 1, 1)) .. string.lower(string.sub(txt, 2)),
	}
	if DIGIT_NAMES[txt] then table.insert(candidates, 1, DIGIT_NAMES[txt]) end
	for _, name in ipairs(candidates) do
		local ok, kc = pcall(function() return Enum.KeyCode[name] end)
		if ok and kc and kc ~= Enum.KeyCode.Unknown then return kc end
	end
	return nil
end

connect(UIS.InputBegan, function(input, processed)
	if processed or not State.Punch then return end
	if input.UserInputType == Enum.UserInputType.Keyboard and input.KeyCode == State.DashKey then
		skillDash()
	end
end)

--================== AUTO PICKUP ITEM ==================
local PICKUP_RANGE = 30
local pickDebounce = setmetatable({}, {__mode = "k"})

local function promptPosition(prompt)
	local p = prompt.Parent
	while p and p ~= workspace do
		if p:IsA("Attachment") then return p.WorldPosition end
		if p:IsA("BasePart") then return p.Position end
		if p:IsA("Model") then return p:GetPivot().Position end
		p = p.Parent
	end
	return nil
end

-- skip: PickItem.Crescendo, anything named BoomBox, anything inside Features.WearOn
local function pickExcluded(prompt, features, pick)
	local wearOn = features:FindFirstChild("WearOn")
	if wearOn and prompt:IsDescendantOf(wearOn) then return true end
	local crescendo = pick:FindFirstChild("Crescendo")
	if crescendo and prompt:IsDescendantOf(crescendo) then return true end
	local a = prompt
	while a and a ~= pick do
		if string.lower(a.Name) == "boombox" then return true end
		a = a.Parent
	end
	return false
end

local function normName(str)
	return (string.lower(tostring(str or "")):gsub("[^%w]", ""))
end

local function ownedToolNames()
	local set = {}
	local function scan(container)
		if not container then return end
		for _, t in ipairs(container:GetChildren()) do
			if t:IsA("Tool") then
				local k = normName(t.Name)
				if k ~= "" then set[k] = true end
			end
		end
	end
	scan(LP:FindFirstChildOfClass("Backpack"))
	scan(LP.Character)
	return set
end

-- the item = the direct child of PickItem that holds the prompt; same name as the Tool it gives
local function itemOwned(prompt, pick, owned)
	local a = prompt
	while a.Parent and a.Parent ~= pick do a = a.Parent end
	if a ~= prompt and a.Parent == pick then
		local k = normName(a.Name)
		if k ~= "" and owned[k] then return true end
	end
	local k2 = normName(prompt.ObjectText)
	if k2 ~= "" and owned[k2] then return true end
	return false
end

local function firePrompt(prompt)
	if type(fireproximityprompt) == "function" then
		pcall(function() prompt.HoldDuration = 0 end)
		pcall(fireproximityprompt, prompt)
	else
		pcall(function()
			prompt:InputHoldBegin()
			task.wait(prompt.HoldDuration)
			prompt:InputHoldEnd()
		end)
	end
end

task.spawn(function()
	while Running do
		task.wait(0.3)
		if State.AutoPickup then
			local ok, err = pcall(function()
				local root = getRoot()
				local features = workspace:FindFirstChild("Features")
				local pick = features and features:FindFirstChild("PickItem")
				if not pick then
					if not State.PickupWarned then
						State.PickupWarned = true
						notify("Khong thay workspace.Features.PickItem")
					end
					return
				end
				State.PickupWarned = false
				if not root then return end
				local owned = ownedToolNames()
				for _, d in ipairs(pick:GetDescendants()) do
					if d:IsA("ProximityPrompt") and d.Enabled and not pickExcluded(d, features, pick)
						and not itemOwned(d, pick, owned) then
						local pos = promptPosition(d)
						if pos and (pos - root.Position).Magnitude <= PICKUP_RANGE
							and os.clock() - (pickDebounce[d] or 0) > 0.6 then
							pickDebounce[d] = os.clock()
							task.spawn(firePrompt, d)
						end
					end
				end
			end)
			if not ok then warn("[Hub] pickup: " .. tostring(err)) end
		end
	end
end)

--================== AUTO NO COOLDOWN JUMP ==================
connect(RunService.Heartbeat, function()
	if not State.NoJumpCD then return end
	local chars = workspace:FindFirstChild("Characters")
	local me = chars and chars:FindFirstChild(LP.Name)
	local jc = (me and me:FindFirstChild("JumpCooldown")) or (LP.Character and LP.Character:FindFirstChild("JumpCooldown"))
	if jc then jc:Destroy() end
end)

local Features = {}

--================== ESP ==================
do
	local ESP_ON = {}
	local ESP_OBJECTS = {}
	local ESP_DEFS = {
		capacitor = {
			title = "Capacitor", color = Color3.fromRGB(255, 220, 60),
			find = function()
				local pp = workspace:FindFirstChild("PowerPhase")
				return pp and pp:FindFirstChild("CapacitorSpots")
			end,
		},
		fireshard = {
			title = "Fire Shard", color = Color3.fromRGB(255, 110, 40),
			find = function()
				local bq = workspace:FindFirstChild("BazirQuest")
				return bq and bq:FindFirstChild("FireShards")
			end,
		},
	}

	-- every Model / Part inside the container (folders are walked through)
	local function collectTargets(container)
		local list = {}
		local function walk(c)
			for _, ch in ipairs(c:GetChildren()) do
				if ch:IsA("Model") or ch:IsA("BasePart") then
					table.insert(list, ch)
				else
					walk(ch)
				end
			end
		end
		walk(container)
		return list
	end

	local function adornPart(target)
		if target:IsA("BasePart") then return target end
		if target:IsA("Model") then
			return target.PrimaryPart or target:FindFirstChildWhichIsA("BasePart", true)
		end
		return nil
	end

	local function clearSet(name)
		local set = ESP_OBJECTS[name]
		ESP_OBJECTS[name] = nil
		if not set then return end
		for _, o in pairs(set) do
			if o.hl then o.hl:Destroy() end
			if o.bb then o.bb:Destroy() end
		end
	end

	local function refreshSet(name)
		local def = ESP_DEFS[name]
		local container = def.find()
		if not container then
			clearSet(name)
			return
		end
		local set = ESP_OBJECTS[name]
		if not set then
			set = {}
			ESP_OBJECTS[name] = set
		end
		local alive = {}
		for _, target in ipairs(collectTargets(container)) do
			alive[target] = true
			if not set[target] then
				local part = adornPart(target)
				if part then
					local hl = new("Highlight", {
						Adornee = target, FillColor = def.color, FillTransparency = 0.65, OutlineColor = def.color,
						OutlineTransparency = 0, DepthMode = Enum.HighlightDepthMode.AlwaysOnTop, Parent = GuiParent,
					})
					local bb = new("BillboardGui", {
						Adornee = part, AlwaysOnTop = true, Size = UDim2.fromOffset(140, 26),
						StudsOffset = Vector3.new(0, 3, 0), Parent = GuiParent,
					})
					local txt = label({
						Text = def.title, Font = Enum.Font.GothamBold, TextSize = 12, TextColor3 = def.color,
						TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.fromScale(1, 1),
						TextStrokeTransparency = 0.4, Parent = bb,
					})
					set[target] = {hl = hl, bb = bb, txt = txt, part = part}
				end
			end
		end
		local root = getRoot()
		for target, o in pairs(set) do
			if not alive[target] or not target.Parent then
				o.hl:Destroy()
				o.bb:Destroy()
				set[target] = nil
			elseif root and o.part.Parent then
				o.txt.Text = def.title .. " [" .. math.floor((o.part.Position - root.Position).Magnitude) .. "]"
			end
		end
	end

	task.spawn(function()
		while Running do
			task.wait(0.3)
			for name in pairs(ESP_DEFS) do
				if ESP_ON[name] then pcall(refreshSet, name) end
			end
		end
	end)

	function Features.SetEsp(name, on)
		ESP_ON[name] = on
		if not on then clearSet(name) end
	end
	function Features.ClearEsp()
		for name in pairs(ESP_DEFS) do
			ESP_ON[name] = false
			clearSet(name)
		end
	end
end

--================== NPC: HITBOX MOBS + AUTO ATTACK NPC ==================
do
	local NPC_ATTACK_RANGE = 17
	local MOB_HITBOX_SIZE = 50
	local NPCs = {}
	local tracking = false

	local function track(inst)
		if not inst:IsA("Humanoid") then return end
		local model = inst.Parent
		if not model or not model:IsA("Model") then return end
		if Players:GetPlayerFromCharacter(model) then return end
		NPCs[model] = inst
	end

	function Features.EnsureNPCTracking()
		if tracking then return end
		tracking = true
		connect(workspace.DescendantAdded, track)
		task.spawn(function()
			for i, d in ipairs(workspace:GetDescendants()) do
				track(d)
				if i % 2000 == 0 then task.wait() end
			end
		end)
	end

	-- alive NPC models (players' characters are filtered out here too)
	local function npcList()
		local out = {}
		for model, hum in pairs(NPCs) do
			if not model.Parent or not hum.Parent then
				NPCs[model] = nil
			elseif Players:GetPlayerFromCharacter(model) then
				NPCs[model] = nil
			elseif hum.Health > 0 then
				table.insert(out, model)
			end
		end
		return out
	end

	local function npcRoot(model)
		return model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
	end

	local function npcNear(range)
		local root = getRoot()
		if not root then return false end
		for _, model in ipairs(npcList()) do
			local hrp = npcRoot(model)
			if hrp and (hrp.Position - root.Position).Magnitude <= range then return true end
		end
		return false
	end

	task.spawn(function() -- Auto attack NPC
		while Running do
			task.wait(0.1)
			if State.AutoAttackNPC and not State.Healing and not State.ComboBusy and npcNear(NPC_ATTACK_RANGE) then
				swing()
			end
		end
	end)

	local MobOrig = setmetatable({}, {__mode = "k"})
	local function restoreMob(part)
		local o = MobOrig[part]
		MobOrig[part] = nil
		if o and part and part.Parent then
			part.Size = o.Size
			part.CanCollide = o.CanCollide
		end
	end
	function Features.RestoreMobHitboxes()
		for part in pairs(MobOrig) do restoreMob(part) end
	end

	connect(RunService.Heartbeat, function() -- Hitbox Mobs (size + CanCollide only, look stays the same)
		if not State.HitboxMobs then
			if next(MobOrig) then Features.RestoreMobHitboxes() end
			return
		end
		local size = Vector3.new(MOB_HITBOX_SIZE, MOB_HITBOX_SIZE, MOB_HITBOX_SIZE)
		local seen = {}
		for _, model in ipairs(npcList()) do
			local hrp = npcRoot(model)
			if hrp then
				seen[hrp] = true
				if not MobOrig[hrp] then
					MobOrig[hrp] = {Size = hrp.Size, CanCollide = hrp.CanCollide}
				end
				if hrp.Size ~= size then hrp.Size = size end
				hrp.CanCollide = false
			end
		end
		for part in pairs(MobOrig) do
			if not seen[part] then restoreMob(part) end
		end
	end)

	connect(RunService.Stepped, function() -- noclip for you while Hitbox Mobs is on
		if not State.HitboxMobs then return end
		local ch = LP.Character
		if not ch then return end
		for _, part in ipairs(ch:GetDescendants()) do
			if part:IsA("BasePart") and part.CanCollide then part.CanCollide = false end
		end
	end)
end

--================== GET ALL SHARD ==================
do
	local SHARD_STAY = 20       -- giay o moi shard
	local SHARD_FIRE_GAP = 0.1  -- giay giua 2 lan kich hoat prompt
	local SHARD_EQUIP_GAP = 0.2 -- giay giua 2 lan doi tool ngau nhien
	local warned = false

	local function instPosition(inst)
		if inst:IsA("BasePart") then return inst.Position end
		if inst:IsA("Model") then return inst:GetPivot().Position end
		if inst:IsA("Attachment") then return inst.WorldPosition end
		local p = inst:FindFirstChildWhichIsA("BasePart", true)
		return p and p.Position or nil
	end

	local function shardPrompt(shard)
		if shard:IsA("ProximityPrompt") then return shard end
		return shard:FindFirstChildWhichIsA("ProximityPrompt", true)
	end

	local function randomEquip()
		local hum = getHum()
		if not hum or hum.Health <= 0 then return end
		hum:UnequipTools()
		local bp = LP:FindFirstChildOfClass("Backpack")
		if not bp then return end
		local tools = {}
		for _, t in ipairs(bp:GetChildren()) do
			if t:IsA("Tool") then table.insert(tools, t) end
		end
		if #tools > 0 then hum:EquipTool(tools[math.random(#tools)]) end
	end

	local function runFarm()
		local quest = workspace:FindFirstChild("BazirQuest")
		local folder = quest and quest:FindFirstChild("FireShards")
		if not folder then
			if not warned then
				warned = true
				notify("Khong thay workspace.BazirQuest.FireShards")
			end
			task.wait(1)
			return
		end
		warned = false
		local list = folder:GetChildren()
		if #list == 0 then
			task.wait(1)
			return
		end
		for _, shard in ipairs(list) do
			if not (Running and State.GetShards) then return end
			if shard.Parent then
				local t0 = os.clock()
				local lastFire, lastEquip = 0, 0
				while Running and State.GetShards and shard.Parent and os.clock() - t0 < SHARD_STAY do
					local root, hum = getRoot(), getHum()
					if root and hum and hum.Health > 0 then
						local pos = instPosition(shard)
						if pos then
							root.CFrame = CFrame.new(pos + Vector3.new(0, 3, 0))
							root.AssemblyLinearVelocity = Vector3.zero
						end
						local now = os.clock()
						if now - lastFire >= SHARD_FIRE_GAP then
							lastFire = now
							local prompt = shardPrompt(shard)
							if prompt then task.spawn(firePrompt, prompt) end
						end
						if now - lastEquip >= SHARD_EQUIP_GAP then
							lastEquip = now
							pcall(randomEquip)
						end
					end
					task.wait()
				end
			end
		end
	end

	task.spawn(function()
		while Running do
			task.wait(0.1)
			if State.GetShards then
				local ok, err = pcall(runFarm)
				if not ok then
					warn("[Hub] shards: " .. tostring(err))
					task.wait(1)
				end
			end
		end
	end)
end

--================== POPULATE PAGES ==================
local Combat = TabPages.Combat

Combat:Section("Auto Attack")
Combat:Toggle({
	Title = "Auto attack", Alias = "swing kill aura ring circle",
	Desc = "Shows a circle around you. Swings when a player from another team steps inside.",
	Default = true,
	Callback = function(v) State.AutoAttack = v end,
})
Combat:Slider({
	Title = "Attack range", Alias = "radius studs", Desc = "Circle radius in studs.",
	Min = 3, Max = 40, Default = 9,
	Callback = function(v) State.AttackRange = v end,
})

Combat:Section("Auto Health")
Combat:Toggle({
	Title = "Auto health", Alias = "heal bloxiade cola",
	Desc = "Below " .. HEALTH_TRIGGER .. "% HP: equips " .. HEAL_TOOL_1 .. " + swing, " .. HEAL_GAP .. "s later equips " .. HEAL_TOOL_2 .. ".",
	Callback = function(v)
		State.AutoHealth = v
		State.HealWarned = false
	end,
})
Combat:Slider({
	Title = "Stop health", Alias = "stop heal",
	Desc = "Stops swinging once HP is this % above the " .. HEALTH_TRIGGER .. "% trigger (20 = " .. HEALTH_TRIGGER .. "% + 20% of " .. HEALTH_TRIGGER .. " = " .. (HEALTH_TRIGGER * 1.2) .. "%).",
	Min = 0, Max = 100, Default = 20,
	Callback = function(v) State.StopHealth = v end,
})

Combat:Section("x2 Combo")
Combat:Toggle({
	Title = "x2 combo", Alias = "double hit knife",
	Desc = "Enemy within " .. COMBO_RANGE .. " studs: swing, unequip, equip chosen tool, swing, then " .. BASE_TOOL .. " again after " .. COMBO_RETURN .. "s. Then " .. COMBO_COOLDOWN .. "s cooldown.",
	Callback = function(v)
		State.Combo = v
		if v then
			if not State.ComboTool then notify("Chon tool trong dropdown 'Combo tool' truoc") end
			task.spawn(equipTool, BASE_TOOL)
		end
	end,
})
Combat:Dropdown({
	Title = "Combo tool", Alias = "backpack tools", Desc = "All tools in your Backpack. Tap to refresh the list.",
	Placeholder = "Select tool...", Options = getToolNames,
	Callback = function(name) State.ComboTool = name end,
})
Combat:Slider({
	Title = "Knife time", Alias = "combo wait knife delay",
	Desc = "Seconds " .. BASE_TOOL .. " stays out after its swing, before the next tool is equipped.",
	Min = 0.2, Max = 3, Step = 0.05, Default = COMBO_FIRST_WAIT,
	Callback = function(v) State.KnifeTime = v end,
})
Combat:Slider({
	Title = "Swing delay", Alias = "combo equip swing wait delay",
	Desc = "Seconds to wait after equipping the combo tool before it swings. Raise it if the tool equips but does not swing.",
	Min = 0, Max = 0.6, Step = 0.01, Default = State.SwingDelay,
	Callback = function(v) State.SwingDelay = v end,
})

Combat:Section("Hitbox")
Combat:Toggle({
	Title = "Hitbox", Alias = "hitbox expander big enemy",
	Desc = "Enlarges the hitbox of every player on another team.",
	Default = true,
	Callback = function(v) State.Hitbox = v end,
})
Combat:Slider({
	Title = "Hitbox range", Alias = "hitbox size", Desc = "Hitbox size (4 - 22).",
	Min = 4, Max = 22, Default = HITBOX_DEFAULT,
	Callback = function(v) State.HitboxSize = v end,
})
Combat:ColorPicker({
	Title = "Hitbox color", Alias = "hitbox colour change", Desc = "Top bar: hue. Bottom bar: dark <-> light.",
	Default = State.HitboxColor,
	Callback = function(c) State.HitboxColor = c end,
})
Combat:Slider({
	Title = "Hitbox transparency", Alias = "hitbox opacity invisible", Desc = "0 = solid, 100 = invisible.",
	Min = 0, Max = 100, Default = 80,
	Callback = function(v) State.HitboxTransparency = v / 100 end,
})

Combat:Section("Dash Attack")
Combat:Toggle({
	Title = "Dash attack", Alias = "dash lunge tween forward",
	Desc = "On every swing, tween forward for " .. DASH_TIME .. "s (distance slider below). Cooldown " .. DASH_COOLDOWN .. "s.",
	Callback = function(v) State.Dash = v end,
})
Combat:Slider({
	Title = "Dash attack distance", Alias = "dash range studs",
	Desc = "How far the Dash attack moves you (studs, 5 - 13).",
	Min = 5, Max = 13, Step = 0.2, Default = State.DashDistance,
	Callback = function(v) State.DashDistance = v end,
})

Combat:Section("Punch")
Combat:Toggle({
	Title = "Punch", Alias = "limited dame dash skill crucible blue effects",
	Desc = "While " .. PUNCH_TOOL .. " is equipped: blue Crucible effects on it, 'Limited Dame' when the nearest enemy loses "
		.. LIMITED_DAMAGE .. " HP, and a rainbow Dash skill button.",
	Callback = function(v)
		State.Punch = v
		State.PunchWarned = false
		if not v then removePunchFX() end
	end,
})
Combat:TextInput({
	Title = "Dash key", Alias = "keybind hotkey phim bind",
	Desc = "Type a key (C, F, Q, X, LeftShift...). Pressing it uses the Dash skill while " .. PUNCH_TOOL .. " is equipped.",
	Default = "C", Placeholder = "Key, e.g. C",
	Validate = function(t) return parseKeyCode(t) ~= nil end,
	OnInvalid = function(t) notify("Key '" .. t .. "' khong hop le") end,
	Callback = function(t)
		local kc = parseKeyCode(t)
		if kc then State.DashKey = kc end
	end,
})

local Support = TabPages.Support
Support:Section("Loopspeed")
Support:Toggle({
	Title = "Loopspeed", Alias = "walkspeed speed run fast",
	Desc = "Keeps your WalkSpeed at the value below (default 32).",
	Callback = function(v)
		local hum = getHum()
		if v then
			State.OrigSpeed = hum and hum.WalkSpeed or 16
		elseif hum then
			hum.WalkSpeed = State.OrigSpeed or 16
		end
		State.LoopSpeed = v
	end,
})
Support:Slider({
	Title = "Loopspeed value", Alias = "walkspeed speed", Desc = "WalkSpeed (24 - 32).",
	Min = 24, Max = 32, Default = 32,
	Callback = function(v) State.SpeedValue = v end,
})

Support:Section("Crucible")
Support:Toggle({
	Title = "Crucible weapon Effects", Alias = "crucible effects particle trail pickitem",
	Desc = "Copies every effect from workspace.Features.PickItem.Crucible onto the tools in your Backpack.",
	Callback = function(v)
		State.CrucibleFX = v
		State.CrucibleWarned = false
		if not v then removeCrucibleFX() end
	end,
})

Support:Section("Pickup")
Support:Toggle({
	Title = "Auto pickup item", Alias = "proximity prompt pick item range 30",
	Desc = "Fires every ProximityPrompt in workspace.Features.PickItem within " .. PICKUP_RANGE
		.. " studs. Skips Crescendo, BoomBox, Features.WearOn and items already in your Backpack.",
	Default = true,
	Callback = function(v)
		State.AutoPickup = v
		State.PickupWarned = false
	end,
})

Support:Section("Jump")
Support:Toggle({
	Title = "Auto no cooldownjump", Alias = "jump cooldown no cooldown jump",
	Desc = "Keeps deleting workspace.Characters.<YourName>.JumpCooldown.",
	Default = true,
	Callback = function(v) State.NoJumpCD = v end,
})

local EspPage = TabPages.Esp
EspPage:Section("Esp")
EspPage:Toggle({
	Title = "Esp capacitor", Alias = "esp capacitor spots powerphase",
	Desc = "Highlights everything inside workspace.PowerPhase.CapacitorSpots.",
	Default = true,
	Callback = function(v) Features.SetEsp("capacitor", v) end,
})
EspPage:Toggle({
	Title = "Esp Fire shard", Alias = "esp fire shards bazirquest",
	Desc = "Highlights every shard in workspace.BazirQuest.FireShards.",
	Callback = function(v) Features.SetEsp("fireshard", v) end,
})

local EventPage = TabPages.Event
EventPage:Section("Fire Shards")
EventPage:Toggle({
	Title = "Get all shard", Alias = "fire shard bazirquest teleport collect",
	Desc = "Teleports to every shard in workspace.BazirQuest.FireShards, 20s each: fires its prompt every 0.1s and swaps to a random tool every 0.2s.",
	Callback = function(v) State.GetShards = v end,
})
EventPage:Section("Mobs")
EventPage:Toggle({
	Title = "Hitbox Mobs", Alias = "npc hitbox noclip mob",
	Desc = "Makes every NPC's hitbox 50 studs. You are in noclip while it is on.",
	Callback = function(v)
		State.HitboxMobs = v
		if v then Features.EnsureNPCTracking() end
	end,
})
EventPage:Toggle({
	Title = "Auto attack NPC", Alias = "npc swing mob attack",
	Desc = "Swings when an NPC is within 17 studs.",
	Callback = function(v)
		State.AutoAttackNPC = v
		if v then Features.EnsureNPCTracking() end
	end,
})

for _, n in ipairs({"Teleport"}) do
	TabPages[n]:Section(n)
	TabPages[n]:Note("Coming soon")
end

SettingPage:Section("UI")
SettingPage:Button({
	Title = "Delete UI", Alias = "close unload destroy", Desc = "Removes the UI and stops every loop (asks to confirm).", Text = "Delete",
	Callback = function() Confirm.Visible = true end,
})

--================== FINISH ==================
connect(SearchBox:GetPropertyChangedSignal("Text"), function() applySearch(SearchBox.Text) end)

env.CombatHubUnload = function()
	Running = false
	State.AutoAttack, State.AutoHealth, State.Combo = false, false, false
	State.Hitbox, State.Dash = false, false
	if State.LoopSpeed then
		pcall(function()
			local h = getHum()
			if h then h.WalkSpeed = State.OrigSpeed or 16 end
		end)
	end
	State.LoopSpeed = false
	State.CrucibleFX = false
	pcall(removeCrucibleFX)
	State.Punch = false
	pcall(removePunchFX)
	State.GetShards, State.AutoAttackNPC, State.HitboxMobs = false, false, false
	pcall(Features.RestoreMobHitboxes)
	pcall(Features.ClearEsp)
	pcall(restoreAllHitboxes)
	for _, c in ipairs(Conns) do pcall(function() c:Disconnect() end) end
	pcall(function() ring:Destroy() end)
	pcall(function() Screen:Destroy() end)
	env.CombatHubUnload = nil
end

selectTab(TabPages.Combat)
notify(CAN_FILE and "Loaded! (auto save on)" or "Loaded! (this executor cannot save files)")
