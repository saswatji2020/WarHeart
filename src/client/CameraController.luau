--[[
	CameraController: a tilted strategy camera over the map.

	Pan with WASD / arrow keys, the middle mouse button, the screen edges or a
	one-finger drag; zoom with the mouse wheel, Q/E or a pinch.
]]

local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")

local MapView = require(script.Parent.MapView)

local CameraController = {
	focus = Vector3.new(0, 0, 0),
	distance = 160,
	minDistance = 28,
	maxDistance = 420,
	pitch = math.rad(58),
	edgePan = false,
}

local bounds = { minX = -100, maxX = 100, minZ = -100, maxZ = 100 }
local dragging = false
local lastMouse = nil
local targetDistance = CameraController.distance

function CameraController.setBounds(minX: number, maxX: number, minZ: number, maxZ: number)
	bounds = { minX = minX, maxX = maxX, minZ = minZ, maxZ = maxZ }
end

function CameraController.focusOn(pos: Vector3, distance: number?)
	CameraController.focus = Vector3.new(pos.X, 0, pos.Z)
	if distance then
		targetDistance = math.clamp(distance, CameraController.minDistance, CameraController.maxDistance)
	end
end

local function clampFocus()
	local f = CameraController.focus
	CameraController.focus = Vector3.new(
		math.clamp(f.X, bounds.minX, bounds.maxX),
		0,
		math.clamp(f.Z, bounds.minZ, bounds.maxZ)
	)
end

local function apply()
	local camera = workspace.CurrentCamera
	camera.CameraType = Enum.CameraType.Scriptable
	local d = CameraController.distance
	local offset = Vector3.new(0, math.sin(CameraController.pitch) * d, math.cos(CameraController.pitch) * d)
	camera.CFrame = CFrame.lookAt(CameraController.focus + offset, CameraController.focus)
	camera.FieldOfView = 45
end

local function zoomBy(factor: number)
	targetDistance = math.clamp(targetDistance * factor, CameraController.minDistance, CameraController.maxDistance)
end

-- world units per screen pixel at the focus, for drag panning
local function unitsPerPixel(): number
	local camera = workspace.CurrentCamera
	local h = camera.ViewportSize.Y
	return 2 * CameraController.distance * math.tan(math.rad(camera.FieldOfView / 2)) / math.max(1, h)
end

function CameraController.init()
	UserInputService.InputChanged:Connect(function(input, processed)
		if input.UserInputType == Enum.UserInputType.MouseWheel and not processed then
			zoomBy(if input.Position.Z > 0 then 0.85 else 1 / 0.85)
		elseif input.UserInputType == Enum.UserInputType.MouseMovement and dragging and lastMouse then
			local delta = input.Position - lastMouse
			lastMouse = input.Position
			local k = unitsPerPixel()
			-- screen-up is world -Z because the camera looks north from the south
			CameraController.focus -= Vector3.new(delta.X * k, 0, delta.Y * k / math.sin(CameraController.pitch))
			clampFocus()
		end
	end)
	UserInputService.InputBegan:Connect(function(input, processed)
		if input.UserInputType == Enum.UserInputType.MouseButton3 and not processed then
			dragging = true
			lastMouse = input.Position
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton3 then
			dragging = false
			lastMouse = nil
		end
	end)
	UserInputService.TouchPan:Connect(function(_touches, translation, _velocity, state, processed)
		if processed or state == Enum.UserInputState.Begin then
			return
		end
		local k = unitsPerPixel() * 0.05
		CameraController.focus -= Vector3.new(translation.X * k, 0, translation.Y * k / math.sin(CameraController.pitch))
		clampFocus()
	end)
	local pinchStart = nil
	UserInputService.TouchPinch:Connect(function(_touches, scale, _velocity, state, processed)
		if processed then
			return
		end
		if state == Enum.UserInputState.Begin then
			pinchStart = targetDistance
		elseif pinchStart then
			targetDistance = math.clamp(pinchStart / math.max(0.2, scale), CameraController.minDistance, CameraController.maxDistance)
		end
	end)

	RunService:BindToRenderStep("WarHeartCamera", Enum.RenderPriority.Camera.Value + 1, function(dt)
		local typing = UserInputService:GetFocusedTextBox() ~= nil
		local move = Vector3.zero
		if not typing then
			local K = Enum.KeyCode
			if UserInputService:IsKeyDown(K.W) or UserInputService:IsKeyDown(K.Up) then
				move += Vector3.new(0, 0, -1)
			end
			if UserInputService:IsKeyDown(K.S) or UserInputService:IsKeyDown(K.Down) then
				move += Vector3.new(0, 0, 1)
			end
			if UserInputService:IsKeyDown(K.A) or UserInputService:IsKeyDown(K.Left) then
				move += Vector3.new(-1, 0, 0)
			end
			if UserInputService:IsKeyDown(K.D) or UserInputService:IsKeyDown(K.Right) then
				move += Vector3.new(1, 0, 0)
			end
			if UserInputService:IsKeyDown(K.Q) then
				zoomBy(1 + dt * 1.5)
			end
			if UserInputService:IsKeyDown(K.E) then
				zoomBy(1 - dt * 1.5)
			end
		end
		if CameraController.edgePan and not dragging and UserInputService.MouseEnabled and not GuiService.MenuIsOpen then
			local m = UserInputService:GetMouseLocation()
			local size = workspace.CurrentCamera.ViewportSize
			local edge = 6
			if m.X <= edge then
				move += Vector3.new(-1, 0, 0)
			elseif m.X >= size.X - edge then
				move += Vector3.new(1, 0, 0)
			end
			if m.Y <= edge then
				move += Vector3.new(0, 0, -1)
			elseif m.Y >= size.Y - edge then
				move += Vector3.new(0, 0, 1)
			end
		end
		if move.Magnitude > 0 then
			CameraController.focus += move.Unit * CameraController.distance * 1.1 * dt
			clampFocus()
		end
		CameraController.distance += (targetDistance - CameraController.distance) * math.min(1, dt * 10)
		apply()
		MapView.setZoom(CameraController.distance)
	end)
end

return CameraController
