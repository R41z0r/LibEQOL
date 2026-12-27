local MODULE_MAJOR, BASE_MAJOR, MINOR = "LibEQOLEditMode-1.0", "LibEQOL-1.0", 26002002
local _, addon = ...
local private = type(addon) == "table" and addon._loadPrivateLibEQOLEditMode
local C_Timer = _G.C_Timer
local lib

if private then
	addon._loadPrivateLibEQOLEditMode = nil
	if addon.LibEQOLEditMode then
		return
	end
	lib = {}
else
	local LibStub = _G.LibStub
	assert(LibStub, MODULE_MAJOR .. " requires LibStub")

	-- Keep both names bound to the highest public version.
	local moduleLib, moduleMinor = LibStub:GetLibrary(MODULE_MAJOR, true)
	local baseLib, baseMinor = LibStub:GetLibrary(BASE_MAJOR, true)
	lib = moduleLib or baseLib
	local oldMinor = moduleMinor or baseMinor

	if baseMinor and (not oldMinor or baseMinor > oldMinor) then
		lib, oldMinor = baseLib, baseMinor
	end

	-- LibStub callers may look up the library again between AddFrame and AddFrameSettings.
	-- Upgrade the existing table in place, including the legacy alias.
	local current = oldMinor and oldMinor >= MINOR
	if not lib then lib = LibStub:NewLibrary(MODULE_MAJOR, MINOR) end
	local version = current and oldMinor or MINOR
	LibStub.libs[MODULE_MAJOR] = lib
	LibStub.minors[MODULE_MAJOR] = version
	LibStub.libs[BASE_MAJOR] = lib
	LibStub.minors[BASE_MAJOR] = version
	if current then return end
end

-- Namespaces/state ----------------------------------------------------------------
lib.internal = lib.internal or {}
local Internal = lib.internal

Internal.managerAddonName = ...

-- Keep one dispatch target for permanent hooks across compatible upgrades.
local Layout = Internal.Layout
if not Layout then
	Layout = { revision = 0, index = lib.activeLayoutIndex, name = lib.activeLayoutName }
	Internal.Layout = Layout
	if Internal.dialog or Internal._dialogInfrastructureReady then
		-- Anonymous listeners and secure hooks from earlier builds are permanent.
		Layout.legacy = true
		-- An upgrade between an API change and its event must not consume the diff.
		Layout.snapshot = Internal.layoutNameSnapshot
		-- An old delete hook may still clear its captured pending entry.
		lib.pendingDeletedLayouts = CopyTable(lib.pendingDeletedLayouts or {})
		Internal._dialogInfrastructureReady = true
	else
		-- Before AddFrame, an earlier GetLayouts closure has no listener of
		-- its own to keep its captured array current.
		Layout.earlySnapshot = Internal.layoutNameSnapshot
	end
end

local State = {
	selectionRegistry = lib.selectionRegistry or {},
	frameHandlers = lib.frameHandlers or {},
	defaultPositions = lib.defaultPositions or {},
	settingSheets = lib.settingSheets or {},
	buttonSpecs = lib.buttonSpecs or {},
	resetToggles = lib.resetToggles or {},
	settingsResetToggles = lib.settingsResetToggles or {},
	collapseFlags = lib.collapseFlags or {},
	collapseExclusiveFlags = lib.collapseExclusiveFlags or {},
	settingsSpacingOverrides = lib.settingsSpacingOverrides or {},
	settingsMaxHeightOverrides = lib.settingsMaxHeightOverrides or {},
	sliderHeightOverrides = lib.sliderHeightOverrides or {},
	rowHeightOverrides = lib.rowHeightOverrides or {},
	widgetPools = lib.widgetPools or {},
	overlayToggleFlags = lib.overlayToggleFlags or {},
	dragPredicates = lib.dragPredicates or {},
	managerToggleSpecs = lib.managerToggleSpecs or {},
	managerToggleState = lib.managerToggleState or {},
	managerToggleOrder = lib.managerToggleOrder or {},
	managerCategorySpecs = lib.managerCategorySpecs or {},
	managerCategoryOrder = lib.managerCategoryOrder or {},
	pendingDeletedLayouts = lib.pendingDeletedLayouts or {},
}

lib.selectionRegistry = State.selectionRegistry
lib.frameHandlers = State.frameHandlers
lib.defaultPositions = State.defaultPositions
lib.settingSheets = State.settingSheets
lib.buttonSpecs = State.buttonSpecs
lib.resetToggles = State.resetToggles
lib.settingsResetToggles = State.settingsResetToggles
lib.collapseFlags = State.collapseFlags
lib.collapseExclusiveFlags = State.collapseExclusiveFlags
lib.settingsSpacingOverrides = State.settingsSpacingOverrides
lib.settingsMaxHeightOverrides = State.settingsMaxHeightOverrides
lib.sliderHeightOverrides = State.sliderHeightOverrides
lib.rowHeightOverrides = State.rowHeightOverrides
lib.widgetPools = State.widgetPools
lib.overlayToggleFlags = State.overlayToggleFlags
lib.dragPredicates = State.dragPredicates
lib.managerToggleSpecs = State.managerToggleSpecs
lib.managerToggleState = State.managerToggleState
lib.managerToggleOrder = State.managerToggleOrder
lib.managerCategorySpecs = State.managerCategorySpecs
lib.managerCategoryOrder = State.managerCategoryOrder
lib.pendingDeletedLayouts = State.pendingDeletedLayouts

local DEFAULT_SETTINGS_SPACING = 2
local DEFAULT_SLIDER_HEIGHT = 32
local COLOR_BUTTON_WIDTH = 22
local DEFAULT_INPUT_MAX_WIDTH = 193
local DEFAULT_INPUT_MIN_WIDTH = 80
local DROPDOWN_COLOR_MAX_WIDTH = 200
local DEFAULT_MANAGER_TOGGLE_MAX_HEIGHT = 220
local DEFAULT_MANAGER_TOGGLE_ROW_HEIGHT = 32
local MANAGER_TOGGLE_PANEL_PADDING = 12
local MANAGER_TOGGLE_CATEGORY_SPACING = 8
local MANAGER_TOGGLE_SECTION_SPACING = 4
local MANAGER_TOGGLE_COLUMN_SPACING = 12
local MANAGER_TOGGLE_EXPANDER_HEIGHT = 24
local MANAGER_TOGGLE_EXPANDER_SPACING = 2
local DEFAULT_MANAGER_TOGGLE_CATEGORY_ID = "_default"
local DEFAULT_MANAGER_TOGGLE_CATEGORY_LABEL = "Other"

local function normalizeManagerCategoryId(id, label)
	if id and id ~= "" then
		return id
	end
	if label and label ~= "" then
		return label
	end
	return DEFAULT_MANAGER_TOGGLE_CATEGORY_ID
end

local function normalizeSpacing(value, fallback)
	local numberValue = tonumber(value)
	if numberValue == nil or numberValue < 0 then
		return fallback
	end
	return numberValue
end

local function normalizePositive(value, fallback)
	local numberValue = tonumber(value)
	if numberValue == nil or numberValue <= 0 then
		return fallback
	end
	return numberValue
end

local function setRowHeightOverride(frame, kind, value)
	if not frame then
		return
	end
	local normalized = normalizePositive(value, nil)
	local overrides = State.rowHeightOverrides[frame]
	if normalized == nil then
		if overrides then
			overrides[kind] = nil
			if next(overrides) == nil then
				State.rowHeightOverrides[frame] = nil
			end
		end
		return
	end
	if not overrides then
		overrides = {}
		State.rowHeightOverrides[frame] = overrides
	end
	overrides[kind] = normalized
end

local function getRowHeightOverride(frame, kind)
	local overrides = frame and State.rowHeightOverrides[frame]
	if overrides then
		return overrides[kind]
	end
end

local function applyRowHeightOverride(frame, selectionParent, kind)
	if not frame then
		return
	end
	local height = getRowHeightOverride(selectionParent, kind)
	if height then
		frame.fixedHeight = height
		frame:SetHeight(height)
	end
	return height
end

local function getFrameSettingsSpacing(frame)
	if not frame then
		return DEFAULT_SETTINGS_SPACING
	end
	local override = State.settingsSpacingOverrides[frame]
	return normalizeSpacing(override, DEFAULT_SETTINGS_SPACING)
end

local function getFrameSliderHeight(frame)
	if not frame then
		return DEFAULT_SLIDER_HEIGHT
	end
	local override = getRowHeightOverride(frame, "slider")
	if override then
		return normalizePositive(override, DEFAULT_SLIDER_HEIGHT)
	end
	local legacy = State.sliderHeightOverrides[frame]
	return normalizePositive(legacy, DEFAULT_SLIDER_HEIGHT)
end

local function getFrameSettingsMaxHeight(frame)
	if not frame then
		return nil
	end
	return normalizePositive(State.settingsMaxHeightOverrides[frame], nil)
end

local function FixScrollBarInside(scroll)
	local sb = scroll and scroll.ScrollBar
	if not sb or scroll._eqolScrollBarFixed then
		return
	end
	scroll._eqolScrollBarFixed = true

	local keepW = sb:GetWidth()

	sb:ClearAllPoints()
	sb:SetPoint("TOPRIGHT", scroll, "TOPRIGHT", -2, -16)
	sb:SetPoint("BOTTOMRIGHT", scroll, "BOTTOMRIGHT", -2, 16)

	if (sb:GetWidth() or 0) < 1 then
		sb:SetWidth((keepW and keepW > 0) and keepW or 16)
	end
end

local function UpdateScrollChildWidthFor(scroll, child)
	if not (scroll and child) then
		return
	end

	local sb = scroll.ScrollBar
	local sbW = 0
	if sb and sb:IsShown() then
		sbW = sb:GetWidth() or 0
		if sbW < 1 then
			sbW = 16
		end
	end

	local paddingRight = 6
	local w = (scroll:GetWidth() or 0) - sbW - paddingRight
	if w < 1 then
		return
	end

	if child._eqolLastWidth ~= w then
		child._eqolLastWidth = w
		child:SetWidth(w)
		for _, row in ipairs({ child:GetChildren() }) do
			if row and row.SetWidth then
				row:SetWidth(w)
				if row.ApplyLayout then
					row:ApplyLayout()
				end
			end
		end
	end
end

local function UpdateScrollChildWidth(dialog)
	local scroll = dialog and dialog.SettingsScroll
	local child = dialog and dialog.Settings
	if not (scroll and child) then
		return
	end
	UpdateScrollChildWidthFor(scroll, child)
end

local function ApplySettingsRowWidth(row, settings)
	if not (row and row.SetWidth and settings) then
		return
	end
	local width = settings._eqolLastWidth or settings:GetWidth() or 0
	if width > 0 then
		row:SetWidth(width)
	end
end

-- Blizzard frames we also toggle via the manager eye (if they exist)
Internal.managerExtraFrames = Internal.managerExtraFrames
	or (private and {})
	or {
		"PlayerFrame",
		"TargetFrame",
		"FocusFrame",
		"PartyFrame",
		"CompactRaidFrameContainer",
		"BossTargetFrameContainer",
		"ArenaEnemyFramesContainer",
		"MinimapCluster",
		"MainMenuBar",
		"ObjectiveTrackerFrame",
		-- Action bars / buttons
		"MainActionBar",
		"MultiBarBottomLeft",
		"MultiBarBottomRight",
		"MultiBarRight",
		"MultiBarLeft",
		"MultiBar5",
		"MultiBar6",
		"MultiBar7",
		"MultiBar8",
		"StanceBar",
		"StanceBarFrame",
		"PetActionBar",
		"PossessActionBar",
		"ExtraAbilityContainer",
		"MainMenuBarVehicleLeaveButton",
		"EncounterBar",
		"UtilityCooldownViewer",
		"EssentialCooldownViewer",
		"BuffIconCooldownViewer",
		"BuffBarCooldownViewer",
		-- Bags / micromenu
		"BagsBar",
		"MicroMenuContainer",
		-- Tooltips / chat / loot
		"GameTooltipDefaultContainer",
		"ChatFrame1",
		"LootFrame",
		-- Unit frames
		"PetFrame",
		"CompactArenaFrame",
		"DurabilityFrame",
		"DebuffFrame",
		"BuffFrame",
		"TalkingHeadFrame",
		"MainStatusTrackingBarContainer",
		"SecondaryStatusTrackingBarContainer",
		"PlayerCastingBarFrame",
		-- Midnight only now
		"PersonalResourceDisplayFrame",
		"EncounterTimeline",
		"DamageMeter",
		"CriticalEncounterWarnings",
		"MediumEncounterWarnings",
		"MinorEncounterWarnings",
		"MirrorTimerContainer",
		"ArcheologyDigsideProgressBar",
		"VehicleSeatIndicator",
		"ExternalDefensivesFrame",
	}
Internal.managerHiddenFrames = Internal.managerHiddenFrames or {}
Internal.managerToggleMaxHeight = Internal.managerToggleMaxHeight or DEFAULT_MANAGER_TOGGLE_MAX_HEIGHT
Internal.managerToggleExpanded = Internal.managerToggleExpanded ~= false
Internal.managerEyeLocales = Internal.managerEyeLocales
	or {
		enUS = {
			show = "Show all windows",
			hide = "Hide all windows",
			body = "Toggles every edit mode window, including Blizzard frames.",
		},
		enGB = {
			show = "Show all windows",
			hide = "Hide all windows",
			body = "Toggles every edit mode window, including Blizzard frames.",
		},
		deDE = {
			show = "Alle Fenster einblenden",
			hide = "Alle Fenster ausblenden",
			body = "Schaltet alle Edit-Mode-Fenster inklusive Blizzard-Frames um.",
		},
		frFR = {
			show = "Afficher toutes les fenêtres",
			hide = "Masquer toutes les fenêtres",
			body = "Bascule toutes les fenêtres du mode édition, y compris celles de Blizzard.",
		},
		esES = {
			show = "Mostrar todas las ventanas",
			hide = "Ocultar todas las ventanas",
			body = "Alterna todas las ventanas del modo de edición, incluidas las de Blizzard.",
		},
		esMX = {
			show = "Mostrar todas las ventanas",
			hide = "Ocultar todas las ventanas",
			body = "Alterna todas las ventanas del modo de edición, incluidas las de Blizzard.",
		},
		itIT = {
			show = "Mostra tutte le finestre",
			hide = "Nascondi tutte le finestre",
			body = "Attiva o disattiva tutte le finestre della modalità di modifica, incluse quelle Blizzard.",
		},
		ptBR = {
			show = "Mostrar todas as janelas",
			hide = "Ocultar todas as janelas",
			body = "Alterna todas as janelas do modo de edição, incluindo as da Blizzard.",
		},
		ruRU = {
			show = "Показать все окна",
			hide = "Скрыть все окна",
			body = "Переключает все окна режима редактирования, включая окна Blizzard.",
		},
		koKR = {
			show = "모든 창 보이기",
			hide = "모든 창 숨기기",
			body = "블리자드 창을 포함한 모든 편집 모드 창을 전환합니다.",
		},
		zhCN = {
			show = "显示所有窗口",
			hide = "隐藏所有窗口",
			body = "切换所有编辑模式窗口（含暴雪框体）。",
		},
		zhTW = {
			show = "顯示所有視窗",
			hide = "隱藏所有視窗",
			body = "切換所有編輯模式視窗（包含暴雪框體）。",
		},
	}
setmetatable(Internal.managerEyeLocales, {
	__index = function(t)
		return t.enUS
	end,
})

-- frequently used globals ----------------------------------------------------------
local CreateFrame = _G.CreateFrame
local CopyTable = _G.CopyTable
local Mixin = _G.Mixin
local InCombatLockdown = _G.InCombatLockdown
local IsShiftKeyDown = _G.IsShiftKeyDown
local GetLocale = _G.GetLocale
local CreateUnsecuredObjectPool = _G.CreateUnsecuredObjectPool
local hooksecurefunc = _G.hooksecurefunc
local securecallfunction = _G.securecallfunction
local UIParent = _G.UIParent
local EventRegistry = _G.EventRegistry
local GameTooltip = _G.GameTooltip
local GameTooltip_Hide = _G.GameTooltip_Hide
local ColorPickerFrame = _G.ColorPickerFrame
local SOUNDKIT = _G.SOUNDKIT
local GetCursorPosition = _G.GetCursorPosition
local GetMouseFoci = _G.GetMouseFoci or _G.GetMouseFocus
local Enum = _G.Enum
local EditModeManagerFrame = _G.EditModeManagerFrame
local GenerateClosure = _G.GenerateClosure
local MinimalSliderWithSteppersMixin = _G.MinimalSliderWithSteppersMixin
local CreateMinimalSliderFormatter = _G.CreateMinimalSliderFormatter
local GetBuildInfo = _G.GetBuildInfo
local PlaySound = _G.PlaySound
local math = _G.math
local EditModeMagnetismManager = _G.EditModeMagnetismManager
local tostring = _G.tostring
local type = _G.type
local pairs = _G.pairs
local ipairs = _G.ipairs
local select = _G.select
local next = _G.next
local table = _G.table
local UIErrorsFrame = _G.UIErrorsFrame
local HUD_EDIT_MODE_COLLAPSE_OPTIONS = _G.HUD_EDIT_MODE_COLLAPSE_OPTIONS
local HUD_EDIT_MODE_EXPAND_OPTIONS = _G.HUD_EDIT_MODE_EXPAND_OPTIONS

local C_EditMode = _G.C_EditMode
local C_EditMode_GetLayouts = C_EditMode and C_EditMode.GetLayouts
local C_EditMode_ConvertLayoutInfoToString = C_EditMode and C_EditMode.ConvertLayoutInfoToString
local C_SpecializationInfo = _G.C_SpecializationInfo
local GetSpecialization = C_SpecializationInfo and C_SpecializationInfo.GetSpecialization

local hasGamepadPreset = Enum.EditModePresetLayouts and Enum.EditModePresetLayouts.Gamepad ~= nil
local presetLayoutCount = hasGamepadPreset and 3 or 2

-- Only an existing listener needs a separate cache for its old index mapping.
local layoutNames = setmetatable(not Layout.legacy and lib.layoutNames or {}, {
	__index = function(t, key)
		if type(key) ~= "number" or key <= presetLayoutCount then
			return rawget(t, key)
		end
		local idx = key - presetLayoutCount
		local snapshot = Layout.snapshot
		local cached = snapshot and snapshot[idx]
		if cached and cached ~= "" then
			rawset(t, key, cached)
			return cached
		end
		local layouts = C_EditMode_GetLayouts and C_EditMode_GetLayouts()
		layouts = layouts and layouts.layouts
		local name = layouts and layouts[idx] and layouts[idx].layoutName
		if name and name ~= "" then
			rawset(t, key, name)
		end
		return name
	end,
})
layoutNames[1] = _G.LAYOUT_STYLE_MODERN or "Modern"
layoutNames[2] = _G.LAYOUT_STYLE_CLASSIC or "Classic"
layoutNames[3] = hasGamepadPreset and (_G.LAYOUT_STYLE_GAMEPAD or "Gamepad") or nil
lib.layoutNames = layoutNames

local function syncLayoutNameCache(snapshot)
	snapshot = snapshot or {}
	-- SenseiClassResourceBar reads this list inside its rename callback.
	if not Layout.legacy then Internal.layoutNameSnapshot = snapshot end
	local early = Layout.earlySnapshot
	if early then
		for i = 1, math.max(#early, #snapshot) do early[i] = snapshot[i] end
	end
	for key in pairs(layoutNames) do
		if type(key) == "number" and key > presetLayoutCount then
			local idx = key - presetLayoutCount
			local name = snapshot[idx]
			if name and name ~= "" then
				rawset(layoutNames, key, name)
			else
				rawset(layoutNames, key, nil)
			end
		end
	end
	for idx, name in ipairs(snapshot) do
		local uiIndex = idx + presetLayoutCount
		if name and name ~= "" then
			rawset(layoutNames, uiIndex, name)
		else
			rawset(layoutNames, uiIndex, nil)
		end
	end
end

-- Setting types: we keep Blizzard enums but extend for custom widgets
lib.SettingType = lib.SettingType or CopyTable(Enum.EditModeSettingDisplayType)
lib.SettingType.Color = "Color"
lib.SettingType.CheckboxColor = "CheckboxColor"
lib.SettingType.DropdownColor = "DropdownColor"
lib.SettingType.MultiDropdown = "MultiDropdown"
lib.SettingType.Divider = "Divider"
lib.SettingType.SortableList = "SortableList"
lib.SettingType.Collapsible = "Collapsible"
lib.SettingType.Input = "Input"
lib.SettingType.SoundDropdown = "SoundDropdown"
lib.SettingType.Action = "Action"

-- Debug toggle lives on internal; defaults to false
Internal.debugEnabled = Internal.debugEnabled or false

-- Utilities -----------------------------------------------------------------------
local Util = {}

function Util:DebugTraceDialogChildren(label)
	if not Internal.debugEnabled then
		return
	end
	local dlg = Internal.dialog
	if not dlg or not dlg.Settings then
		print("[LibEQOL] Debug", label or "", "dialog/settings missing")
		return
	end
	local shown, total = 0, 0
	for _, child in ipairs({ dlg.Settings:GetChildren() }) do
		total = total + 1
		if child:IsShown() then
			shown = shown + 1
		end
	end
	print(string.format("[LibEQOL] Debug %s: %d shown / %d total children", label or "", shown, total))
end
Internal.DebugTraceDialogChildren = Util.DebugTraceDialogChildren

function Util:SortMixedKeys(keys)
	table.sort(keys, function(a, b)
		local ta, tb = type(a), type(b)
		if ta == tb then
			if ta == "number" or ta == "string" then
				return a < b
			end
			return tostring(a) < tostring(b)
		end
		if ta == "number" then
			return true
		end
		if tb == "number" then
			return false
		end
		return tostring(a) < tostring(b)
	end)
	return keys
end

local function cloneOption(option, fallback)
	local cloned = {}
	if type(option) == "table" then
		for k, v in pairs(option) do
			cloned[k] = v
		end
	else
		cloned.value = option
	end
	if cloned.value == nil and fallback ~= nil then
		cloned.value = fallback
	end
	local defaultLabel = cloned.text or cloned.label or tostring(cloned.value or "")
	cloned.label = cloned.label or defaultLabel
	cloned.text = cloned.text or defaultLabel
	if cloned.value == nil then
		cloned.value = cloned.text
	end
	return cloned
end

function Util:NormalizeOptions(list)
	if type(list) ~= "table" then
		return {}
	end
	local normalized = {}
	if #list > 0 then
		for _, option in ipairs(list) do
			table.insert(normalized, cloneOption(option))
		end
	else
		local keys = {}
		for key in pairs(list) do
			table.insert(keys, key)
		end
		self:SortMixedKeys(keys)
		for _, key in ipairs(keys) do
			table.insert(normalized, cloneOption(list[key], key))
		end
	end
	return normalized
end

function Util:NormalizeSelection(value)
	local map = {}
	if type(value) == "table" then
		if #value > 0 then
			for _, entry in ipairs(value) do
				map[entry] = true
			end
		else
			for key, state in pairs(value) do
				if state then
					map[key] = true
				end
			end
		end
	elseif value ~= nil then
		map[value] = true
	end
	return map
end

function Util:CopySelectionMap(map)
	local copy = {}
	if type(map) ~= "table" then
		return copy
	end
	for key, state in pairs(map) do
		if state then
			copy[key] = true
		end
	end
	return copy
end

function Util:ApplyTooltip(widget, target, tooltip)
	target = target or widget
	if not (target and target.SetScript) then
		return
	end
	target:SetScript("OnEnter", nil)
	target:SetScript("OnLeave", nil)
	if not tooltip or tooltip == "" then
		return
	end
	target:EnableMouse(true)
	target:SetScript("OnEnter", function()
		GameTooltip:SetOwner(target, "ANCHOR_RIGHT")
		GameTooltip:SetText(tooltip, nil, nil, nil, nil, true)
		GameTooltip:Show()
	end)
	target:SetScript("OnLeave", GameTooltip_Hide)
end

local function resolveOptions(data, layoutName)
	if not data then
		return {}
	end
	if data.optionfunc then
		local ok, result = pcall(data.optionfunc, layoutName)
		if ok and type(result) == "table" then
			return Util:NormalizeOptions(result)
		end
	end
	if type(data.options) == "table" then
		return Util:NormalizeOptions(data.options)
	end
	if type(data.values) == "table" then
		return Util:NormalizeOptions(data.values)
	end
	return {}
end

local function evaluateVisibility(data, layoutName, layoutIndex)
	if not data then
		return true
	end
	if layoutName == nil then
		layoutName = lib.activeLayoutName
	end
	if layoutIndex == nil then
		layoutIndex = lib:GetActiveLayoutIndex()
	end
	if data.isShown then
		local ok, result = pcall(data.isShown, layoutName, layoutIndex)
		if ok and result == false then
			return false
		end
	elseif data.hidden then
		local ok, result = pcall(data.hidden, layoutName, layoutIndex)
		if ok and result == true then
			return false
		end
	end
	return true
end

local function evaluateVisibilityFast(data, layoutName, layoutIndex)
	return evaluateVisibility(data, layoutName, layoutIndex)
end

local function updateLabelVisibility(selection, hidden)
	if not selection then
		return
	end
	selection.labelHidden = not not hidden
	if selection.Label then
		selection.Label:SetAlpha(hidden and 0 or 1)
	end
	if selection.Text then
		selection.Text:SetAlpha(hidden and 0 or 1)
	end
end

local function setupSelectionAccent(selection, color)
	if type(color) ~= "table" then return end
	local r, g, b = color.r or color[1], color.g or color[2], color.b or color[3]
	if type(r) ~= "number" or type(g) ~= "number" or type(b) ~= "number" then return end

	local fill = selection:CreateTexture(nil, "BACKGROUND")
	fill:SetAllPoints()
	fill:SetColorTexture(r, g, b, 1)

	local edges = {}
	for _, anchors in ipairs({
		{ "TOPLEFT", "TOPRIGHT", true },
		{ "BOTTOMLEFT", "BOTTOMRIGHT", true },
		{ "TOPLEFT", "BOTTOMLEFT", false },
		{ "TOPRIGHT", "BOTTOMRIGHT", false },
	}) do
		local edge = selection:CreateTexture(nil, "BORDER")
		edge:SetPoint(anchors[1], selection, anchors[1])
		edge:SetPoint(anchors[2], selection, anchors[2])
		if anchors[3] then edge:SetHeight(2) else edge:SetWidth(2) end
		edges[#edges + 1] = edge
	end

	local nativeRegions = {
		"TopLeftCorner", "TopRightCorner", "BottomLeftCorner", "BottomRightCorner",
		"TopEdge", "BottomEdge", "LeftEdge", "RightEdge", "Center",
	}
	local function update()
		for _, region in ipairs(nativeRegions) do
			if selection[region] then selection[region]:SetAlpha(0) end
		end
		local selected = selection.isSelected
		local visible = not selection.overlayHidden
		fill:SetAlpha(visible and (selected and 0.32 or 0.18) or 0)
		for _, edge in ipairs(edges) do
			edge:SetColorTexture(selected and 1 or r, selected and 1 or g, selected and 1 or b, 1)
			edge:SetAlpha(visible and 1 or 0)
		end
	end

	selection.UpdateOverlayAccent = update
	hooksecurefunc(selection, "ShowHighlighted", update)
	hooksecurefunc(selection, "ShowSelected", update)
	update()
end

local function updateOverlayVisibility(selection, hidden)
	if not selection then
		return
	end
	selection.overlayHidden = not not hidden
	selection.overlayAlphas = selection.overlayAlphas or {}
	local numRegions = selection.GetNumRegions and selection:GetNumRegions() or 0
	for i = 1, numRegions do
		local region = select(i, selection:GetRegions())
		if region and region.GetObjectType and region:GetObjectType() == "Texture" then
			if hidden then
				if selection.overlayAlphas[region] == nil then
					selection.overlayAlphas[region] = region:GetAlpha() or 1
				end
				region:SetAlpha(0)
			else
				local alpha = selection.overlayAlphas[region]
				region:SetAlpha(alpha ~= nil and alpha or 1)
			end
		end
	end
	if selection.UpdateOverlayAccent then selection:UpdateOverlayAccent() end
end

local function updateSelectionVisuals(selection, hidden)
	if hidden == nil and selection then
		hidden = selection.overlayHidden
	end
	updateLabelVisibility(selection, hidden)
	updateOverlayVisibility(selection, hidden)
end

function Internal:IsAnchorModeActive()
	local config = self.anchorModeConfig
	return lib.isEditing and config and type(config.isActive) == "function" and config.isActive() == true or false
end

local function isDragAllowed(frame)
	local anchor = Internal.anchorModeConfig
	if Internal:IsAnchorModeActive() and type(anchor.canDrag) == "function" then
		local allowed = anchor.canDrag(frame)
		if allowed ~= nil then
			return allowed == true
		end
	end
	local predicate = State.dragPredicates[frame]
	if predicate == nil then
		return true
	end
	if type(predicate) == "function" then
		local ok, result = pcall(predicate, lib.activeLayoutName, lib:GetActiveLayoutIndex())
		if ok then
			return result ~= false
		end
		return true
	end
	return predicate ~= false
end

local function isInCombat()
	return InCombatLockdown and InCombatLockdown()
end

local function roundOffset(val)
	local n = tonumber(val) or 0
	if math.abs(n) < 0.001 then
		return 0
	end
	if n >= 0 then
		return math.floor(n + 0.5)
	else
		return math.ceil(n - 0.5)
	end
end

-- Magnetism helpers ---------------------------------------------------------------
local function isFrameAnchoredTo(frame, target, visited)
	if not (frame and target and frame.GetNumPoints) then
		return false
	end
	visited = visited or {}
	if visited[frame] then
		return false
	end
	visited[frame] = true
	for i = 1, frame:GetNumPoints() do
		local _, relativeTo = frame:GetPoint(i)
		if relativeTo then
			if relativeTo == target or isFrameAnchoredTo(relativeTo, target, visited) then
				return true
			end
		end
	end
	return false
end

-- Share visible selection geometry only while a drag is being evaluated.
do
	local event = "EditModeExternal.addMagneticFrames"
	local function validRect(selection)
		local left, bottom, width, height = selection:GetRect()
		if issecretvalue and (issecretvalue(left) or issecretvalue(bottom) or issecretvalue(width) or issecretvalue(height)) then
			return false
		end
		return left and bottom and width and height and width > 0 and height > 0
	end

	local function scaledSides(selection)
		local left, bottom, width, height = selection:GetRect()
		local scale = selection:GetEffectiveScale() / UIParent:GetEffectiveScale()
		return left * scale, (left + width) * scale, bottom * scale, (bottom + height) * scale
	end

	local function scaledCenter(selection)
		local left, right, bottom, top = scaledSides(selection)
		return (left + right) / 2, (bottom + top) / 2
	end

	local function dependsOnMovingFrame(selection, other)
		return isFrameAnchoredTo(other, selection.parent)
	end

	local function addTargets(_, targets, moving)
		if not lib.isEditing then return end
		for frame, selection in pairs(State.selectionRegistry) do
			if selection ~= moving and frame ~= moving and selection:IsVisible() and validRect(selection) then
				targets[selection] = true
			end
		end
	end

	local geometryMethods = {
		"GetFrameMagneticEligibility", "IsToTheLeftOfFrame", "IsToTheRightOfFrame",
		"IsAboveFrame", "IsBelowFrame", "IsVerticallyAlignedWithFrame", "IsHorizontallyAlignedWithFrame",
	}
	local selectionMixin = {
		HasValidSelectionRect = validRect,
		GetScaledSelectionSides = scaledSides,
		GetScaledSelectionCenter = scaledCenter,
		IsFrameAnchoredToMe = dependsOnMovingFrame,
	}

	function Internal:EnableSharedSnapping(selection)
		if not (EventRegistry and EventRegistry.TriggerEvent and EventRegistry.RegisterCallback and EditModeSystemMixin) then return end
		if not self.magneticTargets then
			for _, method in ipairs(geometryMethods) do
				if not EditModeSystemMixin[method] then return end
				selectionMixin[method] = EditModeSystemMixin[method]
			end
			self.magneticTargets = {}
			EventRegistry:RegisterCallback(event, addTargets, self)
		end
		Mixin(selection, selectionMixin)
		self.sharedSnapEnabled = EditModeMagnetismManager and EditModeMagnetismManager.GetMagneticFrameInfos
			and EditModeMagnetismManager.magneticFrames and EditModeManagerFrame and EditModeManagerFrame.IsSnapEnabled ~= nil
	end

	function Internal:CollectMagneticTargets(frame)
		local targets = self.magneticTargets
		local selection = State.selectionRegistry[frame]
		if not targets or not selection or not validRect(selection) then return end
		for target in pairs(targets) do targets[target] = nil end
		EventRegistry:TriggerEvent(event, targets, selection)
		targets[selection], targets[frame] = nil, nil
		return targets, selection
	end
end

do
	local function snapInfos(frame)
		if not EditModeManagerFrame:IsSnapEnabled() then return end
		local targets, selection = Internal:CollectMagneticTargets(frame)
		if not targets then return end
		for target in pairs(targets) do
			if not (type(target.HasValidSelectionRect) == "function" and target.GetScaledSelectionSides and target.GetScaledSelectionCenter and target.IsToTheLeftOfFrame
				and target.IsAboveFrame and target.IsVisible and target:IsVisible()) then
				targets[target] = nil
			end
		end
		local manager = EditModeMagnetismManager
		for target in pairs(manager.magneticFrames) do
			if target ~= frame and target ~= selection then targets[target] = true end
		end
		-- Keep the manager's grid and range settings, but isolate our candidate list.
		if not Internal.snapLookup then
			Internal.snapLookup = setmetatable({ magneticFrames = targets }, { __index = manager })
		end
		local infos = Internal.snapLookup:GetMagneticFrameInfos(selection)
		for target in pairs(targets) do targets[target] = nil end
		return infos, selection
	end

	-- Match EditModeSystemMixin's SELECTION_PADDING on both selections.
	-- Keep the raw bounds for candidate lookup and preview lines.
	local SELECTION_PADDING = 2
	local function pointXY(frame, point)
		local left, right, bottom, top
		if frame == UIParent then
			left, bottom, right, top = 0, 0, frame:GetWidth(), frame:GetHeight()
		else
			left, right, bottom, top = frame:GetScaledSelectionSides()
			local padding = SELECTION_PADDING * frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
			left, right = left - padding, right + padding
			bottom, top = bottom - padding, top + padding
		end
		local x = point:find("LEFT") and left or point:find("RIGHT") and right or (left + right) / 2
		local y = point:find("BOTTOM") and bottom or point:find("TOP") and top or (bottom + top) / 2
		return x, y
	end

	function Internal:ApplySharedSnap(frame)
		local infos, selection = snapInfos(frame)
		if not infos then return end
		local dx, dy = 0, 0
		for _, info in ipairs(infos) do
			local x, y = pointXY(selection, info.point)
			local tx, ty = pointXY(info.frame, info.relativePoint)
			if info.isCornerSnap or info.isHorizontal then dx = tx - x + info.offset end
			if info.isCornerSnap or not info.isHorizontal then dy = ty - y + info.offset end
		end
		local scale = UIParent:GetEffectiveScale() / frame:GetEffectiveScale()
		frame:AdjustPointsOffset(dx * scale, dy * scale)
		return true
	end

	local function updatePreview(driver)
		if Internal.snapLines then Internal.snapLines:ReleaseAll() end
		if isInCombat() or not lib.isEditing then return end
		local infos = snapInfos(driver.movingFrame)
		if not infos then return end
		for _, info in ipairs(infos) do
			for _, anchor in ipairs(EditModeMagnetismManager:GetPreviewLineAnchors(info)) do
				Internal.snapLines:Acquire():Setup(info, anchor)
			end
		end
	end

	function Internal:StartSharedPreview(frame)
		if not (EditModeUtil and EditModeUtil.CreateLinePool and EditModeMagnetismManager.GetPreviewLineAnchors) then return end
		if not self.snapDriver then
			local driver = CreateFrame("Frame", nil, UIParent)
			driver:SetFrameStrata("HIGH")
			driver:SetAllPoints()
			self.snapLines = EditModeUtil.CreateLinePool(driver, "MagnetismPreviewLineTemplate")
			self.snapDriver = driver
		end
		self.snapDriver.movingFrame = frame
		self.snapDriver:SetScript("OnUpdate", updatePreview)
	end

	function Internal:StopSharedPreview(frame)
		local driver = self.snapDriver
		if driver and driver.movingFrame == frame then
			driver:SetScript("OnUpdate", nil)
			driver.movingFrame = nil
			self.snapLines:ReleaseAll()
		end
	end

	-- Keep the v26 entry point. Its own implementation still handles frames
	-- registered before the upgrade that use Blizzard's native preview.
	Internal.ClearSelectionSnapPreview = Internal.ClearSelectionSnapPreview or Internal.StopSharedPreview
end

-- Layout helpers ------------------------------------------------------------------
local LFG_EYE_TEXTURE = [[Interface\LFGFrame\LFG-Eye]]
local LFG_EYE_FRAME_OPEN = 0
local LFG_EYE_FRAME_CLOSED = 4
local LFG_EYE_FRAME_WIDTH = 64
local LFG_EYE_FRAME_HEIGHT = 64
local LFG_EYE_TEXTURE_WIDTH = 512
local LFG_EYE_TEXTURE_HEIGHT = 256

local function setEyeFrame(tex, frameIndex)
	if not tex or not frameIndex then
		return
	end
	local cols = LFG_EYE_TEXTURE_WIDTH / LFG_EYE_FRAME_WIDTH
	local col = frameIndex % cols
	local row = math.floor(frameIndex / cols)

	local left = (col * LFG_EYE_FRAME_WIDTH) / LFG_EYE_TEXTURE_WIDTH
	local right = ((col + 1) * LFG_EYE_FRAME_WIDTH) / LFG_EYE_TEXTURE_WIDTH
	local top = (row * LFG_EYE_FRAME_HEIGHT) / LFG_EYE_TEXTURE_HEIGHT
	local bottom = ((row + 1) * LFG_EYE_FRAME_HEIGHT) / LFG_EYE_TEXTURE_HEIGHT

	tex:SetTexCoord(left, right, top, bottom)
end

local function updateEyeButton(eyeButton, hidden)
	if not eyeButton then
		return
	end
	local tex = eyeButton:GetNormalTexture()
	if tex then
		tex:SetTexture(LFG_EYE_TEXTURE)
		setEyeFrame(tex, hidden and LFG_EYE_FRAME_CLOSED or LFG_EYE_FRAME_OPEN)
		tex:SetDesaturated(false)
	end
end

-- Overlay toggle helpers ------------------------------------------------------
local function resolveFrame(entry)
	if type(entry) == "string" then
		return _G[entry]
	end
	return entry
end

local function getManagerEyeTooltip(allHidden)
	local locale = GetLocale and GetLocale() or "enUS"
	local strings = Internal.managerEyeLocales[locale] or Internal.managerEyeLocales.enUS
	local header = allHidden and strings.show or strings.hide
	return header, strings.body
end

local function areAllOverlayTogglesHidden()
	local anySelection = false
	for _, selection in next, State.selectionRegistry do
		anySelection = true
		if not selection.overlayHidden then
			return false, anySelection
		end
	end
	for _, entry in ipairs(Internal.managerExtraFrames) do
		local frame = resolveFrame(entry)
		if frame and frame.Selection then
			local element = frame.Selection
			anySelection = true
			if Internal.managerHiddenFrames[element] == nil then
				return false, anySelection
			end
		end
	end
	return anySelection and true or false, anySelection
end

local function setAllOverlayHidden(hidden)
	for _, selection in next, State.selectionRegistry do
		updateSelectionVisuals(selection, hidden)
	end
	for _, entry in ipairs(Internal.managerExtraFrames) do
		local frame = resolveFrame(entry)
		local element = frame and frame.Selection
		if element and element.IsShown and element.Hide then
			if hidden then
				if Internal.managerHiddenFrames[element] == nil then
					Internal.managerHiddenFrames[element] = {
						shown = element:IsShown() and true or false,
						alpha = element.GetAlpha and element:GetAlpha() or nil,
					}
					if element.SetAlpha then
						element:SetAlpha(0)
					else
						element:Hide()
					end
				end
			else
				local wasShown = Internal.managerHiddenFrames[element]
				if wasShown ~= nil then
					if element.SetAlpha and wasShown.alpha ~= nil then
						element:SetAlpha(wasShown.alpha)
					elseif element.SetAlpha then
						element:SetAlpha(1)
					end
					if wasShown.shown and element.Show then
						element:Show()
					end
					Internal.managerHiddenFrames[element] = nil
				end
			end
		end
	end
	local dialog = Internal.dialog
	if dialog and dialog.mode ~= "standalone" and dialog.selection and dialog.HideLabelButton then
		updateEyeButton(dialog.HideLabelButton, dialog.selection.overlayHidden)
		dialog:Layout()
	end
end

local function restoreManagerExtraFrames(setAlphaToOne)
	for element, state in next, Internal.managerHiddenFrames do
		if element then
			local targetAlpha
			if setAlphaToOne then
				targetAlpha = 1
			elseif state and state.alpha ~= nil then
				targetAlpha = state.alpha
			end
			if targetAlpha and element.SetAlpha then
				element:SetAlpha(targetAlpha)
			end
			if state and state.shown and element.Show then
				element:Show()
			end
		end
		Internal.managerHiddenFrames[element] = nil
	end
end

-- Discover the shared button once. Each instance keeps ownership of its selections.
local function managerEyeState(button)
	local any = false
	for owner, provider in pairs(button.overlayProviders) do
		if owner.isEditing then
			local hidden, present = provider.state()
			if present and not hidden then return false, true end
			any = any or present
		end
	end
	return any, any
end

local function updateManagerEyeButton()
	local button = Internal.managerEyeButton
	if not button then return end
	local hidden, present = managerEyeState(button)
	button.allHidden = hidden
	button:SetShown(present)
	if present then updateEyeButton(button, hidden) end
end

local function anchorManagerControl(control, kind)
	local previous
	for _, child in ipairs({ EditModeManagerFrame:GetChildren() }) do
		if child._libEQOLPrivateManagerControl == kind
			and (not previous or child._libEQOLPrivateManagerSlot > previous._libEQOLPrivateManagerSlot)
		then
			previous = child
		end
	end
	control._libEQOLPrivateManagerControl = kind
	control._libEQOLPrivateManagerSlot = previous and previous._libEQOLPrivateManagerSlot + 1 or 1
	if kind == "anchor" then
		if previous then
			control:SetPoint("TOP", previous, "BOTTOM", 0, -4)
		else
			control:SetPoint("TOPLEFT", EditModeManagerFrame, "TOPLEFT", 6, -6)
		end

	else
		control:SetPoint("BOTTOMLEFT", previous or EditModeManagerFrame, "TOPLEFT", 0, 6)
		control:SetPoint("BOTTOMRIGHT", previous or EditModeManagerFrame, "TOPRIGHT", 0, 6)
	end
end

local function createManagerEyeButton()
	local close = EditModeManagerFrame.CloseButton
	local button = CreateFrame("Button", nil, UIParent)
	button.overlayProviders = {}
	button.hiddenFrames = {}
	button:SetSize(32, 32)
	button:SetFrameStrata(EditModeManagerFrame:GetFrameStrata())
	button:SetFrameLevel(EditModeManagerFrame:GetFrameLevel() + 1)
	if close then
		button:SetPoint("RIGHT", close, "LEFT", -4, 0)
	else
		button:SetPoint("TOPRIGHT", EditModeManagerFrame, "TOPRIGHT", -42, -6)
	end
	button:SetNormalTexture(LFG_EYE_TEXTURE)
	local tex = button:GetNormalTexture()
	if tex then
		setEyeFrame(tex, LFG_EYE_FRAME_OPEN)
	end
	button:SetHighlightTexture([[Interface\Buttons\ButtonHilight-Square]])
	local highlight = button:GetHighlightTexture()
	if highlight then
		highlight:SetAlpha(0)
	end
	button:SetScript("OnClick", function(self)
		local hidden, present = managerEyeState(self)
		if not present then return end
		for owner, provider in pairs(self.overlayProviders) do
			if owner.isEditing then provider.apply(not hidden) end
		end
		updateManagerEyeButton()
	end)
	button:SetScript("OnEnter", function(self)
		if not GameTooltip then
			return
		end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		local state = managerEyeState(self)
		local header, body = getManagerEyeTooltip(state)
		GameTooltip:SetText(header or "Toggle")
		if body then
			GameTooltip:AddLine(body, 1, 1, 1, true)
		end
		GameTooltip:Show()
	end)
	button:SetScript("OnLeave", GameTooltip_Hide)
	return button
end

local function ensureManagerEyeButton()
	if Internal.managerEyeButton or not EditModeManagerFrame then return end
	local event = "LibEQOL.GetManagerEyeButton"
	local request = {}
	EventRegistry:TriggerEvent(event, request)
	local button = request.button
	if not button then
		button = createManagerEyeButton()
		EventRegistry:RegisterCallback(event, function(self, result) result.button = self end, button)
	end
	button.overlayProviders[lib] = { state = areAllOverlayTogglesHidden, apply = setAllOverlayHidden }
	Internal.managerHiddenFrames = button.hiddenFrames
	Internal.managerEyeButton = button
	updateManagerEyeButton()
end

function Internal:UpdateAnchorModeButton()
	local button = self.managerAnchorModeButton
	if not button then return end
	local config = self.anchorModeConfig
	button:SetShown(lib.isEditing == true and config ~= nil)
	if not config then return end
	button.Label:SetText(config.label or config.title or "")
	button.Label:SetShown(not config.icon)
	button.Icon:SetTexture(config.icon)
	button.Icon:SetShown(config.icon ~= nil)
	local active = self:IsAnchorModeActive()
	button.Active:SetShown(active)
	button.Label:SetTextColor(active and 1 or 0.4, active and 0.82 or 0.85, active and 0 or 1)
	button.Icon:SetVertexColor(1, active and .82 or 1, active and .25 or 1)
	button:SetEnabled(not ((_G.UnitAffectingCombat and _G.UnitAffectingCombat("player")) or isInCombat()))
end

function Internal:EnsureAnchorModeButton()
	if self.managerAnchorModeButton or not EditModeManagerFrame or not self.anchorModeConfig then return end
	local button = CreateFrame("Button", nil, EditModeManagerFrame)
	button:SetSize(32, 32)
	button:SetFrameStrata(EditModeManagerFrame:GetFrameStrata())
	button:SetFrameLevel(EditModeManagerFrame:GetFrameLevel() + 1)
	anchorManagerControl(button, "anchor")
	local roundMask = button:CreateMaskTexture(nil, "BACKGROUND")
	roundMask:SetAllPoints()
	roundMask:SetTexture([[Interface\CharacterFrame\TempPortraitAlphaMask]], "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
	local background = button:CreateTexture(nil, "BACKGROUND", nil, -1)
	background:SetAllPoints()
	background:SetColorTexture(.045, .045, .05, 1)
	background:AddMaskTexture(roundMask)
	button.Background = background
	local icon = button:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("CENTER")
	icon:SetSize(28, 28)
	button.Icon = icon
	local label = button:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	label:SetPoint("CENTER")
	label:SetWidth(30)
	button.Label = label
	local active = button:CreateTexture(nil, "BACKGROUND")
	active:SetAllPoints()
	active:SetColorTexture(1, 0.82, 0, 0.22)
	active:AddMaskTexture(roundMask)
	button.Active = active
	button:SetHighlightTexture([[Interface\Buttons\WHITE8x8]])
	local highlight = button:GetHighlightTexture()
	highlight:SetAllPoints()
	highlight:SetVertexColor(1, 1, 1, .16)
	highlight:AddMaskTexture(roundMask)
	button:SetScript("OnClick", function()
		if isInCombat() then return end
		local config = Internal.anchorModeConfig
		if config and type(config.toggle) == "function" then config.toggle() end
		Internal:UpdateAnchorModeButton()
	end)
	button:SetScript("OnEnter", function(widget)
		local config = Internal.anchorModeConfig
		if not config or not GameTooltip then return end
		GameTooltip:SetOwner(widget, "ANCHOR_RIGHT")
		GameTooltip:SetText(config.title or config.label or "")
		if config.tooltip then GameTooltip:AddLine(config.tooltip, 1, 1, 1, true) end
		GameTooltip:Show()
	end)
	button:SetScript("OnLeave", GameTooltip_Hide)
	self.managerAnchorModeButton = button
	self:UpdateAnchorModeButton()
end

-- Manager toggle panel -----------------------------------------------------------
local function ensureManagerCategory(id, label, sort)
	if not label or label == "" then
		label = id
	end
	if not label or label == "" then
		label = DEFAULT_MANAGER_TOGGLE_CATEGORY_LABEL
	end
	id = normalizeManagerCategoryId(id, label)
	local spec = State.managerCategorySpecs[id]
	if not spec then
		spec = {
			id = id,
			label = label,
		}
		State.managerCategorySpecs[id] = spec
		table.insert(State.managerCategoryOrder, id)
	end
	spec.label = label
	if sort ~= nil then
		spec.sort = sort
	end
	return id, spec
end

local function getManagerCategoryById(id)
	if id and id ~= "" then
		local spec = State.managerCategorySpecs[id]
		if spec then
			return id, spec
		end
	end
	return nil
end

local function resolveManagerToggleCategory(data)
	if not data then
		return ensureManagerCategory(DEFAULT_MANAGER_TOGGLE_CATEGORY_ID, DEFAULT_MANAGER_TOGGLE_CATEGORY_LABEL)
	end
	local category = data.category or data.categoryId or data.categoryName
	if type(category) == "table" then
		local label = category.label or category.name or category.id
		local id = category.id or category.name or category.label
		local sort = category.sort
		if id and (not label or label == "") then
			local existingId, existingSpec = getManagerCategoryById(id)
			if existingSpec then
				return existingId, existingSpec
			end
		end
		return ensureManagerCategory(id, label, sort)
	end
	if type(category) == "string" then
		local existingId, existingSpec = getManagerCategoryById(category)
		if existingSpec then
			return existingId, existingSpec
		end
		return ensureManagerCategory(nil, category)
	end
	return ensureManagerCategory(DEFAULT_MANAGER_TOGGLE_CATEGORY_ID, DEFAULT_MANAGER_TOGGLE_CATEGORY_LABEL)
end

local function getManagerToggleSort(categorySpec)
	if not categorySpec then
		return nil
	end
	local sort = categorySpec.sort
	if type(sort) == "string" then
		local key = sort:lower()
		if key == "label" then
			return function(a, b)
				local al = (a.label or ""):lower()
				local bl = (b.label or ""):lower()
				if al == bl then
					return (a.order or 0) < (b.order or 0)
				end
				return al < bl
			end
		end
	elseif type(sort) == "function" then
		return function(a, b)
			local ok, result = pcall(sort, a, b)
			if ok and result ~= nil then
				return result and true or false
			end
			return (a.order or 0) < (b.order or 0)
		end
	end
	return nil
end

local function resolveManagerToggleFrames(data)
	if not data then
		return nil
	end
	local frames = data.frames or data.frame
	if type(frames) == "function" then
		local ok, result = pcall(frames)
		if ok then
			frames = result
		else
			frames = nil
		end
	end
	if frames == nil then
		return nil
	end
	if type(frames) == "string" or (type(frames) == "table" and (frames.GetObjectType or frames.IsObjectType)) then
		frames = { frames }
	end
	if type(frames) ~= "table" then
		return nil
	end

	local resolved = {}
	for _, entry in ipairs(frames) do
		local frame = resolveFrame(entry)
		if frame then
			resolved[#resolved + 1] = frame
		end
	end
	if #resolved == 0 then
		for _, entry in pairs(frames) do
			local frame = resolveFrame(entry)
			if frame then
				resolved[#resolved + 1] = frame
			end
		end
	end
	if #resolved == 0 then
		return nil
	end
	return resolved
end

local function getManagerToggleValue(data)
	if not data then
		return true
	end
	if data.get then
		local ok, value = pcall(data.get, lib.activeLayoutName, lib:GetActiveLayoutIndex())
		if ok and value ~= nil then
			return not not value
		end
	end
	local stored = State.managerToggleState[data.id]
	if stored ~= nil then
		return stored
	end
	local frames = resolveManagerToggleFrames(data)
	if frames and frames[1] and frames[1].IsShown then
		return frames[1]:IsShown() and true or false
	end
	if data.default ~= nil then
		return not not data.default
	end
	return true
end

local function applyManagerToggleValue(data, value)
	if not data then
		return false
	end
	if isInCombat() and not data.allowInCombat then
		return false
	end
	local layoutName = lib.activeLayoutName
	local layoutIndex = lib:GetActiveLayoutIndex()
	if data.set then
		local ok, result = pcall(data.set, layoutName, value, layoutIndex)
		if not ok or result == false then
			return false
		end
	else
		local frames = resolveManagerToggleFrames(data)
		if frames then
			for _, frame in ipairs(frames) do
				if frame then
					if frame.SetShown then
						frame:SetShown(value)
					elseif value and frame.Show then
						frame:Show()
					elseif (not value) and frame.Hide then
						frame:Hide()
					end
				end
			end
		end
	end
	if State.managerToggleSpecs[data.id] == data then
		State.managerToggleState[data.id] = not not value
	end
	return true
end

Internal.managerSelections = State.selectionRegistry
Internal.resolveToggleFrames = resolveManagerToggleFrames
Internal.getToggle = getManagerToggleValue
Internal.applyToggle = applyManagerToggleValue

local function createManagerToggleButton(parent)
	local button = CreateFrame("Frame", nil, parent, "EditModeManagerSettingCheckButtonTemplate")
	button.fixedHeight = DEFAULT_MANAGER_TOGGLE_ROW_HEIGHT
	button:SetHeight(DEFAULT_MANAGER_TOGGLE_ROW_HEIGHT)
	function button:ApplyLayout()
		if self.EditModeManagerSettingCheckButton_OnLoad then
			self:EditModeManagerSettingCheckButton_OnLoad()
			return
		end
		local width = self:GetWidth() or 0
		if width < 1 or not self.Label then
			return
		end
		local offset = select(4, self.Label:GetPoint(1)) or 0
		local labelWidth = width - (self.Button:GetWidth() or 0) - offset
		if labelWidth < 1 then
			labelWidth = 1
		end
		self.Label:SetWidth(labelWidth)
	end
	-- Use the selection's visual feedback without opening its instructional tooltip.
	function button:ClearFrameHighlight()
		local targets = self.highlightedSelections
		if not targets then return end
		for selection in pairs(targets) do
			selection:ShowEditInstructions(false)
			targets[selection] = nil
		end
	end
	button:SetMouseOverCallback(function(hovered)
		button:ClearFrameHighlight()
		if not hovered or not button.data or not button:ShouldEnable() then return end
		local provider = button.provider
		if provider.managerRows[button.data.id] ~= button.data then return end
		local frames = provider.resolveToggleFrames(button.data)
		if not frames then return end
		for _, frame in ipairs(frames) do
			local selection = provider.managerSelections[frame]
			if selection and selection.ShowEditInstructions and selection:IsVisible() and not selection.overlayHidden then
				button.highlightedSelections = button.highlightedSelections or {}
				button.highlightedSelections[selection] = true
				selection:ShowEditInstructions(true)
			end
		end
	end)
	button:HookScript("OnHide", button.ClearFrameHighlight)
	function button:OnCheckButtonClick()
		if not self.data then
			return
		end
		local value = self.Button:GetChecked() and true or false
		if not self.provider or self.provider.managerRows[self.data.id] ~= self.data then return end
		if not self.provider.applyToggle(self.data, value) then
			self.Button:SetChecked(self.provider.getToggle(self.data))
			return
		end
		if Internal.RefreshManagerTogglePanel then
			Internal:RefreshManagerTogglePanel()
		end
	end
	function button:ShouldEnable()
		return not self.data or self.provider:IsManagerToggleEnabled(self.data)
	end
	return button
end

-- Only the host builds the panel. Other embeds keep their own settings and callbacks.
function Internal:JoinManagerMenu()
	if self.managerMenu then return end
	local event = "LibEQOL.GetManagerMenu"
	local request = {}
	EventRegistry:TriggerEvent(event, request)
	local menu = request.menu
	if not menu then
		menu = { providers = {}, host = self }
		EventRegistry:RegisterCallback(event, function(shared, result) result.menu = shared end, menu)
	end
	self.managerMenu = menu
	self.managerMenuIndex = #menu.providers + 1
	menu.providers[self.managerMenuIndex] = self
	self.managerRows = State.managerToggleSpecs
	self.managerOrder = State.managerToggleOrder
	if #menu.providers > 1 and not menu.host.managerTogglePanelConfig then
		menu.host.managerTogglePanelConfig = {}
		menu.host.managerTogglePanelConfigurationDirty = true
	end
end

function Internal:HasManagerToggles()
	if not self.managerMenu then return #State.managerToggleOrder > 0 end
	for _, provider in ipairs(self.managerMenu.providers) do
		if #provider.managerOrder > 0 then return true end
	end
	return false
end

function Internal:UpdateManagerMenuButton()
	local button = self.managerMenuButton
	if not button then
		return
	end
	local config = self.managerTogglePanelConfig
	button:SetShown(config ~= nil and self.managerMenu and self.managerMenu.host == self and self:HasManagerToggles())
	if not config then
		return
	end
	if config.menuIconTexture then
		button.Icon:SetTexture(config.menuIconTexture)
		button.Icon:SetTexCoord(0, 1, 0, 1)
		button.Icon:SetSize(32, 32)
	else
		button.Icon:SetAtlas("Gamepad_Ltr_Menu_32", true)
	end
	button.Icon:SetVertexColor(1, self.managerTogglePanelOpen and 0.82 or 1, self.managerTogglePanelOpen and 0 or 1)
end

function Internal:EnsureManagerMenuButton()
	if self.managerMenuButton or not EditModeManagerFrame or not self.managerTogglePanelConfig or not self.managerMenu then
		return
	end
	local button = CreateFrame("Button", nil, EditModeManagerFrame)
	self.managerMenuButton = button
	button.ignoreInLayout = true
	button:SetSize(32, 32)
	if EditModeManagerFrame.CloseButton then
		button:SetPoint("RIGHT", EditModeManagerFrame.CloseButton, "LEFT", -40, 0)
	else
		button:SetPoint("TOPRIGHT", EditModeManagerFrame, "TOPRIGHT", -78, -6)
	end
	button.Icon = button:CreateTexture(nil, "ARTWORK")
	button.Icon:SetPoint("CENTER")
	button:SetHighlightTexture([[Interface\Buttons\ButtonHilight-Square]])
	button:SetScript("OnClick", function()
		self.managerTogglePanelOpen = not self.managerTogglePanelOpen
		self.managerTogglePanelConfigurationDirty = true
		self:RefreshManagerTogglePanel()
	end)
	button:SetScript("OnEnter", function(widget)
		local config = self.managerTogglePanelConfig
		if config and GameTooltip then
			GameTooltip:SetOwner(widget, "ANCHOR_RIGHT")
			GameTooltip:SetText(config.menuTitle or config.title or "Frame visibility")
			if config.menuDescription then
				GameTooltip:AddLine(config.menuDescription, 1, 1, 1, true)
			end
			GameTooltip:Show()
		end
	end)
	button:SetScript("OnLeave", GameTooltip_Hide)
	self:UpdateManagerMenuButton()
end

function Internal:IsManagerToggleEnabled(data)
	if not data then
		return true
	end
	if isInCombat() and not data.allowInCombat then
		return false
	end
	local layoutName = lib.activeLayoutName
	local layoutIndex = lib:GetActiveLayoutIndex()
	if data.isEnabled then
		local ok, result = pcall(data.isEnabled, layoutName, layoutIndex)
		if ok then
			return result ~= false
		end
	elseif data.disabled then
		local ok, result = pcall(data.disabled, layoutName, layoutIndex)
		if ok then
			return result ~= true
		end
	end
	return true
end

function Internal:ApplyAllManagerToggles(value)
	-- A setter may remove another row or change its enabled state.
	local pending = {}
	for _, provider in ipairs(self.managerMenu.providers) do
		for _, id in ipairs(provider.managerOrder) do
			local data = provider.managerRows[id]
			if data and (not self.managerMatches or self.managerMatches[data]) then pending[#pending + 1] = { provider = provider, data = data } end
		end
	end
	for _, entry in ipairs(pending) do
		local provider, data = entry.provider, entry.data
		if provider.managerRows[data.id] == data and provider:IsManagerToggleEnabled(data)
			and provider.managerRows[data.id] == data then
			provider.applyToggle(data, value)
		end
	end
	self:RefreshManagerTogglePanel()
end

local function getManagerToggleExpanderLabel(expanded)
	if expanded then
		return HUD_EDIT_MODE_COLLAPSE_OPTIONS or "Collapse options"
	end
	return HUD_EDIT_MODE_EXPAND_OPTIONS or "Expand options"
end

local function ensureManagerTogglePanel()
	if Internal.managerTogglePanel or not EditModeManagerFrame then
		return Internal.managerTogglePanel
	end

	local panel = CreateFrame("Frame", nil, EditModeManagerFrame)
	panel.ignoreInLayout = true
	local function setDefaultPosition()
		panel:SetWidth(EditModeManagerFrame:GetWidth())
		panel:SetPoint("TOPLEFT", EditModeManagerFrame, "TOPRIGHT", 8, 0)
	end
	panel:SetClampedToScreen(true)
	setDefaultPosition()
	panel:SetHeight(1)
	panel:EnableMouse(true)
	panel:SetFrameStrata(EditModeManagerFrame:GetFrameStrata())
	panel:SetFrameLevel(EditModeManagerFrame:GetFrameLevel())
	panel:Hide()

	local border = CreateFrame("Frame", nil, panel, "DialogBorderTranslucentTemplate")
	border.ignoreInLayout = true

	local scroll = CreateFrame("ScrollFrame", nil, panel, "ScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", panel, "TOPLEFT", MANAGER_TOGGLE_PANEL_PADDING, -MANAGER_TOGGLE_PANEL_PADDING)
	scroll:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -(MANAGER_TOGGLE_PANEL_PADDING + 6), -MANAGER_TOGGLE_PANEL_PADDING)
	scroll:SetHeight(1)
	scroll:EnableMouseWheel(true)
	if scroll.ScrollBar and scroll.ScrollBar.SetHideIfUnscrollable then
		scroll.ScrollBar:SetHideIfUnscrollable(true)
	end
	FixScrollBarInside(scroll)

	local list = CreateFrame("Frame", nil, scroll, "VerticalLayoutFrame")
	list:SetWidth(1)
	list.spacing = MANAGER_TOGGLE_CATEGORY_SPACING
	scroll:SetScrollChild(list)

	local expander = CreateFrame("Frame", nil, panel, "ResizeLayoutFrame")
	expander.ignoreInLayout = true
	expander:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", MANAGER_TOGGLE_PANEL_PADDING, MANAGER_TOGGLE_PANEL_PADDING)
	expander:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -MANAGER_TOGGLE_PANEL_PADDING, MANAGER_TOGGLE_PANEL_PADDING)
	expander:SetHeight(MANAGER_TOGGLE_EXPANDER_HEIGHT)
	expander:EnableMouse(true)

	local divider = expander:CreateTexture(nil, "ARTWORK")
	divider:SetTexture([[Interface\FriendsFrame\UI-FriendsFrame-OnlineDivider]])
	divider:SetPoint("TOPLEFT", expander, "TOPLEFT", 0, 0)
	divider:SetPoint("TOPRIGHT", expander, "TOPRIGHT", 0, 0)
	divider:SetHeight(16)
	expander.Divider = divider

	local label = expander:CreateFontString(nil, "ARTWORK", "GameFontHighlightMedium")
	label:SetPoint("TOP", divider, "BOTTOM", 0, 4)
	expander.Label = label

	expander:SetScript("OnMouseUp", function()
		panel:ToggleExpandedState()
	end)

	panel.Scroll = scroll
	panel.List = list
	panel.Expander = expander
	panel.padding = MANAGER_TOGGLE_PANEL_PADDING
	panel.maxHeight = Internal.managerToggleMaxHeight or DEFAULT_MANAGER_TOGGLE_MAX_HEIGHT
	panel.expanderHeight = MANAGER_TOGGLE_EXPANDER_HEIGHT
	panel.expanderSpacing = MANAGER_TOGGLE_EXPANDER_SPACING
	panel.expanded = Internal.managerToggleExpanded ~= false

	function panel:ApplyScrollLimit()
		local isExpanded = self.expanded ~= false
		scroll:SetShown(isExpanded)
		local targetHeight = 0
		local needsScroll = false

		if isExpanded then
			if scroll.UpdateScrollChildRect then
				scroll:UpdateScrollChildRect()
			end
			if list.Layout then
				list:Layout()
			end

			local contentHeight = list:GetHeight() or 1
			targetHeight = contentHeight
			local maxHeight = self.maxHeight
			if maxHeight and contentHeight > maxHeight then
				targetHeight = maxHeight
				needsScroll = true
			end
			if targetHeight < 1 then
				targetHeight = 1
			end
		end

		if scroll._eqolLastHeight ~= targetHeight then
			scroll._eqolLastHeight = targetHeight
			scroll:SetHeight(targetHeight)
			scroll.fixedHeight = targetHeight
		end

		local panelHeight = self.expanderHeight + (self.padding * 2) + (self.headerHeight or 0)
		if isExpanded then
			panelHeight = panelHeight + targetHeight + self.expanderSpacing
		end
		if panel._eqolLastHeight ~= panelHeight then
			panel._eqolLastHeight = panelHeight
			panel:SetHeight(panelHeight)
		end

		if scroll.ScrollBar and scroll.ScrollBar.SetShown then
			scroll.ScrollBar:SetShown(isExpanded and needsScroll)
		end

		if isExpanded and scroll.UpdateScrollChildRect then
			scroll:UpdateScrollChildRect()
		end

		if isExpanded then
			UpdateScrollChildWidthFor(scroll, list)
			if Internal.UpdateManagerToggleLayout then
				Internal:UpdateManagerToggleLayout()
			end
		end

		if (not isExpanded) or not needsScroll then
			scroll:SetVerticalScroll(0)
		else
			local maxScroll = scroll:GetVerticalScrollRange()
			scroll:SetVerticalScroll(math.min(scroll:GetVerticalScroll(), maxScroll))
		end
	end

	function panel:ApplyConfiguration()
		local config = Internal.managerTogglePanelConfig
		if not self.CustomHeader and not config then
			return
		end
		if not self.CustomHeader then
			local header = CreateFrame("Frame", nil, self)
			self.CustomHeader = header
			header:SetPoint("TOPLEFT", self, "TOPLEFT", self.padding, -self.padding)
			header:SetPoint("TOPRIGHT", self, "TOPRIGHT", -self.padding, -self.padding)
			header:SetHeight(26)
			header.Title = header:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
			header.Title:SetPoint("LEFT", 4, 0)
			header.Title:SetJustifyH("LEFT")
			local search = CreateFrame("EditBox", nil, header, "SearchBoxTemplate")
			panel.Search = search
			search:SetSize(180, 22)
			search:SetPoint("RIGHT", -4, 0)
			search:SetAutoFocus(false)
			header.Title:SetPoint("RIGHT", search, "LEFT", -16, 0)
			local onTextChanged = search:GetScript("OnTextChanged")
			search:SetScript("OnTextChanged", function(box, userInput)
				if onTextChanged then onTextChanged(box, userInput) end
				local query = strlower(strtrim(search:GetText()))
				if query == "" then query = nil end
				if query == panel.query then return end
				panel.query = query
				if not panel:IsShown() then return end
				panel.Scroll:SetVerticalScroll(0)
				if query and not panel.expanded then panel:SetExpandedState(true) end
				Internal:RefreshManagerTogglePanel()
			end)
			search:SetScript("OnEscapePressed", function()
				search:SetText("")
				search:ClearFocus()
			end)
			panel:HookScript("OnHide", function()
				panel.query = nil
				search:ClearFocus()
				if search:GetText() ~= "" then search:SetText("") end
			end)
			header:EnableMouse(true)
			header:RegisterForDrag("LeftButton")
			header:SetScript("OnDragStart", function()
				local current = Internal.managerTogglePanelConfig
				if not isInCombat() and current and current.setPosition then
					self.managerConfigDragging = {
						config = current,
						width = self:GetWidth(),
						points = { { self:GetPoint(1) }, { self:GetPoint(2) } },
					}
					self:SetWidth(self.managerConfigDragging.width)
					self:StartMoving()
				end
			end)
			self.CancelConfigurationDrag = function(movedPanel)
				local drag = movedPanel.managerConfigDragging
				if not drag then
					return
				end
				movedPanel.managerConfigDragging = nil
				movedPanel:StopMovingOrSizing()
				movedPanel:ClearAllPoints()
				movedPanel:SetWidth(drag.points[2][1] and 0 or drag.width)
				for _, point in ipairs(drag.points) do
					if point[1] then
						movedPanel:SetPoint(point[1], point[2], point[3], point[4], point[5])
					end
				end
			end
			self:HookScript("OnHide", self.CancelConfigurationDrag)
			header:SetScript("OnDragStop", function()
				local drag = self.managerConfigDragging
				if not drag then
					return
				end
				local current = Internal.managerTogglePanelConfig
				local x, y = self:GetLeft(), self:GetTop()
				local managerX, managerY = EditModeManagerFrame:GetRight(), EditModeManagerFrame:GetTop()
				if current ~= drag.config or isInCombat() or not (x and y and managerX and managerY) then
					self:CancelConfigurationDrag()
					return
				end
				self.managerConfigDragging = nil
				self:StopMovingOrSizing()
				self:ClearAllPoints()
				self:SetWidth(drag.width)
				self:SetPoint("TOPLEFT", EditModeManagerFrame, "TOPRIGHT", x - managerX, y - managerY)
				self.positionConfigured = true
				securecallfunction(current.setPosition, "TOPLEFT", "TOPRIGHT", x - managerX, y - managerY)
			end)
			self:SetMovable(true)

			local actions = CreateFrame("Frame", nil, header)
			header.Actions = actions
			actions:SetHeight(22)
			actions:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -2)
			actions:SetPoint("TOPRIGHT", header, "BOTTOMRIGHT", 0, -2)
			actions.ShowAll = CreateFrame("Button", nil, actions, "UIPanelButtonTemplate")
			actions.ShowAll:SetPoint("TOPLEFT")
			actions.ShowAll:SetPoint("BOTTOMRIGHT", actions, "BOTTOM", -3, 0)
			actions.ShowAll:SetScript("OnClick", function() Internal:ApplyAllManagerToggles(true) end)
			actions.HideAll = CreateFrame("Button", nil, actions, "UIPanelButtonTemplate")
			actions.HideAll:SetPoint("TOPLEFT", actions, "TOP", 3, 0)
			actions.HideAll:SetPoint("BOTTOMRIGHT")
			actions.HideAll:SetScript("OnClick", function() Internal:ApplyAllManagerToggles(false) end)
		end
		local header = self.CustomHeader
		header:SetShown(config ~= nil)
		self.headerHeight = config and 54 or 0
		scroll:ClearAllPoints()
		scroll:SetPoint("TOPLEFT", self, "TOPLEFT", self.padding, -self.padding - self.headerHeight)
		scroll:SetPoint("TOPRIGHT", self, "TOPRIGHT", -(self.padding + 6), -self.padding - self.headerHeight)
		local position
		if config then
			header.Title:SetText(config.title or "Edit Mode frames")
			header.Actions.ShowAll:SetText(config.showAll or "Show all")
			header.Actions.HideAll:SetText(config.hideAll or "Hide all")
			if config.getPosition then
				local ok, result = pcall(config.getPosition)
				if ok and type(result) == "table" and result.point then
					position = result
				end
			end
		end
		if self.managerConfigDragging then
			return
		end
		local changedOwner = self.positionConfigOwner ~= config
		self.positionConfigOwner = config
		if position then
			local width = self:GetWidth()
			self:ClearAllPoints()
			self:SetWidth(width > 1 and width or EditModeManagerFrame:GetWidth())
			self:SetPoint(position.point, EditModeManagerFrame, position.relativePoint or position.point, position.x or 0, position.y or 0)
			self.positionConfigured = true
		elseif self.positionConfigured and (changedOwner or (config and config.getPosition)) then
			self:ClearAllPoints()
			setDefaultPosition()
			self.positionConfigured = nil
		end
	end

	function panel:SetExpandedState(expanded)
		local wasExpanded = self.expanded ~= false
		self.expanded = not not expanded
		Internal.managerToggleExpanded = self.expanded
		self.Expander.Label:SetText(getManagerToggleExpanderLabel(self.expanded))
		self:ApplyScrollLimit()
		if self.expanded and not wasExpanded and C_Timer and C_Timer.After then
			C_Timer.After(0, function()
				if self and self.expanded and self.ApplyScrollLimit and self:IsShown() then
					self:ApplyScrollLimit()
				end
			end)
		end
	end

	function panel:ToggleExpandedState()
		self:SetExpandedState(not self.expanded)
	end

	panel:SetExpandedState(panel.expanded)

	panel.sharedMenu = true
	Internal.managerTogglePanel = panel
	return panel
end

local function createManagerToggleCategoryBlock(parent)
	local block = CreateFrame("Frame", nil, parent, "VerticalLayoutFrame")
	block.spacing = MANAGER_TOGGLE_SECTION_SPACING

	local title = CreateFrame("Frame", nil, block)
	title:SetHeight(24)
	title.layoutIndex = 1
	title.Text = title:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	title.Text:SetPoint("TOPLEFT", 4, 0)
	title.Text:SetPoint("TOPRIGHT", -4, 0)
	title.Text:SetHeight(24)
	title.Text:SetJustifyH("LEFT")
	title.Category = title:CreateFontString(nil, "ARTWORK", "GameFontHighlightMedium")
	title.Category:SetPoint("TOPLEFT", title.Text, "BOTTOMLEFT")
	title.Category:SetPoint("TOPRIGHT", title.Text, "BOTTOMRIGHT")
	title.Category:SetHeight(22)
	title.Category:SetJustifyH("LEFT")
	block.Title = title

	local container = CreateFrame("Frame", nil, block, "GridLayoutFrame")
	container.layoutIndex = 2
	container.childXPadding = MANAGER_TOGGLE_COLUMN_SPACING
	container.childYPadding = DEFAULT_SETTINGS_SPACING
	container.isHorizontal = true
	container.stride = 2
	container.layoutFramesGoingRight = true
	container.layoutFramesGoingUp = false
	container.alwaysUpdateLayout = true
	block.Container = container

	return block
end

function Internal:UpdateManagerToggleLayout()
	local panel = self.managerTogglePanel
	if not panel then
		return
	end
	local list = panel.List
	local width = list and list._eqolLastWidth or nil
	if not width or width < 1 then
		return
	end
	local columnWidth = math.floor((width - MANAGER_TOGGLE_COLUMN_SPACING) / 2)
	if columnWidth < 1 then
		columnWidth = width
	end
	local blocks = self.managerToggleCategoryBlocks
	if not blocks then
		return
	end
	for _, block in pairs(blocks) do
		if block:IsShown() then
			block:SetWidth(width)
			if block.Title then
				block.Title:SetWidth(width)
			end
			local container = block.Container
			if container then
				container:SetWidth(width)
				container.childXPadding = MANAGER_TOGGLE_COLUMN_SPACING
				for _, row in ipairs({ container:GetChildren() }) do
					if row and row.SetWidth then
						row.fixedWidth = columnWidth
						row:SetWidth(columnWidth)
						if row.ApplyLayout then
							row:ApplyLayout()
						end
					end
				end
				if container.Layout then
					container:Layout()
				end
			end
			if block.Layout then
				block:Layout()
			end
		end
	end
end

local function retireManagerToggleRow(row)
	row:Hide()
	row.ignoreInLayout = true
	row.layoutIndex = nil
	row.data = nil
end

function Internal:RefreshManagerTogglePanel()
	self.managerToggleRefreshPending = nil
	if not self.managerMenu then
		if #State.managerToggleOrder == 0 then return end
		self:JoinManagerMenu()
	end
	if self.managerMenu.host ~= self then return self.managerMenu.host:RefreshManagerTogglePanel() end
	self:EnsureManagerMenuButton()
	self:UpdateManagerMenuButton()
	if self.managerTogglePanel and not self.managerTogglePanel.sharedMenu then
		self.managerTogglePanel:Hide()
		for _, row in pairs(self.managerToggleButtons or {}) do
			retireManagerToggleRow(row)
		end
		self.managerTogglePanel = nil
		self.managerToggleButtons = nil
		self.managerToggleCategoryBlocks = nil
		self.managerTogglePanelConfigurationDirty = true
	end
	local panel
	if not self:HasManagerToggles() then
		panel = self.managerTogglePanel
	elseif self.managerTogglePanelConfig and not self.managerTogglePanelOpen then
		if self.managerTogglePanel then
			self.managerTogglePanel:Hide()
		end
		return
	elseif EditModeManagerFrame and EditModeManagerFrame:IsShown() then
		panel = ensureManagerTogglePanel()
	end
	if not panel then
		return
	end

	local list = panel.List
	local buttons = Internal.managerToggleButtons or {}
	local blocks = Internal.managerToggleCategoryBlocks or {}
	Internal.managerToggleButtons = buttons
	Internal.managerToggleCategoryBlocks = blocks

	local orderedCategories = self:ManagerCategories()
	local grouped = #orderedCategories > 0 and orderedCategories[1].addon ~= orderedCategories[#orderedCategories].addon
	self.managerMatches = nil
	if panel.query then
		self.managerMatches = self:FilterManagerCategories(orderedCategories, panel.query)
	end
	local empty = #orderedCategories == 0
	local previousAddon

	local usedButtons = {}
	local usedBlocks = {}
	local blockIndex = 0
	for _, category in ipairs(orderedCategories) do
		blockIndex = blockIndex + 1
		local block = blocks[category.id]
		if not block then
			block = createManagerToggleCategoryBlock(list)
			blocks[category.id] = block
		end
		block.layoutIndex = blockIndex
		block.ignoreInLayout = nil
		block:Show()

		local title = block.Title
		local first = previousAddon ~= category.addon
		local heading = grouped and first
		local subtitle = heading and not category.default
		title.Text:SetText(heading and category.addon or category.spec.label)
		if title.Category then
			title.Text:SetFontObject((heading or not grouped) and "GameFontNormalLarge" or "GameFontHighlightMedium")
			title.Category:SetShown(subtitle)
			if subtitle then title.Category:SetText(category.spec.label) end
			title:SetHeight(subtitle and 46 or 24)
		end
		previousAddon = category.addon

		local container = block.Container
		if container then
			local sorter = getManagerToggleSort(category.spec)
			if sorter then
				table.sort(category.entries, sorter)
			end
			local rowIndex = 0
			for _, entry in ipairs(category.entries) do
				rowIndex = rowIndex + 1
				local row = buttons[entry.key]
				if not row then
					row = createManagerToggleButton(container)
					buttons[entry.key] = row
				elseif row:GetParent() ~= container then
					row:SetParent(container)
				end
				if row.data and row.data ~= entry.data then row:ClearFrameHighlight() end
				row.provider = category.provider
				row.data = entry.data
				row.layoutIndex = rowIndex
				row.ignoreInLayout = nil
				row.Label:SetText(entry.label)
				row.Button:SetChecked(category.provider.getToggle(entry.data))
				row:Show()
				if row.EditModeCheckButton_OnShow then
					row:EditModeCheckButton_OnShow()
				end
				usedButtons[entry.key] = true
			end
			if container.Layout then
				container:Layout()
			end
		end
		if block.Layout then
			block:Layout()
		end
		usedBlocks[category.id] = true
	end

	for id, row in pairs(buttons) do
		if not usedButtons[id] then
			retireManagerToggleRow(row)
		end
	end

	for id, block in pairs(blocks) do
		if not usedBlocks[id] then
			block:Hide()
			block.ignoreInLayout = true
			block.layoutIndex = nil
		end
	end

	local showPanel = blockIndex > 0 or (panel.query and self:HasManagerToggles()) or false
	if showPanel then
		if self.managerTogglePanelConfigurationDirty then
			if panel.ApplyConfiguration and not panel.managerConfigDragging then
				self.managerTogglePanelConfigurationDirty = nil
				panel:ApplyConfiguration()
			end
		end
		if panel.CustomHeader and self.managerTogglePanelConfig then
			local config = self.managerTogglePanelConfig
			panel.CustomHeader.Actions.ShowAll:SetEnabled(not empty)
			panel.CustomHeader.Actions.HideAll:SetEnabled(not empty)
			panel.CustomHeader.Title:SetText((empty and BROWSE_NO_RESULTS) or (grouped and config.menuTitle) or config.title or "Edit Mode frames")
		end
		if list.Layout then
			list:Layout()
		end
		panel:ApplyScrollLimit()
	end
	panel:SetShown(showPanel)
end

function Internal:FilterManagerCategories(categories, query)
	local matches = {}
	local function contains(text) return strlower(text):find(query, 1, true) end
	for i = #categories, 1, -1 do
		local category = categories[i]
		local all = contains(category.addon) or contains(category.spec.label)
		local entries = category.entries
		local count = 0
		for _, entry in ipairs(entries) do
			if all or contains(entry.label) then
				count = count + 1
				entries[count] = entry
				matches[entry.data] = true
			end
		end
		for j = #entries, count + 1, -1 do entries[j] = nil end
		if count == 0 then table.remove(categories, i) end
	end
	return matches
end

function Internal:AppendManagerCategories(result, host)
	local categories = {}
	local order = {}
	for i, category in ipairs(State.managerCategoryOrder) do order[category] = i end
	local prefix = self == host and "" or ("\031" .. self.managerMenuIndex .. "\031")
	local config = self.managerTogglePanelConfig
	for index, id in ipairs(State.managerToggleOrder) do
		local data = State.managerToggleSpecs[id]
		if data then
			local name = data.addonName or (config and config.addonName)
			if type(name) ~= "string" or name == "" then name = self.managerAddonName end
			local categoryId, spec = resolveManagerToggleCategory(data)
			local key = prefix .. name .. "\031" .. categoryId
			local group = categories[key]
			if not group then
				group = { id = key, addon = name, spec = spec, entries = {}, order = order[categoryId] or index, provider = self,
					default = categoryId == "_default" }
				categories[key] = group
				result[#result + 1] = group
			end
			group.entries[#group.entries + 1] = {
				id = id, key = prefix .. id, data = data, label = data.label or data.name or id, order = index,
			}
		end
	end
end

function Internal:ManagerCategories()
	local result = {}
	if self.managerMenu then
		for _, provider in ipairs(self.managerMenu.providers) do provider:AppendManagerCategories(result, self) end
	else
		self:AppendManagerCategories(result, self)
	end
	table.sort(result, function(a, b)
		if a.addon ~= b.addon then return a.addon < b.addon end
		if a.default ~= b.default then return a.default end
		if a.provider ~= b.provider then return a.provider.managerMenuIndex < b.provider.managerMenuIndex end
		local left, right = tonumber(a.spec.order) or math.huge, tonumber(b.spec.order) or math.huge
		if left ~= right then return left < right end
		if a.provider.managerSortLabels and a.spec.label ~= b.spec.label then return a.spec.label < b.spec.label end
		return a.order < b.order
	end)
	return result
end

function Internal:RequestManagerToggleRefresh()
	if not self.managerMenu and #State.managerToggleOrder > 0 then self:JoinManagerMenu() end
	if self.managerMenu and self.managerMenu.host ~= self then return self.managerMenu.host:RequestManagerToggleRefresh() end
	if not EditModeManagerFrame then
		return
	end
	if not self.managerToggleShowHooked then
		self.managerToggleShowHooked = true
		EditModeManagerFrame:HookScript("OnShow", function()
			if not self._dialogInfrastructureReady then
				self:RequestManagerToggleRefresh()
			end
		end)
	end
	if not EditModeManagerFrame:IsShown() then
		return
	end
	if not (C_Timer and C_Timer.After) then
		self:RefreshManagerTogglePanel()
		return
	end
	if not self.managerToggleRefreshPending then
		local function refresh()
			if self.managerToggleRefreshPending == refresh then
				self:RefreshManagerTogglePanel()
			end
		end
		self.managerToggleRefreshPending = refresh
		C_Timer.After(0, refresh)
	end
end

local function snapshotLayoutNames(layoutInfo)
	if not (layoutInfo and layoutInfo.layouts) then
		return {}
	end
	local snapshot = {}
	for index, info in ipairs(layoutInfo.layouts) do
		if info and info.layoutName then
			snapshot[index] = info.layoutName
		end
	end
	return snapshot
end

-- Track deleted layout names so we can still surface them once the delete event fires.
local function recordDeletedLayouts(oldSnapshot, newSnapshot)
	if not oldSnapshot or #newSnapshot >= #oldSnapshot then
		return
	end
	local deletedIndex
	for i = 1, #oldSnapshot do
		if oldSnapshot[i] ~= newSnapshot[i] then
			deletedIndex = i
			break
		end
	end
	deletedIndex = deletedIndex or #oldSnapshot
	local deletedName = oldSnapshot[deletedIndex]
	if not deletedName then
		return
	end
	local uiIndex = deletedIndex + presetLayoutCount
	-- A refresh can shrink the list without a matching delete hook. Never let
	-- that stale name mask a later deletion at the same UI index.
	State.pendingDeletedLayouts[uiIndex] = deletedName
end

-- Prefer cached names so we can resolve deleted layouts before reloading from the API.
local function getCachedLayoutName(layoutIndex)
	if not layoutIndex then
		return nil
	end
	if layoutIndex > presetLayoutCount then
		local pending = State.pendingDeletedLayouts
		if pending and pending[layoutIndex] then
			return pending[layoutIndex]
		end
		local snapshot = Layout.snapshot
		local cached = snapshot and snapshot[layoutIndex - presetLayoutCount]
		if cached then
			return cached
		end
	end
	return layoutNames[layoutIndex]
end

function Layout:SyncLayouts(layoutInfo)
	self.snapshot = snapshotLayoutNames(layoutInfo)
	syncLayoutNameCache(self.snapshot)

	local index = layoutInfo.activeLayout
	local name = index and layoutNames[index]
	if not name then return false end
	local changed = index ~= self.index or name ~= self.name
	if changed then self.revision = self.revision + 1 end
	self.index, self.name = index, name
	lib.activeLayoutIndex = index
	lib.activeLayoutName = name
	return changed
end

local function updateActiveLayoutFromAPI()
	local layouts = C_EditMode_GetLayouts and C_EditMode_GetLayouts()
	if layouts and layouts.layouts then
		Layout:SyncLayouts(layouts)
	elseif not Layout.snapshot then
		Layout.snapshot = {}
		syncLayoutNameCache(Layout.snapshot)
	end
end

if Layout.snapshot and Layout.index then
	syncLayoutNameCache(Layout.snapshot)
	-- The old listener may already have published a new snapshot with a stale name.
	Layout.name = layoutNames[Layout.index] or Layout.name
	lib.activeLayoutName = Layout.name
else
	updateActiveLayoutFromAPI()
end

function Layout:HandleLayoutsChanged(layoutInfo)
	if self.legacy then self.legacyPublication = nil end
	if not (layoutInfo and layoutInfo.activeLayout and layoutInfo.layouts) then
		layoutInfo = C_EditMode_GetLayouts and C_EditMode_GetLayouts()
	end
	if not (layoutInfo and layoutInfo.activeLayout and layoutInfo.layouts) then return end

	-- Publish the new state before callbacks, keeping the previous names for diffs.
	local oldSnapshot = self.snapshot or {}
	local changed = self:SyncLayouts(layoutInfo)
	local revision = self.revision
	local newSnapshot = self.snapshot
	local didLayoutCountShrink = #newSnapshot < #oldSnapshot
	-- Blizzard shifts custom layout indices on delete, which makes unchanged names
	-- look like rename diffs across the remaining entries.
	if not didLayoutCountShrink then
		for index, newName in ipairs(newSnapshot) do
			local oldName = oldSnapshot[index]
			if oldName and newName and oldName ~= newName then
				local uiIndex = index + presetLayoutCount
				for _, callback in next, self:Subscribers("renamed") do
					securecallfunction(callback, oldName, newName, uiIndex)
				end
			end
		end
	end
	recordDeletedLayouts(oldSnapshot, newSnapshot)
	-- A callback can synchronously switch layouts. Do not replay a superseded change.
	if changed and revision == self.revision then
		lib:InvalidateContext("layout")
		for _, callback in next, self:Subscribers("changed") do
			if revision ~= self.revision then break end
			securecallfunction(callback, lib.activeLayoutName, lib.activeLayoutIndex)
		end
	end
end

function Layout:HandleSpecChanged()
	lib:InvalidateContext("spec")
	self:HandleLayoutsChanged()
	for _, callback in next, self:Subscribers("spec") do
		local specID = GetSpecialization and GetSpecialization()
		securecallfunction(callback, specID)
	end
end

function Layout:HandleLayoutDeleted(deletedLayoutIndex)
	local deletedName = getCachedLayoutName(deletedLayoutIndex)
	for _, callback in next, self:Subscribers("deleted") do
		securecallfunction(callback, deletedLayoutIndex, deletedName)
	end
	State.pendingDeletedLayouts[deletedLayoutIndex] = nil
end

function Layout:HandleLayoutAdded(addedLayoutIndex, activateNewLayout, isLayoutImported)
	local layoutType
	local layoutName
	if C_EditMode_GetLayouts then
		local info = C_EditMode_GetLayouts()
		local entry = info and info.layouts and info.layouts[addedLayoutIndex - presetLayoutCount]
		if entry and entry.layoutType then
			layoutType = entry.layoutType
		end
		layoutName = entry and entry.layoutName
	end
	layoutName = layoutName or layoutNames[addedLayoutIndex]
	for _, callback in next, self:Subscribers("added") do
		securecallfunction(callback, addedLayoutIndex, activateNewLayout, isLayoutImported, layoutType, layoutName)
	end

	-- Detect duplicates by serializing and comparing layout info
	if C_EditMode_GetLayouts and C_EditMode_ConvertLayoutInfoToString then
		local layoutInfo = C_EditMode_GetLayouts()
		if layoutInfo and layoutInfo.layouts then
			local customIndex = addedLayoutIndex - presetLayoutCount
			local newLayout = layoutInfo.layouts[customIndex]
			if newLayout then
				local newString = C_EditMode_ConvertLayoutInfoToString(newLayout)
				local newName = newLayout.layoutName or layoutName
				if newString and newString ~= "" then
					local dupes = {}
					for idx, info in ipairs(layoutInfo.layouts) do
						if idx ~= customIndex then
							local str = C_EditMode_ConvertLayoutInfoToString(info)
							if str == newString or (newName and info.layoutName == newName) then
								table.insert(dupes, idx + presetLayoutCount) -- convert to UI indices
							end
						end
					end
					if #dupes > 0 then
						for _, callback in next, self:Subscribers("duplicate") do
							securecallfunction(callback, addedLayoutIndex, dupes, isLayoutImported, layoutType, newName)
						end
					end
				end
			end
		end
	end
end

-- Editor context is independent of localized layout names and preset counts.
function lib:GetContextGeneration() return self.contextGeneration or 0 end

function lib:InvalidateContext(reason)
	if reason == "layout" and Layout.legacyPublication then
		Layout.legacyPublication = nil
		local running = EventRegistry.executingEvents
		if running and (running.EDIT_MODE_LAYOUTS_UPDATED or running["EditMode.SavedLayouts"]) then
			-- The old listener writes on every refresh, but only sometimes calls
			-- this method. Other addons can call it in the same dispatch. Check
			-- the immediate caller, not the current API data (which may lag).
			local caller = _G.debugstack and _G.debugstack(2, 1, 0)
			if not caller or (caller:find("LibEQOLEditMode.lua", 1, true) and caller:find("HandleLayoutsChanged", 1, true)) then return end
		end
	end
	self.contextGeneration = self:GetContextGeneration() + 1
	Internal._refreshQueued = nil
	Internal._refreshValuesQueued = nil
	Internal._refreshValueTargets = nil
	Internal.pendingDialogSettingsUpdate = nil
	Internal:CloseSettingsInteractions(false)
	Internal:CancelSelectionDrag()
	for _, callback in next, self.eventHandlersContext or {} do
		securecallfunction(callback, self.contextGeneration, reason)
	end
end

-- Settings interactions belong to their pooled row and editor generation.
function Internal:FindSettingsRow(control)
	while control do
		if control._eqolSettingsRow == self then return control end
		control = control.GetParent and control:GetParent()
	end
end

function Internal:CaptureSettingsRow(row)
	return { row = row, version = row._eqolSettingsVersion, setting = row.setting,
		generation = lib:GetContextGeneration() }
end

function Internal:IsSettingsRowCurrent(token, allowNewGeneration)
	return token and token.row._eqolSettingsRow == self and token.row._eqolSettingsVersion == token.version and token.row.setting == token.setting
		and (allowNewGeneration or token.generation == lib:GetContextGeneration())
end

function Internal:GetOwnedSettingsMenu()
	local manager = _G.Menu and _G.Menu.GetManager and _G.Menu.GetManager()
	local menu = manager and manager.GetOpenMenu and manager:GetOpenMenu()
	local owner = menu and menu.GetOwnerRegion and menu:GetOwnerRegion()
	local row = self:FindSettingsRow(owner)
	if row and row:IsShown() then return menu, owner end
end

function Internal:IsOwnedSettingsColorPicker(token)
	token = token or self.settingsColorOwner
	local picker = _G.ColorPickerFrame
	return token and picker and picker.GetExtraInfo and picker:GetExtraInfo() == token
end

function Internal:ShowSettingsColorPicker(row, info)
	local token = self:CaptureSettingsRow(row)
	self.settingsColorOwner = token
	info.extraInfo = token
	for _, key in ipairs({ "swatchFunc", "opacityFunc", "cancelFunc" }) do
		local callback = info[key]
		if callback then
			info[key] = function(...)
				if Internal.settingsColorOwner == token and Internal:IsSettingsRowCurrent(token) and Internal:IsOwnedSettingsColorPicker(token) then return callback(...) end
			end
		end
	end
	_G.ColorPickerFrame:SetupColorPickerAndShow(info)
end

function Internal:CloseSettingsInteractions(commit, onlyRow)
	if self.settingsInteractionsClosing then return end
	self.settingsInteractionsClosing = true
	local ok, err = pcall(self.CloseSettingsInteractionsForRows, self, commit, onlyRow)
	self.settingsInputDiscarding = nil
	self.settingsInteractionsClosing = nil
	if not ok then error(err) end
end

function Internal:ScheduleSettingsMouseCleanup()
	if self.settingsMouseCleanupScheduled or not (C_Timer and C_Timer.After) then
		return
	end
	self.settingsMouseCleanupScheduled = true
	C_Timer.After(0.05, function()
		self.settingsMouseCleanupScheduled = nil
		local held
		for button, token in pairs(self.settingsMouseOwners) do
			if token.discard then
				if _G.IsMouseButtonDown(button) then
					held = true
				else
					self.settingsMouseOwners[button] = nil
				end
			end
		end
		if held then
			self:ScheduleSettingsMouseCleanup()
		end
	end)
end

function Internal:CloseSettingsInteractionsForRows(commit, onlyRow)
	self:HideDropdownPicker(onlyRow)
	self.settingsInputDiscarding = not commit
	local focus = _G.GetCurrentKeyBoardFocus and _G.GetCurrentKeyBoardFocus()
	local row = self:FindSettingsRow(focus)
	if row and focus._eqolSettingsFocusToken and not self:IsSettingsRowCurrent(focus._eqolSettingsFocusToken) then self.settingsInputDiscarding = true end
	if row and (not onlyRow or onlyRow == row) and focus.ClearFocus then focus:ClearFocus() end
	self.settingsInputDiscarding = nil
	for button, token in pairs(self.settingsMouseOwners or {}) do
		if not onlyRow or token.row == onlyRow then
			if _G.IsMouseButtonDown and _G.IsMouseButtonDown(button) then
				token.discard = true
				self:ScheduleSettingsMouseCleanup()
			else
				self.settingsMouseOwners[button] = nil
			end
		end
	end
	local menu, owner = self:GetOwnedSettingsMenu()
	if menu and (not onlyRow or self:FindSettingsRow(owner) == onlyRow) then
		if owner.CloseMenu then owner:CloseMenu() else menu:Close() end
	end
	local legacy = self:FindSettingsRow(_G.UIDROPDOWNMENU_OPEN_MENU)
	if legacy and (not onlyRow or legacy == onlyRow) and _G.CloseDropDownMenus then _G.CloseDropDownMenus() end
	local token = self.settingsColorOwner
	if token and (not onlyRow or token.row == onlyRow) then
		self.settingsColorOwner = nil
		if self:IsOwnedSettingsColorPicker(token) then _G.ColorPickerFrame:Hide() end
	end
end

function Internal:GuardSettingsMenu(root, token)
	if not root.EnumerateElementDescriptions then return end
	for _, description in root:EnumerateElementDescriptions() do
		local selected = description.isSelected
		if type(selected) == "function" then
			description:SetIsSelected(function(...)
				if Internal:IsSettingsRowCurrent(token) then return selected(...) end
				return false
			end)
		end
		local responder = description.responder
		if type(responder) == "function" then
			description:SetResponder(function(...)
				if Internal:IsSettingsRowCurrent(token) then return responder(...) end
			end)
		end
		self:GuardSettingsMenu(description, token)
	end
end

function Internal:HookSettingsInputs(control)
	if not control._eqolSettingsInputHooks then
		control._eqolSettingsInputHooks = true
		if control.HasScript and control:HasScript("OnMouseDown") then
			control:HookScript("OnMouseDown", function(widget, button)
				local owner = Internal:FindSettingsRow(widget)
				if owner and button then
					local token = Internal:CaptureSettingsRow(owner)
					token.button = button
					Internal.settingsMouseOwners = Internal.settingsMouseOwners or {}
					Internal.settingsMouseOwners[button] = token
				end
			end)
			control:HookScript("OnMouseUp", function(_, button)
				local owners = Internal.settingsMouseOwners
				local token = owners and owners[button]
				if token and not token.discard then owners[button] = nil end
			end)
		end
		if control.HasScript and control:HasScript("OnEditFocusGained") then
			control:HookScript("OnEditFocusGained", function(widget)
				local owner = Internal:FindSettingsRow(widget)
				if owner then widget._eqolSettingsFocusToken = Internal:CaptureSettingsRow(owner) end
			end)
		end
	end
	for _, child in ipairs({ control:GetChildren() }) do self:HookSettingsInputs(child) end
end

function Internal:CanCommitSettingsMouse(row)
	for button, token in pairs(self.settingsMouseOwners or {}) do
		if token.row == row and (token.discard or not self:IsSettingsRowCurrent(token)) then
			if self.settingsMouseCleanupScheduled or (_G.IsMouseButtonDown and _G.IsMouseButtonDown(button)) then
				return false
			end
			self.settingsMouseOwners[button] = nil
		end
	end
	return true
end

function Internal:CanCommitSettingsInput(control)
	return not self.settingsInputDiscarding and (not control._eqolSettingsFocusToken or self:IsSettingsRowCurrent(control._eqolSettingsFocusToken))
end

function Internal:InitializeSettingsRow(row)
	row._eqolSettingsRow = self
	row._eqolSettingsVersion = 0
	local setup = row.Setup
	if setup then
		row.Setup = function(widget, ...)
			widget._eqolSettingsVersion = widget._eqolSettingsVersion + 1
			setup(widget, ...)
			Internal:HookSettingsInputs(widget)
		end
	end
	for _, dropdown in pairs({ row.Dropdown, row.OldDropdown, row.Control and row.Control.Dropdown }) do
		if dropdown.SetupMenu and not dropdown._eqolSettingsMenuGuard then
			dropdown._eqolSettingsMenuGuard = true
			local setupMenu = dropdown.SetupMenu
			dropdown.SetupMenu = function(widget, generator, ...)
				local token = Internal:CaptureSettingsRow(row)
				return setupMenu(widget, function(owner, root)
					if not Internal:IsSettingsRowCurrent(token, true) then return end
					local menuToken = Internal:CaptureSettingsRow(row)
					generator(owner, root)
					Internal:GuardSettingsMenu(root, menuToken)
				end, ...)
			end
		end
	end
	return row
end

function Internal:RetireSettingsRow(row)
	self:CloseSettingsInteractions(false, row)
	row._eqolSettingsVersion = (row._eqolSettingsVersion or 0) + 1
end

-- Pools ----------------------------------------------------------------------------
local Pools = {}

function Pools:Create(kind, creator, resetter)
	local pool = CreateUnsecuredObjectPool(function(...)
		return Internal:InitializeSettingsRow(creator(...))
	end, function(owner, row, ...)
		Internal:RetireSettingsRow(row)
		resetter(owner, row, ...)
	end)
	local acquire = pool.Acquire
	pool.Acquire = function(poolObj, parent)
		local obj, new = acquire(poolObj)
		if parent then
			obj:SetParent(parent)
		end
		return obj, new
	end
	State.widgetPools[kind] = pool
	return pool
end

function Pools:Get(kind)
	return State.widgetPools[kind]
end

function Pools:ReleaseAll()
	for _, pool in next, State.widgetPools do
		pool:ReleaseAll()
	end
	if Internal.dialog and Internal.dialog.Settings then
		for _, child in ipairs({ Internal.dialog.Settings:GetChildren() }) do
			if child ~= Internal.dialog.Settings.ResetButton and child ~= Internal.dialog.Settings.Divider then
				child.ignoreInLayout = true
				if child.Hide then
					child:Hide()
				end
				if child.SetParent then
					child:SetParent(nil)
				end
			end
		end
	end
	Util:DebugTraceDialogChildren("ReleaseAllPools")
end

-- compatibility shims for callers that expect lib.internal pool helpers
function Internal:CreatePool(kind, creator, resetter)
	return Pools:Create(kind, creator, resetter)
end
function Internal:GetPool(kind)
	return Pools:Get(kind)
end
function Internal:ReleaseAllPools()
	return Pools:ReleaseAll()
end

-- Collapse state -------------------------------------------------------------------
local Collapse = {}

function Collapse:Get(frame, groupId)
	local layout = lib.activeLayoutName or "Default"
	local byFrame = State.collapseFlags[frame]
	local byLayout = byFrame and byFrame[layout]
	return byLayout and byLayout[groupId]
end

function Collapse:Set(frame, groupId, collapsed)
	local layout = lib.activeLayoutName or "Default"
	State.collapseFlags[frame] = State.collapseFlags[frame] or {}
	State.collapseFlags[frame][layout] = State.collapseFlags[frame][layout] or {}
	State.collapseFlags[frame][layout][groupId] = not not collapsed
end

-- compatibility helpers for legacy internal calls
function Internal:GetCollapseState(frame, groupId)
	return Collapse:Get(frame, groupId)
end
function Internal:SetCollapseState(frame, groupId, collapsed)
	return Collapse:Set(frame, groupId, collapsed)
end

-- Widget factory -------------------------------------------------------------------
local Widgets = {}
local SUMMARY_CHAR_LIMIT = 80

local function buildCheckbox()
	local mixin = {}

	function mixin:Setup(data, selection)
		self.setting = data
		self.Label:SetText(data.name)
		applyRowHeightOverride(self, selection and selection.parent, "checkbox")
		local value = data.get(lib.activeLayoutName, lib:GetActiveLayoutIndex())
		if value == nil then
			value = data.default
		end
		self.checked = value
		self.Button:SetChecked(not not value)
		Util:ApplyTooltip(self, self, data.tooltip)
	end

	function mixin:OnCheckButtonClick()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		self.checked = not self.checked
		self.setting.set(lib.activeLayoutName, not not self.checked, lib:GetActiveLayoutIndex())
		Internal:RequestRefreshSettings()
	end

	function mixin:SetEnabled(enabled)
		self.Button:SetEnabled(enabled)
		self.Label:SetFontObject(enabled and "GameFontHighlightMedium" or "GameFontDisable")
	end

	return function()
		local frame = CreateFrame("Frame", nil, UIParent, "EditModeSettingCheckboxTemplate")
		return Mixin(frame, mixin)
	end, function(_, frame)
		frame:Hide()
		frame.layoutIndex = nil
	end
end

local function dropdownGet(data)
	local val = data.value ~= nil and data.value or data.text
	return data.get(lib.activeLayoutName, lib:GetActiveLayoutIndex()) == val
end

local function dropdownSet(data)
	local val = data.value ~= nil and data.value or data.text
	data.set(lib.activeLayoutName, val, lib:GetActiveLayoutIndex())
	Internal:RequestRefreshSettings()
end

do
	local function playSoundDropdownPreview(data, option)
		if not (data and option) then return end
		local value = option.value ~= nil and option.value or option.text
		if value == nil or value == "" then return end

		if type(data.previewSoundFunc) == "function" then
			local ok = pcall(data.previewSoundFunc, value, option, data)
			if ok then return end
		end

		local sound
		if type(data.soundResolver) == "function" then
			local ok, resolved = pcall(data.soundResolver, value, option, data)
			if ok and resolved then sound = resolved end
		end
		local stub = not private and _G.LibStub
		if not sound and stub and type(value) == "string" then
			local lsm = stub("LibSharedMedia-3.0", true)
			if lsm then sound = lsm:Fetch("sound", value, true) end
		end
		sound = sound or value

		local channel = data.playbackChannel or "Master"
		local soundID = tonumber(sound)
		if soundID and _G.PlaySound then
			_G.PlaySound(soundID, channel)
		elseif type(sound) == "string" and sound ~= "" and _G.PlaySoundFile then
			_G.PlaySoundFile(sound, channel)
		end
	end

	function Internal:AttachSoundDropdownPreview(description, data, option, token)
		if not (description and description.AddInitializer) then
			return
		end
		description:AddInitializer(function(button)
			local label = button.fontString
			local value = option and (option.value ~= nil and option.value or option.text)
			if not (label and button.AttachFrame) or value == nil or value == "" then
				return
			end
			local preview = button:AttachFrame("Button")
			preview:SetFrameStrata(button:GetFrameStrata())
			preview:SetFrameLevel(button:GetFrameLevel() + 2)
			preview:SetSize(18, 18)
			-- An attached region contributes to the menu width and is recycled with the row.
			preview:SetPoint("LEFT", label, "RIGHT", 8, 0)
			preview:SetMouseClickEnabled(true)
			preview:SetMouseMotionEnabled(true)
			if preview.SetPropagateMouseClicks then
				preview:SetPropagateMouseClicks(false)
			end
			local icon = preview:AttachTexture()
			icon:SetAllPoints()
			icon:SetTexture([[Interface\Common\VoiceChat-Speaker]])
			icon:SetVertexColor(0.78, 0.72, 0.62, 1)
			icon:Show()
			preview:SetScript("OnEnter", function(widget)
				icon:SetVertexColor(1, 0.82, 0.35, 1)
				if GameTooltip then
					GameTooltip:SetOwner(widget, "ANCHOR_RIGHT")
					GameTooltip:SetText(option.text or option.label or _G.SOUND or "Sound")
					GameTooltip:Show()
				end
			end)
			preview:SetScript("OnLeave", function()
				icon:SetVertexColor(0.78, 0.72, 0.62, 1)
				if GameTooltip then
					GameTooltip:Hide()
				end
			end)
			preview:SetScript("OnClick", function(widget, mouseButton)
				if mouseButton == "LeftButton" and Internal:IsSettingsRowCurrent(token) then
					if widget.StopPropagation then
						widget:StopPropagation()
					end
					playSoundDropdownPreview(data, option)
				end
			end)
			preview:Show()
		end)
	end

	local ROW_HEIGHT, MAX_ROWS, MIN_DROPDOWN_OPTIONS = 22, 10, 40

	function Internal.GetDropdownOptions(data)
		if type(data.values) == "function" then return data.values(lib.activeLayoutName, lib:GetActiveLayoutIndex()) or {} end
		return data.values
	end

	local function optionLabel(option)
		return option.text or option.label
	end

	function Internal.CanUseDropdownPicker(dropdown, data)
		return dropdown.ClearMenuState and type(data.get) == "function" and type(data.set) == "function"
	end

	function Internal.ShouldUseDropdownPicker(data, options)
		if data.kind == lib.SettingType.SoundDropdown then return true end
		if type(options) ~= "table" then return false end
		local count = 0
		for _, option in next, options do
			if type(option) ~= "table" or type(optionLabel(option)) ~= "string" then return false end
			count = count + 1
		end
		return count >= MIN_DROPDOWN_OPTIONS
	end

	local function optionValue(option)
		return option.value ~= nil and option.value or optionLabel(option)
	end

	local function updateDropdownLabel(dropdown, options, selected)
		local text
		for _, option in next, options do
			local label = optionLabel(option)
			if optionValue(option) == selected and label ~= nil then
				text = text and (text .. _G.LIST_DELIMITER .. label) or label
				if dropdown.dontConcatenateText then break end
			end
		end
		dropdown:SetText(text or dropdown:GetDefaultText())
	end

	function Internal:HideDropdownPicker(onlyRow)
		local picker = self.dropdownPicker
		if picker and picker.token and (not onlyRow or picker.token.row == onlyRow) then picker:Hide() end
	end

	local function refreshPickerRows(picker)
		local offset = math.floor(picker.scroll:GetValue() + 0.5)
		for index, row in ipairs(picker.rows) do
			local option = index <= picker.visibleRows and picker.options[offset + index]
			local preview = row.preview
			if _G.GameTooltip and _G.GameTooltip:IsOwned(preview) then _G.GameTooltip:Hide() end
			if option then
				local label, value = optionLabel(option), optionValue(option)
				row.label:SetText(label)
				row.check:SetShown(value == picker.selected)
				row.option.value, row.option.text = value, label
				preview:SetShown(picker.showPreview and value ~= nil and value ~= "")
				row:Show()
			else
				row:Hide()
			end
		end
	end

	local function createDropdownPicker()
		local picker = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
		picker:Hide()
		picker:SetFrameStrata("FULLSCREEN_DIALOG")
		picker:SetClampedToScreen(true)
		picker:EnableMouse(true)
		picker:EnableMouseWheel(true)
		picker:SetBackdrop({
			bgFile = [[Interface\Tooltips\UI-Tooltip-Background]],
			edgeFile = [[Interface\Tooltips\UI-Tooltip-Border]],
			edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 },
		})
		picker:SetBackdropColor(0.055, 0.055, 0.055, 1)
		picker:SetBackdropBorderColor(0.65, 0.60, 0.49, 1)

		local scroll = CreateFrame("Slider", nil, picker)
		scroll:SetPoint("TOPRIGHT", -7, -9)
		scroll:SetPoint("BOTTOMRIGHT", -7, 9)
		scroll:SetWidth(14)
		scroll:SetOrientation("VERTICAL")
		scroll:SetValueStep(1)
		scroll:SetObeyStepOnDrag(true)
		scroll:SetThumbTexture([[Interface\Buttons\UI-ScrollBar-Knob]])
		scroll:GetThumbTexture():SetSize(14, 24)
		local track = scroll:CreateTexture(nil, "BACKGROUND")
		track:SetAllPoints()
		track:SetColorTexture(0.19, 0.18, 0.16, 1)
		picker.scroll, picker.rows = scroll, {}

		for index = 1, MAX_ROWS do
			local row = CreateFrame("Button", nil, picker)
			row:SetPoint("TOPLEFT", picker, "TOPLEFT", 7, -7 - (index - 1) * ROW_HEIGHT)
			row:SetPoint("RIGHT", picker, "RIGHT", -25, 0)
			row:SetHeight(ROW_HEIGHT)
			row:SetHighlightTexture([[Interface\QuestFrame\UI-QuestTitleHighlight]])

			local check = row:CreateTexture(nil, "ARTWORK")
			check:SetSize(18, 18)
			check:SetPoint("LEFT", row, "LEFT", 1, 0)
			check:SetTexture([[Interface\Buttons\UI-CheckBox-Check]])
			local preview = CreateFrame("Button", nil, row)
			preview:SetPoint("RIGHT", row, "RIGHT", -3, 0)
			preview:SetSize(18, 18)
			preview:SetNormalTexture([[Interface\Common\VoiceChat-Speaker]])
			preview:GetNormalTexture():SetVertexColor(0.78, 0.72, 0.62, 1)
			if preview.SetPropagateMouseClicks then preview:SetPropagateMouseClicks(false) end
			preview:SetScript("OnEnter", function(widget)
				widget:GetNormalTexture():SetVertexColor(1, 0.82, 0.35, 1)
				if _G.GameTooltip then
					_G.GameTooltip:SetOwner(widget, "ANCHOR_RIGHT")
					_G.GameTooltip:SetText(row.option.text or _G.SOUND)
					_G.GameTooltip:Show()
				end
			end)
			preview:SetScript("OnLeave", function(widget)
				widget:GetNormalTexture():SetVertexColor(0.78, 0.72, 0.62, 1)
				if _G.GameTooltip and _G.GameTooltip:IsOwned(widget) then _G.GameTooltip:Hide() end
			end)
			preview:SetScript("OnClick", function(widget, mouseButton)
				if mouseButton == "LeftButton" and Internal:IsSettingsRowCurrent(picker.token) then
					if widget.StopPropagation then widget:StopPropagation() end
					playSoundDropdownPreview(picker.token.setting, row.option)
				end
			end)
			row.preview = preview
			local label = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
			label:SetPoint("LEFT", check, "RIGHT", 3, 0)
			label:SetJustifyH("LEFT")
			label:SetWordWrap(false)
			row.label, row.check, row.option = label, check, {}
			row:SetScript("OnClick", function(self)
				if not self:IsVisible() then return end
				local token, owner = picker.token, picker.owner
				if not Internal:IsSettingsRowCurrent(token) or not owner:IsVisible() or not owner:IsEnabled() or InCombatLockdown() then
					picker:Hide()
					return
				end
				local data, value = token.setting, row.option.value
				picker:Hide()
				data.set(lib.activeLayoutName, value, lib:GetActiveLayoutIndex())
				if Internal:IsSettingsRowCurrent(token) then owner:SignalUpdate() end
				Internal:RequestRefreshSettings()
			end)
			picker.rows[index] = row
		end

		scroll:SetScript("OnValueChanged", function()
			if picker:IsShown() then refreshPickerRows(picker) end
		end)
		picker:SetScript("OnMouseWheel", function(_, delta)
			local maximum = #picker.options - picker.visibleRows
			scroll:SetValue(math.max(0, math.min(maximum, scroll:GetValue() - delta * 3)))
		end)
		picker:SetScript("OnEvent", function(self, event)
			if event == "PLAYER_REGEN_DISABLED" or (not self:IsMouseOver() and not self.owner:IsMouseOver()) then self:Hide() end
		end)
		picker:SetScript("OnKeyDown", function(self, key)
			if key == "ESCAPE" and not InCombatLockdown() then
				self:SetPropagateKeyboardInput(false)
				self:Hide()
			end
		end)
		picker:SetScript("OnShow", function(self)
			self:SetPropagateKeyboardInput(true)
			self:EnableKeyboard(true)
			self:RegisterEvent("GLOBAL_MOUSE_DOWN")
			self:RegisterEvent("PLAYER_REGEN_DISABLED")
		end)
		picker:SetScript("OnHide", function(self)
			self:UnregisterAllEvents()
			for _, row in ipairs(self.rows) do
				local preview = row.preview
				if _G.GameTooltip and _G.GameTooltip:IsOwned(preview) then _G.GameTooltip:Hide() end
				preview:Hide()
				row.option.value, row.option.text = nil, nil
			end
			self.owner, self.token, self.options, self.selected = nil, nil, nil, nil
			self:ClearAllPoints()
		end)
		return picker
	end

	local function openDropdownPicker(owner, row)
		if InCombatLockdown() or not owner:IsVisible() or not owner:IsEnabled() then return end
		Internal:HideDropdownPicker()
		local menu, menuOwner = Internal:GetOwnedSettingsMenu()
		if menu then
			if menuOwner.CloseMenu then menuOwner:CloseMenu() else menu:Close() end
		end
		local data = row.setting
		local token = Internal:CaptureSettingsRow(row)
		local selected = data.get(lib.activeLayoutName, lib:GetActiveLayoutIndex())
		local options = {}
		local selectedIndex = 1
		for _, option in next, Internal.GetDropdownOptions(data) do
			options[#options + 1] = option
			if selected == optionValue(option) then selectedIndex = #options end
		end
		if not Internal:IsSettingsRowCurrent(token) then return end
		updateDropdownLabel(owner, options, selected)
		if #options == 0 then return end

		local picker = Internal.dropdownPicker or createDropdownPicker()
		Internal.dropdownPicker = picker
		picker.owner, picker.token, picker.options, picker.selected = owner, token, options, selected
		picker.showPreview = data.kind == lib.SettingType.SoundDropdown
		for _, visibleRow in ipairs(picker.rows) do
			visibleRow.label:SetPoint("RIGHT", visibleRow, "RIGHT", picker.showPreview and -26 or -4, 0)
		end
		local maxRows = data.height and math.max(1, math.floor(data.height / ROW_HEIGHT)) or MAX_ROWS
		picker.visibleRows = math.min(MAX_ROWS, maxRows, #options)
		local maxOffset = #options - picker.visibleRows
		local height = ROW_HEIGHT * picker.visibleRows + 14
		picker:SetSize(math.max(owner:GetWidth(), 300), height)
		local below = (owner:GetBottom() or 0) * owner:GetEffectiveScale()
		if below >= height * UIParent:GetEffectiveScale() then
			picker:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -3)
		else
			picker:SetPoint("BOTTOMLEFT", owner, "TOPLEFT", 0, 3)
		end
		picker.scroll:SetMinMaxValues(0, maxOffset)
		picker.scroll:SetValue(math.min(maxOffset, selectedIndex - 1))
		picker.scroll:SetShown(maxOffset > 0)
		refreshPickerRows(picker)
		picker:Show()
	end

	function Internal.SetDropdownPickerOwner(dropdown, row, options)
		dropdown:ClearMenuState()
		dropdown._eqolDropdownPickerRow = row
		if not dropdown._eqolDropdownPickerWrapped then
			dropdown._eqolDropdownPickerWrapped = true
			local openMenu, closeMenu = dropdown.OpenMenu, dropdown.CloseMenu
			local isMenuOpen, signalUpdate = dropdown.IsMenuOpen, dropdown.SignalUpdate
			function dropdown:OpenMenu(...)
				local pickerRow = self._eqolDropdownPickerRow
				if not pickerRow then return openMenu(self, ...) end
				if not self:IsMenuOpen() then openDropdownPicker(self, pickerRow) end
			end
			function dropdown:CloseMenu(...)
				if not self._eqolDropdownPickerRow then return closeMenu(self, ...) end
				Internal:HideDropdownPicker(self._eqolDropdownPickerRow)
			end
			function dropdown:IsMenuOpen()
				if not self._eqolDropdownPickerRow then return isMenuOpen(self) end
				local picker = Internal.dropdownPicker
				return picker and picker.owner == self and picker:IsShown() or false
			end
			function dropdown:SignalUpdate(...)
				if not self._eqolDropdownPickerRow then return signalUpdate(self, ...) end
				local data = self._eqolDropdownPickerRow.setting
				updateDropdownLabel(self, Internal.GetDropdownOptions(data), data.get(lib.activeLayoutName, lib:GetActiveLayoutIndex()))
			end
			dropdown:HookScript("OnHide", function(self)
				if self._eqolDropdownPickerRow then Internal:HideDropdownPicker(self._eqolDropdownPickerRow) end
			end)
		end
		updateDropdownLabel(dropdown, options, row.setting.get(lib.activeLayoutName, lib:GetActiveLayoutIndex()))
	end
end

local function buildDropdown()
	local mixin = {}

	function mixin:Setup(data, selection)
		Internal:HideDropdownPicker(self)
		self.Dropdown._eqolDropdownPickerRow = nil
		self.setting = data
		self.Label:SetText(data.name)
		self.ignoreInLayout = nil
		applyRowHeightOverride(self, selection and selection.parent, "dropdown")

		if data.useOldStyle and self.OldDropdown then
			self.Control:Hide()
			self.OldDropdown:Show()
			self.Dropdown = self.OldDropdown
		else
			if self.OldDropdown then
				self.OldDropdown:Hide()
			end
			self.Control:Show()
			self.Dropdown = self.Control.Dropdown
		end

		if data.generator then
			self.Dropdown:SetupMenu(function(owner, rootDescription)
				if data.height then
					rootDescription:SetScrollMode(data.height)
				end
				if data.kind == lib.SettingType.SoundDropdown then
					local token = Internal:CaptureSettingsRow(self)
					local function attachPreview(description, value, label)
						local option = type(value) == "table" and value or { value = value, text = label }
						Internal:AttachSoundDropdownPreview(description, data, option, token)
					end
					pcall(data.generator, owner, rootDescription, data, attachPreview)
				else
					pcall(data.generator, owner, rootDescription, data)
				end
			end)
		elseif data.values then
			local initialOptions
			if Internal.CanUseDropdownPicker(self.Dropdown, data) and self.Dropdown:IsShown() then
				initialOptions = Internal.GetDropdownOptions(data)
			end
			if initialOptions and Internal.ShouldUseDropdownPicker(data, initialOptions) then
				Internal.SetDropdownPickerOwner(self.Dropdown, self, initialOptions)
			else
				self.Dropdown:SetupMenu(function(_, rootDescription)
					if data.height then rootDescription:SetScrollMode(data.height) end
					local values = initialOptions or Internal.GetDropdownOptions(data)
					initialOptions = nil
					local isSound = data.kind == lib.SettingType.SoundDropdown
					local token = isSound and Internal:CaptureSettingsRow(self)
					for _, value in next, values do
						local label = value.text or value.label
						local option = { get = data.get, set = data.set, value = value.value, text = label }
						if option.value == nil then
							option.value = label
						end
						local radio = rootDescription:CreateRadio(label, dropdownGet, dropdownSet, option)
						if isSound then
							Internal:AttachSoundDropdownPreview(radio, data, option, token)
						end
					end
				end)
			end
		end

		Util:ApplyTooltip(self, self.Dropdown, data.tooltip)
	end

	function mixin:SetEnabled(enabled)
		if not enabled then Internal:HideDropdownPicker(self) end
		self.Dropdown:SetEnabled(enabled)
		self.Label:SetFontObject(enabled and "GameFontHighlightMedium" or "GameFontDisable")
	end

	return function()
		local frame = CreateFrame("Frame", nil, UIParent, "ResizeLayoutFrame")
		frame.fixedHeight = 32
		Mixin(frame, mixin)

		local label = frame:CreateFontString(nil, nil, "GameFontHighlightMedium")
		label:SetPoint("LEFT")
		label:SetWidth(100)
		label:SetJustifyH("LEFT")
		frame.Label = label

		local control = CreateFrame("Frame", nil, frame, "SettingsDropdownWithButtonsTemplate")
		control:SetPoint("LEFT", label, "RIGHT", 5, 0)
		frame.Control = control

		if control.DecrementButton then
			control.DecrementButton:Hide()
		end
		if control.IncrementButton then
			control.IncrementButton:Hide()
		end

		local dropdown = control.Dropdown
		dropdown:SetPoint("LEFT", label, "RIGHT", 5, 0)
		dropdown:SetSize(200, 30)
		frame.Dropdown = dropdown

		local oldDropdown = CreateFrame("DropdownButton", nil, frame, "WowStyle1DropdownTemplate")
		oldDropdown:SetPoint("LEFT", label, "RIGHT", 5, 0)
		oldDropdown:SetSize(200, 30)
		oldDropdown:Hide()
		frame.OldDropdown = oldDropdown

		return frame
	end, function(_, frame)
		frame.Dropdown._eqolDropdownPickerRow = nil
		frame:Hide()
		frame.layoutIndex = nil
	end
end

local function buildMultiDropdown()
	local mixin = {}


	function mixin:UpdateMultiDropdownHeight()
		local height = math.max(self.multiDropdownMinHeight, self.Label:GetStringHeight() + 4)
		if self.Summary and not self.hideSummary then
			-- The dropdown is centered, so reserve the summary's space on both sides.
			local summaryHeight = self.Summary:GetStringHeight() + 4
			height = math.max(height, self.Dropdown:GetHeight() + 2 * summaryHeight)
		end
		self.fixedHeight = height
		if self:GetHeight() ~= height then self:SetHeight(height) end
	end

	function mixin:Setup(data, selection)
		self.setting = data
		self.ignoreInLayout = nil
		self.summaryAnchored = nil
		self.hideSummary = data.hideSummary or data.noSummary or data.summary == false
		local selectionParent = selection and selection.parent

		local defaultText
		if data.customText ~= nil then
			defaultText = tostring(data.customText)
		elseif data.customDefaultText ~= nil then
			defaultText = tostring(data.customDefaultText)
		else
			defaultText = ""
		end

		self.Label:SetText(data.name)

		if data.useOldStyle and self.OldDropdown then
			self.Control:Hide()
			self.OldDropdown:Show()
			self.Dropdown = self.OldDropdown
		else
			if self.OldDropdown then
				self.OldDropdown:Hide()
			end
			self.Control:Show()
			self.Dropdown = self.Control.Dropdown
		end

		-- Keep both dropdown variants in sync so switching styles doesn't bring back "Custom"
		if self.Control and self.Control.Dropdown then
			self.Control.Dropdown:SetDefaultText(defaultText)
		end
		if self.OldDropdown then
			self.OldDropdown:SetDefaultText(defaultText)
		end
		self.Dropdown:SetDefaultText(defaultText)

		if self.Summary then
			self.Summary:ClearAllPoints()
			self.Summary:SetPoint("TOPLEFT", self.Dropdown, "BOTTOMLEFT", 0, -2)
			self.Summary:SetPoint("TOPRIGHT", self.Dropdown, "BOTTOMRIGHT", 0, -2)
		end

		local targetHeight = self.hideSummary and 32 or 48
		local override
		if self.hideSummary then
			override = getRowHeightOverride(selectionParent, "multiDropdown")
			if not override then
				override = getRowHeightOverride(selectionParent, "dropdown")
			end
		else
			override = getRowHeightOverride(selectionParent, "multiDropdownSummary")
			if not override then
				override = getRowHeightOverride(selectionParent, "multiDropdown")
			end
		end
		if override then
			targetHeight = override
		end
		self.multiDropdownMinHeight = targetHeight
		self.fixedHeight = targetHeight
		self:SetHeight(targetHeight)
		if self.Summary then
			self.Summary:SetShown(not self.hideSummary)
		end

		self.Dropdown:SetupMenu(function(_, rootDescription)
			if data.height then
				rootDescription:SetScrollMode(data.height)
			end
			local groups, sections = {}, {}
			for _, option in ipairs(resolveOptions(data, lib.activeLayoutName)) do
				if option.value ~= nil then
					local menu = rootDescription
					local groupName = option.group
					if type(groupName) == "string" and groupName ~= "" then
						local group = groups[groupName]
						if not group then
							group = { menu = rootDescription:CreateButton(groupName), values = {} }
							groups[groupName] = group
							local token = Internal:CaptureSettingsRow(self)
							group.menu:AddInitializer(function(button)
								if not Internal:IsSettingsRowCurrent(token) then return end
								local hasSelection
								for _, value in ipairs(group.values) do
									if self:IsSelected(value) then
										hasSelection = true
										break
									end
								end
								button.fontString:SetTextToFit(groupName .. (hasSelection and " |TInterface\\Buttons\\UI-CheckBox-Check:16:16|t" or ""))
							end)
						end
						group.values[#group.values + 1] = option.value
						menu = group.menu
					end

					local section = option.menuSection
					if section ~= nil then
						if sections[menu] ~= nil and sections[menu] ~= section then menu:CreateDivider() end
						sections[menu] = section
					end

					local label = option.label or option.text or tostring(option.value)
					menu:CreateCheckbox(label, function()
						return self:IsSelected(option.value)
					end, function()
						self:ToggleOption(option.value)
					end, option)
				end
			end
		end)

		self:RefreshSummary()
		self:UpdateMultiDropdownHeight()

		Util:ApplyTooltip(self, self.Dropdown, data.tooltip)
	end

	function mixin:GetSelectionMap()
		local selection = self.setting
			and self.setting.get
			and self.setting.get(lib.activeLayoutName, lib:GetActiveLayoutIndex())
		if selection == nil and self.setting then
			selection = self.setting.default
		end
		return Util:NormalizeSelection(selection)
	end

	function mixin:IsSelected(value)
		if value == nil then
			return false
		end
		if self.setting and self.setting.isSelected then
			return not not self.setting.isSelected(lib.activeLayoutName, value, lib:GetActiveLayoutIndex())
		end
		local map = self:GetSelectionMap()
		return map[value] == true
	end

	function mixin:SetSelected(value, shouldSelect)
		if not self.setting then
			return
		end
		if self.setting.setSelected then
			self.setting.setSelected(lib.activeLayoutName, value, shouldSelect, lib:GetActiveLayoutIndex())
		elseif self.setting.set then
			local map = self:GetSelectionMap()
			map[value] = shouldSelect and true or nil
			self.setting.set(lib.activeLayoutName, map, lib:GetActiveLayoutIndex())
		end
		if self.setting.refreshOnSelect ~= false then
			Internal:RequestRefreshSettings()
		end
	end

	function mixin:ToggleOption(value)
		self:SetSelected(value, not self:IsSelected(value))
		self:RefreshSummary()
	end

	function mixin:EnsureSummaryAnchors()
		if self.summaryAnchored or not (self.Summary and self.Dropdown) or self.hideSummary then
			return
		end
		self.summaryAnchored = true
		self.Summary:ClearAllPoints()
		self.Summary:SetPoint("TOPLEFT", self.Dropdown, "BOTTOMLEFT", 0, -2)
		self.Summary:SetPoint("TOPRIGHT", self.Dropdown, "BOTTOMRIGHT", 0, -2)
		self.Summary:SetWidth(self.Dropdown:GetWidth())
	end

	function mixin:GetSummaryWidthLimit()
		if self.Dropdown then
			return self.Dropdown:GetWidth()
		end
		if self.Summary then
			return self.Summary:GetWidth()
		end
	end

	function mixin:GetSummaryMeasureFontString()
		if self.summaryMeasure and self.summaryMeasure:IsObjectType("FontString") then
			return self.summaryMeasure
		end
		if not self.Summary then
			return nil
		end
		local fs = self.Summary:GetParent():CreateFontString(nil, "OVERLAY")
		if not fs then
			return nil
		end
		fs:SetFontObject(self.Summary:GetFontObject())
		fs:Hide()
		fs:SetWordWrap(false)
		fs:SetNonSpaceWrap(false)
		fs:SetSpacing(0)
		self.summaryMeasure = fs
		return fs
	end

	function mixin:WouldExceedSummaryWidth(text, widthLimit)
		if not text or text == "" then
			return false
		end
		if not widthLimit then
			return #text > SUMMARY_CHAR_LIMIT
		end
		local measure = self:GetSummaryMeasureFontString()
		if not measure then
			return #text > SUMMARY_CHAR_LIMIT
		end
		measure:SetFontObject(self.Summary:GetFontObject())
		measure:SetText(text)
		local getWidth = measure.GetUnboundedStringWidth or measure.GetStringWidth
		return getWidth(measure) > widthLimit
	end

	function mixin:FormatSummaryText(texts)
		if #texts == 0 then
			return "–"
		end
		local widthLimit = self:GetSummaryWidthLimit()
		local summary = ""
		local overflow = 0
		for index, text in ipairs(texts) do
			local candidate = (summary == "") and text or (summary .. ", " .. text)
			if widthLimit and summary ~= "" and self:WouldExceedSummaryWidth(candidate, widthLimit) then
				overflow = #texts - index + 1
				break
			elseif widthLimit and summary == "" and self:WouldExceedSummaryWidth(candidate, widthLimit) then
				summary = text
				overflow = #texts - index
				break
			else
				summary = candidate
			end
		end
		if overflow > 0 then
			local overflowText = (" … (+%d)"):format(overflow)
			local candidate = summary .. overflowText
			if widthLimit and self:WouldExceedSummaryWidth(candidate, widthLimit) then
				candidate = summary .. " …"
			end
			summary = candidate
		end
		if not widthLimit and #summary > SUMMARY_CHAR_LIMIT then
			summary = summary:sub(1, SUMMARY_CHAR_LIMIT) .. " …"
		end
		return summary
	end

	function mixin:RefreshSummary()
		if self.hideSummary or not self.Summary then
			return
		end
		self:EnsureSummaryAnchors()
		local texts = {}
		local selection
		for _, opt in ipairs(resolveOptions(self.setting, lib.activeLayoutName)) do
			if opt.value ~= nil then
				local selected
				if self.setting and not self.setting.isSelected then
					selection = selection or self:GetSelectionMap()
					selected = selection[opt.value] == true
				else
					selected = self:IsSelected(opt.value)
				end
				if selected then
					table.insert(texts, opt.text or tostring(opt.value))
				end
			end
		end
		local summary = self:FormatSummaryText(texts)
		self.Summary:SetText(summary)
		local enabled = not self.Dropdown or self.Dropdown:IsEnabled()
		self.Summary:SetFontObject(enabled and "GameFontHighlightSmall" or "GameFontDisableSmall")
	end

	function mixin:SetEnabled(enabled)
		self.Dropdown:SetEnabled(enabled)
		self.Label:SetFontObject(enabled and "GameFontHighlightMedium" or "GameFontDisable")
		if self.Summary then
			self.Summary:SetFontObject(enabled and "GameFontHighlightSmall" or "GameFontDisableSmall")
		end
	end

	return function()
		local frame = CreateFrame("Frame", nil, UIParent, "ResizeLayoutFrame")
		frame.fixedHeight = 48
		frame:SetHeight(48)
		Mixin(frame, mixin)

		local label = frame:CreateFontString(nil, nil, "GameFontHighlightMedium")
		label:SetPoint("LEFT")
		label:SetWidth(100)
		label:SetJustifyH("LEFT")
		frame.Label = label

		local control = CreateFrame("Frame", nil, frame, "SettingsDropdownWithButtonsTemplate")
		control:SetPoint("LEFT", label, "RIGHT", 5, 0)
		frame.Control = control

		if control.DecrementButton then
			control.DecrementButton:Hide()
		end
		if control.IncrementButton then
			control.IncrementButton:Hide()
		end

		local dropdown = control.Dropdown
		dropdown:SetPoint("LEFT", label, "RIGHT", 5, 0)
		dropdown:SetSize(200, 30)
		frame.Dropdown = dropdown

		local oldDropdown = CreateFrame("DropdownButton", nil, frame, "WowStyle1DropdownTemplate")
		oldDropdown:SetPoint("LEFT", label, "RIGHT", 5, 0)
		oldDropdown:SetSize(200, 30)
		oldDropdown:Hide()
		frame.OldDropdown = oldDropdown

		local summary = frame:CreateFontString(nil, nil, "GameFontHighlightSmall")
		summary:SetPoint("TOPLEFT", dropdown, "BOTTOMLEFT", 0, -2)
		summary:SetPoint("TOPRIGHT", dropdown, "BOTTOMRIGHT", 0, -2)
		summary:SetJustifyH("LEFT")
		summary:SetText("–")
		frame.Summary = summary

		return frame
	end, function(_, frame)
		frame:Hide()
		frame.layoutIndex = nil
		frame.summaryAnchored = nil
	end
end

local function normalizeColor(value)
	if type(value) == "table" then
		return value.r or value[1] or 1, value.g or value[2] or 1, value.b or value[3] or 1, value.a or value[4]
	elseif type(value) == "number" then
		return value, value, value
	end
	return 1, 1, 1
end

local function buildColor()
	local mixin = {}

	function mixin:Setup(data, selection)
		self.setting = data
		self.Label:SetText(data.name)
		self.ignoreInLayout = nil
		applyRowHeightOverride(self, selection and selection.parent, "color")
		local r, g, b, a = normalizeColor(data.get(lib.activeLayoutName, lib:GetActiveLayoutIndex()) or data.default)
		self.hasOpacity = not not (data.hasOpacity or a)
		self:SetColor(r, g, b, a)
	end

	function mixin:SetColor(r, g, b, a)
		self.r, self.g, self.b, self.a = r, g, b, a
		self.Swatch:SetColorTexture(r, g, b, a or 1)
	end

	function mixin:OnClick()
		local prev = { r = self.r or 1, g = self.g or 1, b = self.b or 1, a = self.a }
		Internal:ShowSettingsColorPicker(self, {
			r = prev.r,
			g = prev.g,
			b = prev.b,
			opacity = prev.a,
			hasOpacity = self.hasOpacity,
			swatchFunc = function()
				local r, g, b = ColorPickerFrame:GetColorRGB()
				local a = self.hasOpacity
					and (ColorPickerFrame.GetColorAlpha and ColorPickerFrame:GetColorAlpha() or prev.a)
				self:SetColor(r, g, b, a)
				self.setting.set(lib.activeLayoutName, { r = r, g = g, b = b, a = a }, lib:GetActiveLayoutIndex())
				Internal:RequestRefreshSettings()
			end,
			opacityFunc = function()
				if not self.hasOpacity then
					return
				end
				local r, g, b = ColorPickerFrame:GetColorRGB()
				local a = ColorPickerFrame.GetColorAlpha and ColorPickerFrame:GetColorAlpha() or prev.a
				self:SetColor(r, g, b, a)
				self.setting.set(lib.activeLayoutName, { r = r, g = g, b = b, a = a }, lib:GetActiveLayoutIndex())
				Internal:RequestRefreshSettings()
			end,
			cancelFunc = function()
				self:SetColor(prev.r, prev.g, prev.b, prev.a)
				self.setting.set(
					lib.activeLayoutName,
					{ r = prev.r, g = prev.g, b = prev.b, a = prev.a },
					lib:GetActiveLayoutIndex()
				)
				Internal:RequestRefreshSettings()
			end,
		})
	end

	function mixin:SetEnabled(enabled)
		if enabled then
			self.Button:Enable()
			self.Swatch:SetVertexColor(1, 1, 1, 1)
			self.Label:SetFontObject("GameFontHighlightMedium")
		else
			self.Button:Disable()
			self.Swatch:SetVertexColor(0.4, 0.4, 0.4, 1)
			self.Label:SetFontObject("GameFontDisable")
		end
	end

	return function()
		local frame = CreateFrame("Frame", nil, UIParent, "ResizeLayoutFrame")
		frame.fixedHeight = 32
		Mixin(frame, mixin)

		local label = frame:CreateFontString(nil, nil, "GameFontHighlightMedium")
		label:SetPoint("LEFT")
		label:SetWidth(100)
		label:SetJustifyH("LEFT")
		frame.Label = label

		local button = CreateFrame("Button", nil, frame)
		button:SetSize(COLOR_BUTTON_WIDTH, 22)
		button:SetPoint("LEFT", label, "RIGHT", 8, 0)

		local border = button:CreateTexture(nil, "BACKGROUND")
		border:SetColorTexture(0.7, 0.7, 0.7, 1)
		border:SetAllPoints()

		local swatch = button:CreateTexture(nil, "ARTWORK")
		swatch:SetPoint("TOPLEFT", 2, -2)
		swatch:SetPoint("BOTTOMRIGHT", -2, 2)
		swatch:SetColorTexture(1, 1, 1, 1)
		frame.Swatch = swatch

		button:SetScript("OnClick", function()
			frame:OnClick()
		end)
		frame.Button = button

		return frame
	end, function(_, frame)
		frame:Hide()
		frame.layoutIndex = nil
	end
end

local function buildCheckboxColor()
	local mixin = {}

	function mixin:Setup(data, selection)
		self.setting = data
		self.Label:SetText(data.name)
		self.ignoreInLayout = nil
		local selectionParent = selection and selection.parent
		local override = getRowHeightOverride(selectionParent, "checkboxColor")
			or getRowHeightOverride(selectionParent, "color")
		if override then
			self.fixedHeight = override
			self:SetHeight(override)
		end

		local value = data.get and data.get(lib.activeLayoutName, lib:GetActiveLayoutIndex())
		if value == nil then
			value = data.default
		end
		self.checked = not not value
		self.Check:SetChecked(self.checked)

		local colorVal
		if data.colorGet then
			colorVal = data.colorGet(lib.activeLayoutName, lib:GetActiveLayoutIndex())
		end
		if not colorVal then
			colorVal = data.colorDefault or { 1, 1, 1, 1 }
		end
		local r, g, b, a = normalizeColor(colorVal)
		self.hasOpacity = not not (data.hasOpacity or a)
		self:SetColor(r, g, b, a)
		self:UpdateColorEnabled()

		Util:ApplyTooltip(self, self, data.tooltip)
	end

	function mixin:UpdateColorEnabled()
		local enabled = self.checked
		if enabled then
			self.Button:Enable()
			self.Swatch:SetVertexColor(1, 1, 1, 1)
		else
			self.Button:Disable()
			self.Swatch:SetVertexColor(0.4, 0.4, 0.4, 1)
		end
	end

	function mixin:SetColor(r, g, b, a)
		self.r, self.g, self.b, self.a = r, g, b, a
		self.Swatch:SetColorTexture(r, g, b, a or 1)
	end

	function mixin:OnCheckboxClick()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		self.checked = not self.checked
		if self.setting.set then
			self.setting.set(lib.activeLayoutName, self.checked, lib:GetActiveLayoutIndex())
		end
		self:UpdateColorEnabled()
		Internal:RequestRefreshSettings()
	end

	function mixin:OnColorClick()
		local prev = { r = self.r or 1, g = self.g or 1, b = self.b or 1, a = self.a }
		local apply = self.setting.colorSet or self.setting.setColor
		if not apply then
			return
		end
		Internal:ShowSettingsColorPicker(self, {
			r = prev.r,
			g = prev.g,
			b = prev.b,
			opacity = prev.a,
			hasOpacity = self.hasOpacity,
			swatchFunc = function()
				local r, g, b = ColorPickerFrame:GetColorRGB()
				local a = self.hasOpacity
					and (ColorPickerFrame.GetColorAlpha and ColorPickerFrame:GetColorAlpha() or prev.a)
				self:SetColor(r, g, b, a)
				apply(lib.activeLayoutName, { r = r, g = g, b = b, a = a }, lib:GetActiveLayoutIndex())
				Internal:RequestRefreshSettings()
			end,
			opacityFunc = function()
				if not self.hasOpacity then
					return
				end
				local r, g, b = ColorPickerFrame:GetColorRGB()
				local a = ColorPickerFrame.GetColorAlpha and ColorPickerFrame:GetColorAlpha() or prev.a
				self:SetColor(r, g, b, a)
				apply(lib.activeLayoutName, { r = r, g = g, b = b, a = a }, lib:GetActiveLayoutIndex())
				Internal:RequestRefreshSettings()
			end,
			cancelFunc = function()
				self:SetColor(prev.r, prev.g, prev.b, prev.a)
				apply(
					lib.activeLayoutName,
					{ r = prev.r, g = prev.g, b = prev.b, a = prev.a },
					lib:GetActiveLayoutIndex()
				)
				Internal:RequestRefreshSettings()
			end,
		})
	end

	function mixin:SetEnabled(enabled)
		self.Check:SetEnabled(enabled)
		if not enabled then
			self.Button:Disable()
			self.Swatch:SetVertexColor(0.2, 0.2, 0.2, 1)
			self.Label:SetFontObject("GameFontDisable")
		else
			self:UpdateColorEnabled()
			self.Label:SetFontObject("GameFontHighlightMedium")
		end
	end

	return function()
		local frame = CreateFrame("Frame", nil, UIParent, "ResizeLayoutFrame")
		frame.fixedHeight = 32
		Mixin(frame, mixin)

		local check = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
		check:SetPoint("LEFT", -5, 0)
		check:SetScript("OnClick", function(btn)
			btn:GetParent():OnCheckboxClick()
		end)
		frame.Check = check

		local label = frame:CreateFontString(nil, nil, "GameFontHighlightMedium")
		label:SetPoint("LEFT", check, "RIGHT", 2, 0)
		label:SetWidth(175)
		label:SetJustifyH("LEFT")
		frame.Label = label

		local button = CreateFrame("Button", nil, frame)
		button:SetSize(COLOR_BUTTON_WIDTH, 22)
		button:SetPoint("LEFT", label, "RIGHT", 4, 0)

		local border = button:CreateTexture(nil, "BACKGROUND")
		border:SetColorTexture(0.7, 0.7, 0.7, 1)
		border:SetAllPoints()

		local swatch = button:CreateTexture(nil, "ARTWORK")
		swatch:SetPoint("TOPLEFT", 2, -2)
		swatch:SetPoint("BOTTOMRIGHT", -2, 2)
		swatch:SetColorTexture(1, 1, 1, 1)
		frame.Swatch = swatch

		button:SetScript("OnClick", function()
			frame:OnColorClick()
		end)
		frame.Button = button

		return frame
	end, function(_, frame)
		frame:Hide()
		frame.layoutIndex = nil
	end
end

local function buildDropdownColor()
	local mixin = {}

	function mixin:Setup(data, selection)
		self.setting = data
		self.Label:SetText(data.name)
		self.ignoreInLayout = nil
		local selectionParent = selection and selection.parent
		local override = getRowHeightOverride(selectionParent, "dropdownColor")
			or getRowHeightOverride(selectionParent, "dropdown")
		if override then
			self.fixedHeight = override
			self:SetHeight(override)
		end

		if data.useOldStyle then
			if self.OldDropdown then
				self.Control:Hide()
				self.OldDropdown:Show()
				self.Dropdown = self.OldDropdown
			end
		else
			if self.OldDropdown then
				self.OldDropdown:Hide()
			end
			self.Control:Show()
			self.Dropdown = self.Control.Dropdown
		end

		local function createEntries(rootDescription)
			if data.height then
				rootDescription:SetScrollMode(data.height)
			end
			local function getCurrent()
				return data.get(lib.activeLayoutName, lib:GetActiveLayoutIndex())
			end
			local function makeSetter(value)
				return function()
					data.set(lib.activeLayoutName, value, lib:GetActiveLayoutIndex())
					Internal:RequestRefreshSettings()
				end
			end
			if data.values then
				for _, value in next, data.values do
					rootDescription:CreateRadio(value.text, function()
						return getCurrent() == value.text
					end, makeSetter(value.value or value.text))
				end
			end
		end

		if data.generator then
			self.Dropdown:SetupMenu(function(owner, rootDescription)
				if data.height then
					rootDescription:SetScrollMode(data.height)
				end
				pcall(data.generator, owner, rootDescription, data)
			end)
		elseif data.values then
			self.Dropdown:SetupMenu(function(_, rootDescription)
				createEntries(rootDescription)
			end)
		end

		local colorVal
		if data.colorGet then
			colorVal = data.colorGet(lib.activeLayoutName, lib:GetActiveLayoutIndex())
		end
		if not colorVal then
			colorVal = data.colorDefault or { 1, 1, 1, 1 }
		end
		local r, g, b, a = normalizeColor(colorVal)
		self.hasOpacity = not not (data.hasOpacity or a)
		self:SetColor(r, g, b, a)

		Util:ApplyTooltip(self, self, data.tooltip)
	end

	function mixin:SetColor(r, g, b, a)
		self.r, self.g, self.b, self.a = r, g, b, a
		self.Swatch:SetColorTexture(r, g, b, a or 1)
	end

	function mixin:OnColorClick()
		local prev = { r = self.r or 1, g = self.g or 1, b = self.b or 1, a = self.a }
		local apply = self.setting.colorSet or self.setting.setColor
		if not apply then
			return
		end
		Internal:ShowSettingsColorPicker(self, {
			r = prev.r,
			g = prev.g,
			b = prev.b,
			opacity = prev.a,
			hasOpacity = self.hasOpacity,
			swatchFunc = function()
				local r, g, b = ColorPickerFrame:GetColorRGB()
				local a = self.hasOpacity
					and (ColorPickerFrame.GetColorAlpha and ColorPickerFrame:GetColorAlpha() or prev.a)
				self:SetColor(r, g, b, a)
				apply(lib.activeLayoutName, { r = r, g = g, b = b, a = a }, lib:GetActiveLayoutIndex())
				Internal:RequestRefreshSettings()
			end,
			opacityFunc = function()
				if not self.hasOpacity then
					return
				end
				local r, g, b = ColorPickerFrame:GetColorRGB()
				local a = ColorPickerFrame.GetColorAlpha and ColorPickerFrame:GetColorAlpha() or prev.a
				self:SetColor(r, g, b, a)
				apply(lib.activeLayoutName, { r = r, g = g, b = b, a = a }, lib:GetActiveLayoutIndex())
				Internal:RequestRefreshSettings()
			end,
			cancelFunc = function()
				self:SetColor(prev.r, prev.g, prev.b, prev.a)
				apply(
					lib.activeLayoutName,
					{ r = prev.r, g = prev.g, b = prev.b, a = prev.a },
					lib:GetActiveLayoutIndex()
				)
				Internal:RequestRefreshSettings()
			end,
		})
	end

	function mixin:SetEnabled(enabled)
		self.Dropdown:SetEnabled(enabled)
		if enabled then
			self.Button:Enable()
			self.Swatch:SetVertexColor(1, 1, 1, 1)
			self.Label:SetFontObject("GameFontHighlightMedium")
		else
			self.Button:Disable()
			self.Swatch:SetVertexColor(0.4, 0.4, 0.4, 1)
			self.Label:SetFontObject("GameFontDisable")
		end
	end

	return function()
		local frame = CreateFrame("Frame", nil, UIParent, "ResizeLayoutFrame")
		frame.fixedHeight = 32
		Mixin(frame, mixin)

		local label = frame:CreateFontString(nil, nil, "GameFontHighlightMedium")
		label:SetPoint("LEFT")
		label:SetWidth(100)
		label:SetJustifyH("LEFT")
		frame.Label = label

		-- modern control
		local control = CreateFrame("Frame", nil, frame, "SettingsDropdownWithButtonsTemplate")
		control:SetPoint("LEFT", label, "RIGHT", 5, 0)
		frame.Control = control

		if control.DecrementButton then
			control.DecrementButton:Hide()
		end
		if control.IncrementButton then
			control.IncrementButton:Hide()
		end

		local dropdown = control.Dropdown
		dropdown:SetPoint("LEFT", label, "RIGHT", 5, 0)
		dropdown:SetHeight(30)
		dropdown:SetWidth(175)
		frame.Dropdown = dropdown

		-- old style control (hidden by default)
		local oldDropdown = CreateFrame("DropdownButton", nil, frame, "WowStyle1DropdownTemplate")
		oldDropdown:SetPoint("LEFT", label, "RIGHT", 5, 0)
		oldDropdown:SetHeight(30)
		oldDropdown:SetWidth(175)
		oldDropdown:Hide()
		frame.OldDropdown = oldDropdown

		local button = CreateFrame("Button", nil, frame)
		button:SetSize(COLOR_BUTTON_WIDTH, 22)
		button:SetPoint("LEFT", frame.Dropdown, "RIGHT", 2, 0)

		local border = button:CreateTexture(nil, "BACKGROUND")
		border:SetColorTexture(0.7, 0.7, 0.7, 1)
		border:SetAllPoints()

		local swatch = button:CreateTexture(nil, "ARTWORK")
		swatch:SetPoint("TOPLEFT", 2, -2)
		swatch:SetPoint("BOTTOMRIGHT", -2, 2)
		swatch:SetColorTexture(1, 1, 1, 1)
		frame.Swatch = swatch

		button:SetScript("OnClick", function()
			frame:OnColorClick()
		end)
		frame.Button = button

		return frame
	end, function(_, frame)
		frame:Hide()
		frame.layoutIndex = nil
	end
end

local function formatInputValue(data, value)
	if data and data.formatter then
		local ok, formatted = pcall(data.formatter, value)
		if ok and formatted ~= nil then
			return tostring(formatted)
		end
	end
	if value == nil then
		return ""
	end
	return tostring(value)
end

local function buildInput()
	local mixin = {}

	function mixin:ApplyLayout()
		local data = self.setting or self.data
		local labelWidth = tonumber(data and data.labelWidth) or 100
		self.Label:SetWidth(labelWidth)
		local inputWidth = tonumber(data and data.inputWidth)
		self.Input:ClearAllPoints()
		self.Input:SetPoint("LEFT", self.Label, "RIGHT", 12, 0)
		local maxWidth = DEFAULT_INPUT_MAX_WIDTH
		local totalWidth = self:GetWidth() or 0
		if totalWidth > 0 then
			local available = totalWidth - labelWidth - 12 - 2
			if available < DEFAULT_INPUT_MIN_WIDTH then
				available = DEFAULT_INPUT_MIN_WIDTH
			end
			if available < maxWidth then
				maxWidth = available
			end
		end
		if inputWidth and inputWidth > 0 then
			if inputWidth > maxWidth then
				inputWidth = maxWidth
			end
			self.Input:SetWidth(inputWidth)
		else
			self.Input:SetWidth(maxWidth)
		end
	end

	function mixin:SetValue(value)
		self.currentValue = value
		self._suppressInput = true
		self.Input:SetText(formatInputValue(self.setting, value))
		self._suppressInput = nil
	end

	function mixin:CommitInput()
		if not Internal:CanCommitSettingsInput(self.Input) then
			return
		end
		if not self.setting or self.readOnly then
			self:SetValue(self.currentValue)
			return
		end
		local text = self.Input:GetText() or ""
		local value = text
		if self.numeric then
			local num = tonumber((text or ""):gsub(",", "."))
			if not num then
				self:SetValue(self.currentValue)
				return
			end
			value = num
		end
		if value ~= self.currentValue then
			self.setting.set(lib.activeLayoutName, value, lib:GetActiveLayoutIndex())
			self.currentValue = value
			Internal:RequestRefreshSettings()
		end
		self:SetValue(self.currentValue)
	end

	function mixin:Setup(data, selection)
		self.setting = data
		self.data = data
		self.Label:SetText(data.name or "")
		applyRowHeightOverride(self, selection and selection.parent, "input")

		self.numeric = not not data.numeric
		self.readOnly = not not data.readOnly
		self.selectAllOnFocus = data.selectAllOnFocus or self.readOnly

		if data.maxChars then
			self.Input:SetMaxLetters(data.maxChars)
		else
			self.Input:SetMaxLetters(0)
		end

		if data.justifyH then
			self.Input:SetJustifyH(data.justifyH)
		else
			self.Input:SetJustifyH("LEFT")
		end

		if data.inputHeight then
			self.Input:SetHeight(data.inputHeight)
		end

		local value = data.get(lib.activeLayoutName, lib:GetActiveLayoutIndex())
		if value == nil then
			value = data.default
		end
		self:SetValue(value)
		self:ApplyLayout()
		Util:ApplyTooltip(self, self.Input, data.tooltip)
	end

	function mixin:SetEnabled(enabled)
		if enabled then
			self.Input:Enable()
			self.Label:SetFontObject("GameFontHighlightMedium")
		else
			self.Input:Disable()
			self.Label:SetFontObject("GameFontDisable")
		end
	end

	return function()
		local frame = CreateFrame("Frame", nil, UIParent, "ResizeLayoutFrame")
		frame.fixedHeight = DEFAULT_SLIDER_HEIGHT
		frame:SetHeight(DEFAULT_SLIDER_HEIGHT)
		Mixin(frame, mixin)

		local label = frame:CreateFontString(nil, nil, "GameFontHighlightMedium")
		label:SetPoint("LEFT")
		label:SetWidth(100)
		label:SetJustifyH("LEFT")
		frame.Label = label

		local input = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
		input:SetAutoFocus(false)
		input:SetHeight(20)
		input:SetJustifyH("LEFT")
		input:SetScript("OnEnterPressed", function(box)
			box:ClearFocus()
			frame:CommitInput()
		end)
		input:SetScript("OnEscapePressed", function(box)
			frame:SetValue(frame.currentValue)
			box:ClearFocus()
		end)
		input:SetScript("OnEditFocusLost", function()
			frame:CommitInput()
		end)
		input:SetScript("OnEditFocusGained", function()
			if frame.selectAllOnFocus then
				input:HighlightText()
			end
		end)
		input:SetScript("OnTextChanged", function(box, userInput)
			if frame._suppressInput then
				return
			end
			if frame.readOnly and userInput then
				frame._suppressInput = true
				box:SetText(formatInputValue(frame.setting, frame.currentValue))
				box:HighlightText()
				frame._suppressInput = nil
			end
		end)
		frame.Input = input

		return frame
	end, function(_, frame)
		frame:Hide()
		frame.layoutIndex = nil
	end
end

local function buildSlider()
	local mixin = {}

	function mixin:Setup(data, selection)
		self.setting = data
		self.Label:SetText(data.name)
		self.ignoreInLayout = nil
		self.initInProgress = true
		self.formatters = {}
		local sliderHeight = getFrameSliderHeight(selection and selection.parent)
		if sliderHeight then
			self.fixedHeight = sliderHeight
			self:SetHeight(sliderHeight)
		end
		local formatter = data.formatter
		if not formatter then
			local stepHint = tonumber(data.valueStep)
			if stepHint and stepHint >= 1 and stepHint == math.floor(stepHint) then
				formatter = function(value)
					local n = tonumber(value) or 0
					if n >= 0 then
						n = math.floor(n + 0.5)
					else
						n = math.ceil(n - 0.5)
					end
					return tostring(n)
				end
			end
		end
		self.formatters[MinimalSliderWithSteppersMixin.Label.Right] =
			CreateMinimalSliderFormatter(MinimalSliderWithSteppersMixin.Label.Right, formatter)

		local minV = tonumber(data.minValue) or 0
		local maxV = tonumber(data.maxValue) or 1
		if maxV < minV then
			minV, maxV = maxV, minV
		end

		local stepSize = tonumber(data.valueStep) or 1
		if stepSize <= 0 then
			local span = maxV - minV
			stepSize = span > 0 and (span / 100) or 1
		end
		local steps = (maxV - minV) / stepSize
		if steps < 1 then
			steps = 1
		end

		local current = tonumber(data.get(lib.activeLayoutName, lib:GetActiveLayoutIndex()))
			or tonumber(data.default)
			or minV
		if current < minV then
			current = minV
		end
		if current > maxV then
			current = maxV
		end
		self.currentValue = current
		self.Slider:Init(current, minV, maxV, steps, self.formatters)

		if self.Input then
			if data.allowInput then
				self.Input:Show()
				self.Input:SetNumeric(false)
				local fmt = self.formatters and self.formatters[MinimalSliderWithSteppersMixin.Label.Right]
				self.Input:SetText(fmt and fmt(current) or tostring(current or ""))
				if self.Slider.RightText then
					self.Slider.RightText:Hide()
				end
			else
				self.Input:Hide()
				if self.Slider.RightText then
					self.Slider.RightText:Show()
				end
			end
		end

		self.initInProgress = false
		Util:ApplyTooltip(self, self, data.tooltip)
	end

	function mixin:OnSliderValueChanged(value)
		if not self.initInProgress and Internal:CanCommitSettingsMouse(self) then
			-- Avoid redundant setter calls on identical values (helps rapid slider drags).
			if value ~= self.currentValue then
				self.setting.set(lib.activeLayoutName, value, lib:GetActiveLayoutIndex())
				self.currentValue = value
				Internal:RequestRefreshSettings()
			end
			if self.Input and self.Input:IsShown() then
				local fmt = self.formatters and self.formatters[MinimalSliderWithSteppersMixin.Label.Right]
				self.Input:SetText(fmt and fmt(value) or tostring(value))
				if self.Slider.RightText and self.Slider.RightText:IsShown() then
					self.Slider.RightText:Hide()
				end
			end
		end
	end

	function mixin:SetEnabled(enabled)
		self.Slider:SetEnabled(enabled)
		self.Label:SetFontObject(enabled and "GameFontHighlight" or "GameFontDisable")
		if self.Input then
			if enabled then
				self.Input:Enable()
			else
				self.Input:Disable()
			end
		end
	end

	return function()
		local frame = CreateFrame("Frame", nil, UIParent, "EditModeSettingSliderTemplate")
		Mixin(frame, mixin)

		frame:SetHeight(DEFAULT_SLIDER_HEIGHT)
		frame.Slider:SetWidth(160)
		frame.Slider.MinText:Hide()
		frame.Slider.MaxText:Hide()
		frame.Label:SetPoint("LEFT")

		local input = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
		input:SetAutoFocus(false)
		input:SetSize(34, 20)
		input:SetJustifyH("CENTER")
		input:SetPoint("LEFT", frame.Slider, "RIGHT", 5, 0)
		input:Hide()
		frame.Input = input

		local function commitInput(box)
			if not Internal:CanCommitSettingsInput(box) then
				return
			end
			if not box:IsEnabled() then
				return
			end
			local owner = box:GetParent()
			local data = owner.setting
			if not data then
				return
			end
			local minV = tonumber(data.minValue) or 0
			local maxV = tonumber(data.maxValue) or 1
			if maxV < minV then
				minV, maxV = maxV, minV
			end
			local step = tonumber(data.valueStep) or 0
			if step <= 0 then
				step = 0
			end
			local inputText = (box:GetText() or ""):gsub(",", ".")
			local val = tonumber(inputText)
			if not val then
				local fmt = owner.formatters and owner.formatters[MinimalSliderWithSteppersMixin.Label.Right]
				box:SetText(
					fmt and owner.currentValue and fmt(owner.currentValue) or tostring(owner.currentValue or "")
				)
				return
			end
			if val < minV then
				val = minV
			end
			if val > maxV then
				val = maxV
			end
			if step and step > 0 then
				val = minV + math.floor((val - minV) / step + 0.5) * step
				if val < minV then
					val = minV
				end
				if val > maxV then
					val = maxV
				end
			end
			local fmt = owner.formatters and owner.formatters[MinimalSliderWithSteppersMixin.Label.Right]
			owner.Input:SetText(fmt and fmt(val) or tostring(val))
			owner.currentValue = val
			owner.Slider:SetValue(val)
			owner.setting.set(lib.activeLayoutName, val, lib:GetActiveLayoutIndex())
			Internal:RequestRefreshSettings()
			box:ClearFocus()
		end

		input:SetScript("OnEnterPressed", commitInput)
		input:SetScript("OnEscapePressed", function(box)
			local owner = box:GetParent()
			local currentValue = owner and owner.currentValue
			if currentValue ~= nil then
				local fmt = owner and owner.formatters and owner.formatters[MinimalSliderWithSteppersMixin.Label.Right]
				box:SetText(fmt and fmt(currentValue) or tostring(currentValue))
			end
			box:ClearFocus()
		end)
		input:SetScript("OnEditFocusLost", function(box)
			if box:HasFocus() then
				return
			end
			if box:GetText() ~= "" then
				commitInput(box)
			end
		end)

		frame:OnLoad()
		return frame
	end, function(_, frame)
		frame:Hide()
		frame.layoutIndex = nil
	end
end

local function buildDivider()
	return function()
		local frame = CreateFrame("Frame", nil, UIParent)
		frame.fixedHeight = 16
		frame:SetSize(330, 16)
		local tex = frame:CreateTexture(nil, "ARTWORK")
		tex:SetAllPoints()
		tex:SetTexture([[Interface\FriendsFrame\UI-FriendsFrame-OnlineDivider]])
		frame.Divider = tex
		function frame:ApplyLayout()
			local heading = self.Heading
			if heading and heading:IsShown() then
				heading:SetWidth(0)
				heading:SetWidth(math.max(1, math.min(heading:GetStringWidth(), self:GetWidth() - 48)))
			end
		end

		function frame:Setup(data, selection)
			self.setting = data
			local hasLabel = type(data.label) == "string" and data.label ~= ""
			if hasLabel and not self.Heading then
				local label = self:CreateFontString(nil, "OVERLAY", "GameFontNormal")
				local font, size, flags = label:GetFont()
				label:SetFont(font, size + 2, flags)
				label:SetPoint("CENTER")
				label:SetJustifyH("CENTER")
				label:SetWordWrap(false)
				self.Heading = label

				local faint = _G.CreateColor(1, 0.82, 0, 0.04)
				local strong = _G.CreateColor(1, 0.82, 0, 0.65)
				local left = self:CreateTexture(nil, "ARTWORK")
				left:SetPoint("LEFT", self, "LEFT", 4, 0)
				left:SetPoint("RIGHT", label, "LEFT", -8, 0)
				left:SetHeight(2)
				left:SetColorTexture(1, 1, 1, 1)
				left:SetGradient("HORIZONTAL", faint, strong)
				self.HeadingLeft = left

				local right = self:CreateTexture(nil, "ARTWORK")
				right:SetPoint("LEFT", label, "RIGHT", 8, 0)
				right:SetPoint("RIGHT", self, "RIGHT", -4, 0)
				right:SetHeight(2)
				right:SetColorTexture(1, 1, 1, 1)
				right:SetGradient("HORIZONTAL", strong, faint)
				self.HeadingRight = right
			end
			self.Divider:SetShown(not hasLabel)
			if self.Heading then
				self.Heading:SetShown(hasLabel)
				self.HeadingLeft:SetShown(hasLabel)
				self.HeadingRight:SetShown(hasLabel)
				if hasLabel then
					self.Heading:SetText(data.label)
					self:ApplyLayout()
				end
			end
			local height = getRowHeightOverride(selection and selection.parent, "divider") or (hasLabel and 20 or 16)
			self.fixedHeight = height
			self:SetHeight(height)
			self.Divider:SetHeight(height)
		end
		return frame
	end, function(_, frame)
		frame:Hide()
		frame.layoutIndex = nil
		frame.ignoreInLayout = nil
	end
end

local getDialogFrame
local getDialogSettings

local function buildCollapsible()
	return function()
		local button = CreateFrame("Button", nil, UIParent, "UIMenuButtonStretchTemplate")
		button.fixedHeight = 24
		button:SetSize(330, 24)
		local hl = button:GetHighlightTexture()
		if hl then
			hl:SetAlpha(0)
		end

		local label = button:CreateFontString(nil, nil, "GameFontNormal")
		label:SetPoint("LEFT", 10, 0)
		label:SetJustifyH("LEFT")
		label:SetWidth(270)
		button.Label = label

		local collapseIcon = button:CreateTexture(nil, "ARTWORK")
		collapseIcon:SetSize(16, 16)
		collapseIcon:SetPoint("RIGHT", -6, 0)
		button.CollapseIcon = collapseIcon

		local function updateIcon(collapsed)
			if collapsed then
				button.CollapseIcon:SetTexture([[Interface\Buttons\UI-PlusButton-Up]])
			else
				button.CollapseIcon:SetTexture([[Interface\Buttons\UI-MinusButton-Up]])
			end
		end

		function button:Setup(data, selection)
			self.setting = data
			self.selection = selection
			self.Label:SetText(data.name or "")

			local selectionParent = selection and selection.parent
			applyRowHeightOverride(self, selectionParent, "collapsible")
			if not selectionParent and Internal.dialog then
				selectionParent = getDialogFrame(Internal.dialog)
			end

			local collapsed = not not data.defaultCollapsed
			local stored
			if selectionParent then
				stored = Collapse:Get(selectionParent, data.id or data.name)
			end
			if stored ~= nil then
				collapsed = not not stored
			end
			if data.getCollapsed then
				local ok, val = pcall(data.getCollapsed, lib.activeLayoutName, lib:GetActiveLayoutIndex())
				if ok and val ~= nil then
					collapsed = not not val
				end
			end
			if selectionParent and stored == nil and data.defaultCollapsed ~= nil then
				Collapse:Set(selectionParent, data.id or data.name, collapsed)
			end

			self.collapsed = collapsed
			updateIcon(collapsed)

			self:SetScript("OnClick", function()
				local newState = not self.collapsed
				self.collapsed = newState
				updateIcon(newState)
				local touched = { data }
				if data.setCollapsed then
					data.setCollapsed(lib.activeLayoutName, newState, lib:GetActiveLayoutIndex())
				elseif selectionParent then
					Collapse:Set(selectionParent, data.id or data.name, newState)
				end
				if State.collapseExclusiveFlags[selectionParent] and newState == false then
					local dialog = Internal.dialog
					local settings
					if dialog and getDialogFrame(dialog) == selectionParent then
						settings = getDialogSettings(dialog)
					else
						settings = Internal:GetFrameSettings(selectionParent)
					end
					if settings then
						for _, other in ipairs(settings) do
							if other ~= data and other.kind == lib.SettingType.Collapsible then
								local otherId = other.id or other.name
								if other.setCollapsed then
									other.setCollapsed(lib.activeLayoutName, true, lib:GetActiveLayoutIndex())
								elseif selectionParent then
									Collapse:Set(selectionParent, otherId, true)
								end
								touched[#touched + 1] = other
							end
						end
					end
				end
				Internal:RefreshSettings()
				Internal:RefreshSettingValues(touched)
			end)
		end

		function button:SetEnabled(enabled)
			if enabled then
				self:Enable()
				self.Label:SetFontObject("GameFontNormal")
			else
				self:Disable()
				self.Label:SetFontObject("GameFontDisable")
			end
		end

		return button
	end, function(_, frame)
		frame:Hide()
		frame.layoutIndex = nil
		frame.ignoreInLayout = nil
		frame.selection = nil
		frame.setting = nil
		frame.collapsed = nil
		frame:SetScript("OnClick", nil)
	end
end

local function buildSortableList()
	local height = 32
	local function decorate(frame)
		local bg = frame:CreateTexture(nil, "BACKGROUND")
		bg:SetPoint("TOPLEFT", 0, -1)
		bg:SetPoint("BOTTOMRIGHT", 0, 1)
		bg:SetColorTexture(0.095, 0.085, 0.065, 0.85)
		frame.background = bg
		local text = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		text:SetPoint("LEFT", 10, 0)
		text:SetPoint("RIGHT", -10, 0)
		text:SetJustifyH("LEFT")
		text:SetWordWrap(false)
		frame.text = text
	end

	-- Draw the card outline locally. The character selection templates only exist at login.
	local function outline(frame, r, g, b)
		for _, edge in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
			local line = frame:CreateTexture(nil, "OVERLAY")
			line:SetColorTexture(r, g, b, 0.9)
			if edge == "TOP" or edge == "BOTTOM" then
				line:SetPoint(edge .. "LEFT", 0, 0)
				line:SetPoint(edge .. "RIGHT", 0, 0)
				line:SetHeight(1)
			else
				line:SetPoint("TOP" .. edge, 0, 0)
				line:SetPoint("BOTTOM" .. edge, 0, 0)
				line:SetWidth(1)
			end
		end
	end

	local function showDestination(row, target, swap)
		if not target and not row.destination then return end
		if not row.destination then
			local frame = CreateFrame("Frame", nil, row)
			outline(frame, 0.43, 0.95, 0.21)
			local tint = frame:CreateTexture(nil, "BACKGROUND")
			tint:SetAllPoints(frame)
			tint:SetColorTexture(0.35, 0.9, 0.12, 0.13)
			row.destination = frame
		end
		local frame = row.destination
		frame:ClearAllPoints()
		frame:SetShown(target ~= nil)
		if not target then return end
		local button = row.buttons[target]
		-- The scroll viewport clips any border outside the row.
		frame:SetFrameLevel(button:GetFrameLevel() + 1)
		if swap then
			frame:SetPoint("TOPLEFT", button, "TOPLEFT", 0, 0)
			frame:SetPoint("TOPRIGHT", button, "TOPRIGHT", 0, 0)
			frame:SetHeight(height)
		else
			local edge = target < row.from and "TOP" or "BOTTOM"
			frame:SetPoint("TOPLEFT", button, edge .. "LEFT", 0, 1)
			frame:SetPoint("TOPRIGHT", button, edge .. "RIGHT", 0, 1)
			frame:SetHeight(2)
		end
	end

	local function showGhost(row)
		local ghost = row.ghost
		if not ghost then
			ghost = CreateFrame("Frame", nil, UIParent)
			ghost:SetFrameStrata("TOOLTIP")
			ghost:SetClampedToScreen(true)
			ghost:EnableMouse(false)
			decorate(ghost)
			outline(ghost, 0.78, 0.72, 0.56)
			ghost.background:SetColorTexture(0.065, 0.055, 0.035, 0.78)
			ghost.text:SetTextColor(1, 0.82, 0.36)
			row.ghost = ghost
		end
		ghost.text:SetText(row.labels[row.keys[row.from]])
		ghost:SetScale(row:GetEffectiveScale() / UIParent:GetEffectiveScale())
		ghost:SetSize(row:GetWidth(), height)
		ghost:Show()
	end

	local function paint(row, target, swap)
		for i = 1, #row.keys do
			local dim = i == row.from or (swap and i == target)
			row.buttons[i]:SetAlpha(dim and 0.4 or (row.enabled and 1 or 0.45))
		end
		showDestination(row, target, swap)
		row.target, row.swap = target, swap
	end

	local function cancel(row)
		row.grabX, row.grabY = nil, nil
		if not row.from then return end
		-- OnDragStop can finish a drag without the shared OnMouseUp hook.
		-- Release this press before Setup advances the pooled row version.
		local owners = Internal.settingsMouseOwners
		local owner = owners and owners.LeftButton
		if owner and owner.row == row and owner.version == row.token.version and not owner.discard then
			owners.LeftButton = nil
		end
		row:SetScript("OnUpdate", nil)
		if row.pressX then
			row.pressX, row.pressY, row.from, row.token = nil, nil, nil, nil
			return
		end
		row.ghost:Hide()
		row.from, row.token = nil, nil
		paint(row)
		for i = 1, #row.keys do
			local button = row.buttons[i]
			Util:ApplyTooltip(button, button, row.setting.tooltip)
		end
	end

	local function update(row)
		if not Internal:IsSettingsRowCurrent(row.token) or isInCombat() then
			cancel(row)
			return
		end
		local x, y = GetCursorPosition()
		-- Respond to small movements before the client's drag event, but ignore click jitter.
		if row.pressX then
			local dx, dy = x - row.pressX, y - row.pressY
			if dx * dx + dy * dy < 4 then return end
			row.pressX, row.pressY = nil, nil
			local button = row.buttons[row.from]
			if GameTooltip and GameTooltip:IsOwned(button) then GameTooltip:Hide() end
			for i = 1, #row.keys do Util:ApplyTooltip(row.buttons[i], row.buttons[i], nil) end
			showGhost(row)
			paint(row)
		end
		local scale = row.ghost:GetEffectiveScale()
		row.ghost:ClearAllPoints()
		row.ghost:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", (x + row.grabX) / scale, (y + row.grabY) / scale)
		local target
		for i = 1, #row.keys do
			if row.buttons[i]:IsMouseOver() then target = i; break end
		end
		local swap
		if target then
			local hovered = target
			local offset = row.buttons[target]:GetTop() - y / row:GetEffectiveScale()
			-- The middle swaps rows. The outer quarters insert before or after.
			if offset < height / 4 or offset > height * 0.75 then
				if offset > height * 0.75 then target = target + 1 end
				if target > row.from then target = target - 1 end
			else
				swap = true
			end
			-- Inserting next to the source would be a no-op. Let the adjacent row accept the swap.
			if hovered == row.from then
				target, swap = nil, nil
			elseif target == row.from then
				target, swap = hovered, true
			end
		end
		if target ~= row.target or swap ~= row.swap then paint(row, target, swap) end
	end

	local function start(button, mouse)
		local row = button:GetParent()
		if mouse ~= "LeftButton" or row.from then return end
		if not row.enabled or isInCombat() or #row.keys < 2 then return end
		local token = Internal.settingsMouseOwners and Internal.settingsMouseOwners.LeftButton
		if token and (token.row ~= row or token.discard or not Internal:IsSettingsRowCurrent(token)) then return end
		row.from, row.token = button.index, token or Internal:CaptureSettingsRow(row)
		row.pressX, row.pressY = GetCursorPosition()
		local scale = button:GetEffectiveScale()
		row.grabX = button:GetLeft() * scale - row.pressX
		row.grabY = button:GetTop() * scale - row.pressY
		row:SetScript("OnUpdate", update)
	end

	local function stop(button, mouse)
		if mouse and mouse ~= "LeftButton" then return end
		local row = button:GetParent()
		if row.from ~= button.index then return end
		update(row)
		local from, target, token, swap = row.from, row.target, row.token, row.swap
		cancel(row)
		if not target or from == target or not row:IsVisible() then return end
		local data, name, index = row.setting, lib.activeLayoutName, lib:GetActiveLayoutIndex()
		if not evaluateVisibility(data, name, index) then return end
		if data.isEnabled and data.isEnabled(name, index) == false then return end
		if data.disabled and data.disabled(name, index) then return end
		local current = data.get(name, index)
		if not Internal:IsSettingsRowCurrent(token) or #current ~= #row.keys then return end
		local keys = {}
		for i, key in ipairs(row.keys) do
			if current[i] ~= key then return end
			keys[i] = key
		end
		if swap then
			keys[from], keys[target] = keys[target], keys[from]
		else
			table.insert(keys, target, table.remove(keys, from))
		end
		data.set(name, keys, index)
		if Internal:IsSettingsRowCurrent(token) then row:Setup(data, row.selection) end
	end

	local function createButton(row, i)
		local button = CreateFrame("Button", nil, row)
		button.index = i
		button:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -(i - 1) * height)
		button:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, -(i - 1) * height)
		button:SetHeight(height)
		decorate(button)
		outline(button, 0.26, 0.23, 0.18)
		local hover = button:CreateTexture(nil, "HIGHLIGHT")
		hover:SetAllPoints(button.background)
		hover:SetColorTexture(1, 0.86, 0.5, 0.09)
		button:RegisterForDrag("LeftButton")
		button:SetScript("OnMouseDown", start)
		button:SetScript("OnMouseUp", stop)
		button:SetScript("OnDragStop", stop)
		return button
	end

	return function()
		local row = CreateFrame("Frame", nil, UIParent)
		row.buttons, row.enabled = {}, true
		row:SetScript("OnHide", cancel)
		function row:SetEnabled(enabled)
			if not enabled then cancel(self) end
			self.enabled = enabled
			for i = 1, #self.keys do
				self.buttons[i]:SetEnabled(enabled and #self.keys > 1)
				self.buttons[i]:SetAlpha(enabled and 1 or 0.45)
			end
		end
		function row:Setup(data, selection)
			cancel(self)
			self.setting, self.selection = data, selection
			self.labels, self.keys = {}, {}
			for _, item in ipairs(data.items) do self.labels[item.key] = item.label end
			for i, key in ipairs(data.get(lib.activeLayoutName, lib:GetActiveLayoutIndex())) do
				self.keys[i] = key
				local button = self.buttons[i] or createButton(self, i)
				self.buttons[i] = button
				button.text:SetText(self.labels[key])
				Util:ApplyTooltip(button, button, data.tooltip)
				button:Show()
			end
			for i = #self.keys + 1, #self.buttons do self.buttons[i]:Hide() end
			self.fixedHeight = math.max(1, #self.keys * height)
			self:SetHeight(self.fixedHeight)
			self:SetEnabled(self.enabled)
		end
		return row
	end, function(_, row)
		cancel(row)
		row:Hide()
		for _, button in ipairs(row.buttons) do Util:ApplyTooltip(button, button, nil) end
		row.setting, row.selection, row.labels, row.keys = nil, nil, nil, nil
		row.layoutIndex, row.fixedWidth, row.fixedHeight, row.ignoreInLayout = nil, nil, nil, nil
		row.enabled = true
	end
end

local function buildButton()
	return function()
		return CreateFrame("Button", nil, UIParent, "EditModeSystemSettingsDialogExtraButtonTemplate")
	end, function(_, frame)
		frame:Hide()
		frame.layoutIndex = nil
		frame.fixedWidth = nil
		frame.ignoreInLayout = nil
	end
end

-- Slider pool is used by checkbox+color / dropdown+color etc
local builders = {
	[lib.SettingType.Checkbox] = buildCheckbox,
	[lib.SettingType.Dropdown] = buildDropdown,
	[lib.SettingType.SoundDropdown] = buildDropdown,
	[lib.SettingType.MultiDropdown] = buildMultiDropdown,
	[lib.SettingType.Slider] = buildSlider,
	[lib.SettingType.Input] = buildInput,
	[lib.SettingType.Color] = buildColor,
	[lib.SettingType.CheckboxColor] = buildCheckboxColor,
	[lib.SettingType.DropdownColor] = buildDropdownColor,
	[lib.SettingType.Divider] = buildDivider,
	[lib.SettingType.SortableList] = buildSortableList,
	[lib.SettingType.Collapsible] = buildCollapsible,
	[lib.SettingType.Action] = function()
		return function()
			local button = CreateFrame("Button", nil, UIParent, "UIPanelButtonTemplate")
			button.fixedHeight = 24
			button:SetHeight(button.fixedHeight)

			function button:Setup(data, selection)
				self.setting, self.selection = data, selection
				self:SetText(data.name or "")
				local token = Internal:CaptureSettingsRow(self)
				self:SetScript("OnClick", function()
					if isInCombat() or not self:IsVisible() or not self:IsEnabled() or not Internal:CanCommitSettingsMouse(self)
						or not Internal:IsSettingsRowCurrent(token, true)
					then
						return
					end
					local layoutName, layoutIndex = lib.activeLayoutName, lib:GetActiveLayoutIndex()
					local generation = lib:GetContextGeneration()
					if not evaluateVisibility(data, layoutName, layoutIndex) then
						return
					end
					if data.isEnabled then
						local ok, enabled = pcall(data.isEnabled, layoutName, layoutIndex)
						if not ok or enabled == false then
							return
						end
					elseif data.disabled then
						local ok, disabled = pcall(data.disabled, layoutName, layoutIndex)
						if ok and disabled == true then
							return
						end
					end
					if isInCombat() or generation ~= lib:GetContextGeneration() or not Internal:IsSettingsRowCurrent(token, true) then
						return
					end
					if data.onClick then
						securecallfunction(data.onClick, layoutName, layoutIndex)
					end
					Internal:RequestRefreshSettings()
				end)
				Util:ApplyTooltip(self, self, data.tooltip)
			end
			return button
		end, function(_, button)
			button:Hide()
			button:SetScript("OnClick", nil)
			Util:ApplyTooltip(button, button, nil)
			button.setting, button.selection = nil, nil
			button.layoutIndex, button.fixedWidth, button.ignoreInLayout = nil, nil, nil
		end
	end,
	button = buildButton,
}

for kind, maker in pairs(builders) do
	local creator, resetter = maker()
	Pools:Create(kind, creator, resetter)
end

-- Read caches live only for one synchronous render. Later dropdown callbacks
-- and other events must resolve their current settings independently.
function Internal:GetSettingsReadCache(owner)
	local scope = self.settingsReadScope
	if not scope then return nil end
	local cache = scope.caches[owner]
	if not cache then cache = {}; scope.caches[owner] = cache end
	return cache
end

function Internal:InvalidateSettingsReadCache(owner)
	local scope = self.settingsReadScope
	while scope do
		scope.caches[owner] = nil
		scope = scope.parent
	end
end

function Internal:WithSettingsReadScope(callback, ...)
	local previous = self.settingsReadScope
	self.settingsReadScope = { parent = previous, caches = {} }
	local function finish(ok, ...)
		self.settingsReadScope = previous
		-- A nested render may normalize or replace settings used by its caller.
		if previous then previous.caches = {} end
		if not ok then error((...), 0) end
		return ...
	end
	return finish(pcall(callback, ...))
end

function Internal:IsSettingShown(data)
	return evaluateVisibility(data, lib.activeLayoutName)
end

function Internal:LayoutSettingsRow(row, data, width)
	width = math.max(1, width)
	local kind, types = data.kind, lib.SettingType
	local label = row.Label
	if not label or kind == types.Divider or kind == types.Collapsible then return end
	local rightInset, gap = 2, 8
	local labelWidth = math.min(180, math.max(100, math.floor((width - gap) * 0.39)))
	if data.labelWidth then labelWidth = math.max(1, math.min(tonumber(data.labelWidth) or labelWidth, width - 108)) end
	local controlX = labelWidth + gap
	local controlWidth = math.max(80, width - controlX - rightInset)
	local function labelAt(left, available)
		label:ClearAllPoints()
		label:SetPoint("LEFT", row, "LEFT", left, 0)
		label:SetWidth(math.max(1, available))
		label:SetHeight(0)
		label:SetWordWrap(true)
	end
	local function rightAlign(control)
		control:ClearAllPoints()
		control:SetPoint("RIGHT", row, "RIGHT", -rightInset, 0)
	end
	if kind == types.Checkbox then
		labelAt(32, width - 32 - rightInset)
	elseif kind == types.Color then
		rightAlign(row.Button)
		labelAt(0, width - row.Button:GetWidth() - gap - rightInset)
	elseif kind == types.CheckboxColor then
		rightAlign(row.Button)
		labelAt(29, width - 29 - row.Button:GetWidth() - gap - rightInset)
	elseif kind == types.Slider then
		labelAt(0, labelWidth)
		local value = data.allowInput and row.Input or row.Slider.RightText
		local valueWidth = math.min(64, math.max(38, value and value.GetStringWidth and value:GetStringWidth() + 10 or 38))
		row.Slider:ClearAllPoints()
		row.Slider:SetPoint("LEFT", row, "LEFT", controlX, 0)
		row.Slider:SetWidth(math.max(40, controlWidth - valueWidth - 6))
		if row.Input then rightAlign(row.Input); row.Input:SetWidth(valueWidth) end
		if row.Slider.RightText then rightAlign(row.Slider.RightText); row.Slider.RightText:SetWidth(valueWidth); row.Slider.RightText:SetJustifyH("RIGHT") end
	elseif kind == types.Dropdown or kind == types.SoundDropdown or kind == types.MultiDropdown or kind == types.DropdownColor then
		labelAt(0, labelWidth)
		if kind == types.DropdownColor then
			rightAlign(row.Button)
			controlWidth = math.max(1, controlWidth - row.Button:GetWidth() - 4)
		end
		if row.Control then
			row.Control:ClearAllPoints()
			row.Control:SetPoint("LEFT", row, "LEFT", controlX, 0)
			row.Control:SetSize(controlWidth, 30)
		end
		for _, dropdown in pairs({ row.Control and row.Control.Dropdown, row.OldDropdown }) do
			dropdown:ClearAllPoints()
			dropdown:SetPoint("LEFT", row, "LEFT", controlX, 0)
			dropdown:SetWidth(controlWidth)
		end
		if row.RefreshSummary then row.summaryAnchored = nil; row:RefreshSummary() end
	elseif kind == types.Input then
		labelAt(0, labelWidth)
		rightAlign(row.Input)
		row.Input:SetWidth(controlWidth)
	end
	if kind == types.MultiDropdown and row.UpdateMultiDropdownHeight then
		row:UpdateMultiDropdownHeight()
		return
	end
	row._navigationBaseHeight = row._navigationBaseHeight or row:GetHeight()
	local height = math.max(row._navigationBaseHeight, label:GetStringHeight() + 4)
	row.fixedHeight = height
	row:SetHeight(height)
end

function Internal.CreateSettingsView(_, parent)
	local view = { parent = parent, pools = {}, rows = {} }
	function view:Release()
		for _, pool in pairs(self.pools) do
			pool:ReleaseAll()
		end
		self.rows = {}
	end
	function view:IsSettingShown(data) return evaluateVisibility(data, lib.activeLayoutName) end
	local function render(self, settings, selection)
		self:Release()
		local layoutName, layoutIndex = lib.activeLayoutName, lib:GetActiveLayoutIndex()
		local offset, pendingDivider = 0, nil
		local function append(data)
			local maker = builders[data.kind]
			if not maker or data.kind == lib.SettingType.Collapsible or data.kind == "button" then return end
			local pool = self.pools[data.kind]
			if not pool then
				local creator, resetter = maker()
				pool = CreateUnsecuredObjectPool(function(...)
					local row = Internal:InitializeSettingsRow(creator(...))
					row._settingsViewDefaultHeight = row:GetHeight()
					row._settingsViewDefaultFixedHeight = row.fixedHeight
					return row
				end, function(owner, row, ...)
					Internal:RetireSettingsRow(row)
					resetter(owner, row, ...)
					row:ClearAllPoints()
					row.setting, row.selection = nil, nil
				end)
				self.pools[data.kind] = pool
			end
			local row = pool:Acquire()
			row:SetParent(self.parent)
			row.fixedWidth = self.parent:GetWidth()
			ApplySettingsRowWidth(row, self.parent)
			row.fixedHeight = row._settingsViewDefaultFixedHeight
			row:SetHeight(row.fixedHeight or row._settingsViewDefaultHeight)
			row:Setup(data, selection)
			row._navigationBaseHeight = row.fixedHeight or row:GetHeight()
			row.setting = data
			if row.SetEnabled then
				local enabled = true
				if data.isEnabled then
					local ok, result = pcall(data.isEnabled, layoutName, layoutIndex)
					enabled = ok and result ~= false
				elseif data.disabled then
					local ok, result = pcall(data.disabled, layoutName, layoutIndex)
					enabled = not (ok and result == true)
				end
				row:SetEnabled(enabled)
			end
			Internal:LayoutSettingsRow(row, data, row.fixedWidth)
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", self.parent, "TOPLEFT", 0, -offset)
			row:Show()
			if row.Layout then row:Layout() end
			row._settingsViewOffset = offset
			self.rows[data] = row
			offset = offset + row:GetHeight() + getFrameSettingsSpacing(selection and selection.parent)
		end
		for _, data in ipairs(settings) do
			local visible = evaluateVisibility(data, layoutName, layoutIndex)
			if data.kind == lib.SettingType.Divider then
				pendingDivider = visible and data or nil
			elseif visible then
				if pendingDivider then
					if offset > 0 or (pendingDivider.name and pendingDivider.name ~= "") or (type(pendingDivider.label) == "string" and pendingDivider.label ~= "") then
						append(pendingDivider)
					end
					pendingDivider = nil
				end
				append(data)
			end
		end
		self.parent:SetHeight(math.max(1, offset))
		return self.rows
	end
	function view:Render(settings, selection) return Internal:WithSettingsReadScope(render, self, settings, selection) end
	return view
end

-- Dialog ---------------------------------------------------------------------------
local Dialog = {}

local function saveDialogPosition(dialog)
	if not dialog then
		return
	end
	local point, _, relativePoint, x, y = dialog:GetPoint(1)
	if not point then
		return
	end
	Internal.dialogSavedPoint = {
		point = point,
		relativePoint = relativePoint or point,
		x = x or 0,
		y = y or 0,
	}
end

local function applyDialogPosition(dialog)
	if not dialog then
		return
	end
	dialog:ClearAllPoints()
	local pos = Internal.dialogSavedPoint
	if pos then
		dialog:SetPoint(pos.point, UIParent, pos.relativePoint or pos.point, pos.x or 0, pos.y or 0)
	else
		dialog:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -250, 250)
	end
end

local function setResetVisibility(buttonsFrame, visible)
	if not buttonsFrame then
		return
	end
	if visible then
		buttonsFrame.ignoreInLayout = nil
		buttonsFrame:Show()
	else
		buttonsFrame.ignoreInLayout = true
		buttonsFrame:Hide()
	end
end

function getDialogFrame(dialog)
	if not dialog then
		return nil
	end
	local context = dialog.context
	if type(context) == "table" and context.frame then
		return context.frame
	end
	return dialog.selection and dialog.selection.parent or nil
end

local function getDialogTitle(dialog)
	if not dialog then
		return ""
	end
	local context = dialog.context
	if type(context) == "table" and type(context.title) == "string" and context.title ~= "" then
		return context.title
	end
	local frame = getDialogFrame(dialog)
	if not frame then
		return ""
	end
	return frame.editModeName or (frame.GetName and frame:GetName()) or ""
end

function getDialogSettings(dialog)
	if not dialog then
		return nil, 0
	end
	local context = dialog.context
	local settings = type(context) == "table" and context.settings or nil
	if type(settings) == "table" then
		return settings, #settings
	end
	local frame = getDialogFrame(dialog)
	if frame then
		if dialog.checkedFrameSettings then
			local registered = State.settingSheets[frame]
			return registered, registered and #registered or 0
		end
		return Internal:GetFrameSettings(frame)
	end
	return nil, 0
end

local function getDialogButtons(dialog)
	if not dialog then
		return nil, 0
	end
	local context = dialog.context
	local buttons = type(context) == "table" and context.buttons or nil
	if type(buttons) == "table" then
		return buttons, #buttons
	end
	local frame = getDialogFrame(dialog)
	if frame then
		return Internal:GetFrameButtons(frame)
	end
	return nil, 0
end

local function normalizeDialogButtonLayout(data)
	local layout = type(data) == "table" and tostring(data.layout or ""):lower() or ""
	if layout == "compact" or layout == "grid" or layout == "half" then
		return "compact"
	end
	return "full"
end

local function setDialogButtonContainerVisible(container, visible)
	if not container then
		return
	end
	if visible then
		container.ignoreInLayout = nil
		container:Show()
	else
		container.ignoreInLayout = true
		container:Hide()
	end
end

local function getDialogButtonAreaWidth(dialog)
	local width = dialog and dialog.Settings and dialog.Settings:GetWidth() or 0
	if not width or width < 1 then
		width = dialog and dialog.SettingsScroll and dialog.SettingsScroll:GetWidth() or 0
	end
	if not width or width < 1 then
		width = 330
	end
	return width
end

local function getDialogButtonsReservedHeight(dialog)
	local buttonsRoot = dialog and dialog.Buttons
	if not (buttonsRoot and buttonsRoot.IsShown and buttonsRoot:IsShown()) then
		return 0
	end

	if buttonsRoot.Layout then
		buttonsRoot:Layout()
	end

	local height = tonumber(buttonsRoot:GetHeight()) or 0
	if height <= 0 then
		return 0
	end

	local spacingFromSettings = 12
	return height + spacingFromSettings
end

local function applyDialogButtonWidths(dialog)
	if not (dialog and dialog.Buttons) then
		return
	end

	local width = getDialogButtonAreaWidth(dialog)
	local buttonsRoot = dialog.Buttons
	buttonsRoot:SetWidth(width)

	local primary = buttonsRoot.Primary or buttonsRoot
	local compact = buttonsRoot.Compact
	local reset = buttonsRoot.Reset

	if primary then
		primary:SetWidth(width)
		for _, child in ipairs({ primary:GetChildren() }) do
			if child and child.SetWidth then
				child.fixedWidth = width
				child:SetWidth(width)
			end
		end
		if primary.Layout then
			primary:Layout()
		end
	end

	if compact then
		compact:SetWidth(width)
		local columns = compact.stride or 2
		if columns < 1 then
			columns = 1
		end
		local spacing = tonumber(compact.childXPadding) or DEFAULT_SETTINGS_SPACING
		local totalSpacing = spacing * math.max(0, columns - 1)
		local columnWidth = math.floor((width - totalSpacing) / columns)
		if columnWidth < 1 then
			columnWidth = width
		end
		for _, child in ipairs({ compact:GetChildren() }) do
			if child and child.SetWidth then
				child.fixedWidth = columnWidth
				child:SetWidth(columnWidth)
			end
		end
		if compact.Layout then
			compact:Layout()
		end
	end

	if reset then
		reset:SetWidth(width)
		for _, child in ipairs({ reset:GetChildren() }) do
			if child and child.SetWidth then
				child.fixedWidth = width
				child:SetWidth(width)
			end
		end
		if reset.Layout then
			reset:Layout()
		end
	end

	if buttonsRoot.Layout then
		buttonsRoot:Layout()
	end
end

local function getDialogSettingsSpacing(dialog)
	local context = dialog and dialog.context
	if type(context) == "table" and context.settingsSpacing ~= nil then
		return normalizeSpacing(context.settingsSpacing, DEFAULT_SETTINGS_SPACING)
	end
	return getFrameSettingsSpacing(getDialogFrame(dialog))
end

local function getDialogSettingsMaxHeight(dialog)
	local context = dialog and dialog.context
	if type(context) == "table" then
		local override = context.settingsMaxHeight
		if override == nil then
			override = context.maxSettingsHeight
		end
		if override ~= nil then
			return normalizePositive(override, nil)
		end
	end
	return getFrameSettingsMaxHeight(getDialogFrame(dialog))
end

local function getDialogShowSettingsReset(dialog)
	local context = dialog and dialog.context
	if type(context) == "table" and context.showSettingsReset ~= nil then
		return context.showSettingsReset == true
	end
	local frame = getDialogFrame(dialog)
	local showSettingsReset = frame and State.settingsResetToggles[frame]
	if showSettingsReset == nil then
		showSettingsReset = true
	end
	return showSettingsReset == true
end

local function getDialogShowReset(dialog)
	local context = dialog and dialog.context
	if type(context) == "table" and context.showReset ~= nil then
		return context.showReset == true
	end
	local frame = getDialogFrame(dialog)
	if not frame then
		return false
	end
	if frame and State.resetToggles[frame] == false then
		return false
	end
	local defaultPosition = type(context) == "table" and context.defaultPosition or nil
	return defaultPosition ~= nil or lib:GetFrameDefaultPosition(frame) ~= nil
end

local function getDialogDefaultPosition(dialog)
	local context = dialog and dialog.context
	if type(context) == "table" and context.defaultPosition ~= nil then
		return context.defaultPosition
	end
	local frame = getDialogFrame(dialog)
	if not frame then
		return nil
	end
	return lib:GetFrameDefaultPosition(frame)
end

local function applyDialogPositionOverride(dialog)
	local context = dialog and dialog.context
	if type(context) ~= "table" then
		return false
	end
	local relativeTo = context.relativeTo or context.anchorTo
	local point = context.point or context.anchorPoint
	local relativePoint = context.relativePoint or context.anchorRelativePoint or point
	if not point then
		return false
	end
	dialog:ClearAllPoints()
	dialog:SetPoint(
		point,
		relativeTo or UIParent,
		relativePoint or point,
		context.x or context.offsetX or 0,
		context.y or context.offsetY or 0
	)
	return true
end

local function normalizeDialogContext(value)
	if not value then
		return nil
	end
	if value.parent then
		return {
			mode = "edit",
			frame = value.parent,
			selection = value,
		}
	end

	local context = {}
	for key, entry in pairs(value) do
		context[key] = entry
	end
	context.mode = context.mode or "standalone"
	context.frame = context.frame or (context.selection and context.selection.parent) or context.host
	if not context.frame then
		return nil
	end
	if not context.selection then
		context.selection = {
			parent = context.frame,
			standalone = context.mode ~= "edit",
			overlayHidden = false,
			labelHidden = false,
		}
	elseif not context.selection.parent then
		context.selection.parent = context.frame
	end
	if context.mode ~= "edit" then
		context.selection.standalone = true
	end
	return context
end

local function applyDialogDefaultPosition(frame, pos)
	if not (frame and pos) then
		return
	end
	local point = pos.point or "CENTER"
	local relativeTo = pos.relativeTo
	local relativePoint = pos.relativePoint or point
	local x = pos.x or 0
	local y = pos.y or 0
	frame:ClearAllPoints()
	if relativeTo ~= nil or pos.relativePoint ~= nil then
		frame:SetPoint(point, relativeTo or UIParent, relativePoint, x, y)
	else
		frame:SetPoint(point, x, y)
	end
end

function Dialog:ApplyLayoutOverrides()
	local selectionParent = getDialogFrame(self)
	if self.Settings then
		self.Settings.spacing = getDialogSettingsSpacing(self)
		if self.Settings.Divider then
			local height = getRowHeightOverride(selectionParent, "divider")
			if height then
				self.Settings.Divider:SetHeight(height)
			end
		end
	end
end

function Dialog:Update(selection)
	local context = normalizeDialogContext(selection)
	if not context then
		return
	end
	local checkedFrameSettings = context.mode == "edit" and Internal.CreateSettingsNavigation
		and type(context.settings) ~= "table"
	if checkedFrameSettings then
		Internal:EnsureFrameSettings(context.frame)
	end
	local options = context.settingsNavigation
	if options == nil and context.mode == "edit" then
		options = Internal.navigationOptions and Internal.navigationOptions[context.frame]
	end
	local useNavigation = options and Internal.CreateSettingsNavigation
	local previous = self.navigationActive and self.Navigation
	local changingContext = self.context and (getDialogFrame(self) ~= context.frame or self.mode ~= context.mode
		or ((not not previous) ~= (not not useNavigation))
		or (previous and options and (previous.scopeKey ~= (options.scopeKey or context.mode) or previous.stateKey ~= options.stateKey)))
	if not changingContext and self.context and not useNavigation and self:IsShown() and Internal:IsSettingsInteractionActive() then
		Internal:RequestDialogSettingsUpdate(self, context)
		return
	end
	Internal.pendingDialogSettingsUpdate = nil
	if changingContext then
		Internal:CloseSettingsInteractions(true)
	end
	self.context = context
	self.checkedFrameSettings = checkedFrameSettings
	self.mode = context.mode
	self.selection = context.selection
	self.frameSettingsDirty = nil
	local frame = getDialogFrame(self)
	self.Title:SetText(getDialogTitle(self))
	self:ApplyLayoutOverrides()
	if useNavigation then
		self.Navigation = self.Navigation or Internal:CreateSettingsNavigation(self)
		if not previous then
			self.legacyWidth = self.legacyWidth or self:GetWidth()
			Pools:ReleaseAll()
		end
		self.navigationActive = true
		self.SettingsScroll:Hide()
		self.Buttons:Hide()
		self.Navigation:Activate(frame, options, getDialogTitle(self))
	elseif self.legacyWidth then
		if previous then
			previous:Deactivate()
		end
		self.navigationActive = nil
		self:SetWidth(self.legacyWidth)
		self.legacyWidth = nil
		self.SettingsScroll:Show()
		self.Title:ClearAllPoints()
		self.Title:SetPoint("TOP", 0, -15)
		self.Title:SetWidth(0)
		self.Title:SetJustifyH("CENTER")
	end
	local allowOverlayToggle = self.mode == "edit" and State.overlayToggleFlags[frame] == true
	if self.HideLabelButton then
		if allowOverlayToggle then
			self.HideLabelButton:Show()
			updateSelectionVisuals(self.selection, self.selection.overlayHidden)
			updateEyeButton(self.HideLabelButton, self.selection.overlayHidden)
		else
			self.HideLabelButton:Hide()
			if self.selection then
				self.selection.overlayHidden = false
			end
		end
	end
	if not self.navigationActive then
		self:UpdateSettings()
		self:UpdateButtons()
		FixScrollBarInside(self.SettingsScroll)
		UpdateScrollChildWidth(self)
	end
	local appliedPositionOverride = applyDialogPositionOverride(self)
	if not self:IsShown() and not appliedPositionOverride then
		applyDialogPosition(self)
	end
	local settleScrollLayout = not self.navigationActive and not self:IsShown()
		and not self.skipLayoutOnShow and self:GetParent():IsVisible()
	if settleScrollLayout then
		local skipLayoutOnShow = self.skipLayoutOnShow
		self.skipLayoutOnShow = true
		self:Show()
		self.skipLayoutOnShow = skipLayoutOnShow
		-- The scrollbar can change the content width. Settle the inner layout before sizing the dialog.
		self:ApplySettingsScrollLimit()
		applyDialogButtonWidths(self)
	else
		self:Show()
	end
	self:Layout()
	self.checkedFrameSettings = nil
end

local function updateDialogSettings(self)
	Pools:ReleaseAll()
	local settings, num = getDialogSettings(self)
	local layoutName = lib.activeLayoutName
	local layoutIndex = lib:GetActiveLayoutIndex()
	local collapsedById = {}
	if num > 0 then
		for _, data in next, settings do
			if data.kind == lib.SettingType.Collapsible then
				local selectionParent = getDialogFrame(self)
				local collapsed = Collapse:Get(selectionParent, data.id or data.name)
				if collapsed == nil and data.defaultCollapsed ~= nil then
					collapsed = not not data.defaultCollapsed
				end
				if data.getCollapsed then
					local ok, val = pcall(data.getCollapsed, layoutName, layoutIndex)
					if ok and val ~= nil then
						collapsed = not not val
					end
				end
				collapsedById[data.id or data.name] = not not collapsed
			end
		end

		for index, data in next, settings do
			local pool = Pools:Get(data.kind)
			if pool then
				local setting = pool:Acquire(self.Settings)
				setting.layoutIndex = index
				ApplySettingsRowWidth(setting, self.Settings)
				setting:Setup(data, self.selection)
				local visible = evaluateVisibility(data, layoutName, layoutIndex)
				if data.parentId and collapsedById[data.parentId] then
					visible = false
				end
				if setting.SetEnabled then
					local enabled = true
					if data.isEnabled then
						local ok, result = pcall(data.isEnabled, layoutName, layoutIndex)
						enabled = ok and result ~= false
					elseif data.disabled then
						local ok, result = pcall(data.disabled, layoutName, layoutIndex)
						enabled = not (ok and result == true)
					end
					setting:SetEnabled(enabled)
					setting._eqolEnabled = enabled
				end
				if visible then
					setting.ignoreInLayout = nil
					setting:Show()
				else
					setting.ignoreInLayout = true
					setting:Hide()
				end
			end
		end
	end

	self.Settings.ResetButton.layoutIndex = num + 1
	self.Settings.Divider.layoutIndex = num + 2
	local showSettingsReset = getDialogShowSettingsReset(self)
	self.Settings.ResetButton:SetEnabled(num > 0)
	self.Settings.ResetButton:SetShown(showSettingsReset == true)
	if self.Settings and self.Settings.Layout then
		self.Settings:Layout()
	end
end

function Dialog:UpdateSettings()
	if self.navigationActive then
		return self.Navigation:Queue()
	end
	return Internal:WithSettingsReadScope(updateDialogSettings, self)
end

function Dialog:UpdateButtons()
	if self.navigationActive then
		return self.Navigation:Queue()
	end
	self.Buttons:Show()
	local buttonPool = Pools:Get("button")
	if buttonPool then
		buttonPool:ReleaseAll()
	end
	local buttons, num = getDialogButtons(self)
	local buttonsRoot = self.Buttons
	local primaryContainer = buttonsRoot and (buttonsRoot.Primary or buttonsRoot) or nil
	local compactContainer = buttonsRoot and buttonsRoot.Compact or nil
	local resetContainer = buttonsRoot and buttonsRoot.Reset or primaryContainer
	local primaryIndex = 0
	local compactIndex = 0
	local resetVisible = false
	local anyVisible = false
	if num > 0 then
		for index, data in next, buttons do
			local layout = normalizeDialogButtonLayout(data)
			local targetContainer = primaryContainer
			if layout == "compact" and compactContainer then
				targetContainer = compactContainer
			end
			local button = buttonPool and targetContainer and buttonPool:Acquire(targetContainer)
			if not button then
				break
			end
			if targetContainer == compactContainer then
				compactIndex = compactIndex + 1
				button.layoutIndex = compactIndex
			else
				primaryIndex = primaryIndex + 1
				button.layoutIndex = primaryIndex
			end
			button:SetText(data.text)
			if button.SetOnClickHandler then
				button:SetOnClickHandler(data.click)
			else
				button:SetScript("OnClick", data.click)
			end
			button:Show()
			anyVisible = true
		end
	end

	local showReset = getDialogShowReset(self)
	if showReset and buttonPool and resetContainer then
		local resetPosition = buttonPool:Acquire(resetContainer)
		resetPosition.layoutIndex = 1
		resetPosition:SetText(HUD_EDIT_MODE_RESET_POSITION)
		resetPosition:SetOnClickHandler(GenerateClosure(self.ResetPosition, self))
		resetPosition:Show()
		resetVisible = true
		anyVisible = true
	end

	setDialogButtonContainerVisible(primaryContainer, primaryIndex > 0)
	setDialogButtonContainerVisible(compactContainer, compactIndex > 0)
	setDialogButtonContainerVisible(resetContainer, resetVisible)

	if anyVisible then
		setResetVisibility(self.Buttons, true)
		if self.Settings and self.Settings.Divider then
			self.Settings.Divider.ignoreInLayout = nil
			self.Settings.Divider:Show()
		end
	else
		setResetVisibility(self.Buttons, false)
		if self.Settings and self.Settings.Divider then
			self.Settings.Divider.ignoreInLayout = true
			self.Settings.Divider:Hide()
		end
	end

	applyDialogButtonWidths(self)
end

function Dialog:GetNavigationSettings()
	return getDialogSettings(self)
end

function Dialog:GetNavigationButtons()
	local registered = getDialogButtons(self)
	local buttons = {}
	for _, data in ipairs(registered or {}) do
		buttons[#buttons + 1] = data
	end
	local _, count = getDialogSettings(self)
	if count > 0 and getDialogShowSettingsReset(self) then
		buttons[#buttons + 1] = { text = RESET_TO_DEFAULT, click = function()
			if self.Navigation.ConfirmFrameReset then
				self.Navigation:ConfirmFrameReset()
			else
				self:ResetSettings()
			end
		end }
	end
	if getDialogShowReset(self) then
		buttons[#buttons + 1] = { text = HUD_EDIT_MODE_RESET_POSITION, click = function()
			self:ResetPosition()
			self:UpdateButtons()
		end }
	end
	return buttons
end

function Dialog:ResetSettings()
	local settings, num = getDialogSettings(self)
	if num > 0 then
		for _, data in next, settings do
			local handledDefault = false
			if data.kind == lib.SettingType.MultiDropdown and data.default ~= nil then
				local selection = Util:CopySelectionMap(Util:NormalizeSelection(data.default))
				if data.set then
					data.set(lib.activeLayoutName, selection, lib:GetActiveLayoutIndex())
				elseif data.setSelected then
					for _, option in ipairs(resolveOptions(data, lib.activeLayoutName)) do
						if option.value ~= nil then
							data.setSelected(
								lib.activeLayoutName,
								option.value,
								selection[option.value] and true or false,
								lib:GetActiveLayoutIndex()
							)
						end
					end
				end
				handledDefault = true
			end
			if not handledDefault and data.default ~= nil and data.set then
				data.set(lib.activeLayoutName, data.default, lib:GetActiveLayoutIndex())
			end
			if data.kind == lib.SettingType.CheckboxColor then
				local apply = data.colorSet or data.setColor
				if apply and data.colorDefault ~= nil then
					apply(lib.activeLayoutName, data.colorDefault or { 1, 1, 1, 1 }, lib:GetActiveLayoutIndex())
				end
			end
		end
		self:Update(self.context or self.selection)
	end
end

function Dialog:ResetPosition()
	local parent = getDialogFrame(self)
	if not parent then
		return
	end
	local pos = getDialogDefaultPosition(self) or { point = "CENTER", x = 0, y = 0 }
	applyDialogDefaultPosition(parent, pos)
	Internal:TriggerCallback(parent, pos.point or "CENTER", roundOffset(pos.x or 0), roundOffset(pos.y or 0))
end

function Internal.CreateDialog()
	local dialog = Mixin(CreateFrame("Frame", nil, UIParent, "ResizeLayoutFrame"), Dialog)
	dialog:SetSize(300, 350)
	dialog:SetFrameStrata("DIALOG")
	dialog:SetFrameLevel(200)
	dialog:Hide()
	dialog.widthPadding = 40
	dialog.heightPadding = 40

	dialog:EnableMouse(true)
	dialog:SetMovable(true)
	dialog:SetClampedToScreen(true)
	dialog:SetDontSavePosition(true)
	dialog:RegisterForDrag("LeftButton")
	dialog:SetScript("OnDragStart", function()
		dialog:StartMoving()
	end)
	dialog:SetScript("OnDragStop", function()
		dialog:StopMovingOrSizing()
		saveDialogPosition(dialog)
	end)

	local dialogTitle = dialog:CreateFontString(nil, nil, "GameFontHighlightLarge")
	dialogTitle:SetPoint("TOP", 0, -15)
	dialog.Title = dialogTitle

	local dialogBorder = CreateFrame("Frame", nil, dialog, "DialogBorderTranslucentTemplate")
	dialogBorder.ignoreInLayout = true
	dialog.Border = dialogBorder

	local dialogClose = CreateFrame("Button", nil, dialog, "UIPanelCloseButton")
	dialogClose:SetPoint("TOPRIGHT")
	dialogClose.ignoreInLayout = true
	dialog.Close = dialogClose

	local hideLabelButton = CreateFrame("Button", nil, dialog)
	hideLabelButton:SetSize(32, 32)
	hideLabelButton:SetPoint("RIGHT", dialogClose, "LEFT", -4, 0)
	hideLabelButton:SetNormalTexture(LFG_EYE_TEXTURE)
	local dialogEyeTex = hideLabelButton:GetNormalTexture()
	if dialogEyeTex then
		setEyeFrame(dialogEyeTex, LFG_EYE_FRAME_OPEN)
	end
	hideLabelButton:SetHighlightTexture([[Interface\Buttons\ButtonHilight-Square]])
	if hideLabelButton:GetHighlightTexture() then
		hideLabelButton:GetHighlightTexture():SetAlpha(0)
	end
	hideLabelButton:SetScript("OnClick", function()
		local selection = dialog.selection
		if not selection then
			return
		end
		if State.overlayToggleFlags[selection.parent] == false then
			return
		end
		local hidden = not selection.overlayHidden
		updateSelectionVisuals(selection, hidden)
		updateEyeButton(hideLabelButton, hidden)
		updateManagerEyeButton()
		dialog:Layout()
	end)
	hideLabelButton:SetScript("OnEnter", function()
		if not GameTooltip then
			return
		end
		GameTooltip:SetOwner(hideLabelButton, "ANCHOR_RIGHT")
		local state = dialog.selection and dialog.selection.overlayHidden and HUD_EDIT_MODE_SHOW or HUD_EDIT_MODE_HIDE
		GameTooltip:SetText((state or "Toggle") .. " highlight")
		GameTooltip:Show()
	end)
	hideLabelButton:SetScript("OnLeave", GameTooltip_Hide)
	dialog.HideLabelButton = hideLabelButton

	-- Settings Scroll Container
	local dialogSettingsScroll = CreateFrame("ScrollFrame", nil, dialog, "UIPanelScrollFrameTemplate")
	dialogSettingsScroll:SetPoint("TOP", dialogTitle, "BOTTOM", 0, -12)
	dialogSettingsScroll:SetWidth(330)
	dialogSettingsScroll:SetHeight(1)
	dialogSettingsScroll:EnableMouseWheel(true)
	dialogSettingsScroll:SetScript("OnMouseWheel", function(self, delta)
		local step = 30
		local cur = self:GetVerticalScroll()
		local max = self:GetVerticalScrollRange()
		if delta > 0 then
			self:SetVerticalScroll(math.max(cur - step, 0))
		else
			self:SetVerticalScroll(math.min(cur + step, max))
		end
	end)
	FixScrollBarInside(dialogSettingsScroll)

	local dialogSettings = CreateFrame("Frame", nil, dialogSettingsScroll, "VerticalLayoutFrame")
	dialogSettings:SetWidth(330)
	dialogSettings.spacing = DEFAULT_SETTINGS_SPACING
	dialogSettingsScroll:SetScrollChild(dialogSettings)

	dialog.SettingsScroll = dialogSettingsScroll
	dialog.Settings = dialogSettings

	function dialog:ApplySettingsScrollLimit()
		local scroll = self.SettingsScroll
		local settings = self.Settings
		if not (scroll and settings) then
			return
		end
		FixScrollBarInside(scroll)

		local maxHeight = getDialogSettingsMaxHeight(self)

		applyDialogButtonWidths(self)
		if settings.Layout then
			settings:Layout()
		end

		local contentHeight = settings:GetHeight() or 1
		local targetHeight = contentHeight
		local needsScroll = false
		local reservedBottomHeight = getDialogButtonsReservedHeight(self)

		if maxHeight then
			maxHeight = maxHeight - reservedBottomHeight
			if maxHeight < 1 then
				maxHeight = 1
			end
		end

		if maxHeight and contentHeight > maxHeight then
			targetHeight = maxHeight
			needsScroll = true
		end
		if targetHeight < 1 then
			targetHeight = 1
		end

		if scroll._eqolLastHeight ~= targetHeight then
			scroll._eqolLastHeight = targetHeight
			scroll:SetHeight(targetHeight)
			scroll.fixedHeight = targetHeight
		end

		if scroll.ScrollBar and scroll.ScrollBar.SetShown then
			scroll.ScrollBar:SetShown(needsScroll)
		end

		if scroll.UpdateScrollChildRect then
			scroll:UpdateScrollChildRect()
		end

		UpdateScrollChildWidth(self)

		if not needsScroll then
			scroll:SetVerticalScroll(0)
		else
			local maxScroll = scroll:GetVerticalScrollRange()
			scroll:SetVerticalScroll(math.min(scroll:GetVerticalScroll(), maxScroll))
		end
	end

	local resetSettingsButton = CreateFrame("Button", nil, dialogSettings, "EditModeSystemSettingsDialogButtonTemplate")
	resetSettingsButton:SetText(RESET_TO_DEFAULT)
	resetSettingsButton:SetOnClickHandler(GenerateClosure(dialog.ResetSettings, dialog))
	dialogSettings.ResetButton = resetSettingsButton

	local divider = dialogSettings:CreateTexture(nil, "ARTWORK")
	divider:SetSize(330, 16)
	divider:SetTexture([[Interface\FriendsFrame\UI-FriendsFrame-OnlineDivider]])
	dialogSettings.Divider = divider

	local dialogButtons = CreateFrame("Frame", nil, dialog, "VerticalLayoutFrame")
	dialogButtons:SetPoint("TOP", dialogSettingsScroll, "BOTTOM", 0, -12)
	dialogButtons:SetWidth(330)
	dialogButtons.spacing = DEFAULT_SETTINGS_SPACING

	local primaryButtons = CreateFrame("Frame", nil, dialogButtons, "VerticalLayoutFrame")
	primaryButtons.layoutIndex = 1
	primaryButtons.spacing = DEFAULT_SETTINGS_SPACING
	primaryButtons:SetWidth(330)
	primaryButtons.ignoreInLayout = true
	primaryButtons:Hide()
	dialogButtons.Primary = primaryButtons

	local compactButtons = CreateFrame("Frame", nil, dialogButtons, "GridLayoutFrame")
	compactButtons.layoutIndex = 2
	compactButtons:SetWidth(330)
	compactButtons.childXPadding = DEFAULT_SETTINGS_SPACING
	compactButtons.childYPadding = DEFAULT_SETTINGS_SPACING
	compactButtons.isHorizontal = true
	compactButtons.stride = 2
	compactButtons.layoutFramesGoingRight = true
	compactButtons.layoutFramesGoingUp = false
	compactButtons.alwaysUpdateLayout = true
	compactButtons.ignoreInLayout = true
	compactButtons:Hide()
	dialogButtons.Compact = compactButtons

	local resetButtons = CreateFrame("Frame", nil, dialogButtons, "VerticalLayoutFrame")
	resetButtons.layoutIndex = 3
	resetButtons.spacing = DEFAULT_SETTINGS_SPACING
	resetButtons:SetWidth(330)
	resetButtons.ignoreInLayout = true
	resetButtons:Hide()
	dialogButtons.Reset = resetButtons

	dialog.Buttons = dialogButtons

	if not dialog._eqolOriginalLayout then
		dialog._eqolOriginalLayout = dialog.Layout
		dialog.Layout = function(self, ...)
			if self.navigationActive then
				return
			end
			self:ApplySettingsScrollLimit()
			applyDialogButtonWidths(self)
			return self:_eqolOriginalLayout(...)
		end
	end

	dialog:HookScript("OnHide", function(self)
		Internal.pendingDialogSettingsUpdate = nil
		Internal:CloseSettingsInteractions(true)
		if self.navigationActive then
			self.Navigation:Deactivate()
			self.navigationActive = nil
		end
		if self.mode == "standalone" then
			local context = self.context
			self.context = nil
			self.mode = nil
			self.selection = nil
			if context and type(context.onHide) == "function" then
				securecallfunction(context.onHide, self, context.frame)
			end
		end
	end)

	-- A cached EnsureDialog from an older embed still calls this factory.
	-- Bind the current handlers before that function can install the old ones.
	if Layout.earlySnapshot then Internal:EnsureDialogInfrastructure() end
	return dialog
end

-- Selection and movement -----------------------------------------------------------
local Selection = {}

local function setPropagateKeyboardInputSafe(frame, propagate)
	if not frame or not frame.SetPropagateKeyboardInput or isInCombat() or not lib.isEditing then
		return
	end
	frame:SetPropagateKeyboardInput(not not propagate)
end

local function updateSelectionKeyboard(selection)
	if not selection or not selection.EnableKeyboard then
		return
	end
	local allow = lib.isEditing and not isInCombat()
	selection:EnableKeyboard(allow)
	if allow then
		setPropagateKeyboardInputSafe(selection, true)
	end
end

local function deriveAnchorAndOffset(frame)
	-- Finds the nearest anchor on each axis (left/right/center, top/bottom/center) and
	-- returns a Blizzard anchor string plus offsets relative to the parent.
	local parent = frame:GetParent()
	if not parent then
		return
	end

	local scale = frame:GetScale()
	if not scale then
		return
	end

	local left, right, top, bottom = frame:GetLeft(), frame:GetRight(), frame:GetTop(), frame:GetBottom()
	if not (left and right and top and bottom) then
		return
	end
	left, right, top, bottom = left * scale, right * scale, top * scale, bottom * scale
	local parentWidth, parentHeight = parent:GetSize()

	-- Distance helpers
	local cx = (left + right) * 0.5 - parentWidth * 0.5
	local cy = (bottom + top) * 0.5 - parentHeight * 0.5
	local dx = { label = "LEFT", dist = left, offset = left }
	local cxEntry = { label = "", dist = math.abs(cx), offset = cx }
	local rx = { label = "RIGHT", dist = parentWidth - right, offset = right - parentWidth }

	local dy = { label = "BOTTOM", dist = bottom, offset = bottom }
	local cyEntry = { label = "", dist = math.abs(cy), offset = cy }
	local ty = { label = "TOP", dist = parentHeight - top, offset = top - parentHeight }

	local function pickAxis(neg, center, pos)
		local candidate = neg
		if pos.dist < candidate.dist then
			candidate = pos
		end
		if center.dist <= candidate.dist then
			candidate = center
		end
		return candidate.label, candidate.offset
	end

	local xLabel, xOffset = pickAxis(dx, cxEntry, rx)
	local yLabel, yOffset = pickAxis(dy, cyEntry, ty)

	local point = (yLabel ~= "" and yLabel or "") .. (xLabel ~= "" and xLabel or "")
	if point == "" then
		point = "CENTER"
	end

	return point, xOffset / scale, yOffset / scale
end

local function adjustPosition(frame, dx, dy)
	local anchor = Internal:IsAnchorModeActive() and Internal.anchorModeConfig
	local generation = lib:GetContextGeneration()
	if anchor and type(anchor.dragStart) == "function" then
		anchor.dragStart(frame)
		if generation ~= lib:GetContextGeneration() or anchor ~= Internal.anchorModeConfig
			or not Internal:IsAnchorModeActive() or isInCombat()
		then
			return
		end
	end
	local scale = frame:GetScale() or 1
	local point, relativeTo, relativePoint, x, y = frame:GetPoint(1)
	if not point then
		point, relativePoint, x, y = "CENTER", "CENTER", 0, 0
	end
	x = (x or 0) + dx / scale
	y = (y or 0) + dy / scale
	frame:ClearAllPoints()
	frame:SetPoint(point, relativeTo or UIParent, relativePoint or point, x, y)
	if anchor then
		if type(anchor.dragStop) == "function" then
			anchor.dragStop(frame)
		end
		return
	end
	Internal:TriggerCallback(frame, point, roundOffset(x), roundOffset(y))
end

local function resetSelectionIndicators(force)
	if not force and not lib.isEditing then
		return
	end
	if Internal.dialog then
		Internal.dialog:Hide()
	end
	for frame, selection in next, State.selectionRegistry do
		if selection.isSelected then
			if isInCombat() and frame.IsProtected and frame:IsProtected() then
				Internal.pendingMovabilityReset = Internal.pendingMovabilityReset or {}
				Internal.pendingMovabilityReset[frame] = selection
			else
				frame:SetMovable(false)
			end
		end
		local keepHidden = selection.overlayHidden
		if not lib.isEditing then
			keepHidden = false
		end
		updateSelectionVisuals(selection, keepHidden)
		if not lib.isEditing then
			selection:Hide()
			selection.isSelected = false
		else
			selection:ShowHighlighted()
		end
		updateSelectionKeyboard(selection)
	end
	if Internal.dialog and Internal.dialog.HideLabelButton then
		updateEyeButton(Internal.dialog.HideLabelButton, false)
	end
	updateManagerEyeButton()
end

local function hideOverlapMenu()
	if Internal.overlapMenu then
		Internal.overlapMenu:Hide()
	end
end

function Internal:FinishCanceledSelectionDrag()
	local active = self.activeSelectionDrag
	local frame = self.pendingDragStop
	self.pendingDragStop = nil
	local movable = self.pendingMovabilityReset
	self.pendingMovabilityReset = nil
	if movable then
		for pendingFrame, selection in pairs(movable) do
			if State.selectionRegistry[pendingFrame] == selection and (not active or active.frame ~= pendingFrame) then
				pendingFrame:SetMovable(false)
			end
		end
	end
	if frame and (not active or active.frame ~= frame) then
		frame:StopMovingOrSizing()
	end
end

function Internal:CancelSelectionDrag()
	local context = self.activeSelectionDrag
	if not context then
		return
	end
	self.activeSelectionDrag = nil
	local frame = context.frame
	if isInCombat() and frame.IsProtected and frame:IsProtected() then
		self.pendingDragStop = frame
	else
		frame:StopMovingOrSizing()
	end
	self:StopSharedPreview(frame)
	if context.handler == State.frameHandlers[frame] and context.selection == State.selectionRegistry[frame] then
		if context.anchor then
			if type(context.anchor.dragCancel) == "function" then
				securecallfunction(context.anchor.dragCancel, frame)
			end
		else
			local defaults = State.defaultPositions[frame]
			if defaults and type(defaults.onDragCancel) == "function" then
				securecallfunction(defaults.onDragCancel, frame)
			end
		end
	end
end

local function beginSelectionDrag(self)
	local frame = self.parent
	if isInCombat() or State.selectionRegistry[frame] ~= self then
		return
	end
	local generation = lib:GetContextGeneration()
	local previous = Internal.activeSelectionDrag
	if not isDragAllowed(frame) or Internal.activeSelectionDrag ~= previous then
		return
	end
	Internal:CancelSelectionDrag()
	if isInCombat() or generation ~= lib:GetContextGeneration()
		or State.selectionRegistry[frame] ~= self or Internal.activeSelectionDrag
	then
		return
	end
	local anchor = Internal:IsAnchorModeActive() and Internal.anchorModeConfig
	if anchor and type(anchor.dragStart) == "function" then
		anchor.dragStart(frame)
		if anchor ~= Internal.anchorModeConfig or not Internal:IsAnchorModeActive() or isInCombat()
			or generation ~= lib:GetContextGeneration() or State.selectionRegistry[frame] ~= self or Internal.activeSelectionDrag
		then
			return
		end
	end
	hideOverlapMenu()
	frame:SetMovable(true)
	frame:StartMoving()
	Internal.activeSelectionDrag = {
		frame = frame,
		selection = self,
		handler = State.frameHandlers[frame],
		generation = generation,
		anchor = anchor,
	}
	if not anchor and Internal.sharedSnapEnabled then
		Internal:StartSharedPreview(frame)
	end
end

local function finishSelectionDrag(self)
	local context = Internal.activeSelectionDrag
	if not context or context.selection ~= self then
		return
	end
	local parent = context.frame
	local allowed = not isInCombat() and isDragAllowed(parent)
	if Internal.activeSelectionDrag ~= context then
		return
	end
	local anchor = Internal:IsAnchorModeActive() and Internal.anchorModeConfig
	if not allowed or anchor ~= context.anchor or context.generation ~= lib:GetContextGeneration() or context.handler ~= State.frameHandlers[parent]
		or State.selectionRegistry[parent] ~= self
	then
		Internal:CancelSelectionDrag()
		return
	end
	Internal.activeSelectionDrag = nil
	parent:StopMovingOrSizing()
	Internal:StopSharedPreview(parent)
	if anchor then
		if type(anchor.dragStop) == "function" then
			anchor.dragStop(parent)
		end
		return
	end
	local snapped = Internal.sharedSnapEnabled and Internal:ApplySharedSnap(parent)
	local point, x, y = deriveAnchorAndOffset(parent)
	if not point then
		return
	end
	parent:ClearAllPoints()
	parent:SetPoint(point, x, y)
	-- Rounding scaled snap offsets would move the frame when the layout reloads.
	if not snapped then
		x, y = roundOffset(x), roundOffset(y)
	end
	Internal:TriggerCallback(parent, point, x, y)
end

-- Overlap chooser ---------------------------------------------------------------
local function getCursorPositionUI()
	local x, y = GetCursorPosition()
	local scale = UIParent:GetEffectiveScale() or 1
	return x / scale, y / scale
end

local function getSelectionLabel(selection)
	if not selection then
		return "Frame"
	end
	if selection.systemBaseName and selection.systemBaseName ~= "" then
		return selection.systemBaseName
	end
	if selection.Label and selection.Label.GetText then
		local txt = selection.Label:GetText()
		if txt and txt ~= "" then
			return txt
		end
	end
	local parent = selection.parent
	if parent then
		return parent.editModeName or parent:GetName() or "Frame"
	end
	return "Frame"
end

local function selectionContainsCursor(selection, cx, cy)
	if not selection or not selection:IsVisible() then
		return false
	end
	local frame = selection.parent or selection
	if not (frame and frame:IsVisible()) then
		return false
	end
	local left, right, top, bottom = frame:GetLeft(), frame:GetRight(), frame:GetTop(), frame:GetBottom()
	if not left or not right or not top or not bottom then
		return false
	end
	return cx >= left and cx <= right and cy >= bottom and cy <= top
end

local function ensureOverlapMenu()
	if Internal.overlapMenu then
		return Internal.overlapMenu
	end
	local menu = CreateFrame("Frame", nil, UIParent, "TooltipBackdropTemplate")
	menu:SetFrameStrata("TOOLTIP")
	menu:EnableMouse(true)
	menu:SetPropagateMouseClicks(true)
	menu.buttons = {}
	menu.buttonHeight = 22
	menu.buttonSpacing = 4
	menu:SetScript("OnHide", function(self)
		for _, btn in ipairs(self.buttons) do
			btn:Hide()
			btn.selection = nil
		end
	end)
	Internal.overlapMenu = menu
	return menu
end

local function selectSelection(selection)
	if isInCombat() or not selection then
		return
	end
	local anchor = Internal:IsAnchorModeActive() and Internal.anchorModeConfig
	if anchor and type(anchor.select) == "function" and anchor.select(selection.parent) == true then
		if not isInCombat() then
			selection.parent:SetMovable(isDragAllowed(selection.parent))
		end
		return
	end
	resetSelectionIndicators()
	EventRegistry:TriggerEvent("EditModeExternal.hideDialog")
	if EditModeManagerFrame and EditModeManagerFrame.ClearSelectedSystem then
		EditModeManagerFrame:ClearSelectedSystem()
	end
	if not selection.isSelected then
		selection.parent:SetMovable(true)
		selection:ShowSelected(true)
		selection.isSelected = true
		if Internal.dialog then
			Internal.dialog:Update(selection)
		end
	end
end

function Internal:FocusSettingGroup(frame, groupId)
	if not (frame and groupId) then
		return false
	end
	local dialog = self.dialog
	local current = dialog and dialog:IsShown() and getDialogFrame(dialog) == frame
	if current and dialog.navigationActive then
		return dialog.Navigation.FocusGroup and dialog.Navigation:FocusGroup(groupId) or false
	end
	self:EnsureFrameSettings(frame)
	if not current and self.CreateSettingsNavigation and self.navigationOptions and self.navigationOptions[frame] then
		self.pendingNavigationFocus = self.pendingNavigationFocus or setmetatable({}, { __mode = "k" })
		self.pendingNavigationFocus[frame] = groupId
		return true
	end
	local settings
	if current then
		settings = getDialogSettings(dialog)
	else
		settings = self:GetFrameSettings(frame)
	end
	local found
	for _, data in ipairs(settings or {}) do
		if data.kind == lib.SettingType.Collapsible and (data.id or data.name) == groupId then
			found = true
			break
		end
	end
	if not found then
		return false
	end
	for _, data in ipairs(settings) do
		if data.kind == lib.SettingType.Collapsible then
			local id = data.id or data.name
			if id then
				local collapsed = id ~= groupId
				if data.setCollapsed then
					data.setCollapsed(lib.activeLayoutName, collapsed, lib:GetActiveLayoutIndex())
				else
					Collapse:Set(frame, id, collapsed)
				end
			end
		end
	end
	if current then
		dialog:Update(dialog.context)
	end
	return true
end

function lib:OpenFrameSettings(frame, groupId)
	local selection = frame and State.selectionRegistry[frame]
	if not (lib.isEditing and selection and not isInCombat() and not Internal:IsAnchorModeActive()) then
		return false
	end
	if groupId then
		Internal:FocusSettingGroup(frame, groupId)
	end
	local dialog = Internal.dialog
	local loaders = Internal.frameSettingsLoaders
	if selection.isSelected and dialog and dialog.mode == "edit" and dialog.selection == selection and dialog:IsShown() then
		if dialog.frameSettingsDirty or (loaders and loaders[frame] and State.settingSheets[frame] == nil) then
			dialog:Update(dialog.context)
		end
	else
		selectSelection(selection)
	end
	return Internal.dialog and Internal.dialog:IsShown() and getDialogFrame(Internal.dialog) == frame or false
end

function Internal:CollectOverlappingSelections(hits, cx, cy)
	if not lib.isEditing then return end
	for _, selection in pairs(State.selectionRegistry) do
		if not hits[selection] and selectionContainsCursor(selection, cx, cy) then
			hits[#hits + 1] = selection
			hits[selection] = selectSelection
		end
	end
end

function Internal:BindOverlapChooser()
	if self.overlapChooserBound then return end
	self.overlapChooserBound = true
	EventRegistry:RegisterCallback("LibEQOL.GetOverlappingSelections", function(owner, hits, cx, cy)
		if not owner:IsAnchorModeActive() then owner:CollectOverlappingSelections(hits, cx, cy) end
	end, self)
end

local function showOverlapMenu(hits, cursorX, cursorY, primary)
	if #hits <= 1 then
		hideOverlapMenu()
		return
	end
	local menu = ensureOverlapMenu()
	local buttons = menu.buttons
	local maxWidth = 0
	local yOffset = -8
	table.sort(hits, function(a, b)
		if a == primary then
			return true
		end
		if b == primary then
			return false
		end
		return getSelectionLabel(a) < getSelectionLabel(b)
	end)
	for index, selection in ipairs(hits) do
		local btn = buttons[index]
		if not btn then
			btn = CreateFrame("Button", nil, menu, "UIPanelButtonTemplate")
			buttons[index] = btn
		end
		local label = getSelectionLabel(selection)
		btn.selection = selection
		btn:SetText(label)
		btn:SetWidth(math.max(140, btn:GetTextWidth() + 24))
		btn:SetHeight(menu.buttonHeight)
		btn:ClearAllPoints()
		btn:SetPoint("TOPLEFT", 8, yOffset)
		yOffset = yOffset - (menu.buttonHeight + menu.buttonSpacing)
		local choose = hits[selection]
		btn:SetScript("OnClick", function()
			hideOverlapMenu()
			if selection:IsVisible() then choose(selection) end
		end)
		btn:Show()
		if btn:GetWidth() > maxWidth then
			maxWidth = btn:GetWidth()
		end
	end
	for i = #hits + 1, #buttons do
		buttons[i]:Hide()
		buttons[i].selection = nil
	end
	local totalHeight = 16 + #hits * menu.buttonHeight + (#hits - 1) * menu.buttonSpacing
	menu:SetSize(maxWidth + 16, totalHeight)
	menu:ClearAllPoints()
	menu:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", cursorX, cursorY)
	menu:Show()
end

local function handleSelectionMouseDown(self)
	if isInCombat() then
		return
	end
	hideOverlapMenu()
	local cx, cy = getCursorPositionUI()
	local hits = {}
	if Internal:IsAnchorModeActive() then
		Internal:CollectOverlappingSelections(hits, cx, cy)
	else
		EventRegistry:TriggerEvent("LibEQOL.GetOverlappingSelections", hits, cx, cy)
	end
	if #hits <= 1 and self.isSelected and not Internal:IsAnchorModeActive() then
		return
	end
	if #hits > 1 then
		if not Internal:IsAnchorModeActive() then
			selectSelection(self)
		end
		showOverlapMenu(hits, cx, cy, self)
		return
	end
	selectSelection(self)
end

-- Upgrade selections registered before this copy won the public version check.
for _, selection in pairs(State.selectionRegistry) do
	Internal:BindOverlapChooser()
	selection:SetScript("OnMouseDown", handleSelectionMouseDown)
	Internal:EnableSharedSnapping(selection)
	selection:SetScript("OnDragStart", beginSelectionDrag)
	selection:SetScript("OnDragStop", finishSelectionDrag)
end

-- hide overlap menu when clicking elsewhere (non-blocking)
local function overlapGlobalMouseDown()
	local menu = Internal.overlapMenu
	if not (lib.isEditing and menu and menu:IsShown()) then
		return
	end
	if menu:IsMouseOver(4, 4, 4, 4) then
		return
	end
	local focus = GetMouseFoci and GetMouseFoci() or GetMouseFocus()
	if focus and (focus == menu or (focus.IsDescendantOf and focus:IsDescendantOf(menu))) then
		return
	end
	hideOverlapMenu()
end

local overlapGlobalFrame = CreateFrame("Frame")
overlapGlobalFrame:RegisterEvent("GLOBAL_MOUSE_DOWN")
overlapGlobalFrame:SetScript("OnEvent", overlapGlobalMouseDown)

function Layout:OnEditModeEnter()
	Internal:EnsureAnchorModeButton()
	lib:InvalidateContext("enter")
	-- GetLayouts is allocation-heavy; only refresh when cache is missing.
	if not lib.activeLayoutIndex or not Layout.snapshot then
		updateActiveLayoutFromAPI()
	end
	restoreManagerExtraFrames(true)
	lib.isEditing = true
	Internal:UpdateAnchorModeButton()
	resetSelectionIndicators()
	Internal:RefreshManagerTogglePanel()
	for _, callback in next, lib.eventHandlersEnter do
		securecallfunction(callback)
	end
end

function Layout:OnEditModeExit()
	lib:InvalidateContext("exit")
	lib.isEditing = false
	Internal:UpdateAnchorModeButton()
	resetSelectionIndicators(true)
	hideOverlapMenu()
	updateManagerEyeButton()
	for _, callback in next, lib.eventHandlersExit do
		securecallfunction(callback)
	end
end

-- API callbacks --------------------------------------------------------------------
lib.eventHandlersEnter = lib.eventHandlersEnter or {}
lib.eventHandlersExit = lib.eventHandlersExit or {}
lib.eventHandlersLayout = lib.eventHandlersLayout or {}
lib.eventHandlersLayoutAdded = lib.eventHandlersLayoutAdded or {}
lib.eventHandlersLayoutDeleted = lib.eventHandlersLayoutDeleted or {}
lib.eventHandlersLayoutRenamed = lib.eventHandlersLayoutRenamed or {}
lib.eventHandlersSpec = lib.eventHandlersSpec or {}
lib.eventHandlersContext = lib.eventHandlersContext or {}
lib.eventHandlersLayoutDuplicate = lib.eventHandlersLayoutDuplicate or {}

function Internal.OnCombatEvent(_, event)
	if event == "PLAYER_REGEN_DISABLED" then
		Internal:CancelSelectionDrag()
		hideOverlapMenu()
		resetSelectionIndicators()
	elseif event == "PLAYER_REGEN_ENABLED" then
		Internal:FinishCanceledSelectionDrag()
		if lib.isEditing then
			resetSelectionIndicators()
		end
	elseif event == "PLAYER_SPECIALIZATION_CHANGED" then
		Layout:HandleSpecChanged()
	end
	Internal:UpdateAnchorModeButton()
	if lib.isEditing then
		Internal:RefreshManagerTogglePanel()
	end
end

function Layout:BindEvents()
	if self.bound then return end
	EventRegistry:RegisterFrameEventAndCallback("EDIT_MODE_LAYOUTS_UPDATED", function(owner, layoutInfo)
		owner:HandleLayoutsChanged(layoutInfo)
	end, self)
	EventRegistry:RegisterCallback("EditMode.SavedLayouts", function(owner)
		owner:HandleLayoutsChanged()
	end, self)
	if C_EditMode and C_EditMode.OnLayoutDeleted then
		hooksecurefunc(C_EditMode, "OnLayoutDeleted", function(index)
			self:HandleLayoutDeleted(index)
		end)
	end
	if C_EditMode and C_EditMode.OnLayoutAdded then
		hooksecurefunc(C_EditMode, "OnLayoutAdded", function(...)
			self:HandleLayoutAdded(...)
		end)
	end
	self.bound = true
end

-- A cached pre-upgrade RegisterCallback also appends to the old fields. Move
-- any such additions before either listener runs, regardless of dispatch order.
function Layout:Subscribers(key)
	local callbacks = self[key]
	local legacy = self.bridges and self.bridges[key]
	if legacy then
		for i = 2, #legacy do
			table.insert(callbacks, legacy[i])
			legacy[i] = nil
		end
	end
	return callbacks
end

function Layout:BindSubscribers(key, field, onLegacy)
	if self[key] then return end
	self[key] = lib[field]
	if not self.legacy then return end
	self.bridges = self.bridges or {}
	local bridge = { function()
		self:Subscribers(key)
		if onLegacy then onLegacy() end
	end }
	self.bridges[key] = bridge
	lib[field] = bridge
end

function Layout:RestoreActiveLayout()
	lib.activeLayoutIndex, lib.activeLayoutName = self.index, self.name
end

Layout:BindSubscribers("changed", "eventHandlersLayout", function() Layout:RestoreActiveLayout() end)
Layout:BindSubscribers("renamed", "eventHandlersLayoutRenamed")
Layout:BindSubscribers("added", "eventHandlersLayoutAdded")
Layout:BindSubscribers("deleted", "eventHandlersLayoutDeleted")
Layout:BindSubscribers("duplicate", "eventHandlersLayoutDuplicate")
Layout:BindSubscribers("spec", "eventHandlersSpec", function()
	-- Early embeds kept the watcher local.
	if not Internal.combatWatcher then Layout:HandleSpecChanged() end
end)
if Layout.legacy and not Layout.bound then
	if Internal.combatWatcher then
		Internal.combatWatcher:SetScript("OnEvent", Internal.OnCombatEvent)
	end

	-- Legacy refreshes without an event payload write both active fields and
	-- publish layoutNameSnapshot even when no callback follows. The current
	-- owner stores its snapshot separately. Keep the key virtual so reads see
	-- the current list and every write from the old listeners is intercepted.
	Internal.layoutNameSnapshot = nil
	setmetatable(Internal, {
		__index = function(_, key)
			if key == "layoutNameSnapshot" then return Layout.snapshot end
		end,
		__newindex = function(t, key, value)
			if key == "layoutNameSnapshot" then
				Layout:RestoreActiveLayout()
				Layout.legacyPublication = true
			else
				rawset(t, key, value)
			end
		end,
	})
	Layout:BindEvents()
end

function Internal.BindExternalDialog(dialog)
	if dialog.externalDialogBound then return end
	dialog.externalDialogBound = true
	EventRegistry:RegisterCallback("EditModeExternal.hideDialog", function(self)
		if lib.isEditing and self.mode == "edit" and self:IsShown() then
			hideOverlapMenu()
			self:Hide()
		end
	end, dialog)
end

function Internal:EnsureDialog()
	if not self.dialog then
		self.dialog = self.CreateDialog()
		self.dialog:HookScript("OnHide", function()
			resetSelectionIndicators()
		end)
		Internal.BindExternalDialog(self.dialog)
		applyDialogPosition(self.dialog)
	end

	self:EnsureDialogInfrastructure()
	return self.dialog
end

function Internal:EnsureDialogInfrastructure()
	if self._dialogInfrastructureReady then return end
	self._dialogInfrastructureReady = true

	local combatWatcher = CreateFrame("Frame")
	combatWatcher:RegisterEvent("PLAYER_REGEN_DISABLED")
	combatWatcher:RegisterEvent("PLAYER_REGEN_ENABLED")
	combatWatcher:RegisterUnitEvent("PLAYER_SPECIALIZATION_CHANGED", "player")
	combatWatcher:SetScript("OnEvent", Internal.OnCombatEvent)
	self.combatWatcher = combatWatcher

	Layout:BindEvents()

	if EditModeManagerFrame then
		EditModeManagerFrame:HookScript("OnShow", function() Layout:OnEditModeEnter() end)
		EditModeManagerFrame:HookScript("OnHide", function() Layout:OnEditModeExit() end)
		ensureManagerEyeButton()
		hooksecurefunc(EditModeManagerFrame, "SelectSystem", function()
			resetSelectionIndicators()
		end)
	end
end

-- API ------------------------------------------------------------------------------
function lib:AddFrame(frame, callback, default)
	Internal:BindOverlapChooser()
	local selection = CreateFrame("Frame", nil, frame, "EditModeSystemSelectionTemplate")
	selection:SetAllPoints()
	selection:SetScript("OnMouseDown", handleSelectionMouseDown)
	selection:SetScript("OnDragStart", beginSelectionDrag)
	selection:SetScript("OnDragStop", finishSelectionDrag)
	selection:SetScript("OnKeyDown", function(selectionFrame, key)
		if isInCombat() then
			return
		end
		if Internal:IsAnchorModeActive() then
			local anchor = Internal.anchorModeConfig
			local canDrag = anchor.canDrag
			if Internal.activeSelectionDrag or type(canDrag) ~= "function" or canDrag(selectionFrame.parent) ~= true
				or anchor ~= Internal.anchorModeConfig or not Internal:IsAnchorModeActive()
			then
				return
			end
		elseif not selectionFrame.isSelected or not isDragAllowed(selectionFrame.parent) then
			return
		end
		local step = IsShiftKeyDown() and 10 or 1
		if key == "UP" then
			setPropagateKeyboardInputSafe(selectionFrame, false)
			adjustPosition(selectionFrame.parent, 0, step)
		elseif key == "DOWN" then
			setPropagateKeyboardInputSafe(selectionFrame, false)
			adjustPosition(selectionFrame.parent, 0, -step)
		elseif key == "LEFT" then
			setPropagateKeyboardInputSafe(selectionFrame, false)
			adjustPosition(selectionFrame.parent, -step, 0)
		elseif key == "RIGHT" then
			setPropagateKeyboardInputSafe(selectionFrame, false)
			adjustPosition(selectionFrame.parent, step, 0)
		else
			setPropagateKeyboardInputSafe(selectionFrame, true)
		end
	end)
	selection:SetScript("OnKeyUp", function(selectionFrame)
		setPropagateKeyboardInputSafe(selectionFrame, true)
	end)
	updateSelectionKeyboard(selection)
	selection:Hide()

	frame.Selection = frame.Selection or selection
	Internal:EnableSharedSnapping(selection)

	selection.labelHidden = false
	selection.overlayHidden = false
	if default then
		local toggle = default.enableOverlayToggle
			or default.overlayToggleEnabled
			or (default.enableOverlayToggle == false and false)
			or (default.overlayToggleEnabled == false and false)
		if toggle ~= nil then
			State.overlayToggleFlags[frame] = not not toggle
		end
		if default.allowDrag ~= nil or default.dragEnabled ~= nil then
			State.dragPredicates[frame] = (default.allowDrag ~= nil) and default.allowDrag or default.dragEnabled
		end
	end
	if selection.SetSystem then
		-- Forever uses the modern selection template with a lower interface number.
		selection.systemBaseName = frame.editModeName or frame:GetName() or ""
		selection:SetSystem({
			GetSystemName = function()
				return selection.labelHidden and "" or selection.systemBaseName
			end,
		})
	else
		selection.Label:SetText(frame.editModeName or frame:GetName())
	end
	if default then setupSelectionAccent(selection, default.overlayColor) end

	State.selectionRegistry[frame] = selection
	State.frameHandlers[frame] = callback
	State.defaultPositions[frame] = default
	if default then
		local toggle = default.enableOverlayToggle
			or default.overlayToggleEnabled
			or (default.enableOverlayToggle == false and false)
			or (default.overlayToggleEnabled == false and false)
		if toggle ~= nil then
			State.overlayToggleFlags[frame] = not not toggle
		end
		if default.allowDrag ~= nil or default.dragEnabled ~= nil then
			State.dragPredicates[frame] = (default.allowDrag ~= nil) and default.allowDrag or default.dragEnabled
		end
		if default.collapseExclusive ~= nil or default.exclusiveCollapse ~= nil then
			State.collapseExclusiveFlags[frame] = (default.collapseExclusive ~= nil) and default.collapseExclusive
				or default.exclusiveCollapse
		end
		if default.showReset ~= nil then
			State.resetToggles[frame] = not not default.showReset
		end
		if default.showSettingsReset ~= nil then
			State.settingsResetToggles[frame] = not not default.showSettingsReset
		end
		if default.settingsSpacing ~= nil then
			State.settingsSpacingOverrides[frame] = normalizeSpacing(default.settingsSpacing, DEFAULT_SETTINGS_SPACING)
		end
		if default.settingsMaxHeight ~= nil or default.maxSettingsHeight ~= nil then
			local v = default.settingsMaxHeight ~= nil and default.settingsMaxHeight or default.maxSettingsHeight
			State.settingsMaxHeightOverrides[frame] = normalizePositive(v, nil)
		end
		if default.sliderHeight ~= nil then
			State.sliderHeightOverrides[frame] = normalizePositive(default.sliderHeight, DEFAULT_SLIDER_HEIGHT)
			setRowHeightOverride(frame, "slider", default.sliderHeight)
		end
		if default.checkboxHeight ~= nil then
			setRowHeightOverride(frame, "checkbox", default.checkboxHeight)
		end
		if default.dropdownHeight ~= nil then
			setRowHeightOverride(frame, "dropdown", default.dropdownHeight)
		end
		if default.multiDropdownHeight ~= nil then
			setRowHeightOverride(frame, "multiDropdown", default.multiDropdownHeight)
		end
		if default.multiDropdownSummaryHeight ~= nil then
			setRowHeightOverride(frame, "multiDropdownSummary", default.multiDropdownSummaryHeight)
		end
		if default.colorHeight ~= nil then
			setRowHeightOverride(frame, "color", default.colorHeight)
		end
		if default.checkboxColorHeight ~= nil then
			setRowHeightOverride(frame, "checkboxColor", default.checkboxColorHeight)
		end
		if default.dropdownColorHeight ~= nil then
			setRowHeightOverride(frame, "dropdownColor", default.dropdownColorHeight)
		end
		if default.inputHeight ~= nil then
			setRowHeightOverride(frame, "input", default.inputHeight)
		end
		if default.dividerHeight ~= nil then
			setRowHeightOverride(frame, "divider", default.dividerHeight)
		end
		if default.collapsibleHeight ~= nil then
			setRowHeightOverride(frame, "collapsible", default.collapsibleHeight)
		end
	end

	Internal:EnsureDialog()
	updateManagerEyeButton()
end

function lib:SetFrameSettingsLoader(frame, loader)
	assert(frame, "frame is required")
	assert(loader == nil or type(loader) == "function", "loader must be a function")
	if loader then
		Internal.frameSettingsLoaders = Internal.frameSettingsLoaders or setmetatable({}, { __mode = "k" })
	end
	local loaders = Internal.frameSettingsLoaders
	if loaders then
		loaders[frame] = loader
	end
	if loader and State.settingSheets[frame] == nil then
		Internal:MarkOpenFrameSettingsDirty(frame)
	end
end

function Internal:MarkOpenFrameSettingsDirty(frame)
	if self.loadingFrameSettings and self.loadingFrameSettings[frame] then return end
	local dialog = self.dialog
	if dialog and dialog.mode == "edit" and dialog:IsShown() and getDialogFrame(dialog) == frame then
		dialog.frameSettingsDirty = true
	end
end

function lib:AddFrameSettings(frame, settings)
	if not State.selectionRegistry[frame] then
		error("frame must be registered")
	end
	self:SetFrameSettingsLoader(frame, nil)
	State.settingSheets[frame] = settings
	Internal:MarkOpenFrameSettingsDirty(frame)
end

function lib:SetSettingsNavigationFactory(factory)
	assert(factory == nil or type(factory) == "function", "navigation factory must be a function")
	local dialog = Internal.dialog
	if dialog and dialog.Navigation then
		if dialog.navigationActive then
			dialog.Navigation:Deactivate()
		end
		dialog.Navigation = nil
		dialog.navigationActive = nil
	end
	Internal.CreateSettingsNavigation = factory and function(_, window)
		return factory(window)
	end
	if dialog and dialog:IsShown() then
		dialog:Update(dialog.context)
	end
end

function lib:SetFrameSettingsNavigation(frame, options)
	assert(frame, "frame is required")
	assert(options == nil or options == false or type(options) == "table", "navigation options must be a table")
	Internal.navigationOptions = Internal.navigationOptions or setmetatable({}, { __mode = "k" })
	Internal.navigationOptions[frame] = options or nil
	local dialog = Internal.dialog
	if not (Internal.loadingFrameSettings and Internal.loadingFrameSettings[frame])
		and dialog and dialog.mode == "edit" and dialog:IsShown() and getDialogFrame(dialog) == frame
	then
		dialog:Update(dialog.context)
	end
end

function lib:AddFrameSettingsButton(frame, data)
	if not State.buttonSpecs[frame] then
		State.buttonSpecs[frame] = {}
	end
	table.insert(State.buttonSpecs[frame], data)
	Internal:MarkOpenFrameSettingsDirty(frame)
end

function lib:ShowStandaloneSettingsDialog(frame, options)
	assert(frame, "frame is required")
	assert(options == nil or type(options) == "table", "options must be a table")
	if lib.isEditing then
		return nil, "standalone settings are unavailable while edit mode is active"
	end

	options = options or {}
	local navigation = options.settingsNavigation
	assert(navigation == nil or navigation == false or type(navigation) == "table", "navigation options must be a table")
	local context = normalizeDialogContext({
		mode = "standalone",
		frame = frame,
		title = options.title,
		settings = options.settings,
		settingsNavigation = options.settingsNavigation,
		buttons = options.buttons,
		defaultPosition = options.defaultPosition,
		showReset = options.showReset,
		showSettingsReset = options.showSettingsReset,
		settingsSpacing = options.settingsSpacing,
		settingsMaxHeight = options.settingsMaxHeight or options.maxSettingsHeight,
		point = options.point or options.anchorPoint,
		relativePoint = options.relativePoint or options.anchorRelativePoint,
		relativeTo = options.relativeTo or options.anchorTo,
		x = options.x or options.offsetX,
		y = options.y or options.offsetY,
		onHide = options.onHide,
	})

	local hasSettings = (type(context.settings) == "table" and #context.settings > 0)
		or State.settingSheets[frame] ~= nil
	local hasButtons = (type(context.buttons) == "table" and #context.buttons > 0) or State.buttonSpecs[frame] ~= nil
	local hasReset = options.showReset == true
	if options.showReset ~= false and not hasReset then
		hasReset = options.defaultPosition ~= nil or lib:GetFrameDefaultPosition(frame) ~= nil
	end
	if not hasSettings and not hasButtons and not hasReset and type(context.settings) ~= "table" then
		Internal:EnsureFrameSettings(frame)
		hasSettings = State.settingSheets[frame] ~= nil
	end
	if not hasSettings and not hasButtons and not hasReset then
		return nil, "no settings, buttons, or reset position were provided for this frame"
	end

	local dialog = Internal:EnsureDialog()
	dialog:Update(context)
	return dialog
end

function lib:HideStandaloneSettingsDialog(frame)
	local dialog = Internal.dialog
	if not (dialog and dialog:IsShown() and dialog.mode == "standalone") then
		return false
	end
	if frame and getDialogFrame(dialog) ~= frame then
		return false
	end
	dialog:Hide()
	return true
end

function lib:HideSettingsDialog(frame)
	local dialog = Internal.dialog
	if not (dialog and dialog:IsShown()) then
		return false
	end
	if frame and getDialogFrame(dialog) ~= frame then
		return false
	end
	dialog:Hide()
	return true
end

function lib:IsStandaloneSettingsDialogShown(frame)
	local dialog = Internal.dialog
	if not (dialog and dialog:IsShown() and dialog.mode == "standalone") then
		return false
	end
	if frame and getDialogFrame(dialog) ~= frame then
		return false
	end
	return true
end

function lib:AddManagerToggle(data)
	assert(type(data) == "table", "data must be a table")
	local id = data.id or data.name or data.label
	assert(type(id) == "string" and id ~= "", "manager toggle requires id or label")
	data.id = id
	resolveManagerToggleCategory(data)
	if not State.managerToggleSpecs[id] then
		table.insert(State.managerToggleOrder, id)
	end
	State.managerToggleSpecs[id] = data

	if State.managerToggleState[id] == nil and data.default ~= nil then
		State.managerToggleState[id] = not not data.default
		if data.applyDefault ~= false then
			applyManagerToggleValue(data, State.managerToggleState[id])
		end
	end

	Internal:RequestManagerToggleRefresh()
end

function lib:AddManagerCheckbox(data)
	return lib:AddManagerToggle(data)
end

function lib:ConfigureManagerTogglePanel(options)
	assert(options == nil or type(options) == "table", "options must be a table")
	local panel = Internal.managerTogglePanel
	if panel and panel.CancelConfigurationDrag and options ~= Internal.managerTogglePanelConfig then
		panel:CancelConfigurationDrag()
	end
	Internal.managerTogglePanelConfig = options
	Internal.managerTogglePanelConfigurationDirty = true
	Internal:RequestManagerToggleRefresh()
	if not options then
		Internal:UpdateManagerMenuButton()
	end
end

function lib:ConfigureAnchorMode(config)
	assert(config == nil or type(config) == "table", "config must be a table")
	if config ~= Internal.anchorModeConfig then
		Internal:CancelSelectionDrag()
	end
	Internal.anchorModeConfig = config
	if config and EditModeManagerFrame then
		Internal:EnsureDialog()
		if EditModeManagerFrame:IsShown() and not lib.isEditing then
			Layout:OnEditModeEnter()
		end
	end
	Internal:EnsureAnchorModeButton()
	Internal:UpdateAnchorModeButton()
end

function lib:RefreshAnchorModeButton()
	Internal:UpdateAnchorModeButton()
end

function lib:AddManagerCategory(data)
	assert(type(data) == "table", "data must be a table")
	local label = data.label or data.name
	assert(type(label) == "string" and label ~= "", "category requires label")
	local id = data.id or label
	ensureManagerCategory(id, label, data.sort)
	Internal:RequestManagerToggleRefresh()
end

function lib:RemoveManagerToggle(id)
	if not id then
		return
	end
	State.managerToggleSpecs[id] = nil
	State.managerToggleState[id] = nil
	local row = Internal.managerToggleButtons and Internal.managerToggleButtons[id]
	if row then
		retireManagerToggleRow(row)
	end
	for index, entry in ipairs(State.managerToggleOrder) do
		if entry == id then
			table.remove(State.managerToggleOrder, index)
			break
		end
	end
	if #State.managerToggleOrder == 0 and Internal.managerTogglePanel then
		Internal:RefreshManagerTogglePanel()
	else
		Internal:RequestManagerToggleRefresh()
	end
end

function lib:RefreshManagerToggles()
	Internal:RefreshManagerTogglePanel()
end

function lib:SetManagerTogglePanelMaxHeight(height)
	Internal.managerToggleMaxHeight = normalizePositive(height, DEFAULT_MANAGER_TOGGLE_MAX_HEIGHT)
	local panel = Internal.managerTogglePanel
	if panel then
		panel.maxHeight = Internal.managerToggleMaxHeight
		panel:ApplyScrollLimit()
	end
end

function lib:SetFrameResetVisible(frame, showReset)
	State.resetToggles[frame] = not not showReset
	if Internal.dialog and getDialogFrame(Internal.dialog) == frame then
		Internal.dialog:UpdateButtons()
	end
end

function lib:SetFrameSettingsResetVisible(frame, showReset)
	State.settingsResetToggles[frame] = not not showReset
	if Internal.dialog and getDialogFrame(Internal.dialog) == frame then
		local dialog = Internal.dialog
		if dialog.navigationActive then
			return dialog.Navigation:Queue()
		end
		dialog.Settings.ResetButton:SetShown(getDialogShowSettingsReset(dialog) == true)
		dialog:Layout()
	end
end

function lib:SetFrameSettingsMaxHeight(frame, height)
	if height == nil then
		State.settingsMaxHeightOverrides[frame] = nil
	else
		State.settingsMaxHeightOverrides[frame] = normalizePositive(height, nil)
	end

	if Internal.dialog and getDialogFrame(Internal.dialog) == frame then
		Internal.dialog:Layout()
	end
end

function lib:SetFrameDragEnabled(frame, enabledOrPredicate)
	if enabledOrPredicate == nil then
		State.dragPredicates[frame] = nil
	else
		State.dragPredicates[frame] = enabledOrPredicate
	end
end

function lib:SetFrameCollapseExclusive(frame, enabled)
	if enabled == nil then
		State.collapseExclusiveFlags[frame] = nil
	else
		State.collapseExclusiveFlags[frame] = not not enabled
	end
end

function lib:SetFrameOverlayToggleEnabled(frame, enabled)
	State.overlayToggleFlags[frame] = not not enabled
	if enabled == false and State.selectionRegistry[frame] then
		local selection = State.selectionRegistry[frame]
		selection.overlayHidden = false
		updateSelectionVisuals(selection, false)
	end
	updateManagerEyeButton()
end

function lib:RegisterCallback(event, callback)
	assert(event and type(event) == "string", "event must be a string")
	assert(callback and type(callback) == "function", "callback must be a function")
	if event == "enter" then
		table.insert(lib.eventHandlersEnter, callback)
	elseif event == "exit" then
		table.insert(lib.eventHandlersExit, callback)
	elseif event == "layout" then
		table.insert(Layout:Subscribers("changed"), callback)
	elseif event == "layoutadded" then
		table.insert(Layout:Subscribers("added"), callback)
	elseif event == "layoutdeleted" then
		table.insert(Layout:Subscribers("deleted"), callback)
	elseif event == "layoutrenamed" then
		table.insert(Layout:Subscribers("renamed"), callback)
	elseif event == "context" then
		table.insert(lib.eventHandlersContext, callback)
	elseif event == "spec" then
		table.insert(Layout:Subscribers("spec"), callback)
	elseif event == "layoutduplicate" then
		table.insert(Layout:Subscribers("duplicate"), callback)
	else
		error('invalid callback event "' .. event .. '"')
	end
end

function lib:GetActiveLayoutName()
	return lib.activeLayoutName
end

function lib:GetActiveLayoutIndex()
	if not lib.activeLayoutIndex then
		updateActiveLayoutFromAPI()
	end
	return lib.activeLayoutIndex
end

function lib:IsInEditMode()
	return not not lib.isEditing
end

function lib:GetLayouts()
	-- Read one API result without consuming the snapshot needed by the next event.
	local layoutInfo = C_EditMode_GetLayouts and C_EditMode_GetLayouts()
	local customLayouts = layoutInfo and layoutInfo.layouts
	local modernType = Enum and Enum.EditModeLayoutType and Enum.EditModeLayoutType.Modern
	local classicType = Enum and Enum.EditModeLayoutType and Enum.EditModeLayoutType.Classic
	local gamepadType = Enum.EditModeLayoutType and Enum.EditModeLayoutType.Preset
	local activeLayout = layoutInfo and layoutInfo.activeLayout
	local results = {}
	results[1] = { index = 1, name = layoutNames[1], layoutType = modernType, isActive = activeLayout == 1 and 1 or 0 }
	results[2] = { index = 2, name = layoutNames[2], layoutType = classicType, isActive = activeLayout == 2 and 1 or 0 }
	if hasGamepadPreset then
		results[3] = { index = 3, name = layoutNames[3], layoutType = gamepadType, isActive = activeLayout == 3 and 1 or 0 }
	end
	-- A missing API result is different from an explicitly empty layout list.
	for i, item in ipairs(customLayouts or Layout.snapshot or {}) do
		local uiIndex = i + presetLayoutCount
		local name, layoutType = item, nil
		if customLayouts then name, layoutType = item.layoutName, item.layoutType end
		results[#results + 1] = {
			index = uiIndex,
			name = name,
			layoutType = layoutType,
			isActive = activeLayout == uiIndex and 1 or 0,
		}
	end
	return results
end

function lib:GetFrameDefaultPosition(frame)
	return State.defaultPositions[frame]
end

-- internal entry points ------------------------------------------------------------
function Internal:TriggerCallback(frame, ...)
	if State.frameHandlers[frame] then
		securecallfunction(State.frameHandlers[frame], frame, lib.activeLayoutName, ...)
	end
end

function Internal:EnsureFrameSettings(frame)
	local loaders = self.frameSettingsLoaders
	local loader = loaders and loaders[frame]
	self.loadingFrameSettings = self.loadingFrameSettings or {}
	if not loader or State.settingSheets[frame] ~= nil or self.loadingFrameSettings[frame] then
		return
	end
	-- Remove the loader before invoking it so a nested lookup cannot run it a second time.
	loaders[frame] = nil
	self.loadingFrameSettings[frame] = true
	local ok, err = pcall(loader)
	self.loadingFrameSettings[frame] = nil
	if not ok then
		if State.selectionRegistry[frame] and State.settingSheets[frame] == nil and not loaders[frame] then
			loaders[frame] = loader
		end
		_G.geterrorhandler()(err)
	end
end

function Internal:GetFrameSettings(frame)
	self:EnsureFrameSettings(frame)
	if State.settingSheets[frame] then
		return State.settingSheets[frame], #State.settingSheets[frame]
	else
		return nil, 0
	end
end

function Internal:GetFrameButtons(frame)
	if State.buttonSpecs[frame] then
		return State.buttonSpecs[frame], #State.buttonSpecs[frame]
	else
		return nil, 0
	end
end

function Internal:IsSettingsInteractionActive()
	if self.settingsInteractionsClosing then return true end
	if self:GetOwnedSettingsMenu() then return true end
	if self.dropdownPicker and self.dropdownPicker.token then
		if self:IsSettingsRowCurrent(self.dropdownPicker.token) then return true end
		self:HideDropdownPicker()
	end
	local legacyOwner = self:FindSettingsRow(_G.UIDROPDOWNMENU_OPEN_MENU)
	if legacyOwner and legacyOwner:IsShown() then return true end
	if self:IsSettingsRowCurrent(self.settingsColorOwner) and self:IsOwnedSettingsColorPicker()
		and _G.ColorPickerFrame:IsShown() then return true end
	for button, mouse in pairs(self.settingsMouseOwners or {}) do
		if _G.IsMouseButtonDown and _G.IsMouseButtonDown(button) then
			if not mouse.discard and self:IsSettingsRowCurrent(mouse) and mouse.row:IsShown() then
				return true
			end
		elseif not mouse.discard or not self.settingsMouseCleanupScheduled then
			self.settingsMouseOwners[button] = nil
		end
	end
	local focus = _G.GetCurrentKeyBoardFocus and _G.GetCurrentKeyBoardFocus()
	local row = self:FindSettingsRow(focus)
	if row and focus._eqolSettingsFocusToken and not self:IsSettingsRowCurrent(focus._eqolSettingsFocusToken) then
		self:CloseSettingsInteractions(false, row)
		return false
	end
	return row and row:IsShown() or false
end

local function mergeRefreshSettingValueTargets(existing, incoming)
	if incoming == nil then
		return nil, true
	end
	if type(incoming) ~= "table" then
		return existing, existing ~= nil
	end
	if existing == nil then
		existing = {}
	end
	for _, entry in ipairs(incoming) do
		if type(entry) == "table" then
			existing[entry] = true
		end
	end
	for key, value in pairs(incoming) do
		if type(key) == "table" and value then
			existing[key] = true
		elseif type(value) == "table" then
			existing[value] = true
		end
	end
	return existing, next(existing) ~= nil
end

function Internal:_scheduleSettingsRefresh(delay)
	if self._refreshRunnerScheduled then
		return
	end
	self._refreshRunnerScheduled = true
	local wait = tonumber(delay) or 0
	if wait < 0 then
		wait = 0
	end
	if not (C_Timer and C_Timer.After) then
		self._refreshRunnerScheduled = false
		if not self:IsSettingsInteractionActive() then
			self:_runDeferredSettingsRefresh()
		end
		return
	end
	self._refreshRunner = self._refreshRunner
		or function()
			Internal._refreshRunnerScheduled = false
			Internal:_runDeferredSettingsRefresh()
		end
	C_Timer.After(wait, self._refreshRunner)
end

function Internal:_runDeferredSettingsRefresh()
	if self:IsSettingsInteractionActive() then
		self:_scheduleSettingsRefresh(0.05)
		return
	end

	local refreshLayout = self._refreshQueued == true
	local refreshValues = self._refreshValuesQueued == true
	local targets = self._refreshValueTargets
	local pending = self.pendingDialogSettingsUpdate

	self._refreshQueued = nil
	self._refreshValuesQueued = nil
	self._refreshValueTargets = nil
	self.pendingDialogSettingsUpdate = nil

	if pending and self.dialog == pending.dialog and pending.dialog:IsShown()
		and pending.dialog.context == pending.previous and pending.generation == lib:GetContextGeneration()
	then
		pending.dialog:Update(pending.context)
	end
	if refreshLayout then
		self:RefreshSettings(true)
	end
	if refreshValues then
		self:RefreshSettingValues(targets, true)
	end
end

function Internal:RequestDialogSettingsUpdate(dialog, context)
	self.pendingDialogSettingsUpdate = { dialog = dialog, context = context, previous = dialog.context, generation = lib:GetContextGeneration() }
	self:_scheduleSettingsRefresh(0)
end

function Internal:RequestRefreshSettings()
	self._refreshQueued = true
	self:_scheduleSettingsRefresh(0)
end

function Internal:RequestRefreshSettingValues(targetSettings)
	self._refreshValuesQueued = true
	self._refreshValueTargets = mergeRefreshSettingValueTargets(self._refreshValueTargets, targetSettings)
	self:_scheduleSettingsRefresh(0)
end

local function refreshDialogSettings()
	if not (Internal.dialog and Internal.dialog:IsShown()) then
		return
	end
	if Internal.dialog.navigationActive then
		return Internal.dialog.Navigation:Queue()
	end
	local parent = Internal.dialog.Settings
	if not parent then
		return
	end
	local selectionParent = getDialogFrame(Internal.dialog)
	local layoutName = lib.activeLayoutName
	local layoutIndex = lib:GetActiveLayoutIndex()
	local layoutDirty = false
	for _, child in ipairs({ parent:GetChildren() }) do
		if child.setting then
			local data = child.setting
			if child.SetEnabled then
				local enabled = true
				if data.isEnabled then
					local ok, result = pcall(data.isEnabled, layoutName, layoutIndex)
					enabled = ok and result ~= false
				elseif data.disabled then
					local ok, result = pcall(data.disabled, layoutName, layoutIndex)
					enabled = not (ok and result == true)
				end
				if child._eqolEnabled ~= enabled then
					child._eqolEnabled = enabled
					child:SetEnabled(enabled)
				end
			end

			local collapsedParent = (data.kind ~= lib.SettingType.Collapsible)
				and data.parentId
				and Collapse:Get(selectionParent, data.parentId)
			local visible = evaluateVisibilityFast(data, layoutName, layoutIndex) and not collapsedParent
			local wantIgnore = not visible
			local haveIgnore = child.ignoreInLayout == true
			if wantIgnore ~= haveIgnore then
				child.ignoreInLayout = wantIgnore
				layoutDirty = true
			end
			if visible ~= child:IsShown() then
				if visible then
					child:Show()
				else
					child:Hide()
				end
				layoutDirty = true
			end
		end
	end
	if layoutDirty then
		if parent.Layout then
			parent:Layout()
		end
		if Internal.dialog then
			FixScrollBarInside(Internal.dialog.SettingsScroll)
			UpdateScrollChildWidth(Internal.dialog)
		end
		if Internal.dialog and Internal.dialog.Layout then
			Internal.dialog:Layout()
		end
	end
end

function Internal:RefreshSettings(fromDeferred)
	if not fromDeferred and self:IsSettingsInteractionActive() then
		self:RequestRefreshSettings()
		return
	end
	return self:WithSettingsReadScope(refreshDialogSettings)
end

local function refreshDialogSettingValues(targetSettings)
	if not (Internal.dialog and Internal.dialog:IsShown()) then
		return
	end
	if Internal.dialog.navigationActive then
		return Internal.dialog.Navigation:Queue()
	end
	local parent = Internal.dialog.Settings
	if not parent then
		return
	end
	local selection = Internal.dialog.selection
	if not selection then
		return
	end
	local selectionParent = getDialogFrame(Internal.dialog)
	local layoutName = lib.activeLayoutName
	local layoutIndex = lib:GetActiveLayoutIndex()
	local settings, num = getDialogSettings(Internal.dialog)
	if not settings or num == 0 then
		return
	end
	local targets
	if type(targetSettings) == "table" then
		targets = {}
		for _, entry in ipairs(targetSettings) do
			if type(entry) == "table" then
				targets[entry] = true
			end
		end
		for key, value in pairs(targetSettings) do
			if type(key) == "table" and value then
				targets[key] = true
			elseif type(value) == "table" then
				targets[value] = true
			end
		end
		if next(targets) == nil then
			targets = nil
		end
	end
	for _, child in ipairs({ parent:GetChildren() }) do
		local data
		if child.layoutIndex and settings[child.layoutIndex] then
			data = settings[child.layoutIndex]
		elseif child.setting then
			data = child.setting
		end
		if data and child.Setup and (not targets or targets[data]) then
			ApplySettingsRowWidth(child, parent)
			child:Setup(data, selection)
			child.setting = data
			if child.SetEnabled then
				local enabled = true
				if data.isEnabled then
					local ok, result = pcall(data.isEnabled, layoutName, layoutIndex)
					enabled = ok and result ~= false
				elseif data.disabled then
					local ok, result = pcall(data.disabled, layoutName, layoutIndex)
					enabled = not (ok and result == true)
				end
				child:SetEnabled(enabled)
				child._eqolEnabled = enabled
			end
			local collapsed = (data.kind ~= lib.SettingType.Collapsible)
				and Collapse:Get(selectionParent, data.parentId)
			local visible = evaluateVisibility(data, layoutName, layoutIndex) and not collapsed
			if visible then
				child.ignoreInLayout = nil
				child:Show()
			else
				child.ignoreInLayout = true
				child:Hide()
			end
		end
	end
	if parent.Layout then
		parent:Layout()
	end
	if Internal.dialog then
		FixScrollBarInside(Internal.dialog.SettingsScroll)
		UpdateScrollChildWidth(Internal.dialog)
		if Internal.dialog.Layout then
			Internal.dialog:Layout()
		end
	end
end

function Internal:RefreshSettingValues(targetSettings, fromDeferred)
	if not fromDeferred and self:IsSettingsInteractionActive() then
		self:RequestRefreshSettingValues(targetSettings)
		return
	end
	return self:WithSettingsReadScope(refreshDialogSettingValues, targetSettings)
end

-- A public embed may have built its dialog before this version loaded.
if #State.managerToggleOrder > 0 then
	Internal:JoinManagerMenu()
	if Internal.managerMenu.host ~= Internal then
		if Internal.managerMenuButton then Internal.managerMenuButton:Hide() end
		if Internal.managerTogglePanel then Internal.managerTogglePanel:Hide() end
	end
	Internal:RequestManagerToggleRefresh()
end
if Internal.dialog then Internal.BindExternalDialog(Internal.dialog) end
if Internal.managerEyeButton then
	local previous = Internal.managerEyeButton
	if not previous.overlayProviders then previous:Hide() end
	Internal.managerEyeButton = nil
	ensureManagerEyeButton()
end

if private then
	addon.LibEQOLEditMode = lib
end
