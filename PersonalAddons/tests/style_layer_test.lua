-- MyForeverStyle v6 界面层级: every addon frame sits in the player's chosen
-- strata (default LOW, never DIALOG/FULLSCREEN), popups stay above their
-- owner, protected frames wait for combat to end, and the choice is saved.
local checks = 0
local function ok(value, label) checks = checks + 1; if not value then error("FAIL " .. label, 2) end end

local inCombat = false
function InCombatLockdown() return inCombat end
local events
local function widget(protected)
    local w = { level = 1, scripts = {}, hooks = {}, protected = protected }
    function w:SetFrameStrata(v) if inCombat and self.protected then error("blocked in combat") end self.strata = v end
    function w:GetFrameStrata() return self.strata or "MEDIUM" end
    function w:SetFrameLevel(v) self.level = v end
    function w:GetFrameLevel() return self.level end
    function w:IsProtected() return self.protected == true end
    function w:SetToplevel(v) self.toplevel = v end
    function w:SetScript(name, fn) self.scripts[name] = fn end
    function w:GetScript(name) return self.scripts[name] end
    function w:HookScript(name, fn) self.hooks[name] = fn end
    function w:RegisterEvent(name) if name == "PLAYER_LOGIN" then events = self end end
    function w:SetText(t) self.text = t end
    function w:CreateFontString() return widget() end
    function w:CreateTexture() return widget() end
    return setmetatable(w, { __index = function() return function() end end })
end
UIParent = widget()
function CreateFrame() return widget() end
MyForeverStyleDB = nil
local said = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, text) said[#said + 1] = text end }

dofile("PersonalAddons/shared/MyForeverStyle.lua")
local S = MyForeverStyle
ok(S.version >= 6 and type(S.ApplyLayer) == "function", "style v6 exposes ApplyLayer")
ok(S.GetLayer("chat") == "low", "default layer is 低")

local panel = widget(); panel.level = 5
S.ApplyLayer(panel, "chat", { toplevel = true })
ok(panel.strata == "LOW" and panel.toplevel == true, "window goes to LOW and raises on click")
local popup = widget()
S.ApplyLayer(popup, "chat", { above = panel, raise = 30 })
ok(popup.strata == "LOW" and popup.level == 35, "popup shares the owner's strata, above its level")
panel.level = 12; popup.hooks.OnShow()
ok(popup.level == 42, "popup re-reads the owner's level when shown")
local deco = widget()
S.ApplyLayer(deco, "chat", { follow = panel, raise = 8 })
ok(deco.strata == "LOW" and deco.level == 20, "decoration follows its row")
local menu = widget()
S.ApplyLayer(menu, "chat", { level = 60 })
ok(menu.level == 60, "fixed level for menus without an owner")

local hud = widget(true)
S.ApplyLayer(hud, "onekey")
ok(hud.strata == "LOW", "secure HUD set out of combat")

S.SetLayer("chat", "high")
ok(panel.strata == "HIGH" and popup.strata == "HIGH" and deco.strata == "HIGH", "changing chat moves all its frames")
ok(hud.strata == "LOW", "other addons keep their own layer")
ok(MyForeverStyleDB.layers.chat == "high", "choice saved per addon")

inCombat = true
S.SetLayer("onekey", "medium")
ok(hud.strata == "LOW", "protected frame untouched in combat")
inCombat = false
events.scripts.OnEvent(events, "PLAYER_REGEN_ENABLED")
ok(hud.strata == "MEDIUM", "applied when combat ends")

S.LayerCommand("低")
ok(S.GetLayer("chat") == "low" and S.GetLayer("onekey") == "low" and S.GetLayer("targets") == "low", "/myui layer 低 sets every addon")
ok(panel.strata == "LOW" and hud.strata == "LOW", "all frames moved back to LOW")
ok(said[#said]:find("低", 1, true) ~= nil, "slash command confirms in chat")

local holder = widget(); holder.level = 3
local b = S.AddLayerButton(holder, "targets", widget())
ok(b and b.layerAddon == "targets" and b.level == 11, "layer button sits above the title drag handle")
b.scripts.OnClick(b)
ok(S.GetLayer("targets") == "medium", "clicking the button cycles 低 -> 中")
b.scripts.OnClick(b); b.scripts.OnClick(b)
ok(S.GetLayer("targets") == "low", "cycle wraps 高 -> 低")

for _, strata in ipairs({ "DIALOG", "FULLSCREEN", "FULLSCREEN_DIALOG", "TOOLTIP" }) do
    for _, key in ipairs(S.layerOrder) do ok(S.layerStrata[key] ~= strata, "no layer uses " .. strata) end
end

MyForeverStyleDB = { layers = { navigator = "medium" } }
events.scripts.OnEvent(events, "PLAYER_LOGIN")
ok(S.GetLayer("navigator") == "medium" and S.GetLayer("chat") == "low", "saved choices are read after login")

print("style_layer_test: " .. checks .. " checks passed")
