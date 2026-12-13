-- Run after login in an isolated WoW simulator with LibEQOL loaded.
-- Uses real selection drag handlers and Blizzard's magnetism manager.
local lib = LibStub("LibEQOLEditMode-1.0")
local manager = _G.EditModeMagnetismManager
local saved, enabled = nil, true
lib.isEditing = true
EditModeManagerFrame.IsSnapEnabled = function() return enabled end
manager:UpdateTopLevelParentPoints()
manager:SetMagnetismRange(8)

local moving = CreateFrame("Frame", "SnapMoving", UIParent)
moving:SetSize(100, 60)
lib:AddFrame(moving, function(_, _, point, x, y)
	saved = { point, x, y }
end)
local selection = moving.Selection
selection:Show()

local shared = CreateFrame("Frame", "SnapShared", UIParent)
lib:AddFrame(shared, function() end)
shared.Selection:Hide()
local native = CreateFrame("Frame", "SnapNative", UIParent)
Mixin(native, EditModeSystemMixin)
native.Selection = CreateFrame("Frame", nil, native)
native.Selection:SetPoint("TOPLEFT", -3, 3)
native.Selection:SetPoint("BOTTOMRIGHT", 3, -3)

local function place(frame, scale, x, y)
	frame:ClearAllPoints()
	frame:SetScale(scale)
	frame:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", x / scale, y / scale)
end

local count, failures, first = 0, 0
local function check(label, scale, x, y, expectedX, expectedY)
	count = count + 1
	place(moving, scale, x, y)
	saved = nil
	selection:GetScript("OnDragStart")(selection)
	selection:GetScript("OnDragStop")(selection)
	assert(saved, "Missing drag callback")
	local function verify(stage)
		local left, bottom = moving:GetLeft() * scale, moving:GetBottom() * scale
		if math.abs(left - expectedX) > 0.001 or math.abs(bottom - expectedY) > 0.001 then
			failures = failures + 1
			first = first or ("%s %s scale %g got %g,%g expected %g,%g"):format(label, stage, scale, left, bottom, expectedX, expectedY)
		end
	end
	verify("drop")
	moving:ClearAllPoints()
	moving:SetPoint(saved[1], UIParent, saved[1], saved[2], saved[3])
	verify("restore")
end

for _, scale in ipairs({ 0.75, 1, 1.25, 1.5 }) do
	local w, h, pad = 100 * scale, 60 * scale, 2 * scale
	manager:RegisterGrid()
	manager:RegisterGridLine({}, true, 310 - manager.topLevelParentCenterX)
	manager:RegisterGridLine({}, false, 230 - manager.topLevelParentCenterY)
	check("lower", scale, 313, 233, 310 + pad, 230 + pad)
	check("upper", scale, 313 - w, 233 - h, 310 - w - pad, 230 - h - pad)
	check("center", scale, 313 - w / 2, 233 - h / 2, 310 - w / 2, 230 - h / 2)
	enabled = false
	check("disabled", scale, 315, 240, 315, 240)
	enabled = true
	manager:UnregisterGrid()
	check("screen edge", scale, 3, 3, pad, pad)
	check("screen center", scale, UIParent:GetWidth() / 2 + 3, 3, UIParent:GetWidth() / 2 + pad, pad)

	for _, target in ipairs({ shared, native }) do
		for _, otherScale in ipairs({ 0.75, 1, 1.5 }) do
			local inset = target == native and 3 or 0
			-- Keep the target selection at (350,250)-(470,400) in UIParent units.
			target:SetSize(120 / otherScale - 2 * inset, 150 / otherScale - 2 * inset)
			place(target, otherScale, 350 + inset * otherScale, 250 + inset * otherScale)
			target.Selection:Show()
			if target == native then manager:RegisterFrame(target) end
			local gap = pad + 2 * otherScale
			local name = target:GetName() .. otherScale
			check(name .. " left", scale, 347 - w, 270, 350 - w - gap, 270)
			check(name .. " right", scale, 473, 270, 470 + gap, 270)
			check(name .. " above", scale, 420, 403, 420, 400 + gap)
			check(name .. " below", scale, 420, 247 - h, 420, 250 - h - gap)
			check(name .. " corner", scale, 473, 253, 470 + gap, 250 + pad - 2 * otherScale)
			if target == native then manager:UnregisterFrame(target) end
			target.Selection:Hide()
		end
	end
end
assert(failures == 0, ("%d failures in %d drops: %s"):format(failures, count, tostring(first)))
CreateFrame("Frame", "SnapPassed" .. count, UIParent)
return count
