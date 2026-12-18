-- BGD_MAP=wsg shows manual flag-room selection. BGD_PICKER=1 expands the point list.
-- BGD_UNLOCKED=1 shows automatic mode. BGD_COPY=1 opens the local copy panel.
-- BGD_COMBAT=1 shows the fixed-number prompt, BGD_COMBAT=move tests its cover.
local W = ...
local wsg = os.getenv("BGD_MAP") == "wsg"
local combat = false
InCombatLockdown = function() return combat end
local create = CreateFrame
CreateFrame = function(kind, name, parent, template)
    local frame = create(kind, name, parent, template)
    if template == "SecureActionButtonTemplate" then frame.IsProtected = function() return true end end
    return frame
end
IsInInstance = function() return true, "pvp" end
GetInstanceInfo = function()
    return wsg and "战歌峡谷" or "阿拉希盆地", "pvp", 0, "", 0, nil, nil, wsg and 489 or 529
end
GetSubZoneText = function() return wsg and "银翼要塞" or "伐木场" end
IsInGroup = function(category) return category == 2 end
UnitExists = function() return true end
UnitIsPlayer = function() return true end
UnitIsEnemy = function() return true end
UnitIsDeadOrGhost = function() return false end
local plates = {}
for i = 1, (wsg and 2 or 3) do plates[i] = { namePlateUnitToken = "nameplate" .. i } end
C_NamePlate = { GetNamePlates = function() return plates end }
C_ChatInfo = {
    InChatMessagingLockdown = function() return os.getenv("BGD_UNLOCKED") ~= "1" end,
    SendChatMessage = function() end,
}
local ns = LoadAddon("MyForeverBGDefender")
W.fire("ADDON_LOADED", "MyForeverBGDefender")
CreateFrame = create
W.fire("PLAYER_LOGIN")
W.fire("PLAYER_ENTERING_WORLD")
if wsg then ns.Choose(5) else ns.frame.watch:Click() end
for i = 1, 4 do
    W.advance(0.5)
    ns.UpdateNearby(ns.frame, 0.5)
end
ns.db.y = 90
ns.Place()
if os.getenv("BGD_COMBAT") then
    combat = true
    W.fire("PLAYER_REGEN_DISABLED")
    if os.getenv("BGD_COMBAT") == "move" then ns.Choose(2) end
end
if os.getenv("BGD_PICKER") == "1" then ns.frame.pickButton:Click() end
if os.getenv("BGD_COPY") == "1" then
    if wsg then ns.frame.calls[7]:Click("RightButton") else ns.frame.near:Click("RightButton") end
end
return { { name = "战场防御者", frame = ns.frame }, { name = "选点", frame = ns.frame.picker },
    { name = "复制报文", frame = ns.frame.copyPanel } }
