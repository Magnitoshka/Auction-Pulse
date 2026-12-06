-- AuctionPulse (бывший AuctionWatch): следит за вашими лотами на аукционе
-- и показывает банки всех ваших персонажей.
-- Ядро: данные, перехват выставления лотов, продажи, почта, таймеры.
local ADDON, ns = ...
local T = ns.T
_G.AuctionPulse = ns

local DB
ns.pending = {}
ns.dirty = false

------------------------------------------------------------------------
-- Помощники
------------------------------------------------------------------------
local function Ret(ok, ...) if ok then return ... end end
-- Безопасный вызов: если функции нет или она упала - просто nil
local function S(f, ...)
  if type(f) ~= "function" then return nil end
  return Ret(pcall(f, ...))
end
ns.S = S

local GII = (C_Item and C_Item.GetItemInfo) or GetItemInfo

function ns.Print(msg)
  DEFAULT_CHAT_FRAME:AddMessage("|cffffd100AuctionPulse:|r " .. tostring(msg))
end

function ns.Changed() ns.dirty = true end

function ns.NameFromLink(link)
  if type(link) ~= "string" then return nil end
  return link:match("|h%[(.-)%]|h") or link:match("%[(.-)%]")
end

local function CleanName(s)
  if type(s) ~= "string" then return s end
  if s:find("|H") then s = ns.NameFromLink(s) or s end
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Превращает строку игры вида "Найден покупатель: %s." в шаблон поиска
local PAT = {}
local function FormatToPattern(fmt)
  if type(fmt) ~= "string" or fmt == "" then return nil end
  fmt = fmt:gsub("%%%d%$", "%%")                       -- %1$s -> %s
  local p = fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
  p = p:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
  -- без привязки к началу/концу: в окне чата бывают метки времени и цвет
  return p
end
local function Pat(key)
  if PAT[key] == nil then PAT[key] = FormatToPattern(_G[key]) or false end
  return PAT[key]
end
local function MatchGlobal(key, text)
  local p = Pat(key)
  if p and type(text) == "string" then return text:match(p) end
end

-- Деньги иконками: 12з 30с 5м
local COIN = {
  g = "|TInterface\\MoneyFrame\\UI-GoldIcon:%d:%d:2:0|t",
  s = "|TInterface\\MoneyFrame\\UI-SilverIcon:%d:%d:2:0|t",
  c = "|TInterface\\MoneyFrame\\UI-CopperIcon:%d:%d:2:0|t",
}
function ns.Money(m, size)
  m = math.floor((m or 0) + 0.5)
  size = size or 12
  local sign = ""
  if m < 0 then sign = "-"; m = -m end
  local g = math.floor(m / 10000)
  local s = math.floor(m / 100) % 100
  local c = m % 100
  local parts = {}
  if g > 0 then
    local gs = (BreakUpLargeNumbers and BreakUpLargeNumbers(g)) or tostring(g)
    parts[#parts + 1] = gs .. COIN.g:format(size, size)
  end
  if s > 0 then parts[#parts + 1] = s .. COIN.s:format(size, size) end
  if c > 0 or #parts == 0 then parts[#parts + 1] = c .. COIN.c:format(size, size) end
  return sign .. table.concat(parts, " ")
end

-- Время: "7ч 05м" или "42:10"
function ns.Dur(sec)
  sec = math.floor((sec or 0) + 0.5)
  if sec < 0 then sec = 0 end
  local h = math.floor(sec / 3600)
  local m = math.floor((sec % 3600) / 60)
  local s = sec % 60
  if h > 0 then return string.format(T("%dч %02dм"), h, m) end
  return string.format("%d:%02d", m, s)
end

------------------------------------------------------------------------
-- Окна: размер не больше экрана и свой уголок для растягивания.
-- Стандартный StartSizing сбивается, когда у окна свой масштаб: размер прыгает
-- при каждом клике. Здесь размер считается от движения мыши.
------------------------------------------------------------------------
local function ScreenSize(frame)
  local s = frame:GetEffectiveScale()
  local ps = UIParent:GetEffectiveScale()
  return UIParent:GetWidth() * ps / s, UIParent:GetHeight() * ps / s
end

function ns.FitToScreen(frame)
  local sw, sh = ScreenSize(frame)
  local w, h = frame:GetWidth(), frame:GetHeight()
  if w > sw - 20 then frame:SetWidth(math.max(100, sw - 20)) end
  if h > sh - 20 then frame:SetHeight(math.max(100, sh - 20)) end
end

-- grip: кнопка-уголок; canResize(): можно ли сейчас; onDone(): сохранить размер
function ns.ResizeGrip(grip, frame, minW, minH, maxW, maxH, canResize, onDone, defW, defH)
  grip:SetScript("OnMouseDown", function(self, button)
    if button == "RightButton" then
      -- правый клик: обычный размер
      if defW then
        frame:SetSize(defW, defH)
        ns.FitToScreen(frame)
        if onDone then onDone() end
      end
      return
    end
    if canResize and not canResize() then return end
    local l, t = frame:GetLeft(), frame:GetTop()
    if not l or not t then return end
    -- растём вправо и вниз от левого верхнего угла
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l, t)
    local s = frame:GetEffectiveScale()
    local cx, cy = GetCursorPosition()
    self.start = { cx / s, cy / s, frame:GetWidth(), frame:GetHeight() }
    self:SetScript("OnUpdate", function(g)
      local st = g.start
      if not st then return end
      local sc = frame:GetEffectiveScale()
      local x, y = GetCursorPosition()
      x, y = x / sc, y / sc
      local sw = ScreenSize(frame)
      local left, top = frame:GetLeft() or 0, frame:GetTop() or 0
      local w = st[3] + (x - st[1])
      local h = st[4] + (st[2] - y)
      w = math.max(minW, math.min(w, maxW, sw - left))
      h = math.max(minH, math.min(h, maxH, top))
      frame:SetSize(w, h)
    end)
  end)
  grip:SetScript("OnMouseUp", function(self, button)
    if button == "RightButton" then return end
    self:SetScript("OnUpdate", nil)
    if not self.start then return end
    self.start = nil
    if onDone then onDone() end
  end)
  grip:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(T("Тяните - изменить размер окна"), 1, 0.82, 0)
    if defW then GameTooltip:AddLine(T("Правый клик - обычный размер"), 0.6, 1, 0.6) end
    GameTooltip:Show()
  end)
  grip:SetScript("OnLeave", function() GameTooltip:Hide() end)
  grip:SetScript("OnHide", function(self)
    if self.start then
      self:SetScript("OnUpdate", nil)
      self.start = nil
      if onDone then onDone() end
    end
  end)
end

function ns.Clock(ts)
  if not ts then return "?" end
  if date("%d.%m", ts) ~= date("%d.%m") then return date("%d.%m %H:%M", ts) end
  return date("%H:%M", ts)
end

------------------------------------------------------------------------
-- Предметы
------------------------------------------------------------------------
function ns.FillItem(e)
  if e.link and not e.itemID then e.itemID = tonumber(e.link:match("item:(%d+)")) end
  if not e.itemID and e.name then
    local _, link = S(GII, e.name)
    if link then
      e.link = e.link or link
      e.itemID = tonumber(link:match("item:(%d+)"))
    end
  end
  if e.itemID then
    local name, link, q, _, _, _, _, maxStack, _, icon = S(GII, e.link or e.itemID)
    if name then
      e.name = e.name or name
      if e.q == nil then e.q = q end
      e.icon = e.icon or icon
      e.link = e.link or link
      e.maxStack = maxStack
    end
    if not e.icon then
      e.icon = S(C_Item and C_Item.GetItemIconByID, e.itemID) or S(GetItemIcon, e.itemID)
    end
  end
  if e.link then e.name = ns.NameFromLink(e.link) or e.name end
  return e.name ~= nil
end

-- Ссылка на предмет, который сейчас "заблокирован" в сумке (лежит в слоте продажи)
local function FindLockedLink(itemID)
  if not itemID then return nil end
  local CC = C_Container
  for bag = 0, (NUM_BAG_SLOTS or 4) + (NUM_REAGENTBAG_SLOTS or 0) do
    local n = (CC and S(CC.GetContainerNumSlots, bag)) or S(GetContainerNumSlots, bag) or 0
    for slot = 1, n do
      if CC and CC.GetContainerItemInfo then
        local info = S(CC.GetContainerItemInfo, bag, slot)
        if info and info.itemID == itemID and info.isLocked then return info.hyperlink end
      else
        local _, _, locked = S(GetContainerItemInfo, bag, slot)
        local link = S(GetContainerItemLink, bag, slot)
        if locked and link and tonumber(link:match("item:(%d+)")) == itemID then return link end
      end
    end
  end
end

------------------------------------------------------------------------
-- Цены и сроки
------------------------------------------------------------------------
-- Нейтральные аукционы (Прибамбасск, Пиратская бухта, Круговзор) берут 15%
local NEUTRAL_MAPS = { [1446] = true, [71] = true, [1434] = true, [224] = true, [210] = true, [1452] = true, [83] = true }
local function CurrentCut()
  local map = S(C_Map and C_Map.GetBestMapForUnit, "player")
  if map and NEUTRAL_MAPS[map] then return 0.15 end
  return 0.05
end

local function IsMainline()
  return WOW_PROJECT_ID ~= nil and WOW_PROJECT_MAINLINE ~= nil and WOW_PROJECT_ID == WOW_PROJECT_MAINLINE
end

-- Вариант срока (1, 2, 3) -> часы. В WoW Forever: 2 / 8 / 24 часа.
local function DurationHours(d)
  local map = IsMainline() and { 12, 24, 48 } or { 2, 8, 24 }
  d = tonumber(d) or 2
  if map[d] then return map[d] end
  if d > 3 then return d end
  return map[2]
end

-- Примерный остаток по "полосе" времени (если лот выставлен до установки аддона)
local function BandSeconds(band)
  local t = IsMainline() and { 1800, 7200, 43200, 172800 } or { 1800, 7200, 28800, 86400 }
  return t[(tonumber(band) or 3) + 1] or 28800
end

function ns.Price(e)
  if e.buyout and e.buyout > 0 then return e.buyout end
  return e.bid or 0
end

function ns.CutAmount(e)
  return math.floor(ns.Price(e) * (e.cut or 0.05))
end

function ns.Payout(e)
  if e.actual then return e.actual end
  local p = ns.Price(e)
  if p <= 0 then return 0 end
  return p - ns.CutAmount(e) + (e.deposit or 0)
end

function ns.IsDone(e)
  return e.status ~= "active" and e.status ~= "sold"
end

------------------------------------------------------------------------
-- Записи
------------------------------------------------------------------------
function ns.AddEntry(e)
  e.uid = DB.nextId
  DB.nextId = DB.nextId + 1
  e.status = e.status or "active"
  e.postedAt = e.postedAt or time()
  if e.duration and not e.expiresAt then e.expiresAt = e.postedAt + e.duration * 3600 end
  e.cut = e.cut or 0.05
  ns.FillItem(e)
  table.insert(DB.entries, e)
  ns.Changed()
  return e
end

function ns.RemoveEntry(e)
  for i, x in ipairs(DB.entries) do
    if x == e then table.remove(DB.entries, i); break end
  end
  ns.Changed()
end

function ns.ClearDone()
  for i = #DB.entries, 1, -1 do
    if ns.IsDone(DB.entries[i]) then table.remove(DB.entries, i) end
  end
  ns.Changed()
end

local function FindByAuctionID(id)
  if not id then return nil end
  for _, e in ipairs(DB.entries) do
    if e.auctionID == id then return e end
  end
end

local function MarkSold(e, approx)
  e.status = "sold"
  e.soldAt = time()
  e.mailAt = e.soldAt + (DB.mailDelay or 60) * 60
  e.mailApprox = approx or nil
  ns.Changed()
end

------------------------------------------------------------------------
-- Выставление лотов (ждём подтверждения от сервера)
------------------------------------------------------------------------
local function Copy(t) local c = {}; for k, v in pairs(t) do c[k] = v end; return c end

local function AddPending(e)
  e.cut = e.cut or CurrentCut()
  table.insert(ns.pending, { e = e, t = GetTime() })
end

local function ConfirmPending(auctionID)
  local p = table.remove(ns.pending, 1)
  if not p then return end
  local e = p.e
  if auctionID then e.auctionID = auctionID end
  e.postedAt = time()
  if e.duration then e.expiresAt = e.postedAt + e.duration * 3600 end
  ns.AddEntry(e)
end

local function DropPending()
  table.remove(ns.pending, 1)
end

-- Игра спросила "Вы уверены?" (например, цена сильно ниже рынка) - ждём ответа
local function HoldPending()
  for _, p in ipairs(ns.pending) do p.wait = true; p.t = GetTime() end
end
local function ReleasePending()
  for _, p in ipairs(ns.pending) do p.wait = nil; p.t = GetTime() end
end

local function ItemFromLocation(loc)
  local CI = C_Item
  local e = {}
  if not CI or not loc then return e end
  e.link = S(CI.GetItemLink, loc)
  e.itemID = S(CI.GetItemID, loc)
  e.icon = S(CI.GetItemIcon, loc)
  e.q = S(CI.GetItemQuality, loc)
  e.name = ns.NameFromLink(e.link) or S(CI.GetItemName, loc)
  return e
end

-- Новый аукцион: C_AuctionHouse.PostItem(предмет, срок, количество, ставка, выкуп)
local function OnPostItem(loc, duration, quantity, bid, buyout)
  local base = ItemFromLocation(loc)
  local qty = tonumber(quantity) or 1
  local dep = S(C_AuctionHouse.CalculateItemDeposit, loc, duration, qty)
  local maxStack = base.itemID and select(8, S(GII, base.itemID))
  local n, per = 1, qty
  if qty > 1 and (maxStack or 1) <= 1 then
    -- несколько одинаковых нескладываемых вещей = несколько отдельных лотов
    n, per = qty, 1
    if dep then dep = math.floor(dep / qty) end
  end
  for _ = 1, n do
    local e = Copy(base)
    e.count = per
    e.bid = tonumber(bid)
    e.buyout = tonumber(buyout)
    e.deposit = dep
    e.duration = DurationHours(duration)
    AddPending(e)
  end
end

-- Новый аукцион для товаров: C_AuctionHouse.PostCommodity(предмет, срок, количество, цена за штуку)
local function OnPostCommodity(loc, duration, quantity, unitPrice)
  local e = ItemFromLocation(loc)
  local qty = tonumber(quantity) or 1
  e.count = qty
  e.unit = tonumber(unitPrice)
  e.buyout = (e.unit or 0) * qty
  e.commodity = true
  e.deposit = S(C_AuctionHouse.CalculateCommodityDeposit, e.itemID, duration, qty)
  e.duration = DurationHours(duration)
  AddPending(e)
end

-- Ищем активную запись без номера аукциона под строку из списка "Мои аукционы"
local function MatchUnlinked(itemID, qty)
  local best
  for _, e in ipairs(DB.entries) do
    if (e.status == "active" or e.status == "gone") and not e.auctionID and not e.demo and e.itemID == itemID
      and (not qty or not e.count or e.count == qty) then
      if not best or (e.postedAt or 0) < (best.postedAt or 0) then best = e end
    end
  end
  return best
end

local function OnCancelModern(auctionID)
  local e = FindByAuctionID(auctionID)
  if not e and C_AuctionHouse then
    local n = S(C_AuctionHouse.GetNumOwnedAuctions) or 0
    for i = 1, n do
      local info = S(C_AuctionHouse.GetOwnedAuctionInfo, i)
      if info and info.auctionID == auctionID and info.itemKey then
        e = MatchUnlinked(info.itemKey.itemID, info.quantity)
        break
      end
    end
  end
  if e and e.status == "active" then
    e.status = "cancelled"
    e.endedAt = time()
    ns.Changed()
  end
end

-- Старый аукцион (на случай классического интерфейса)
local lastSell
local function CaptureSellItem()
  local name, icon, count, q, _, _, _, _, _, itemID = S(GetAuctionSellItemInfo)
  if not name then lastSell = nil; return end
  lastSell = { name = name, icon = icon, count = count, q = q, itemID = itemID, link = FindLockedLink(itemID), dep = {} }
  for r = 1, 3 do lastSell.dep[r] = S(CalculateAuctionDeposit, r, count or 1, 1) end
end

local function OnPostLegacy(minBid, buyout, runTime, stackSize, numStacks)
  if not lastSell then CaptureSellItem() end
  local s = lastSell
  if not s then return end
  for _ = 1, (tonumber(numStacks) or 1) do
    AddPending({
      name = s.name, link = s.link, itemID = s.itemID, icon = s.icon, q = s.q,
      count = tonumber(stackSize) or s.count, bid = tonumber(minBid), buyout = tonumber(buyout),
      deposit = s.dep and s.dep[runTime], duration = DurationHours(runTime),
    })
  end
end

local function InstallHooks()
  local AH = C_AuctionHouse
  if AH then
    if AH.PostItem then hooksecurefunc(AH, "PostItem", OnPostItem) end
    if AH.PostCommodity then hooksecurefunc(AH, "PostCommodity", OnPostCommodity) end
    if AH.CancelAuction then hooksecurefunc(AH, "CancelAuction", OnCancelModern) end
    if AH.ConfirmPostItem then hooksecurefunc(AH, "ConfirmPostItem", ReleasePending) end
    if AH.ConfirmPostCommodity then hooksecurefunc(AH, "ConfirmPostCommodity", ReleasePending) end
  end
  if type(PostAuction) == "function" then hooksecurefunc("PostAuction", OnPostLegacy) end
  if type(StartAuction) == "function" then
    hooksecurefunc("StartAuction", function(minBid, buyout, runTime, count)
      OnPostLegacy(minBid, buyout, runTime, count, 1)
    end)
  end
end

------------------------------------------------------------------------
-- Продажа / истечение по сообщениям в чате
------------------------------------------------------------------------
function ns.OnSold(name)
  name = CleanName(name)
  if not name or name == "" then return end
  local best
  for _, e in ipairs(DB.entries) do
    if e.status == "active" and e.name == name and not e.demo then
      -- покупатель обычно берёт самый дешёвый из одинаковых лотов
      if not best or ns.Price(e) < ns.Price(best)
        or (ns.Price(e) == ns.Price(best) and (e.postedAt or 0) < (best.postedAt or 0)) then
        best = e
      end
    end
  end
  if not best then
    -- лот уже пропал из списка аукциона или "истёк" по нашему таймеру раньше времени
    for _, e in ipairs(DB.entries) do
      if (e.status == "gone" or e.status == "expired") and e.name == name and not e.demo
        and (not best or (e.endedAt or 0) > (best.endedAt or 0)) then
        best = e
      end
    end
  end
  if not best then
    -- лот выставлен до установки аддона - заводим запись "по факту"
    best = ns.AddEntry({ name = name, count = 1, imported = true, status = "active" })
  end
  MarkSold(best)
  if DB.toastSold then ns.Toast("sold", best) end
end

local function OnExpiredMsg(name)
  name = CleanName(name)
  local best
  for _, e in ipairs(DB.entries) do
    if e.status == "active" and e.name == name and not e.demo then
      if not best or (e.expiresAt or 0) < (best.expiresAt or 0) then best = e end
    end
  end
  if best then
    best.status = "expired"
    best.endedAt = time()
    ns.Changed()
    if DB.toastExpired then ns.Toast("expired", best) end
  end
end

-- Журнал сигналов от игры (сохраняется в файл аддона, помогает найти причину сбоя)
function ns.Log(...)
  if not DB then return end
  DB.log = DB.log or {}
  local parts = { date("%d.%m %H:%M:%S") }
  for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
  table.insert(DB.log, table.concat(parts, " | "))
  while #DB.log > 60 do table.remove(DB.log, 1) end
end

-- Одна продажа может прийти сразу по нескольким каналам - считаем её один раз
local recent = {}
local function Seen(kind, name)
  local key, t = kind .. "|" .. name, GetTime()
  if recent[key] and t - recent[key] < 2 then return true end
  recent[key] = t
  return false
end

-- Достаём название вещи из текста: ссылка на предмет, строка игры
-- или название одного из наших лотов, найденное внутри текста
local function NameFromText(text, globalKey)
  if type(text) ~= "string" or text == "" then return nil end
  if text:find("|H") then
    local n = ns.NameFromLink(text)
    if n then return n end
  end
  local n = globalKey and MatchGlobal(globalKey, text)
  if n then return CleanName(n) end
  local plain = CleanName(text)
  local best
  for _, e in ipairs(DB.entries) do
    if (e.status == "active" or e.status == "gone") and e.name and not e.demo
      and plain:find(e.name, 1, true) and (not best or #e.name > #best) then
      best = e.name
    end
  end
  return best
end

local function SoldSignal(name, source)
  name = CleanName(name)
  if not name or name == "" then return end
  ns.Log(T("ПРОДАНО"), source, name)
  if Seen("sold", name) then return end
  ns.OnSold(name)
end

local function ExpiredSignal(name, source)
  name = CleanName(name)
  if not name or name == "" then return end
  ns.Log(T("ИСТЁК"), source, name)
  if Seen("expired", name) then return end
  OnExpiredMsg(name)
end

-- Сигналы аукциона: приходят где угодно в мире, аукцион открывать не нужно
local NOTE = (Enum and Enum.AuctionHouseNotification) or {}
local N_SOLD = NOTE.AuctionSold or 4
local N_EXPIRED = NOTE.AuctionExpired or 5

local function OnAuctionNotification(event, note, text)
  ns.Log(event, note, text)
  if note == N_SOLD then
    local name = NameFromText(text, "ERR_AUCTION_SOLD_S")
    if name then SoldSignal(name, event) end
  elseif note == N_EXPIRED then
    local name = NameFromText(text, "ERR_AUCTION_EXPIRED_S")
    if name then ExpiredSignal(name, event) end
  end
end

-- Текст, похожий на продажу/истечение (из системного чата или из окна чата)
local function CheckText(msg, source)
  if type(msg) ~= "string" then return end
  local name = MatchGlobal("ERR_AUCTION_SOLD_S", msg)
  if name then SoldSignal(name, source); return true end
  name = MatchGlobal("ERR_AUCTION_EXPIRED_S", msg)
  if name then ExpiredSignal(name, source); return true end
end

local function OnSystemMessage(msg)
  if type(msg) ~= "string" then return end
  if CheckText(msg, "CHAT_MSG_SYSTEM") then return end
  if ERR_AUCTION_STARTED and msg == ERR_AUCTION_STARTED and not ns.hasCreatedEvent then
    ConfirmPending()
  end
end

-- Подстраховка: смотрим, что игра дописывает прямо в окна чата
local function HookChatFrames()
  local hooked = {}
  local function Hook(f)
    if f and f.AddMessage and not hooked[f] then
      hooked[f] = true
      hooksecurefunc(f, "AddMessage", function(_, text)
        if DB and type(text) == "string" then CheckText(text, "ChatFrame") end
      end)
    end
  end
  Hook(DEFAULT_CHAT_FRAME)
  for i = 1, (NUM_CHAT_WINDOWS or 10) do Hook(_G["ChatFrame" .. i]) end
end

------------------------------------------------------------------------
-- Список "Мои аукционы" (когда открыт аукцион)
------------------------------------------------------------------------
local function SyncOwnedModern()
  local AH = C_AuctionHouse
  if not AH or not AH.GetNumOwnedAuctions then return end
  local n = S(AH.GetNumOwnedAuctions) or 0
  local t = time()
  local seen = {}
  local SOLD = (Enum and Enum.AuctionStatus and Enum.AuctionStatus.Sold) or 1
  for i = 1, n do
    local info = S(AH.GetOwnedAuctionInfo, i)
    if info and info.itemKey then
      local itemID = info.itemKey.itemID
      local qty = info.quantity or 1
      local e = FindByAuctionID(info.auctionID) or MatchUnlinked(itemID, qty)
      local isNew = false
      if not e then
        local price = info.buyoutAmount or 0
        if qty > 1 and price > 0 then price = price * qty end
        e = ns.AddEntry({
          itemID = itemID, link = info.itemLink, count = qty,
          buyout = (price > 0) and price or nil, bid = info.bidAmount,
          imported = true, approx = true, status = "active", postedAt = t,
        })
        isNew = true
      end
      seen[e] = true
      e.auctionID = info.auctionID
      if info.itemLink and not e.link then e.link = info.itemLink; ns.FillItem(e) end
      local left = info.timeLeftSeconds
      if info.status == SOLD then
        if e.status ~= "sold" and e.status ~= "mail" then
          ns.Log(T("ПРОДАНО"), T("список аукциона (сигнал раньше не пришёл)"), e.name)
          MarkSold(e)
          if DB.toastSold then ns.Toast("sold", e) end
        end
        if left and left > 0 and left <= 3 * 3600 then
          e.mailAt = t + left
          e.mailApprox = nil
        end
      elseif e.status == "active" or e.status == "gone" or e.status == "expired" then
        e.status = "active"
        e.endedAt = nil
        if left and left > 0 then
          e.expiresAt = t + left
          e.approx = nil
        elseif isNew or not e.expiresAt then
          e.expiresAt = t + BandSeconds(info.timeLeft)
          e.approx = true
        end
      end
    end
  end
  -- Лоты, которых больше нет в списке: купили и деньги уже пришли, или сняли
  if n > 0 then
    for _, e in ipairs(DB.entries) do
      if e.status == "active" and not seen[e] and not e.demo and (t - (e.postedAt or 0)) > 60 then
        e.status = "gone"
        e.endedAt = t
      end
    end
  end
  ns.Changed()
end

------------------------------------------------------------------------
-- Почта: письма аукциона уточняют, что продано, а что вернулось
------------------------------------------------------------------------
local function FindForMail(name, order)
  name = CleanName(name)
  for _, st in ipairs(order) do
    local best
    for _, e in ipairs(DB.entries) do
      if e.status == st and e.name == name and not e.demo and not (st == "mail" and e.actual) then
        local k = e.mailAt or e.expiresAt or e.postedAt or 0
        if not best or k < (best.mailAt or best.expiresAt or best.postedAt or 0) then best = e end
      end
    end
    if best then return best end
  end
end

local function HandleMail(i, subject, money)
  local invoiceType, itemName = S(GetInboxInvoiceInfo, i)
  if invoiceType == "seller" and itemName then
    local e = FindForMail(itemName, { "sold", "mail", "gone", "active", "expired" })
    if e then
      local was = e.status
      e.status = "mail"
      e.endedAt = e.endedAt or time()
      if money and money > 0 then e.actual = money end
      if was == "active" or was == "gone" or was == "expired" then
        e.soldAt = e.soldAt or e.endedAt
        if DB.toastMail then ns.Toast("mail", e) end
      end
      ns.Changed()
    end
    return true
  elseif invoiceType == "seller_temp_invoice" and itemName then
    local e = FindForMail(itemName, { "active", "gone", "expired" })
    if e then
      MarkSold(e, true)
      if DB.toastSold then ns.Toast("sold", e) end
    end
    return true
  end
  local nm = MatchGlobal("AUCTION_EXPIRED_MAIL_SUBJECT", subject)
  if nm then
    local e = FindForMail(nm, { "active", "gone" })
    if e then e.status = "expired"; e.endedAt = e.endedAt or time(); ns.Changed() end
    return true
  end
  nm = MatchGlobal("AUCTION_REMOVED_MAIL_SUBJECT", subject)
  if nm then
    local e = FindForMail(nm, { "active", "gone" })
    if e then e.status = "cancelled"; e.endedAt = e.endedAt or time(); ns.Changed() end
    return true
  end
  nm = MatchGlobal("AUCTION_SOLD_MAIL_SUBJECT", subject)
  if nm then
    local e = FindForMail(nm, { "sold", "mail", "gone", "active", "expired" })
    if e then
      e.status = "mail"
      e.endedAt = e.endedAt or time()
      if money and money > 0 then e.actual = money end
      ns.Changed()
    end
    return true
  end
  return false
end

local function ProcessInbox()
  local n = S(GetInboxNumItems) or 0
  local t = time()
  for i = 1, n do
    local _, _, _, subject, money, _, daysLeft = S(GetInboxHeaderInfo, i)
    if subject then
      local key = subject .. "|" .. (money or 0) .. "|" .. math.floor((t + (daysLeft or 0) * 86400) / 3600)
      if not DB.seenMail[key] and HandleMail(i, subject, money) then
        DB.seenMail[key] = t
      end
    end
  end
  -- старые отметки о письмах больше не нужны
  for k, v in pairs(DB.seenMail) do
    if t - v > 40 * 86400 then DB.seenMail[k] = nil end
  end
end

------------------------------------------------------------------------
-- Таймеры
------------------------------------------------------------------------
function ns.Tick(silent)
  local t = time()
  local sum = { expired = 0, mail = 0, money = 0 }
  -- нет подтверждения от сервера: через 8 сек считаем лот выставленным,
  -- а если игра ждёт ответа на "Вы уверены?" дольше минуты - забываем его
  local p = ns.pending[1]
  while p do
    local age = GetTime() - p.t
    if p.wait and age > 60 then DropPending()
    elseif not p.wait and age > 8 then ConfirmPending()
    else break end
    p = ns.pending[1]
  end
  local changed = false
  for _, e in ipairs(DB.entries) do
    if e.status == "active" and e.expiresAt and t >= e.expiresAt then
      e.status = "expired"
      e.endedAt = e.expiresAt
      changed = true
      if silent then sum.expired = sum.expired + 1
      elseif DB.toastExpired then ns.Toast("expired", e) end
    elseif e.status == "sold" and e.mailAt and t >= e.mailAt then
      e.status = "mail"
      e.endedAt = e.mailAt
      changed = true
      if silent then
        sum.mail = sum.mail + 1
        sum.money = sum.money + ns.Payout(e)
      elseif DB.toastMail then
        ns.Toast("mail", e)
      end
    end
  end
  local keep = (DB.keepHours or 48) * 3600
  for i = #DB.entries, 1, -1 do
    local e = DB.entries[i]
    local limit = e.demo and 60 or keep
    if ns.IsDone(e) and t - (e.endedAt or e.postedAt or t) > limit then
      table.remove(DB.entries, i)
      changed = true
    end
  end
  if changed then ns.Changed() end
  return sum
end

------------------------------------------------------------------------
-- Проверка работы: проигрывает весь цикл на примерных лотах за минуту
------------------------------------------------------------------------
local function DemoItems()
  local good, any, seen = {}, {}, {}
  local CC = C_Container
  for bag = 0, 4 do
    local n = (CC and S(CC.GetContainerNumSlots, bag)) or 0
    for slot = 1, n do
      local info = CC and S(CC.GetContainerItemInfo, bag, slot)
      if info and info.hyperlink and info.itemID and not seen[info.itemID] then
        seen[info.itemID] = true
        local it = { link = info.hyperlink, itemID = info.itemID, icon = info.iconFileID, q = info.quality }
        if (info.quality or 0) >= 2 then table.insert(good, it) else table.insert(any, it) end
      end
    end
  end
  for _, it in ipairs(any) do table.insert(good, it) end
  local fallback = {
    { name = T("Рубашка из ткани (пример)"), icon = "Interface\\Icons\\INV_Shirt_05", q = 2 },
    { name = T("Шёлковые перчатки (пример)"), icon = "Interface\\Icons\\INV_Gauntlets_19", q = 3 },
  }
  return good[1] or fallback[1], good[2] or fallback[2]
end

function ns.RunDemo()
  if not DB then return end
  for i = #DB.entries, 1, -1 do
    if DB.entries[i].demo then table.remove(DB.entries, i) end
  end
  local t = time()
  local a, b = DemoItems()

  -- 1) "продано": деньги придут на почту через 30 секунд
  local sold = ns.AddEntry({
    demo = true, link = a.link, itemID = a.itemID, name = a.name, icon = a.icon, q = a.q,
    count = 1, bid = 90000, buyout = 125000, deposit = 1500, cut = 0.05,
    postedAt = t - 1800, expiresAt = t + 7200, span = 9000,
  })
  sold.status = "sold"
  sold.soldAt = t
  sold.mailAt = t + 30

  -- 2) "на аукционе": не купят, вернётся на почту через 45 секунд
  ns.AddEntry({
    demo = true, link = b.link, itemID = b.itemID, name = b.name, icon = b.icon, q = b.q,
    count = 1, bid = 40000, buyout = 52000, deposit = 800, cut = 0.05,
    postedAt = t - 15, expiresAt = t + 45, span = 60,
  })

  ns.ready = true
  ns.ShowMain(true)
  ns.Changed()
  if ns.Render then ns.Render() end
  ns.Toast("sold", sold)
end

------------------------------------------------------------------------
-- Запуск и события
------------------------------------------------------------------------
local DEFAULTS = {
  entries = {}, nextId = 1, seenMail = {}, collapsed = {},
  mailDelay = 60, keepHours = 48,
  sound = true, toastSold = true, toastExpired = true, toastMail = true,
  toastTime = 12, toastScale = 1,
  shown = true, minimized = false, locked = false,
  scale = 1, alpha = 0.92, w = 360, h = 400,
  minimap = true, mmAngle = 200,
  -- банки персонажей
  minimapBank = true, mmBankAngle = 235, tipCounts = true, bagIcons = true, bagsAutoOpen = false,
  bankShown = false, bankW = 620, bankH = 440, bankSel = "*", bankMode = "bank",
  -- выгодные рецепты
  minimapCraft = true, mmCraftAngle = 270, craftAHIcon = true, craftAutoOpen = true,
  craftAtr = true, craftMc = true, craftAL = true, craftSort = "profit", craftDesc = true, craftProf = 0,
  craftOnlyProfit = false, craftHideKnown = false,
}

local function DeepCopy(v)
  if type(v) ~= "table" then return v end
  local c = {}
  for k, x in pairs(v) do c[k] = DeepCopy(x) end
  return c
end

local function Init()
  -- переезд со старого имени аддона: забираем лоты и настройки AuctionWatch
  if type(AuctionPulseDB) ~= "table" then
    AuctionPulseDB = (type(AuctionWatchDB) == "table") and AuctionWatchDB or {}
  end
  AuctionWatchDB = nil
  DB = AuctionPulseDB
  for k, v in pairs(DEFAULTS) do
    if DB[k] == nil then DB[k] = DeepCopy(v) end
  end
  ns.DB = DB
  for _, e in ipairs(DB.entries) do
    if not e.icon or not e.name then ns.FillItem(e) end
  end
  InstallHooks()
  ns.InitToasts(DB)
  ns.InitUI(DB)
  ns.InitBanks(DB)
  ns.InitBankUI(DB)
  ns.InitCraft(DB)
  ns.InitCraftUI(DB)
  ns.InitButtons(DB)
  ns.InitOptions(DB)
end

local ev = CreateFrame("Frame")
local function Reg(name)
  return pcall(ev.RegisterEvent, ev, name)
end
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_LOGIN")
Reg("CHAT_MSG_SYSTEM")
Reg("AUCTION_HOUSE_SHOW_NOTIFICATION")
Reg("AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION")
ns.hasCreatedEvent = Reg("AUCTION_HOUSE_AUCTION_CREATED")
Reg("AUCTION_HOUSE_POST_ERROR")
Reg("AUCTION_HOUSE_POST_WARNING")
Reg("AUCTION_MULTISELL_FAILURE")
Reg("AUCTION_HOUSE_SHOW")
Reg("OWNED_AUCTIONS_UPDATED")
Reg("NEW_AUCTION_UPDATE")
Reg("MAIL_INBOX_UPDATE")
Reg("UI_ERROR_MESSAGE")
Reg("GET_ITEM_INFO_RECEIVED")

local mailDirty, ownedDirty = false, false

ev:SetScript("OnEvent", function(_, event, a1, a2)
  if event == "ADDON_LOADED" then
    if a1 == ADDON and not DB then Init() end
    return
  end
  if not DB then return end
  if event == "PLAYER_LOGIN" then
    HookChatFrames()
    local function Summary()
      local s = ns.Tick(true)
      if s.expired + s.mail > 0 then
        local parts = {}
        if s.mail > 0 then parts[#parts + 1] = T("оплата за ") .. s.mail .. T(" шт. на почте (") .. ns.Money(s.money) .. ")" end
        if s.expired > 0 then parts[#parts + 1] = T("вернулось непроданных: ") .. s.expired end
        ns.Toast("summary", nil, { text = table.concat(parts, ", ") })
      end
      ns.ready = true
    end
    if C_Timer and C_Timer.After then C_Timer.After(4, Summary) else Summary() end
  elseif event == "CHAT_MSG_SYSTEM" then
    OnSystemMessage(a1)
  elseif event == "AUCTION_HOUSE_SHOW_NOTIFICATION" or event == "AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION" then
    OnAuctionNotification(event, a1, a2)
  elseif event == "AUCTION_HOUSE_AUCTION_CREATED" then
    ConfirmPending(a1)
  elseif event == "AUCTION_HOUSE_POST_ERROR" then
    DropPending()
  elseif event == "AUCTION_HOUSE_POST_WARNING" then
    HoldPending()
  elseif event == "AUCTION_MULTISELL_FAILURE" then
    ns.pending = {}
  elseif event == "UI_ERROR_MESSAGE" then
    if #ns.pending > 0 and ERR_NOT_ENOUGH_MONEY and a2 == ERR_NOT_ENOUGH_MONEY then DropPending() end
  elseif event == "AUCTION_HOUSE_SHOW" then
    if C_AuctionHouse and C_AuctionHouse.QueryOwnedAuctions then
      S(C_AuctionHouse.QueryOwnedAuctions, {})
    end
  elseif event == "OWNED_AUCTIONS_UPDATED" then
    ownedDirty = true
  elseif event == "NEW_AUCTION_UPDATE" then
    CaptureSellItem()
  elseif event == "MAIL_INBOX_UPDATE" then
    mailDirty = true
  elseif event == "GET_ITEM_INFO_RECEIVED" then
    for _, e in ipairs(DB.entries) do
      if not e.icon or not e.name or e.q == nil then
        if ns.FillItem(e) then ns.Changed() end
      end
    end
  end
end)

local acc, fast = 0, 0
ev:SetScript("OnUpdate", function(_, el)
  if not DB then return end
  fast = fast + el
  if fast >= 0.3 then
    fast = 0
    if ownedDirty then ownedDirty = false; SyncOwnedModern() end
    if mailDirty then mailDirty = false; ProcessInbox() end
    if ns.dirty and ns.Render then ns.Render() end
  end
  acc = acc + el
  if acc >= 1 then
    acc = 0
    if ns.ready then ns.Tick(false) end
    if ns.dirty and ns.Render then ns.Render() end
    if ns.UpdateTimes then ns.UpdateTimes() end
  end
end)
