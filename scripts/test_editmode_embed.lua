-- Run from the repository root with lua scripts/test_editmode_embed.lua.
local moduleName, alias = "LibEQOLEditMode-1.0", "LibEQOL-1.0"
local overlapFrames = 0

local listeners = {}
local function register(_, event, handler, owner)
	assert(not listeners[event], "Duplicate listener for " .. event)
	listeners[event] = { handler = handler, owner = owner }
end
_G.EventRegistry = { RegisterFrameEventAndCallback = register, RegisterCallback = register }
_G.securecallfunction = function(fn, ...) return fn(...) end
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

-- A fresh load must work for consumers of old embeds too. An in-place
-- upgrade alone could hide a deleted method by inheriting the old function.
local function checkMethods(object, names)
	for method in names:gmatch("%S+") do
		assert(type(object[method]) == "function", "Missing Edit Mode method: " .. method)
	end
end
local publicMethods = [[
	AddFrame AddFrameSettings AddFrameSettingsButton AddManagerCategory AddManagerCheckbox AddManagerToggle
	ConfigureAnchorMode ConfigureManagerTogglePanel GetActiveLayoutIndex GetActiveLayoutName GetContextGeneration
	GetFrameDefaultPosition GetLayouts HideSettingsDialog HideStandaloneSettingsDialog InvalidateContext
	IsInEditMode IsStandaloneSettingsDialogShown OpenFrameSettings RefreshAnchorModeButton RefreshManagerToggles
	RegisterCallback RemoveManagerToggle SetFrameCollapseExclusive SetFrameDragEnabled
	SetFrameOverlayToggleEnabled SetFrameResetVisible SetFrameSettingsLoader SetFrameSettingsMaxHeight
	SetFrameSettingsNavigation SetFrameSettingsResetVisible SetManagerTogglePanelMaxHeight
	SetSettingsNavigationFactory ShowStandaloneSettingsDialog
]]
-- Includes functions assigned by reference and the v26 preview helper.
local internalMethods = [[
	AppendManagerCategories ApplyAllManagerToggles ApplySharedSnap AttachSoundDropdownPreview BindExternalDialog
	BindOverlapChooser CanCommitSettingsInput CanCommitSettingsMouse CanUseDropdownPicker CancelSelectionDrag
	CaptureSettingsRow ClearSelectionSnapPreview CloseSettingsInteractions CloseSettingsInteractionsForRows
	CollectMagneticTargets CollectOverlappingSelections CreateDialog CreatePool CreateSettingsView
	DebugTraceDialogChildren EnableSharedSnapping EnsureAnchorModeButton EnsureDialog EnsureFrameSettings
	EnsureManagerMenuButton FilterManagerCategories FindSettingsRow FinishCanceledSelectionDrag FocusSettingGroup
	GetCollapseState GetDropdownOptions GetFrameButtons GetFrameSettings GetOwnedSettingsMenu GetPool
	GetSettingsReadCache GuardSettingsMenu HasManagerToggles HideDropdownPicker HookSettingsInputs
	InitializeSettingsRow InvalidateSettingsReadCache IsAnchorModeActive IsManagerToggleEnabled
	IsOwnedSettingsColorPicker IsSettingShown IsSettingsInteractionActive IsSettingsRowCurrent JoinManagerMenu
	LayoutSettingsRow ManagerCategories MarkOpenFrameSettingsDirty RefreshManagerTogglePanel RefreshSettingValues
	RefreshSettings ReleaseAllPools RequestDialogSettingsUpdate RequestManagerToggleRefresh
	RequestRefreshSettingValues RequestRefreshSettings RetireSettingsRow ScheduleSettingsMouseCleanup
	SetCollapseState SetDropdownPickerOwner ShouldUseDropdownPicker ShowSettingsColorPicker StartSharedPreview
	StopSharedPreview TriggerCallback UpdateAnchorModeButton UpdateManagerMenuButton UpdateManagerToggleLayout
	WithSettingsReadScope _runDeferredSettingsRefresh _scheduleSettingsRefresh applyToggle getToggle
	resolveToggleFrames
]]
for _, instance in ipairs({ public, first }) do
	checkMethods(instance, publicMethods)
	checkMethods(instance.internal, internalMethods)
end

-- Simulate an initialized older embed with anonymous handlers and a cached public reference.
local oldCalls, newCalls = 0, 0
local legacy = {
	internal = { _dialogInfrastructureReady = true },
	eventHandlersLayout = { function() oldCalls = oldCalls + 1 end },
}
local function publish(lib, minor)
	for _, name in ipairs({ moduleName, alias }) do
		LibStub.libs[name] = lib
		LibStub.minors[name] = minor
	end
end
publish(legacy, publicMinor - 1)
_G.LibEQOL = { EditMode = legacy }
local upgraded = loadPublic()
assert(upgraded == legacy and LibEQOL.EditMode == upgraded)
assert(upgraded.internal._dialogInfrastructureReady and #upgraded.internal.Layout.changed == 1)
assert(listeners.EDIT_MODE_LAYOUTS_UPDATED.owner == upgraded.internal.Layout)
assert(listeners["EditMode.SavedLayouts"].owner == upgraded.internal.Layout)

-- A compatible upgrade must reuse the registered owner and replace its methods.
local owner = upgraded.internal.Layout
local previous = owner.HandleLayoutsChanged
upgraded:RegisterCallback("layout", function() newCalls = newCalls + 1 end)
publish(upgraded, publicMinor - 1)
assert(loadPublic() == upgraded and upgraded.internal.Layout == owner)
assert(owner.HandleLayoutsChanged ~= previous and #owner.changed == 2)
local listener = listeners.EDIT_MODE_LAYOUTS_UPDATED
listener.handler(listener.owner, { activeLayout = 4, layouts = { { layoutName = "A" } } })
local snapshotA = legacy.internal.layoutNameSnapshot
assert(snapshotA and snapshotA[1] == "A")
legacy:RegisterCallback("layoutrenamed", function(_, name)
	-- Existing addons read the list through their cached LibStub reference.
	assert(legacy.internal.layoutNameSnapshot[1] == name)
end)
listener.handler(listener.owner, { activeLayout = 4, layouts = { { layoutName = "B" } } })
-- An older listener may publish its own copy after the current handler.
legacy.internal.layoutNameSnapshot = snapshotA
assert(LibStub(alias).internal.layoutNameSnapshot[1] == "B")
assert(oldCalls == 2 and newCalls == 2 and legacy:GetActiveLayoutName() == "B")
_G.LibEQOL = nil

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
