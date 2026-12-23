std = "lua51"
max_line_length = 120
self = false

read_globals = {
   "BAG_NAME_BACKPACK",
   "BAG_NAME_BAG_1",
   "BAG_NAME_BAG_2",
   "BAG_NAME_BAG_3",
   "BAG_NAME_BAG_4",
   "BAG_NAME_BAG_REAGENT",
   "BagItemAutoSortButton",
   "C_Container",
   "C_Item",
   "ClearCursor",
   "ContainerFrameCombinedBags",
   "ContainerFrameContainer",
   "CreateFrame",
   "Enum",
   "GameTooltip_AddInstructionLine",
   "GameTooltip_AddNormalLine",
   "GameTooltip_SetTitle",
   "GetCursorInfo",
   "GetTime",
   "InCombatLockdown",
   "InRepairMode",
   "MenuConstants",
   "MenuUtil",
   "PlaySound",
   "SOUNDKIT",
   "SpellCanTargetItem",
   "SpellCanTargetItemID",
   "SpellIsTargeting",
   "UnitIsDeadOrGhost",
   "bit",
   "hooksecurefunc",
}

globals = { "ZiplockLocks" }

files["spec"] = { std = "+busted" }
