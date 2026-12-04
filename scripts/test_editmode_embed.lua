-- Run from the repository root with lua scripts/test_editmode_embed.lua.
local moduleName, alias = "LibEQOLEditMode-1.0", "LibEQOL-1.0"
local overlapFrames = 0

_G.strmatch = string.match
_G.Enum = {
	EditModeLayoutType = { Preset = 0, Account = 1, Character = 2 },
	EditModePresetLayouts = { Modern = 0, Classic = 1, Gamepad = 2 },
	EditModeSettingDisplayType = { Checkbox = 0, Dropdown = 1, Slider = 2 },
}
_G.CopyTable = function(source)
	local copy = {}
	for key, value in pairs(source) do
		copy[key] = value
	end
	return copy
end
_G.CreateUnsecuredObjectPool = function(creator)
	return { Acquire = creator }
end
_G.CreateFrame = function()
	overlapFrames = overlapFrames + 1
	return { RegisterEvent = function() end, SetScript = function() end }
end

local function loadPrivate(name, addon)
	assert(loadfile("LibEQOLEditModePrivate.lua"))(name, addon)
	assert(loadfile("LibEQOLEditMode.lua"))(name, addon)
	assert(addon._loadPrivateLibEQOLEditMode == nil)
	return assert(addon.LibEQOLEditMode)
end

local function loadPublic()
	local addon = {}
	assert(loadfile("LibEQOLEditMode.lua"))("Public", addon)
	assert(addon.LibEQOLEditMode == nil)
	local stub = _G.LibStub
	local public, minor = stub:GetLibrary(moduleName)
	local legacy, legacyMinor = stub:GetLibrary(alias)
	assert(public == legacy and minor == legacyMinor)
	return public, minor
end

local firstAddon = {}
local first = loadPrivate("FirstAddon", firstAddon)
assert(_G.LibStub == nil and _G.LibEQOL == nil)
local framesAfterFirstLoad = overlapFrames
assert(loadPrivate("FirstAddon", firstAddon) == first)
assert(overlapFrames == framesAfterFirstLoad)

dofile("libs/LibStub/LibStub.lua")
local public, publicMinor = loadPublic()
assert(type(public.AddFrameSettings) == "function")
assert(public ~= first and loadPublic() == public)

-- A newer copy shipped by another addon wins only the public lookup.
local replacement = {}
_G.LibStub.libs[alias] = replacement
_G.LibStub.minors[alias] = publicMinor + 1
assert(loadPublic() == replacement)

local second = loadPrivate("SecondAddon", {})
assert(_G.LibStub:GetLibrary(moduleName) == replacement)
assert(_G.LibStub:GetLibrary(alias) == replacement)
assert(first ~= second and second ~= replacement)
assert(first.internal ~= second.internal and first.widgetPools ~= second.widgetPools)
assert(first.eventHandlersLayout ~= second.eventHandlersLayout)
assert(first.SettingType ~= second.SettingType)

local frame = {}
local settings = { { name = "Private setting", kind = first.SettingType.Checkbox } }
first.selectionRegistry[frame] = {}
first:AddFrameSettings(frame, settings)
first:RegisterCallback("layout", function() end)
assert(first.settingSheets[frame] ~= nil and second.settingSheets[frame] == nil and public.settingSheets[frame] == nil)
assert(#first.eventHandlersLayout == 1 and #second.eventHandlersLayout == 0 and #public.eventHandlersLayout == 0)
assert(_G.LibEQOL == nil)

print("Public and private Edit Mode embeds passed.")
