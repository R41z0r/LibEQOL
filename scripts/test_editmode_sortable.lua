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
function Frame:SetPoint(_, _, _, x, y) self.x, self.y = x, y end
local cursor = 100
UIParent = { GetEffectiveScale = function() return 0.5 end }
_G.GetCursorPosition = function() return cursor, 150 end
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
	hover = button.index
	button:OnDragStart()
	hover = target
	if row.OnUpdate then row:OnUpdate() end
end
drag(a, 3)
assert(c.marker.shown and a.text.text == "B" and b.text.text == "C" and c.text.text == "" and writes == 0)
assert(row.ghost.shown and row.ghost.text.text == "A" and row.ghost.x == 214 and row.ghost.y == 290)
cursor = 120
row:OnUpdate()
assert(row.ghost.x == 254)
a:OnDragStop()
assert(table.concat(order) == "bca" and table.concat(original) == "abc" and not row.OnUpdate)
assert(not row.ghost.shown and not c.marker.shown)
if arg[1] then _G.MouseIsOver = function(frame) return frame.index == hover end end
drag(c, 1)
c:OnDragStop()
assert(table.concat(order) == "abc" and writes == 2)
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
assert(writes == 2 and a.text.text == "A" and not row.ghost.shown and not row.OnUpdate)
print("SortableList preview, moves, cancellation and reuse passed")
