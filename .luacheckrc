std = "lua51"
max_line_length = false

ignore = {
	"211", -- unused locals
	"212", -- unused arguments
	"213", -- unused loop variable
	"214", -- unused field in table literal
	"231", -- value assigned to variable is unused
}

globals = {
	"LibStub",
	"Mixin",
	"CopyTable",
	"CreateFrame",
	"CreateUnsecuredObjectPool",
	"UIParent",
	"Enum",
	"HUD_EDIT_MODE_HIDE",
	"HUD_EDIT_MODE_SHOW",
	"C_EditMode",
	"C_SpecializationInfo",
	"InCombatLockdown",
	"IsShiftKeyDown",
	"securecallfunction",
	"EventRegistry",
	"EditModeManagerFrame",
	"IsInEditMode",
	"GetBuildInfo",
	"GameTooltip",
	"ButtonStateBehaviorMixin",
	"DefaultTooltipMixin",
	"MenuConstants",
	"Settings",
	"ColorPickerFrame",
	"SOUNDKIT",
	"HUD_EDIT_MODE_RESET_POSITION",
	"RESET_TO_DEFAULT",
	"GenerateClosure",
	"CUSTOM",
	"CreateMinimalSliderFormatter",
	"MinimalSliderWithSteppersMixin",
	"DEFAULT_CHAT_FRAME",
	"GameFontHighlightSmall",
	"GameFontDisableSmall",
	"GameFontHighlightMedium",
	"GameFontDisable",
	"GameFontHighlight",
	"GameFontHighlightLarge",
	"GameFontNormal",
	"GameFontNormalSmall",
	"GameFontNormalSmall2",
	"GameFontHighlightSmall2",
	"KeyBindingFrameBindingTemplateMixin",
	"KeyBindingButtonMixin",
	"KeyBindingButtonTemplateMixin",
	"ColorMixin",
	"UIParentBottomLeft",
	"UIParentBottomMiddle",
	"UIParentBottomRight",
	"UIParentTopLeft",
	"UIParentTopMiddle",
	"UIParentTopRight",
	"UIParentMiddleLeft",
	"UIParentMiddleMiddle",
	"UIParentMiddleRight",
	"CreateFromMixins",
	"SettingsListElementMixin",
	"SettingsDropdownControlMixin",
	"SettingsControlMixin",
	"MouseIsOver",
	"GetMouseFocus",
	"CreateSettingsButtonInitializer",
	"CreateFramePool",
	"SettingsDropdownControlMixin",
	"SettingsListElementMixin",
	"SettingsListElementMixin",
	"SettingsDropdownControlMixin",
	"InputScrollFrame_SetInstructions",
	"PlaySoundFile",
	"hooksecurefunc",
	"LibEQOL_ColorOverridesMixin",
	"LibEQOL_MultiDropdownMixin",
	"LibEQOL_ScrollDropdownMixin",
	"LibEQOL_SoundDropdownMixin",
	"LibEQOL_InputControlMixin",
	"LibEQOL_SortableListMixin",
	"GRAY_FONT_COLOR",
	"CreateColor",
	"SlashCmdList",
	"SLASH_LIBEQOLDEBUGEXAMPLE1",
	"SLASH_LIBEQOLNATIVE1",
	"LibEQOLDebugExampleDB",
}

read_globals = {
	"BROWSE_NO_RESULTS",
	"EditModeSystemMixin",
	"EditModeUtil",
	"issecretvalue",
	"strlower",
	"strtrim",
}

files = {
	["scripts/test_editmode_upgrade.lua"] = {
		globals = { "UpgradeRecords", "UpgradeData" },
		read_globals = { "LibEQOL", "UpgradeDelay", "UpgradeCount" },
	},
	["scripts/test_editmode_embed.lua"] = { read_globals = { "LibEQOL" } },
	["scripts/test_editmode_layouts.lua"] = { globals = { "LibLayoutFixture" } },
	["libs/LibStub/LibStub.lua"] = {
		max_line_length = false,
		globals = {
			"strmatch",
		},
	},
	["libs/LibNicknameShare/LibNicknameShare.lua"] = {
		ignore = {
			"113", -- WoW API globals are resolved at runtime
			"321", -- vendor closure ordering uses forward locals
		},
	},
}
