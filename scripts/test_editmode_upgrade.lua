-- Isolated WoW simulator only. Use addon folders Probe1, Probe2, ... in dependency
-- order. Before the first embed, supply this setup (N = number of copies):
--   UpgradeCount = N
--   local get = C_EditMode.GetLayouts
--   C_EditMode.GetLayouts = function() return UpgradeData or get() end
--   C_EditMode.OnLayoutDeleted = function() end
-- Load this test after each copy of LibStub + Edit Mode + LibEQOL.lua, then again
-- via --exec-lua after login. UpgradeDelay skips registration by Probe1.
local module, alias = "LibEQOLEditMode-1.0", "LibEQOL-1.0"
local function methods(object)
	local result = {}
	for key, value in pairs(object) do
		if type(value) == "function" then result[key] = value end
	end
	return result
end
local function checkMethods(previous, current, label)
	for key in pairs(previous) do
		assert(type(current[key]) == "function", label .. " lost " .. key)
	end
end
local name = ...
if name and name:match("^Probe%d+$") then
	UpgradeRecords = UpgradeRecords or {}
	local records = UpgradeRecords
	local lib = LibStub(module)
	local r = { lib = lib, api = methods(lib), internal = methods(lib.internal), alias = LibStub(alias), umbrella = LibEQOL.EditMode, hits = 0 }
	records[#records + 1] = r
	if UpgradeDelay and #records == 1 then return end
	if UpgradeDelay and #records == 2 then
		-- An addon can cache this method before anyone has actually opened a dialog.
		records[1].internal.EnsureDialog(lib.internal)
	end
	r.frame = CreateFrame("Frame", nil, UIParent)
	r.frame:SetSize(40, 40)
	r.frame:SetPoint("CENTER")
	LibStub(module):AddFrame(r.frame, function(frame, layout) r.moved = frame == r.frame and layout end)
	if lib.internal.dialog then r.dialog = methods(lib.internal.dialog) end
	r.selection = r.frame.Selection
	r.settings = { { name = name, kind = lib.SettingType.Checkbox, get = function() return true end } }
	if #records > 1 then LibStub(alias):AddFrameSettings(r.frame, r.settings) end
	LibStub(module):RegisterCallback("layout", function(layout, index)
		r.hits = r.hits + 1
		r.last, r.index = layout, index
	end)
	r.done = true
	return
end

local records = UpgradeRecords
assert(records and #records == UpgradeCount, "missing probe addon")
local lib = LibStub(module)
for i, r in ipairs(records) do
	checkMethods(r.api, lib, "public API of probe " .. i)
	checkMethods(r.internal, lib.internal, "internal API of probe " .. i)
	if r.dialog then checkMethods(r.dialog, lib.internal.dialog, "dialog of probe " .. i) end
	if r.frame then
		assert(r.done, "registration failed in probe " .. i)
		-- Repeat the lookup after another addon upgraded the public library.
		if i > 1 then assert(lib.settingSheets[r.frame] == r.settings, "original settings lost") end
		local settings = { { name = "After upgrade", kind = lib.SettingType.Checkbox } }
		LibStub(module):AddFrameSettings(r.frame, settings)
		assert(r.lib.settingSheets[r.frame] == settings, "settings not shared")
		LibStub(alias):AddFrameSettings(r.frame, r.settings)
		assert(LibEQOL.EditMode.internal:GetFrameSettings(r.frame) == r.settings, "settings missing")
		assert(r.selection and r.selection == lib.selectionRegistry[r.frame], "selection replaced")
	end
	assert(r.lib == lib and r.alias == lib and r.umbrella == lib, "public reference changed in probe " .. i)
	r.hits = 0
end
assert(LibEQOL:GetModule("EditMode") == lib and LibEQOL.EditMode == lib)
local first = Enum.EditModePresetLayouts.Gamepad and 4 or 3
local changes, renames, contexts, cachedCalls = 0, 0, 0, 0
records[1].api.RegisterCallback(records[1].lib, "layout", function() cachedCalls = cachedCalls + 1 end)
local deleted, deletes = nil, 0
lib:RegisterCallback("layoutdeleted", function(_, value)
	deleted = value
	deletes = deletes + 1
end)
LibStub(alias):RegisterCallback("layout", function() changes = changes + 1 end)
local renameSnapshot
LibStub(module):RegisterCallback("layoutrenamed", function()
	renames = renames + 1
	renameSnapshot = records[1].lib.internal.layoutNameSnapshot
end)
lib:RegisterCallback("context", function(_, reason)
	if reason == "layout" then contexts = contexts + 1 end
end)
local function send(index, ...)
	local layouts = {}
	for i, value in ipairs({...}) do layouts[i] = { layoutName = value, layoutType = 1 } end
	UpgradeData = { activeLayout = index, layouts = layouts }
	EventRegistry:TriggerEvent("EditMode.SavedLayouts")
end
local function check(expected, index, count)
	assert(lib:GetActiveLayoutName() == expected and lib:GetActiveLayoutIndex() == index,
		"expected " .. expected .. ", got " .. tostring(lib:GetActiveLayoutName()))
	assert(cachedCalls == count, "cached RegisterCallback lost or duplicated")
	assert(changes == count and contexts == count, "layout/context " .. changes .. "/" .. contexts .. " expected " .. count)
	for _, r in ipairs(records) do
		if r.frame then
			assert(r.hits == count and r.last == expected and r.index == index, "wrong old callback " .. r.hits .. "/" .. tostring(r.last))
			lib.internal:TriggerCallback(r.frame, "CENTER", 0, 0)
			assert(r.moved == expected, "frame handler lost")
		end
	end
end
-- A list refresh without a delete notification must not poison the next deletion.
send(first, "Previous", "A", "C")
send(first, "A", "C")
check("A", first, 2)
renames = 0
-- Rename at the active index, followed by the save notification for the same list.
UpgradeData.layouts[1].layoutName = "B"
EventRegistry:TriggerEvent("EDIT_MODE_LAYOUTS_UPDATED", UpgradeData)
check("B", first, 3)
assert(renameSnapshot and #renameSnapshot == 2 and renameSnapshot[1] == "B" and renameSnapshot[2] == "C")
if UpgradeDelay then
	local cached = records[1].api.GetLayouts(records[1].lib)
	assert(cached[first] and cached[first].name == "B", "cached GetLayouts lost the rename")
end
send(first, "B", "C")
check("B", first, 3)
send(first + 1, "B", "C")
check("C", first + 1, 4)
send(first, "C")
check("C", first, 5)
assert(renames == 1, "unexpected rename count " .. renames)
C_EditMode.OnLayoutDeleted(first)
assert(deleted == "B" and deletes == 1, "wrong deletion: " .. tostring(deleted) .. "/" .. deletes)
assert(#lib.internal.layoutNameSnapshot == 1 and lib.internal.layoutNameSnapshot[1] == "C")
local watcher = lib.internal.combatWatcher
if watcher then
	local specCalls, atSpec = 0, nil
	lib:RegisterCallback("spec", function()
		specCalls = specCalls + 1
		atSpec = lib:GetActiveLayoutName()
	end)
	UpgradeData.layouts[1].layoutName = "D"
	watcher:GetScript("OnEvent")(watcher, "PLAYER_SPECIALIZATION_CHANGED", "player")
	assert(specCalls == 1 and atSpec == "D", "spec callback saw stale layout")
	check("D", first, 6)
end
local manual
lib:RegisterCallback("layout", function()
	local generation = lib:GetContextGeneration()
	lib:InvalidateContext("layout")
	manual = lib:GetContextGeneration() - generation
end)
send(first, "E")
assert(manual == 1, "manual invalidation suppressed")
-- An unchanged publication must not swallow a different addon's explicit
-- invalidation, even when that addon runs immediately after the old listener.
local calls, advanced = 0, 0
local function invalidate()
	local before = lib:GetContextGeneration()
	lib:InvalidateContext("layout")
	calls = calls + 1
	advanced = advanced + lib:GetContextGeneration() - before
end
for _, event in ipairs({ "EDIT_MODE_LAYOUTS_UPDATED", "EditMode.SavedLayouts" }) do
	for _ = 1, 10 do EventRegistry:RegisterCallback(event, invalidate, {}) end
	EventRegistry:TriggerEvent(event, UpgradeData)
end
assert(calls == 20 and advanced == calls, "lost manual invalidations: " .. advanced .. "/" .. calls)
CreateFrame("Frame", "UpgradePassed" .. #records .. "Probes", UIParent)
