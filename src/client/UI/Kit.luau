--[[
	Kit: small helpers for building the interface in code.
]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")

local Kit = {}

Kit.Theme = {
	bg = Color3.fromRGB(24, 26, 30),
	panel = Color3.fromRGB(32, 35, 41),
	panel2 = Color3.fromRGB(40, 44, 52),
	row = Color3.fromRGB(46, 50, 59),
	rowHover = Color3.fromRGB(58, 63, 74),
	border = Color3.fromRGB(70, 76, 88),
	text = Color3.fromRGB(232, 228, 216),
	dim = Color3.fromRGB(160, 160, 160),
	gold = Color3.fromRGB(226, 186, 96),
	good = Color3.fromRGB(110, 200, 110),
	bad = Color3.fromRGB(228, 96, 86),
	warn = Color3.fromRGB(230, 180, 70),
	blue = Color3.fromRGB(90, 140, 230),
	button = Color3.fromRGB(64, 72, 88),
	buttonHover = Color3.fromRGB(84, 94, 114),
	buttonDisabled = Color3.fromRGB(48, 50, 56),
	accent = Color3.fromRGB(150, 110, 50),
	font = Enum.Font.GothamMedium,
	fontBold = Enum.Font.GothamBold,
}
local T = Kit.Theme

function Kit.make(className: string, props, children)
	local inst = Instance.new(className)
	if props then
		local parent = props.Parent
		for k, v in props do
			if k ~= "Parent" then
				inst[k] = v
			end
		end
		if children then
			for _, c in children do
				c.Parent = inst
			end
		end
		if parent then
			inst.Parent = parent
		end
	end
	return inst
end

function Kit.corner(parent: Instance, radius: number?)
	return Kit.make("UICorner", { CornerRadius = UDim.new(0, radius or 6), Parent = parent })
end

function Kit.stroke(parent: Instance, color: Color3?, thickness: number?)
	return Kit.make("UIStroke", {
		Color = color or T.border, Thickness = thickness or 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = parent,
	})
end

function Kit.padding(parent: Instance, p: number, px: number?)
	return Kit.make("UIPadding", {
		PaddingTop = UDim.new(0, p), PaddingBottom = UDim.new(0, p),
		PaddingLeft = UDim.new(0, px or p), PaddingRight = UDim.new(0, px or p), Parent = parent,
	})
end

function Kit.vlist(parent: Instance, spacing: number?)
	return Kit.make("UIListLayout", {
		FillDirection = Enum.FillDirection.Vertical, SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, spacing or 4), Parent = parent,
	})
end

function Kit.hlist(parent: Instance, spacing: number?, align: Enum.VerticalAlignment?)
	return Kit.make("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal, SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, spacing or 4), VerticalAlignment = align or Enum.VerticalAlignment.Center,
		Parent = parent,
	})
end

local order = 0
local function nextOrder(): number
	order += 1
	return order
end

-- A frame that grows with its content (vertical list inside).
function Kit.box(parent: Instance, props)
	local f = Kit.make("Frame", {
		BackgroundColor3 = T.panel2, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = nextOrder(), Parent = parent,
	})
	if props then
		for k, v in props do
			f[k] = v
		end
	end
	Kit.corner(f, 6)
	Kit.padding(f, 6)
	Kit.vlist(f, 4)
	return f
end

function Kit.row(parent: Instance, height: number?, props)
	local f = Kit.make("Frame", {
		BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, height or 24),
		LayoutOrder = nextOrder(), Parent = parent,
	})
	if props then
		for k, v in props do
			f[k] = v
		end
	end
	Kit.hlist(f, 6)
	return f
end

function Kit.label(parent: Instance, text: string, props)
	local l = Kit.make("TextLabel", {
		BackgroundTransparency = 1, Text = text, Font = T.font, TextSize = 14, TextColor3 = T.text,
		TextXAlignment = Enum.TextXAlignment.Left, TextWrapped = true, RichText = true,
		Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = nextOrder(),
		Parent = parent,
	})
	if props then
		for k, v in props do
			l[k] = v
		end
	end
	return l
end

function Kit.title(parent: Instance, text: string)
	return Kit.label(parent, text, { Font = T.fontBold, TextSize = 16, TextColor3 = T.gold })
end

function Kit.small(parent: Instance, text: string, props)
	local l = Kit.label(parent, text, { TextSize = 12, TextColor3 = T.dim })
	if props then
		for k, v in props do
			l[k] = v
		end
	end
	return l
end

---------------------------------------------------------------------------
-- Tooltip
---------------------------------------------------------------------------

local tooltipGui, tooltipLabel
local tooltipOwner = nil

local function ensureTooltip()
	if tooltipGui then
		return
	end
	tooltipGui = Kit.make("ScreenGui", {
		Name = "WarHeartTooltip", DisplayOrder = 100, IgnoreGuiInset = true, ResetOnSpawn = false,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	})
	tooltipLabel = Kit.make("TextLabel", {
		BackgroundColor3 = Color3.fromRGB(16, 17, 20), BackgroundTransparency = 0.05, BorderSizePixel = 0,
		TextColor3 = T.text, Font = T.font, TextSize = 13, TextWrapped = true, RichText = true,
		TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
		AutomaticSize = Enum.AutomaticSize.XY, Size = UDim2.fromOffset(0, 0), Visible = false,
		ZIndex = 50, Parent = tooltipGui,
	})
	Kit.make("UISizeConstraint", { MaxSize = Vector2.new(320, 600), Parent = tooltipLabel })
	Kit.padding(tooltipLabel, 6, 8)
	Kit.corner(tooltipLabel, 4)
	Kit.stroke(tooltipLabel, T.border)
	RunService.RenderStepped:Connect(function()
		if tooltipLabel.Visible then
			local m = UserInputService:GetMouseLocation()
			local size = workspace.CurrentCamera.ViewportSize
			local w, h = tooltipLabel.AbsoluteSize.X, tooltipLabel.AbsoluteSize.Y
			local x = math.min(m.X + 16, size.X - w - 4)
			local y = math.min(m.Y + 16, size.Y - h - 4)
			tooltipLabel.Position = UDim2.fromOffset(x, y)
			if tooltipOwner and not tooltipOwner.Parent then
				tooltipLabel.Visible = false
				tooltipOwner = nil
			end
		end
	end)
end

function Kit.tooltip(gui: GuiObject, text)
	ensureTooltip()
	gui.MouseEnter:Connect(function()
		local t = if type(text) == "function" then text() else text
		if t and t ~= "" then
			tooltipLabel.Text = t
			tooltipLabel.Visible = true
			tooltipOwner = gui
		end
	end)
	gui.MouseLeave:Connect(function()
		if tooltipOwner == gui then
			tooltipLabel.Visible = false
			tooltipOwner = nil
		end
	end)
end

function Kit.hideTooltip()
	if tooltipLabel then
		tooltipLabel.Visible = false
		tooltipOwner = nil
	end
end

---------------------------------------------------------------------------
-- Buttons, bars, lists
---------------------------------------------------------------------------

-- Button. `enabled` false greys it out; `why` explains why in a tooltip.
function Kit.button(parent: Instance, text: string, onClick, props)
	props = props or {}
	local enabled = props.enabled ~= false
	local b = Kit.make("TextButton", {
		BackgroundColor3 = if enabled then (props.color or T.button) else T.buttonDisabled,
		BorderSizePixel = 0, AutoButtonColor = false, Text = text, Font = T.fontBold,
		TextSize = props.textSize or 13,
		TextColor3 = if enabled then T.text else T.dim,
		Size = props.size or UDim2.new(0, 0, 0, 26),
		AutomaticSize = if props.size then Enum.AutomaticSize.None else Enum.AutomaticSize.X,
		LayoutOrder = props.order or nextOrder(), Parent = parent,
	})
	Kit.corner(b, 5)
	if not props.size then
		Kit.padding(b, 0, 10)
	end
	if enabled then
		local base = props.color or T.button
		b.MouseEnter:Connect(function()
			b.BackgroundColor3 = base:Lerp(Color3.new(1, 1, 1), 0.12)
		end)
		b.MouseLeave:Connect(function()
			b.BackgroundColor3 = base
		end)
		b.MouseButton1Click:Connect(function()
			Kit.hideTooltip()
			onClick()
		end)
	end
	local tip = props.tooltip or (if not enabled and props.why then props.why else nil)
	if tip then
		Kit.tooltip(b, tip)
	end
	return b
end

function Kit.bar(parent: Instance, fraction: number, color: Color3?, height: number?)
	local back = Kit.make("Frame", {
		BackgroundColor3 = Color3.fromRGB(18, 19, 22), BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, height or 6), LayoutOrder = nextOrder(), Parent = parent,
	})
	Kit.corner(back, 3)
	local fill = Kit.make("Frame", {
		BackgroundColor3 = color or T.gold, BorderSizePixel = 0,
		Size = UDim2.fromScale(math.clamp(fraction, 0, 1), 1), Parent = back,
	})
	Kit.corner(fill, 3)
	return back
end

-- A clickable row with a left label and right-side detail text.
function Kit.item(parent: Instance, left: string, right: string?, onClick, props)
	props = props or {}
	local f = Kit.make("TextButton", {
		BackgroundColor3 = props.color or T.row, BorderSizePixel = 0, AutoButtonColor = false, Text = "",
		Size = UDim2.new(1, 0, 0, props.height or 30), LayoutOrder = nextOrder(), Parent = parent,
	})
	Kit.corner(f, 5)
	Kit.padding(f, 0, 8)
	local l = Kit.make("TextLabel", {
		BackgroundTransparency = 1, Text = left, Font = T.font, TextSize = 13, RichText = true,
		TextColor3 = props.textColor or T.text, TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Size = UDim2.new(if right then 0.62 else 1, 0, 1, 0), Parent = f,
	})
	if right then
		Kit.make("TextLabel", {
			BackgroundTransparency = 1, Text = right, Font = T.font, TextSize = 12, RichText = true,
			TextColor3 = T.dim, TextXAlignment = Enum.TextXAlignment.Right,
			Size = UDim2.new(0.38, 0, 1, 0), Position = UDim2.fromScale(0.62, 0), Parent = f,
		})
	end
	if onClick then
		local base = props.color or T.row
		f.MouseEnter:Connect(function()
			f.BackgroundColor3 = base:Lerp(Color3.new(1, 1, 1), 0.08)
		end)
		f.MouseLeave:Connect(function()
			f.BackgroundColor3 = base
		end)
		f.MouseButton1Click:Connect(function()
			Kit.hideTooltip()
			onClick()
		end)
	end
	if props.tooltip then
		Kit.tooltip(f, props.tooltip)
	end
	return f, l
end

-- Two-column stat line.
function Kit.stat(parent: Instance, name: string, value: string, props)
	local f = Kit.make("Frame", {
		BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 18), LayoutOrder = nextOrder(), Parent = parent,
	})
	Kit.make("TextLabel", {
		BackgroundTransparency = 1, Text = name, Font = T.font, TextSize = 13, TextColor3 = T.dim,
		TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.fromScale(0.6, 1), Parent = f,
	})
	Kit.make("TextLabel", {
		BackgroundTransparency = 1, Text = value, Font = T.fontBold, TextSize = 13, RichText = true,
		TextColor3 = props and props.color or T.text, TextXAlignment = Enum.TextXAlignment.Right,
		Size = UDim2.fromScale(0.4, 1), Position = UDim2.fromScale(0.6, 0), Parent = f,
	})
	if props and props.tooltip then
		Kit.tooltip(f, props.tooltip)
	end
	return f
end

-- Horizontal tab strip; returns a function that tells which tab is active.
function Kit.tabs(parent: Instance, tabs, current: string, onSelect)
	local row = Kit.make("Frame", {
		BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = nextOrder(), Parent = parent,
	})
	Kit.make("UIGridLayout", {
		CellSize = UDim2.new(1 / math.min(#tabs, 4), -4, 0, 26), CellPadding = UDim2.fromOffset(4, 4),
		SortOrder = Enum.SortOrder.LayoutOrder, Parent = row,
	})
	for i, tab in tabs do
		local active = tab.id == current
		local b = Kit.make("TextButton", {
			BackgroundColor3 = if active then T.accent else T.button, BorderSizePixel = 0,
			Text = tab.name, Font = T.fontBold, TextSize = 12, TextColor3 = T.text, LayoutOrder = i,
			AutoButtonColor = true, Parent = row,
		})
		Kit.corner(b, 5)
		b.MouseButton1Click:Connect(function()
			onSelect(tab.id)
		end)
	end
	return row
end

function Kit.clear(container: Instance)
	for _, c in container:GetChildren() do
		if not c:IsA("UIListLayout") and not c:IsA("UIPadding") and not c:IsA("UIGridLayout")
			and not c:IsA("UICorner") and not c:IsA("UIStroke") then
			c:Destroy()
		end
	end
end

function Kit.spacer(parent: Instance, h: number)
	return Kit.make("Frame", {
		BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, h), LayoutOrder = nextOrder(), Parent = parent,
	})
end

function Kit.textbox(parent: Instance, text: string, placeholder: string?, props)
	local b = Kit.make("TextBox", {
		BackgroundColor3 = T.row, BorderSizePixel = 0, Text = text, PlaceholderText = placeholder or "",
		Font = T.font, TextSize = 13, TextColor3 = T.text, ClearTextOnFocus = false,
		Size = UDim2.new(1, 0, 0, 28), LayoutOrder = nextOrder(), TextXAlignment = Enum.TextXAlignment.Left,
		Parent = parent,
	})
	if props then
		for k, v in props do
			b[k] = v
		end
	end
	Kit.corner(b, 5)
	Kit.padding(b, 0, 8)
	return b
end

---------------------------------------------------------------------------
-- Formatting
---------------------------------------------------------------------------

function Kit.num(n: number): string
	if n >= 1e6 then
		return string.format("%.2fM", n / 1e6)
	elseif n >= 1e4 then
		return string.format("%.1fK", n / 1e3)
	elseif n >= 1000 then
		return string.format("%.2fK", n / 1e3)
	end
	return tostring(math.floor(n + 0.5))
end

function Kit.pct(f: number): string
	return string.format("%d%%", math.floor(f * 100 + 0.5))
end

function Kit.signed(n: number, decimals: number?): string
	local fmt = "%+." .. (decimals or 0) .. "f"
	return string.format(fmt, n)
end

function Kit.colorText(text: string, color: Color3): string
	return string.format('<font color="#%s">%s</font>', color:ToHex(), text)
end

return Kit
