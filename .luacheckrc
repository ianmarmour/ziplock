std = "lua51"
max_line_length = 120
self = false

read_globals = {
   "BagItemAutoSortButton",
   "C_Container",
   "C_Item",
   "ClearCursor",
   "ContainerFrameCombinedBags",
   "ContainerFrameContainer",
   "CreateFrame",
   "Enum",
   "GetCursorInfo",
   "GetTime",
   "InCombatLockdown",
   "InRepairMode",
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
