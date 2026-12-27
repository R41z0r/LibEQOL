-- Isolated WoW simulator only. In the test copy, insert this file between
-- LibStub and LibEQOL.xml in the TOC, then run it again with --exec-lua after login.
if not LibStub:GetLibrary("LibEQOLEditMode-1.0", true) then
	local getLayouts = C_EditMode.GetLayouts
	C_EditMode.GetLayouts = function()
		if LibLayoutFixture == false then return nil end
		if LibLayoutFixture then return LibLayoutFixture end
		return getLayouts()
	end
	return
end

local lib = LibStub("LibEQOLEditMode-1.0")
local presets = Enum.EditModePresetLayouts
local first = presets and presets.Gamepad ~= nil and 4 or 3
local function set(index, ...)
	local layouts = {}
	for i, name in ipairs({...}) do
		layouts[i] = { layoutName = name, layoutType = Enum.EditModeLayoutType.Account }
	end
	LibLayoutFixture = { activeLayout = index, layouts = layouts }
	return LibLayoutFixture
end

-- Capture only the library's listener so synthetic layouts never reach Blizzard frames.
local update
local register = EventRegistry.RegisterFrameEventAndCallback
EventRegistry.RegisterFrameEventAndCallback = function(self, event, callback, ...)
	if event == "EDIT_MODE_LAYOUTS_UPDATED" then
		local owner = ...
		update = function(info) callback(owner, info) end
	end
	return register(self, event, callback, ...)
end
lib.internal:EnsureDialog()
EventRegistry.RegisterFrameEventAndCallback = register
assert(update)
update(set(first, "A", "C"))
assert(lib:GetActiveLayoutName() == "A")

local changes, contexts, renames = 0, 0, 0
local last, renamed, nested, renameSnapshot
lib:RegisterCallback("layout", function(name, index)
	changes = changes + 1
	last = name .. index
end)
lib:RegisterCallback("context", function(_, reason)
	if reason == "layout" then contexts = contexts + 1 end
end)
lib:RegisterCallback("layoutrenamed", function(old, new, index)
	renames = renames + 1
	renamed = old .. new .. index
	renameSnapshot = lib.internal.layoutNameSnapshot
	if nested then
		nested = false
		update(set(first + 1, "F", "G"))
	end
end)
local function check(name, index, count)
	assert(lib:GetActiveLayoutName() == name, "Expected " .. name .. ", got " .. tostring(lib:GetActiveLayoutName()))
	assert(lib:GetActiveLayoutIndex() == index and last == name .. index)
	assert(changes == count and contexts == count, "Unexpected callbacks " .. changes .. "/" .. contexts)
end

local info = set(first, "B", "C")
update(info)
check("B", first, 1)
assert(renamed == "AB" .. first)
assert(renameSnapshot and #renameSnapshot == 2 and renameSnapshot[1] == "B" and renameSnapshot[2] == "C")
update(info)
check("B", first, 1)
assert(renames == 1)
LibLayoutFixture = false
local cached = lib:GetLayouts()
assert(#cached == first + 1 and cached[first].name == "B" and cached[first + 1].name == "C")
set(1)
assert(#lib:GetLayouts() == first - 1, "empty layout list was replaced by cached names")
set(first + 1, "B", "C")
EventRegistry:TriggerEvent("EditMode.SavedLayouts")
check("C", first + 1, 2)
set(first, "C")
local list = lib:GetLayouts()
assert(#list == first and list[first].name == "C" and list[first].isActive == 1)
update(LibLayoutFixture)
check("C", first, 3)
assert(renames == 1 and not lib.layoutNames[first + 1])
assert(#lib.internal.layoutNameSnapshot == 1 and lib.internal.layoutNameSnapshot[1] == "C")
set(first, "D")
update(nil)
check("D", first, 4)
assert(renamed == "CD" .. first)
update(set(first, "D", "E"))
update(set(first, "D", "G"))
check("D", first, 4)
assert(renamed == "EG" .. (first + 1))
nested = true
update(set(first, "F", "G"))
check("G", first + 1, 5)
for i = 1, first - 1 do
	update(set(i, "F", "G"))
	check(lib.layoutNames[i], i, 5 + i)
end
CreateFrame("Frame", "LayoutTestsPassedPresets" .. (first - 1), UIParent)
