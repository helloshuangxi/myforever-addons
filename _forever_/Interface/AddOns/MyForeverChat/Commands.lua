local _, NS = ...

-- Slash commands typed into any MyForever Chat input are handed to the game's
-- own chat parser, exactly as if typed in the stock chat box. Commands the game
-- protects (casting, targeting, logout…) cannot run from addon code, so those
-- are placed in the stock chat box for the player to confirm with Enter.

-- Fallback when the client does not expose IsSecureCmd. Keys follow the
-- game's SLASH_<KEY><n> globals, so localized aliases are covered too.
local SECURE_KEYS = {
    "ASSIST", "CANCELAURA", "CANCELFORM", "CANCELQUEUEDSPELL", "CAST", "CASTRANDOM", "CASTSEQUENCE",
    "CHANGEACTIONBAR", "CLEARFOCUS", "CLEARTARGET", "CLEAR_WORLD_MARKER", "CLICK", "DUEL", "DUEL_CANCEL",
    "EQUIP", "EQUIP_SET", "EQUIP_TO_SLOT", "FOCUS", "GUILD_DEMOTE", "GUILD_DISBAND", "GUILD_LEADER",
    "GUILD_LEAVE", "GUILD_PROMOTE", "GUILD_UNINVITE", "LOGOUT", "MAINASSISTOFF", "MAINASSISTON",
    "MAINTANKOFF", "MAINTANKON", "PET_AGGRESSIVE", "PET_ATTACK", "PET_DEFENSIVE", "PET_DEFENSIVEASSIST",
    "PET_DISMISS", "PET_FOLLOW", "PET_MOVE_TO", "PET_PASSIVE", "PET_STAY", "QUIT", "STARTATTACK",
    "STOPATTACK", "STOPCASTING", "STOPMACRO", "STOPSPELLTARGET", "SWAPACTIONBAR", "TARGET", "TARGET_EXACT",
    "TARGET_LAST_ENEMY", "TARGET_LAST_FRIEND", "TARGET_LAST_TARGET", "TARGET_NEAREST_ENEMY",
    "TARGET_NEAREST_ENEMY_PLAYER", "TARGET_NEAREST_FRIEND", "TARGET_NEAREST_FRIEND_PLAYER",
    "TARGET_NEAREST_PARTY", "TARGET_NEAREST_RAID", "USE", "USERANDOM", "WORLD_MARKER",
}
local secureNames

local function trim(text)
    return (text:gsub("^[ \t\r\n]+", ""):gsub("[ \t\r\n]+$", ""))
end

local function commandWord(text)
    return (text:match("^(/[^%s]+)") or text):upper()
end

local function isSecure(command)
    if type(IsSecureCmd) == "function" then
        local ok, secure = pcall(IsSecureCmd, command)
        if ok then return secure and true or false end
    end
    if not secureNames then
        secureNames = {}
        for _, key in ipairs(SECURE_KEYS) do
            local index = 1
            local name = _G["SLASH_" .. key .. index]
            while type(name) == "string" and index < 50 do
                secureNames[name:upper()] = true
                index = index + 1
                name = _G["SLASH_" .. key .. index]
            end
        end
    end
    return secureNames[command] == true
end

local function nativeBox()
    local box
    if ChatFrameUtil and type(ChatFrameUtil.ChooseBoxForSend) == "function" then
        local ok, value = pcall(ChatFrameUtil.ChooseBoxForSend)
        if ok then box = value end
    end
    if not box and type(ChatEdit_ChooseBoxForSend) == "function" then
        local ok, value = pcall(ChatEdit_ChooseBoxForSend)
        if ok then box = value end
    end
    if not box and DEFAULT_CHAT_FRAME then box = DEFAULT_CHAT_FRAME.editBox end
    return box
end

local function openNative(text)
    if ChatFrameUtil and type(ChatFrameUtil.OpenChat) == "function" then
        return pcall(ChatFrameUtil.OpenChat, text)
    elseif type(ChatFrame_OpenChat) == "function" then
        return pcall(ChatFrame_OpenChat, text)
    end
    return false
end

function NS.IsSlashCommand(text)
    if type(text) ~= "string" then return false end
    local ok, trimmed = pcall(trim, text)
    return ok and trimmed:sub(1, 1) == "/" and trimmed:find("^/[^%s/]") ~= nil
end

-- Returns ok, feedback. ok=true means the command was handed to the game.
function NS.RunSlashCommand(text)
    if not NS.IsSlashCommand(text) then return false, "不是斜杠指令。" end
    text = trim(text):gsub("[\r\n]+", " ")
    if text:find("[%z\1-\31\127]") then return false, "指令不能包含控制字符。" end
    if #text > 255 then return false, "指令太长，请缩短后再试。" end
    if isSecure(commandWord(text)) then
        -- Wait one frame so the Enter that submitted this box cannot bounce
        -- into the stock chat box and close it again.
        local function open()
            if not openNative(text) then print("|cff70d6aa[聊天]|r 请在原生聊天框输入：" .. text) end
        end
        if C_Timer and type(C_Timer.After) == "function" then C_Timer.After(0, open) else open() end
        return true, "这条指令受游戏保护，已放入原生聊天框，按回车执行。"
    end
    local box = nativeBox()
    if not box or type(box.SetText) ~= "function" then return false, "暂时找不到游戏聊天框，指令未执行。" end
    box:SetText(text)
    local ok, err
    if type(box.SendText) == "function" then
        ok, err = pcall(box.SendText, box, 1)
    elseif type(ChatEdit_SendText) == "function" then
        ok, err = pcall(ChatEdit_SendText, box, 1)
    else
        box:SetText("")
        return false, "当前游戏版本不支持代为执行指令。"
    end
    if not ok then
        pcall(box.SetText, box, "")
        return false, "指令执行出错：" .. tostring(err)
    end
    return true, "已执行指令 " .. commandWord(text):lower() .. "。"
end

-- For single-line inputs: run a typed slash command on Enter and clear the box.
function NS.ConsumeSlashInput(editBox)
    if not editBox or type(editBox.GetText) ~= "function" then return false end
    local text = editBox:GetText()
    if not NS.IsSlashCommand(text) then return false end
    local ok, feedback = NS.RunSlashCommand(text)
    if ok then editBox:SetText(""); editBox:ClearFocus() end
    if NS.ShowCommandFeedback then NS.ShowCommandFeedback(feedback, ok)
    elseif not ok then print("|cff70d6aa[聊天]|r " .. feedback) end
    return true
end
