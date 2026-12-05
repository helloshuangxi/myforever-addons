local _, NS = ...
local bindingOwner
local openChatInstalled = false
local handledThisFrame = {}
local suppressQuickEnter = false
local lastIntercepted

local function public(value)
    return not (issecretvalue and issecretvalue(value))
end

local function call(func, ...)
    if type(func) ~= "function" then return end
    local ok, value = pcall(func, ...)
    if ok and public(value) then return value end
end

local function afterZero(callback)
    if C_Timer and type(C_Timer.After) == "function" then
        C_Timer.After(0, callback)
    else
        callback()
    end
end

function NS.SuppressQuickReplyEnter()
    suppressQuickEnter = true
    afterZero(function() suppressQuickEnter = false end)
end

local function deactivateNativeBox(editBox)
    if not editBox then return end
    if ChatFrameUtil and type(ChatFrameUtil.DeactivateChat) == "function" then
        call(ChatFrameUtil.DeactivateChat, editBox)
    elseif type(ChatEdit_DeactivateChat) == "function" then
        call(ChatEdit_DeactivateChat, editBox)
    elseif type(editBox.ClearFocus) == "function" then
        call(editBox.ClearFocus, editBox)
    end
end

local function hasEnterTarget()
    if NS.HasEnterFocusTarget then return NS.HasEnterFocusTarget() end
    return NS.IsQuickReplyOpen and NS.IsQuickReplyOpen()
end

local function handleNativeOpenChat(text, chatFrame, desiredCursorPosition)
    if not public(text) or not public(chatFrame) or not public(desiredCursorPosition) then return end
    if (text ~= nil and text ~= "") or chatFrame ~= nil or desiredCursorPosition ~= nil then return end
    if not hasEnterTarget() then return end

    local activeBox = call(ChatFrameUtil and ChatFrameUtil.GetActiveWindow)
        or (type(ChatEdit_GetActiveWindow) == "function" and call(ChatEdit_GetActiveWindow))
    local intercepted
    if activeBox then
        intercepted = {
            box = activeBox,
            chatType = call(activeBox.GetChatType, activeBox),
            tellTarget = call(activeBox.GetTellTarget, activeBox),
        }
        deactivateNativeBox(activeBox)
    end
    -- Submitting or cancelling with Enter drops focus first; ignore a same-frame
    -- native OPENCHAT bounce so a single Enter never refocuses or opens stock chat.
    if suppressQuickEnter then return end
    if intercepted then
        lastIntercepted = intercepted
        afterZero(function()
            if lastIntercepted == intercepted then lastIntercepted = nil end
        end)
    end
    if NS.FocusLastChattedWindow then NS.FocusLastChattedWindow()
    elseif NS.FocusQuickReply then NS.FocusQuickReply() end
end

local function restoreNativeTell()
    local saved = lastIntercepted
    if not saved then return end
    lastIntercepted = nil
    if NS.BlurChatEditors then NS.BlurChatEditors()
    elseif NS.BlurQuickReply then NS.BlurQuickReply() end
    if saved.chatType then call(saved.box.SetChatType, saved.box, saved.chatType) end
    if saved.tellTarget then call(saved.box.SetTellTarget, saved.box, saved.tellTarget) end
    if ChatFrameUtil and type(ChatFrameUtil.ActivateChat) == "function" then
        call(ChatFrameUtil.ActivateChat, saved.box)
    elseif type(ChatEdit_ActivateChat) == "function" then
        call(ChatEdit_ActivateChat, saved.box)
    end
end

local function installOpenChatBridge()
    if openChatInstalled or type(hooksecurefunc) ~= "function" then return end
    local hooked = false
    if ChatFrameUtil and type(ChatFrameUtil.OpenChat) == "function" then
        hooksecurefunc(ChatFrameUtil, "OpenChat", handleNativeOpenChat)
        for _, method in ipairs({ "ReplyTell", "ReplyTell2", "SendBNetTell" }) do
            if type(ChatFrameUtil[method]) == "function" then
                hooksecurefunc(ChatFrameUtil, method, restoreNativeTell)
            end
        end
        hooked = true
    end
    if type(ChatFrame_OpenChat) == "function" then
        hooksecurefunc("ChatFrame_OpenChat", handleNativeOpenChat)
        hooked = true
    end
    openChatInstalled = hooked
end

local function debounce(token)
    -- Clearing edit focus can deliver the same physical key to the binding too.
    if handledThisFrame[token] then return false end
    handledThisFrame[token] = true
    afterZero(function() handledThisFrame[token] = nil end)
    return true
end

function NS.RunQuickReplyShortcut()
    if not debounce("QUICKREPLY") then return end
    NS.QuickReply()
end

function NS.RunQuickChannelShortcut(channelId)
    if channelId ~= "group" and channelId ~= "guild" and channelId ~= "raid" then return end
    if not debounce("CHANNEL:" .. channelId) then return end
    if NS.OpenQuickReply then NS.OpenQuickReply(channelId) end
end

function NS.RunCloseWindowShortcut()
    if not debounce("CLOSE") then return end
    if NS.CloseTopWindow then NS.CloseTopWindow() end
end

function NS.HandleShortcutKey(editBox, key)
    if not IsControlKeyDown()
        or (IsShiftKeyDown and IsShiftKeyDown()) or (IsAltKeyDown and IsAltKeyDown())
        or (IsMetaKeyDown and IsMetaKeyDown()) then return end
    if key == "X" then
        -- Only our own fields use this handler. Native chat and other add-ons retain
        -- their normal editing shortcuts. Drop focus before the edit box can cut.
        editBox:ClearFocus()
        NS.RunQuickReplyShortcut()
    elseif key == "P" then
        editBox:ClearFocus()
        NS.RunQuickChannelShortcut("group")
    elseif key == "Q" then
        editBox:ClearFocus()
        NS.RunQuickChannelShortcut("guild")
    elseif key == "T" then
        editBox:ClearFocus()
        NS.RunQuickChannelShortcut("raid")
    elseif key == "C" and not editBox.allowNativeCopy then
        editBox:ClearFocus()
        NS.RunCloseWindowShortcut()
    end
end

function NS.InstallQuickReplyShortcut()
    installOpenChatBridge()
    if bindingOwner or type(SetOverrideBinding) ~= "function" then return end
    bindingOwner = CreateFrame("Frame")
    local function install()
        if InCombatLockdown and InCombatLockdown() then
            bindingOwner:RegisterEvent("PLAYER_REGEN_ENABLED")
            return
        end
        -- Session-only overrides leave the player's saved key bindings intact.
        SetOverrideBinding(bindingOwner, false, "CTRL-X", "MYFOREVERCHAT_QUICKREPLY")
        SetOverrideBinding(bindingOwner, false, "CTRL-P", "MYFOREVERCHAT_QUICKPARTY")
        SetOverrideBinding(bindingOwner, false, "CTRL-Q", "MYFOREVERCHAT_QUICKGUILD")
        SetOverrideBinding(bindingOwner, false, "CTRL-T", "MYFOREVERCHAT_QUICKRAID")
        SetOverrideBinding(bindingOwner, false, "CTRL-C", "MYFOREVERCHAT_CLOSE")
        bindingOwner:UnregisterEvent("PLAYER_REGEN_ENABLED")
    end
    bindingOwner:SetScript("OnEvent", install)
    install()
end
