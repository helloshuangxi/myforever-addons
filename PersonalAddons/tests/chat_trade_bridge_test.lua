-- Phase 2 MyForeverChat trade receipt cards & cross-addon bridge simulation.
local checks = 0
local function eq(actual, expected, why)
    checks = checks + 1
    assert(actual == expected, why .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual))
end
local function yes(value, why) eq(not not value, true, why) end

local secret = setmetatable({}, {
    __tostring = function() error("secret coerced") end,
})
issecretvalue = function(v) return rawequal(v, secret) end

local now = 1000
GetTime = function() return now end
time = function() return now end
UnitGUID = function(u) return u == "player" and "Player-self" or nil end
UnitName = function(u) return u == "NPC" and "队友甲" or "自己" end
NameUtil = {
    GetUnmodifiedUnitFullName = function(u)
        if u == "player" then return "自己-艾尔文" end
        if u == "NPC" then return "苏氏集团-苏晚青" end
    end,
}

local playerMoney, targetMoney = 0, 0
local playerItems, targetItems = {}, {}
GetPlayerTradeMoney = function() return playerMoney end
GetTargetTradeMoney = function() return targetMoney end
GetTradePlayerItemInfo = function(slot)
    local it = playerItems[slot]
    if it then return it.name, "icon", it.count end
end
GetTradePlayerItemLink = function(slot) return playerItems[slot] and playerItems[slot].link end
GetTradeTargetItemInfo = function(slot)
    local it = targetItems[slot]
    if it then return it.name, "icon", it.count end
end
GetTradeTargetItemLink = function(slot) return targetItems[slot] and targetItems[slot].link end
ERR_TRADE_COMPLETE = "交易完成。"

local sentChat = 0
SendChatMessage = function() sentChat = sentChat + 1 end
C_ChatInfo = { SendChatMessage = SendChatMessage }

local kitTrades = {}
MyForeverFieldKitAPI = {
    RecordTradeMoney = function(delta, partner)
        kitTrades[#kitTrades + 1] = { delta = delta, partner = partner }
    end,
}

local events = { registered = {} }
function events:RegisterEvent(e) self.registered[e] = true end
function events:SetScript(k, fn) self[k] = fn end
CreateFrame = function() return events end
SlashCmdList = {}

local NS = {}
assert(loadfile("_forever_/Interface/AddOns/MyForeverChat/Core.lua"))("MyForeverChat", NS)
assert(loadfile("_forever_/Interface/AddOns/MyForeverChat/TradeLog.lua"))("MyForeverChat", NS)
local quickOpened, mainOpened, refreshes = {}, {}, 0
NS.OpenQuickReply = function(id) quickOpened[#quickOpened + 1] = id; return true end
NS.OpenPlayerChat = function(name) mainOpened[#mainOpened + 1] = name; return true end
NS.RefreshUI = function() refreshes = refreshes + 1 end
NS.BuildUI = function() end
NS.SyncChannels = function() end
NS.CaptureTarget = function() end
NS.RefreshEmotePacks = function() end
NS.InstallNativeClicks = function() end
NS.InstallItemLinkBridge = function() end
NS.InstallQuickReplyShortcut = function() end
assert(loadfile("_forever_/Interface/AddOns/MyForeverChat/Main.lua"))("MyForeverChat", NS)

events.OnEvent(events, "ADDON_LOADED", "MyForeverChat")
yes(events.registered.TRADE_SHOW and events.registered.UI_INFO_MESSAGE, "trade events registered")

-- 1. Canceled trade produces no receipt card and no FieldKit sync
playerMoney, targetMoney = 500000, 0
playerItems = {}
targetItems = { [1] = { name = "符文布", count = 20 } }
events.OnEvent(events, "TRADE_SHOW")
events.OnEvent(events, "TRADE_MONEY_CHANGED")
events.OnEvent(events, "TRADE_TARGET_ITEM_CHANGED", 1)
events.OnEvent(events, "TRADE_REQUEST_CANCEL")
events.OnEvent(events, "TRADE_CLOSED")
events.OnEvent(events, "UI_INFO_MESSAGE", 0, "交易取消。")
eq(#kitTrades, 0, "canceled trade never notifies FieldKit")
eq(MyForeverChatDB.conversations["whisper:苏氏集团-苏晚青"], nil, "canceled trade creates no whisper card")

-- 2. Completed trade writes a local WeChat receipt card and syncs FieldKit
events.OnEvent(events, "TRADE_SHOW")
playerMoney, targetMoney = 500000, 125000 -- gave 50g, received 12g 50s -> net -37g 50s (-375000c)
playerItems = { [1] = { name = "强效治疗药水", count = 5 } }
targetItems = { [1] = { name = "符文布", count = 20 }, [7] = { name = "附魔胸甲", count = 1 } }
events.OnEvent(events, "TRADE_MONEY_CHANGED")
events.OnEvent(events, "TRADE_PLAYER_ITEM_CHANGED", 1)
events.OnEvent(events, "TRADE_TARGET_ITEM_CHANGED", 1)
events.OnEvent(events, "TRADE_ACCEPT_UPDATE", 1, 1)
events.OnEvent(events, "TRADE_CLOSED")
now = now + 0.5
events.OnEvent(events, "UI_INFO_MESSAGE", 0, "交易完成。")

local conv = MyForeverChatDB.conversations["whisper:苏氏集团-苏晚青"]
yes(conv ~= nil, "completed trade creates or finds partner whisper conversation")
eq(#conv.messages, 1, "completed trade records exactly one local card")
local msg = conv.messages[1]
eq(msg.chatType, "TRADE", "trade card uses TRADE chatType")
eq(msg.localCard, true, "trade card marked localCard")
eq(conv.unread, 0, "local trade card does not create false unread alert")
yes(msg.text:find("[交易记录]", 1, true) ~= nil, "receipt starts with [交易记录]")
yes(msg.text:find("50金", 1, true) ~= nil, "receipt includes gold given")
yes(msg.text:find("[强效治疗药水]×5", 1, true) ~= nil, "receipt includes items given")
yes(msg.text:find("12金 50银", 1, true) ~= nil, "receipt includes gold received")
yes(msg.text:find("[符文布]×20", 1, true) ~= nil, "receipt includes items received")
yes(msg.text:find("附魔:[附魔胸甲]", 1, true) ~= nil, "receipt includes enchant slot 7")
eq(sentChat, 0, "local trade card never sends any chat message")
eq(#kitTrades, 1, "completed trade notifies MyForeverFieldKitAPI once")
eq(kitTrades[1].delta, -375000, "FieldKit receives exact net copper delta")

-- Duplicate UI_INFO_MESSAGE does not double-record
events.OnEvent(events, "UI_INFO_MESSAGE", 0, "交易完成。")
eq(#conv.messages, 1, "duplicate completion message does not double-record trade")
eq(#kitTrades, 1, "duplicate completion message does not double-sync FieldKit")

-- Trade card survives SavedVariables reload via InitDB
local reloaded = NS.InitDB(MyForeverChatDB)
local restored = reloaded.conversations["whisper:苏氏集团-苏晚青"]
yes(restored and #restored.messages == 1, "trade card survives DB reload")
eq(restored.messages[1].chatType, "TRADE", "TRADE chatType preserved across reload")
eq(restored.messages[1].localCard, true, "localCard flag preserved across reload")

-- 3. Cross-addon MyForeverChatAPI: Unread query & OpenWhisper quick reply
MyForeverChatDB = reloaded
NS.HandleEvent("CHAT_MSG_WHISPER", "在吗，打本缺治疗", "苏氏集团-苏晚青", nil, nil, nil, nil, nil, nil, nil, nil, 901, "Player-mate")
eq(MyForeverChatAPI.HasUnreadWhisper("苏氏集团-苏晚青"), true, "HasUnreadWhisper reports true on incoming whisper")
eq(MyForeverChatAPI.GetUnreadWhisperCount("苏氏集团-苏晚青"), 1, "GetUnreadWhisperCount returns exact unread count")
eq(MyForeverChatAPI.HasUnreadWhisper("不存在的人"), false, "unknown player has zero unread")
eq(MyForeverChatAPI.GetUnreadWhisperCount(secret), 0, "secret name safely returns zero unread")

local opened, convId = MyForeverChatAPI.OpenWhisper("苏氏集团-苏晚青", { quick = true })
eq(opened, true, "OpenWhisper succeeds via MyForeverChatAPI")
eq(convId, "whisper:苏氏集团-苏晚青", "OpenWhisper returns normalized conversation id")
eq(#quickOpened, 1, "OpenWhisper prefers quick reply popup when main window is closed")
eq(MyForeverChatAPI.HasUnreadWhisper("苏氏集团-苏晚青"), false, "opening whisper clears unread badge")

print("chat_trade_bridge_test: " .. checks .. " checks passed")
