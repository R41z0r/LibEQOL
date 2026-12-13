-- Run from the repository root. Optionally pass an embedded Edit Mode implementation.
local hover, combat
local function noop() end
Enum = { EditModeSettingDisplayType = { Checkbox = 0, Dropdown = 1, Slider = 2 },
	EditModeLayoutType = {}, EditModePresetLayouts = {} }
CopyTable = function(t) return t end
InCombatLockdown = function() return combat end
CreateUnsecuredObjectPool = function(create, reset) return { Acquire = create, Release = reset } end
local Frame = {}
Frame.__index = Frame
for _, method in ipairs({ "SetColorTexture", "SetPoint", "SetSize", "RegisterForDrag", "RegisterEvent",
	"SetFrameStrata", "SetClampedToScreen", "SetTextColor", "SetJustifyH", "SetWordWrap",
	"SetAlpha", "SetWidth", "SetAllPoints", "ClearAllPoints", "EnableMouse", "GetChildren", "SetEnabled" }) do Frame[method] = noop end
function Frame:SetScript(event, handler) self[event] = handler end
function Frame:GetChildren()
	if self.buttons then return (unpack or rawget(table, "unpack"))(self.buttons) end
end
function Frame:HasScript(event) return event == "OnMouseDown" or event == "OnMouseUp" end
function Frame:HookScript(event, hook)
	local handler = self[event]
	self[event] = function(...)
		if handler then handler(...) end
		hook(...)
	end
end
function Frame:GetParent() return self.parent end
function Frame:SetText(text) self.text = text end
function Frame:SetHeight(height) self.height = height end
function Frame:IsVisible() return true end
function Frame:IsMouseOver() return self.index == hover end
function Frame:Hide() self.shown = false; if self.OnHide then self:OnHide() end end
function Frame:CreateTexture() return CreateFrame() end
function Frame:CreateFontString() return CreateFrame() end
function Frame:SetShown(value) self.shown = value end
function Frame:Show() self.shown = true end
function Frame:GetStringWidth() return #self.text * 7 end
function Frame:GetWidth() return 360 end
function Frame:GetFrameLevel() return self.level or 1 end
function Frame:SetFrameLevel(level) self.level = level end
function Frame:SetPoint(point, relative, anchor, x, y)
	self.x, self.y = x, y
	self[point] = { relative, anchor, x, y }
end
function Frame:SetAlpha(alpha) self.alpha = alpha end
function Frame:SetScale(scale) self.scale = scale end
function Frame:GetEffectiveScale() return (self.scale or 1) * 0.5 end
function Frame:GetLeft() return 40 end
function Frame:GetTop() return 320 - (self.index - 1) * 32 end
function Frame:SetSize(w, h) self.width, self.height = w, h end
local cursor, cursorY = 100, 150
UIParent = { GetEffectiveScale = function() return 0.5 end }
_G.GetCursorPosition = function() return cursor, cursorY end
function CreateFrame(_, _, parent) return setmetatable({parent = parent}, Frame) end

local addon = { _loadPrivateLibEQOLEditMode = true }
if arg[1] then
	local file = assert(io.open(arg[2], "r"))
	local source = file:read("*a")
	file:close()
	local helper = assert(source:match("(local function MouseIsOver%b().-end)%s*addon.functions.MouseIsOver = MouseIsOver"))
	addon.functions = { MouseIsOver = assert((loadstring or load)(helper .. "\nreturn MouseIsOver"))() }
end
assert(loadfile(arg[1] or "LibEQOLEditMode.lua"))("Test", addon)
local lib = addon.LibEQOLEditMode or addon.EditModeLib
lib.activeLayoutIndex = 1
lib.internal.CloseSettingsInteractions = noop
local pool = assert(lib.widgetPools[lib.SettingType.SortableList])
local row = pool:Acquire()
local original = { "a", "b", "c" }
local order, writes = original, 0
local data = {
	items = { {key="a", label="A"}, {key="b", label="B"}, {key="c", label="C"} },
	get = function() return order end,
	set = function(_, keys) order, writes = keys, writes + 1 end,
}
row:Setup(data)
assert(row.height == 96)
local a, b, c = row.buttons[1], row.buttons[2], row.buttons[3]
local function drag(button, target)
	hover, cursorY = button.index, (button:GetTop() - 12) / 2
	button:OnMouseDown("LeftButton")
	hover = target
	if target then cursorY = (row.buttons[target]:GetTop() - 12) / 2 end
	if row.OnUpdate then row:OnUpdate() end
end
hover = 1
a:OnMouseDown("LeftButton")
cursor = 101
row:OnUpdate()
assert(not row.ghost)
a:OnMouseUp("LeftButton")
assert(not row.OnUpdate and writes == 0)
a:OnMouseDown("LeftButton")
cursor = 103
row:OnUpdate()
assert(row.ghost.shown and row.ghost.x == 44)
a:OnMouseUp("LeftButton")
assert(not row.ghost.shown and not row.OnUpdate and writes == 0)
cursor = 100
drag(a, 3)
assert(row.destination.shown and a.alpha == 0.4 and b.alpha == 1 and c.alpha == 0.4 and c.text.text == "C" and writes == 0)
assert(row.ghost.shown and row.ghost.text.text == "A" and row.ghost.x == 40 and row.ghost.y == 256)
cursor = 120
row:OnUpdate()
assert(row.ghost.x == 80)
a:OnDragStop()
assert(table.concat(order) == "cba" and table.concat(original) == "abc" and not row.OnUpdate)
assert(not row.ghost.shown and not row.destination.shown)
-- A native drag may end with OnDragStop alone. Start the next one before any refresh.
if arg[1] then _G.MouseIsOver = function(frame) return frame.index == hover end end
drag(c, 1)
assert(row.from == 3 and row.ghost.shown, "second drag was blocked")
c:OnDragStop()
assert(table.concat(order) == "abc" and writes == 2)
for i = 1, 10 do
	drag(a, 2)
	assert(row.from == 1 and row.ghost.shown)
	a:OnDragStop()
	assert(not lib.internal.settingsMouseOwners.LeftButton and writes == 2 + i)
end
assert(table.concat(order) == "abc")
lib.internal.settingsMouseOwners = { LeftButton = lib.internal:CaptureSettingsRow(row) }
row:Setup(data)
drag(a, 2)
assert(not row.OnUpdate)
lib.internal.settingsMouseOwners = nil
drag(a, nil)
a:OnDragStop()
drag(b, 2)
b:OnDragStop()
drag(a, 2)
combat = true
a:OnDragStop()
combat = false
drag(a, 3)
row:SetEnabled(false)
a:OnDragStop()
row:SetEnabled(true)
drag(a, 3)
lib.contextGeneration = lib:GetContextGeneration() + 1
a:OnDragStop()
drag(a, 2)
pool:Release(row)
row:Setup(data)
a:OnDragStop()
assert(writes == 12 and a.text.text == "A" and not row.ghost.shown and not row.OnUpdate)
print("SortableList preview, moves, cancellation and reuse passed")

row:Setup(data)
local function move(from, to, offset, expected)
	local source = row.buttons[from]
	hover, cursor, cursorY = from, 100, (source:GetTop() - 12) / 2
	source:OnMouseDown("LeftButton")
	cursor = 105
	row:OnUpdate()
	assert(row.ghost.x == 50 and row.ghost.y == source:GetTop() and row.ghost.width == 360)
	assert(source.alpha == 0.4 and not row.destination.shown)
	hover, cursorY = to, (row.buttons[to]:GetTop() - offset) / 2
	row:OnUpdate()
	assert(row.destination.shown == (expected ~= nil))
	if row.swap then
		local dest, button = row.destination, row.buttons[to]
		for _, edge in ipairs({ "TOPLEFT", "TOPRIGHT" }) do
			local point = dest[edge]
			assert(point[1] == button and point[2] == edge and point[3] == 0 and point[4] == 0, "swap border outside " .. edge)
		end
		assert(dest.height == button.height and dest:GetFrameLevel() > button:GetFrameLevel())
	end
	assert(row.ghost.y == cursorY * 2 + 12)
	local previous = writes
	source:OnMouseUp("LeftButton")
	source:OnDragStop()
	assert(not row.destination.shown and not row.ghost.shown and source.alpha == 1)
	assert(writes == previous + (expected and 1 or 0))
	if expected then assert(table.concat(order) == expected) end
end
move(1, 3, 16, "cba")
move(3, 1, 16, "abc")
move(1, 3, 2, "bac")
move(2, 1, 2, "abc")
move(1, 3, 31, "bca")
move(3, 1, 31, "bac")
move(1, 2, 1, "abc")
move(2, 1, 30, "bac")
move(2, 2, 2, nil)
drag(a, 3)
pool:Release(row)
assert(not row.ghost.shown and not row.destination.shown and not row.OnUpdate)
row:Setup(data)
drag(a, 3)
row:Hide()
assert(not row.ghost.shown and not row.OnUpdate and not row.destination.shown)
print("Character selection grab offset, swap, insertion, cancellation and reuse passed")
