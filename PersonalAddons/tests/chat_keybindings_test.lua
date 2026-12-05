local checks = 0
local function check(value, label) checks=checks+1; assert(value,label) end
local base="_forever_/Interface/AddOns/MyForeverChat/"
local frames, overrides, timers={}, {}, {}
local combat, control, shift, alt, meta=false,false,false,false,false
local activated, closed, quickOpen, quickFocused = 0, 0, false, false
local openedChannels = {}
local NS={
    QuickReply=function() activated=activated+1 end,
    OpenQuickReply=function(id) openedChannels[#openedChannels+1]=id; return true end,
    CloseTopWindow=function() closed=closed+1; return true end,
    IsQuickReplyOpen=function() return quickOpen end,
    HasEnterFocusTarget=function() return quickOpen end,
    FocusQuickReply=function() quickFocused=true; return true end,
    FocusLastChattedWindow=function() quickFocused=true; return true end,
    BlurQuickReply=function() quickFocused=false; return true end,
    BlurChatEditors=function() quickFocused=false; return true end,
}
local hooks={}
hooksecurefunc=function(target,name,fn)
    if type(target)=="string" then
        local orig=_G[target]
        _G[target]=function(...) local r=orig(...); fn(...); return r end
    else
        local orig=target[name]
        target[name]=function(...) local r=orig(...); fn(...); return r end
    end
    hooks[#hooks+1]=name
end
local nativeBox={
    focused=false, shown=false, chatType="SAY", tellTarget=nil, text="",
    SetFocus=function(self) self.focused=true end,
    ClearFocus=function(self) self.focused=false end,
    GetChatType=function(self) return self.chatType end,
    SetChatType=function(self,v) self.chatType=v end,
    GetTellTarget=function(self) return self.tellTarget end,
    SetTellTarget=function(self,v) self.tellTarget=v end,
}
local activeNativeWindow
ChatFrameUtil={
    GetActiveWindow=function() return activeNativeWindow end,
    ActivateChat=function(box) activeNativeWindow=box; box.shown=true; box:SetFocus() end,
    DeactivateChat=function(box) if activeNativeWindow==box then activeNativeWindow=nil end; box.shown=false; box:ClearFocus() end,
    OpenChat=function(text,chatFrame)
        ChatFrameUtil.ActivateChat(nativeBox)
        nativeBox.text=text or ""
        return nativeBox
    end,
    ReplyTell=function(chatFrame)
        nativeBox:SetChatType("WHISPER"); nativeBox:SetTellTarget("原生密语好友-家族")
        ChatFrameUtil.OpenChat("",chatFrame)
    end,
    ReplyTell2=function(chatFrame)
        nativeBox:SetChatType("WHISPER"); nativeBox:SetTellTarget("上次发送对象-家族")
        ChatFrameUtil.OpenChat("",chatFrame)
    end,
    SendBNetTell=function(name)
        nativeBox:SetChatType("BN_WHISPER"); nativeBox:SetTellTarget(name)
        ChatFrameUtil.OpenChat("")
    end,
}
issecretvalue=function(v) return type(v)=="table" and v.__secret==true end
CreateFrame=function()
    local frame={events={},scripts={}}
    function frame:RegisterEvent(name) self.events[name]=true end
    function frame:UnregisterEvent(name) self.events[name]=nil end
    function frame:SetScript(name,fn) self.scripts[name]=fn end
    frames[#frames+1]=frame
    return frame
end
InCombatLockdown=function() return combat end
SetOverrideBinding=function(owner,priority,key,action)
    assert(not combat,"cannot modify bindings in combat")
    overrides[#overrides+1]={owner=owner,priority=priority,key=key,action=action}
end
SetBinding=function() error("must not modify saved bindings") end
SaveBindings=function() error("must not modify saved bindings") end
IsControlKeyDown=function() return control end
IsShiftKeyDown=function() return shift end
IsAltKeyDown=function() return alt end
IsMetaKeyDown=function() return meta end
C_Timer={After=function(delay,fn) check(delay==0,"only same-frame deduplication timer"); timers[#timers+1]=fn end}
local function nextFrame() local current=timers; timers={}; for _,fn in ipairs(current) do fn() end end
assert(loadfile(base.."Keybindings.lua"))("MyForeverChat",NS)
combat=true; NS.InstallQuickReplyShortcut()
check(#overrides==0 and frames[1].events.PLAYER_REGEN_ENABLED,"combat login defers registration")
frames[1].scripts.OnEvent(frames[1],"PLAYER_REGEN_ENABLED")
check(#overrides==0,"premature combat event cannot modify binding")
combat=false; frames[1].scripts.OnEvent(frames[1],"PLAYER_REGEN_ENABLED")
check(#overrides==5
    and overrides[1].key=="CTRL-X" and overrides[1].action=="MYFOREVERCHAT_QUICKREPLY"
    and overrides[2].key=="CTRL-P" and overrides[2].action=="MYFOREVERCHAT_QUICKPARTY"
    and overrides[3].key=="CTRL-Q" and overrides[3].action=="MYFOREVERCHAT_QUICKGUILD"
    and overrides[4].key=="CTRL-T" and overrides[4].action=="MYFOREVERCHAT_QUICKRAID"
    and overrides[5].key=="CTRL-C" and overrides[5].action=="MYFOREVERCHAT_CLOSE",
    "registers requested CTRL-X/P/Q/T quick reply and CTRL-C LIFO close actions")
check(not overrides[1].priority and not overrides[2].priority and not overrides[3].priority
    and not overrides[4].priority and not overrides[5].priority and not frames[1].events.PLAYER_REGEN_ENABLED,
    "low-priority session overrides leave no pending combat listener")
NS.InstallQuickReplyShortcut()
check(#overrides==5 and #frames==1,"installation is idempotent")
local editor={focus=true,text="草稿保持不变",ClearFocus=function(self) self.focus=false end}
NS.HandleShortcutKey(editor,"X")
NS.HandleShortcutKey(editor,"P")
NS.HandleShortcutKey(editor,"Q")
NS.HandleShortcutKey(editor,"T")
check(activated==0 and closed==0 and #openedChannels==0 and editor.focus,"ordinary X/P/Q/T are untouched")
control=true; shift=true; NS.HandleShortcutKey(editor,"X"); NS.HandleShortcutKey(editor,"C"); NS.HandleShortcutKey(editor,"P"); shift=false
alt=true; NS.HandleShortcutKey(editor,"X"); NS.HandleShortcutKey(editor,"C"); NS.HandleShortcutKey(editor,"Q"); alt=false
meta=true; NS.HandleShortcutKey(editor,"X"); NS.HandleShortcutKey(editor,"C"); NS.HandleShortcutKey(editor,"T"); meta=false
check(activated==0 and closed==0 and #openedChannels==0 and editor.focus,"other modifiers are untouched")
local copyEditor={focus=true,allowNativeCopy=true,ClearFocus=function(self) self.focus=false end}
NS.HandleShortcutKey(copyEditor,"C")
check(closed==0 and copyEditor.focus,"copy dialog preserves native Ctrl-C")
NS.HandleShortcutKey(editor,"C")
check(closed==1 and not editor.focus and editor.text=="草稿保持不变","Ctrl-C clears chat field focus and triggers LIFO window close")
NS.RunCloseWindowShortcut()
check(closed==1,"same physical Ctrl-C cannot close two stacked windows in one frame")
nextFrame(); NS.RunCloseWindowShortcut()
check(closed==2,"next Ctrl-C closes the next window on the stack")
editor.focus=true
NS.HandleShortcutKey(editor,"P"); NS.RunQuickChannelShortcut("group")
check(#openedChannels==1 and openedChannels[1]=="group" and not editor.focus,"Ctrl-P opens party quick chat once per frame")
editor.focus=true
NS.HandleShortcutKey(editor,"Q"); NS.RunQuickChannelShortcut("guild")
check(#openedChannels==2 and openedChannels[2]=="guild" and not editor.focus,"Ctrl-Q opens guild quick chat once per frame")
editor.focus=true
NS.HandleShortcutKey(editor,"T"); NS.RunQuickChannelShortcut("raid")
check(#openedChannels==3 and openedChannels[3]=="raid" and not editor.focus,"Ctrl-T opens raid quick chat once per frame")
NS.RunQuickChannelShortcut("say")
check(#openedChannels==3,"channel shortcut rejects non-team/guild targets")
nextFrame()
editor.focus=true
NS.HandleShortcutKey(editor,"X")
check(activated==1 and not editor.focus and editor.text=="草稿保持不变","Ctrl-X clears own field focus without editing text")
NS.RunQuickReplyShortcut()
check(activated==1,"same physical key cannot trigger twice in one frame")
nextFrame(); combat=true; NS.RunQuickReplyShortcut()
check(activated==2 and #overrides==5,"existing shortcut operates in combat without rebinding")
nextFrame(); NS.RunQuickReplyShortcut()
check(activated==3,"next keypress remains responsive")
-- Enter bridge operates even in combat, ignores non-empty/slash/reply native opens, and prevents same-frame bounce.
quickOpen=false; quickFocused=false
ChatFrameUtil.OpenChat("")
check(activeNativeWindow==nativeBox and nativeBox.focused and not quickFocused,
    "closed quick reply leaves stock Enter chat completely untouched")
ChatFrameUtil.DeactivateChat(nativeBox)
quickOpen=true; quickFocused=false; combat=true
NS.SuppressQuickReplyEnter()
ChatFrameUtil.OpenChat("")
check(activeNativeWindow==nil and not nativeBox.focused and not nativeBox.shown and not quickFocused,
    "same-frame Enter after dropping quick-reply focus neither refocuses quick reply nor leaves stock chat open")
nextFrame()
ChatFrameUtil.OpenChat("")
check(activeNativeWindow==nil and not nativeBox.focused and quickFocused,
    "next Enter while quick reply is open and unfocused focuses quick reply even in combat")
nextFrame(); quickFocused=false
ChatFrameUtil.OpenChat("/")
check(activeNativeWindow==nativeBox and nativeBox.focused and nativeBox.text=="/" and not quickFocused,
    "slash command open still activates stock chat box while quick reply is open")
ChatFrameUtil.DeactivateChat(nativeBox)
ChatFrameUtil.OpenChat("|Hitem:6948::::::::60:::::|h[炉石]|h")
check(activeNativeWindow==nativeBox and nativeBox.focused and not quickFocused,
    "item link open still activates stock chat box when quick reply is unfocused")
ChatFrameUtil.DeactivateChat(nativeBox)
ChatFrameUtil.OpenChat("",{name="DedicatedChatFrame"})
check(activeNativeWindow==nativeBox and nativeBox.focused and not quickFocused,
    "targeted chatFrame OpenChat is not hijacked by quick reply")
ChatFrameUtil.DeactivateChat(nativeBox)
ChatFrameUtil.ReplyTell()
nextFrame()
check(activeNativeWindow==nativeBox and nativeBox.focused and nativeBox.chatType=="WHISPER"
    and nativeBox.tellTarget=="原生密语好友-家族" and not quickFocused,
    "native R reply preserves whisper target and keeps stock chat active")
ChatFrameUtil.DeactivateChat(nativeBox)
ChatFrameUtil.SendBNetTell("好友#5123")
nextFrame()
check(activeNativeWindow==nativeBox and nativeBox.focused and nativeBox.chatType=="BN_WHISPER"
    and nativeBox.tellTarget=="好友#5123" and not quickFocused,
    "native Battle.net tell preserves target and keeps stock chat active")
ChatFrameUtil.DeactivateChat(nativeBox)
ChatFrameUtil.OpenChat({__secret=true})
check(not quickFocused,"secret OpenChat argument is safely ignored without error")
combat=false
print("chat_keybindings_test: "..checks.." checks passed")
