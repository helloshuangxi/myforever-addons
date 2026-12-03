local _, NS = ...
-- Local WeChat-style trade receipt cards for MyForeverChat.
-- Records completed player-to-player trades strictly locally in the partner's
-- whisper conversation and optionally notifies MyForeverFieldKit. Never sends
-- chat messages or touches protected combat state.
local T = {
    active = nil,
    pending = nil,
}
NS.TradeLog = T

T.Events = {
    "TRADE_SHOW",
    "TRADE_PLAYER_ITEM_CHANGED",
    "TRADE_TARGET_ITEM_CHANGED",
    "TRADE_MONEY_CHANGED",
    "TRADE_ACCEPT_UPDATE",
    "TRADE_CLOSED",
    "TRADE_REQUEST_CANCEL",
    "UI_INFO_MESSAGE",
}

local CONFIRM_WINDOW_SECONDS = 3

local function isPublic(value)
    if type(issecretvalue) == "function" then
        local ok, secret = pcall(issecretvalue, value)
        if not ok or secret then return false end
    end
    return true
end

local function safeCall(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d, e = pcall(fn, ...)
    if not ok then return nil end
    if not isPublic(a) then a = nil end
    if not isPublic(b) then b = nil end
    if not isPublic(c) then c = nil end
    if not isPublic(d) then d = nil end
    if not isPublic(e) then e = nil end
    return a, b, c, d, e
end

local function isNumber(v)
    return isPublic(v) and type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function cleanString(v)
    if not isPublic(v) or type(v) ~= "string" then return nil end
    v = v:gsub("[%z\1-\31\127]", ""):match("^%s*(.-)%s*$")
    return v ~= "" and v or nil
end

local function nowTime()
    local t = safeCall(GetTime)
    return isNumber(t) and t or 0
end

local function readPartnerName()
    local canonical = cleanString(safeCall(NameUtil and NameUtil.GetUnmodifiedUnitFullName, "NPC"))
    if canonical then return canonical end
    local first, realm = safeCall(UnitFullName or UnitName, "NPC")
    first, realm = cleanString(first), cleanString(realm)
    if first then
        return realm and (first .. "-" .. realm) or first
    end
    return cleanString(safeCall(GetUnitName, "NPC", true))
end

local function formatCopper(copper)
    if not isNumber(copper) or copper <= 0 then return nil end
    local amount = math.floor(copper)
    local gold = math.floor(amount / 10000)
    local silver = math.floor(amount / 100) % 100
    local coin = amount % 100
    local parts = {}
    if gold > 0 then parts[#parts + 1] = gold .. "金" end
    if silver > 0 then parts[#parts + 1] = silver .. "银" end
    if coin > 0 or #parts == 0 then parts[#parts + 1] = coin .. "铜" end
    return table.concat(parts, " ")
end

local function snapshotItems(infoFn, linkFn)
    local items = {}
    if type(infoFn) ~= "function" then return items end
    for slot = 1, 7 do
        local name, _, count = safeCall(infoFn, slot)
        name = cleanString(name)
        if name then
            local link = cleanString(safeCall(linkFn, slot))
            local qty = isNumber(count) and count > 1 and math.floor(count) or 1
            local label = link or ("[" .. name .. "]")
            if slot == 7 then label = "附魔:" .. label end
            items[#items + 1] = qty > 1 and (label .. "×" .. qty) or label
        end
    end
    return items
end

local function refreshSnapshot()
    local trade = T.active
    if not trade then return end
    local partner = readPartnerName()
    if partner then trade.partner = partner end
    local pMoney = safeCall(GetPlayerTradeMoney)
    local tMoney = safeCall(GetTargetTradeMoney)
    if isNumber(pMoney) and pMoney >= 0 then trade.playerMoney = math.floor(pMoney) end
    if isNumber(tMoney) and tMoney >= 0 then trade.targetMoney = math.floor(tMoney) end
    trade.playerItems = snapshotItems(GetTradePlayerItemInfo, GetTradePlayerItemLink)
    trade.targetItems = snapshotItems(GetTradeTargetItemInfo, GetTradeTargetItemLink)
end

function T.FormatReceipt(trade)
    if type(trade) ~= "table" then return nil end
    local given, received = {}, {}
    local pMoney = formatCopper(trade.playerMoney or 0)
    local tMoney = formatCopper(trade.targetMoney or 0)
    if pMoney then given[#given + 1] = pMoney end
    for _, item in ipairs(trade.playerItems or {}) do given[#given + 1] = item end
    if tMoney then received[#received + 1] = tMoney end
    for _, item in ipairs(trade.targetItems or {}) do received[#received + 1] = item end
    if #given == 0 and #received == 0 then return nil end
    local parts = {}
    if #given > 0 then parts[#parts + 1] = "给出 " .. table.concat(given, "、") end
    if #received > 0 then parts[#parts + 1] = "收到 " .. table.concat(received, "、") end
    return "[交易记录] " .. table.concat(parts, "；")
end

local function isTradeCompleteMessage(messageType, message)
    if isPublic(messageType) and LE_GAME_ERR_TRADE_COMPLETE ~= nil and messageType == LE_GAME_ERR_TRADE_COMPLETE then
        return true
    end
    local text = cleanString(message)
    if not text then return false end
    local localized = cleanString(ERR_TRADE_COMPLETE)
    if localized and text == localized then return true end
    return text == "交易完成。" or text == "Trade complete."
end

local function commitTrade(trade)
    if not trade or not trade.partner then return false end
    local summary = T.FormatReceipt(trade)
    if not summary then return false end
    local netCopper = (trade.targetMoney or 0) - (trade.playerMoney or 0)
    local ok = false
    if type(NS.AddLocalTradeRecord) == "function" then
        local conv = NS.AddLocalTradeRecord(trade.partner, summary, {
            netCopper = netCopper,
            playerMoney = trade.playerMoney or 0,
            targetMoney = trade.targetMoney or 0,
        })
        ok = conv ~= nil
    end
    local kitAPI = rawget(_G, "MyForeverFieldKitAPI")
    if type(kitAPI) == "table" and type(kitAPI.RecordTradeMoney) == "function" then
        pcall(kitAPI.RecordTradeMoney, netCopper, trade.partner)
    end
    if type(NS.RefreshUI) == "function" then NS.RefreshUI() end
    return ok
end

function T.OnEvent(event, ...)
    if event == "TRADE_SHOW" then
        T.pending = nil
        T.active = {
            partner = readPartnerName(),
            playerMoney = 0,
            targetMoney = 0,
            playerItems = {},
            targetItems = {},
            bothAccepted = false,
        }
        refreshSnapshot()
        return true
    elseif event == "TRADE_PLAYER_ITEM_CHANGED" or event == "TRADE_TARGET_ITEM_CHANGED" or event == "TRADE_MONEY_CHANGED" then
        refreshSnapshot()
        return true
    elseif event == "TRADE_ACCEPT_UPDATE" then
        local pAccept, tAccept = ...
        refreshSnapshot()
        if T.active and isPublic(pAccept) and isPublic(tAccept) then
            T.active.bothAccepted = (pAccept == 1 and tAccept == 1)
        end
        return true
    elseif event == "TRADE_REQUEST_CANCEL" then
        T.active = nil
        T.pending = nil
        return true
    elseif event == "TRADE_CLOSED" then
        if T.active then
            T.pending = T.active
            T.pending.closedAt = nowTime()
            T.active = nil
        end
        return true
    elseif event == "UI_INFO_MESSAGE" then
        local messageType, message = ...
        if not isTradeCompleteMessage(messageType, message) then return false end
        local candidate = T.active or T.pending
        if candidate and (not candidate.closedAt or nowTime() - candidate.closedAt <= CONFIRM_WINDOW_SECONDS) then
            T.active = nil
            T.pending = nil
            commitTrade(candidate)
            return true
        end
        T.pending = nil
        return false
    end
    return false
end
