-- AuctionPulse: банки и сумки всех персонажей учётной записи.
-- Данные: запоминаем содержимое банка, когда он открыт, и сумок - всегда.
-- Хранится в AuctionPulseBanks (общая для всех персонажей).
local ADDON, ns = ...
local T = ns.T
local S = ns.S
local DB, BDB, me, meKey

local CC = C_Container
local BI = Enum and Enum.BagIndex

------------------------------------------------------------------------
-- Доступ к сумкам (новый и старый интерфейс игры)
------------------------------------------------------------------------
local function NumSlots(bag)
  if CC and CC.GetContainerNumSlots then return S(CC.GetContainerNumSlots, bag) or 0 end
  return S(GetContainerNumSlots, bag) or 0
end

local function SlotInfo(bag, slot)
  if CC and CC.GetContainerItemInfo then
    local info = S(CC.GetContainerItemInfo, bag, slot)
    if info and info.itemID then
      return info.itemID, info.stackCount or 1, info.hyperlink, info.iconFileID, info.quality
    end
    return nil
  end
  local icon, count, _, quality, _, _, link, _, _, itemID = S(GetContainerItemInfo, bag, slot)
  link = link or S(GetContainerItemLink, bag, slot)
  if not itemID and link then itemID = tonumber(link:match("item:(%d+)")) end
  if itemID then return itemID, count or 1, link, icon, quality end
end

local function AddUnique(list, seen, id)
  if id and not seen[id] then seen[id] = true; list[#list + 1] = id end
end

local function LastBagIndex()
  return NUM_TOTAL_EQUIPPED_BAG_SLOTS or ((NUM_BAG_SLOTS or 4) + (NUM_REAGENTBAG_SLOTS or 0))
end

local function BagIDs()
  local list, seen = {}, {}
  for b = 0, LastBagIndex() do AddUnique(list, seen, b) end
  if BI and BI.ReagentBag then AddUnique(list, seen, BI.ReagentBag) end
  return list
end

local function BankIDs()
  local list, seen = {}, {}
  -- новый банк с вкладками
  if BI then
    for i = 1, 12 do AddUnique(list, seen, BI["CharacterBankTab_" .. i]) end
  end
  if #list == 0 then
    -- старый банк: основное хранилище + сумки банка + банк реагентов
    AddUnique(list, seen, (BI and BI.Bank) or BANK_CONTAINER or -1)
    if BI and BI.BankBag_1 then
      for i = 1, 12 do AddUnique(list, seen, BI["BankBag_" .. i]) end
    else
      local first = LastBagIndex() + 1
      for b = first, first + (NUM_BANKBAGSLOTS or 7) - 1 do AddUnique(list, seen, b) end
    end
    local reagent = (BI and BI.Reagentbank) or REAGENTBANK_CONTAINER
    if reagent and (not IsReagentBankUnlocked or S(IsReagentBankUnlocked)) then
      AddUnique(list, seen, reagent)
    end
  end
  return list
end

local function WarbandIDs()
  local list, seen = {}, {}
  if BI then
    for i = 1, 12 do AddUnique(list, seen, BI["AccountBankTab_" .. i]) end
  end
  return list
end

local function ScanList(ids)
  local items, used, total = {}, 0, 0
  for _, bag in ipairs(ids) do
    local n = NumSlots(bag)
    total = total + n
    for slot = 1, n do
      local id, cnt, link, icon, q = SlotInfo(bag, slot)
      if id then
        used = used + 1
        local it = items[id]
        if it then
          it.c = it.c + (cnt or 1)
        else
          items[id] = { c = cnt or 1, l = link, i = icon, q = q }
        end
      end
    end
  end
  return { items = items, used = used, total = total, at = time() }
end

------------------------------------------------------------------------
-- Сканирование
------------------------------------------------------------------------
ns.bankOpen = false

local function UpdateMe()
  if not me then return end
  me.name = UnitName("player") or me.name
  me.realm = GetRealmName() or me.realm
  me.class = select(2, UnitClass("player")) or me.class
  me.faction = UnitFactionGroup("player") or me.faction
  me.level = UnitLevel("player") or me.level
  me.money = S(GetMoney) or me.money
  me.seen = time()
end

function ns.ScanBags()
  if not me then return end
  local r = ScanList(BagIDs())
  if r.total > 0 then me.bags = r end
  UpdateMe()
  ns.BanksChanged()
end

function ns.ScanBank()
  if not me or not ns.bankOpen then return end
  local r = ScanList(BankIDs())
  -- банк ещё не прогрузился - не затираем сохранённое
  if r.total > 0 then me.bank = r end
  local wids = WarbandIDs()
  if #wids > 0 then
    local w = ScanList(wids)
    if w.total > 0 then BDB.warband = w end
  end
  UpdateMe()
  ns.BanksChanged()
end

function ns.BanksChanged()
  ns.bankDirty = true
end

------------------------------------------------------------------------
-- Запросы для окна и подсказок
------------------------------------------------------------------------
function ns.BankChars() return BDB and BDB.chars or {} end
function ns.BankWarband() return BDB and BDB.warband end
function ns.MyBankKey() return meKey end

-- Одноразовые подсказки: показываются один раз на всю учётную запись
function ns.GetHelpFlag(k) return BDB and BDB.help and BDB.help[k] end
function ns.SetHelpFlag(k)
  if not BDB then return end
  BDB.help = BDB.help or {}
  BDB.help[k] = true
end
function ns.ResetHelp() if BDB then BDB.help = {} end end

function ns.ForgetChar(key)
  if BDB and BDB.chars[key] and key ~= meKey then
    BDB.chars[key] = nil
    ns.BanksChanged()
    return true
  end
end

function ns.ClassColor(class)
  local c = class and ((CUSTOM_CLASS_COLORS and CUSTOM_CLASS_COLORS[class]) or (RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]))
  if c then return c.r, c.g, c.b end
  return 0.85, 0.85, 0.85
end

function ns.ColoredName(ch)
  local r, g, b = ns.ClassColor(ch.class)
  return string.format("|cff%02x%02x%02x%s|r", r * 255, g * 255, b * 255, ch.name or "?")
end

-- Кто и сколько держит предмет: { {ch=, key=, bank=, bags=}, ... }, всего, в банке отряда
function ns.ItemOwners(itemID)
  local list, total = {}, 0
  if not BDB or not itemID then return list, 0, 0 end
  for key, ch in pairs(BDB.chars) do
    local bank = ch.bank and ch.bank.items[itemID] and ch.bank.items[itemID].c or 0
    local bags = ch.bags and ch.bags.items[itemID] and ch.bags.items[itemID].c or 0
    if bank + bags > 0 then
      list[#list + 1] = { ch = ch, key = key, bank = bank, bags = bags }
      total = total + bank + bags
    end
  end
  local wb = BDB.warband and BDB.warband.items[itemID] and BDB.warband.items[itemID].c or 0
  table.sort(list, function(a, b) return (a.bank + a.bags) > (b.bank + b.bags) end)
  return list, total + wb, wb
end

function ns.AddOwnerLines(tt, itemID)
  local list, total, wb = ns.ItemOwners(itemID)
  if #list == 0 and wb == 0 then return end
  tt:AddLine(" ")
  tt:AddLine(T("AuctionPulse - есть у ваших персонажей:"), 1, 0.82, 0)
  local shown = 0
  for _, o in ipairs(list) do
    shown = shown + 1
    if shown > 10 then
      tt:AddLine(T("... и ещё ") .. (#list - 10), 0.6, 0.6, 0.6)
      break
    end
    local parts = {}
    if o.bank > 0 then parts[#parts + 1] = T("банк ") .. o.bank end
    if o.bags > 0 then parts[#parts + 1] = T("сумки ") .. o.bags end
    local name = ns.ColoredName(o.ch)
    if o.ch.realm and me and o.ch.realm ~= me.realm then name = name .. " |cff888888(" .. o.ch.realm .. ")|r" end
    tt:AddDoubleLine(name, table.concat(parts, ", "), 1, 1, 1, 1, 1, 1)
  end
  if wb > 0 then tt:AddDoubleLine(T("|cff66ccffБанк отряда|r"), tostring(wb), 1, 1, 1, 1, 1, 1) end
  if #list + (wb > 0 and 1 or 0) > 1 then
    tt:AddDoubleLine(T("Всего:"), tostring(total), 0.8, 0.8, 0.8, 1, 0.82, 0)
  end
end

------------------------------------------------------------------------
-- Количество у персонажей в подсказках предметов
------------------------------------------------------------------------
local function OnItemTip(tt, data)
  if not BDB or not DB then return end
  if tt ~= GameTooltip and tt ~= ItemRefTooltip then return end
  if not tt.apForce and DB.tipCounts == false then return end
  local id = data and data.id
  if not id and tt.GetItem then
    local _, link = S(tt.GetItem, tt)
    id = link and tonumber(link:match("item:(%d+)"))
  end
  if id then
    ns.AddOwnerLines(tt, id)
    if not data then tt:Show() end
  end
end

local function HookTooltips()
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, OnItemTip)
  else
    for _, tt in ipairs({ GameTooltip, ItemRefTooltip }) do
      if tt and tt.HookScript then
        pcall(tt.HookScript, tt, "OnTooltipSetItem", function(self) OnItemTip(self) end)
      end
    end
  end
end

------------------------------------------------------------------------
-- События
------------------------------------------------------------------------
local ev = CreateFrame("Frame")
local function Reg(name) pcall(ev.RegisterEvent, ev, name) end
local bagsDirty, bankDirtyScan, bankOpenedAt = false, false, 0

local PIT = Enum and Enum.PlayerInteractionType
local function IsBankInteraction(t)
  return PIT and t and (t == PIT.Banker or t == PIT.AccountBanker or t == PIT.CharacterBanker)
end

local function BankOpened()
  ns.bankOpen = true
  bankOpenedAt = GetTime()
  bankDirtyScan = true
end

local function BankClosed()
  ns.bankOpen = false
  bankDirtyScan = false
end

ev:SetScript("OnEvent", function(_, event, a1)
  if not me then return end
  if event == "BANKFRAME_OPENED" then
    BankOpened()
  elseif event == "BANKFRAME_CLOSED" then
    BankClosed()
  elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" then
    if IsBankInteraction(a1) then BankOpened() end
  elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" then
    if IsBankInteraction(a1) then BankClosed() end
  elseif event == "PLAYER_MONEY" then
    me.money = S(GetMoney) or me.money
    ns.BanksChanged()
  elseif event == "PLAYER_LEVEL_UP" then
    me.level = tonumber(a1) or me.level
  elseif event == "PLAYER_LOGOUT" then
    ns.ScanBags()
  else
    -- любые изменения в сумках или банке
    bagsDirty = true
    if ns.bankOpen then bankDirtyScan = true end
  end
end)

local acc = 0
ev:SetScript("OnUpdate", function(_, el)
  if not me then return end
  acc = acc + el
  if acc < 0.3 then return end
  acc = 0
  if bagsDirty then bagsDirty = false; ns.ScanBags() end
  -- после открытия банка даём игре полсекунды прогрузить содержимое
  if bankDirtyScan and ns.bankOpen and GetTime() - bankOpenedAt > 0.4 then
    bankDirtyScan = false
    ns.ScanBank()
  end
  if ns.bankDirty and ns.RenderBanks then ns.RenderBanks() end
end)

function ns.InitBanks(db)
  DB = db
  if type(AuctionPulseBanks) ~= "table" then AuctionPulseBanks = {} end
  BDB = AuctionPulseBanks
  BDB.chars = BDB.chars or {}
  meKey = (UnitName("player") or "?") .. " - " .. (GetRealmName() or "?")
  BDB.chars[meKey] = BDB.chars[meKey] or {}
  me = BDB.chars[meKey]
  UpdateMe()

  Reg("BANKFRAME_OPENED"); Reg("BANKFRAME_CLOSED")
  Reg("PLAYER_INTERACTION_MANAGER_FRAME_SHOW"); Reg("PLAYER_INTERACTION_MANAGER_FRAME_HIDE")
  Reg("BAG_UPDATE_DELAYED"); Reg("BAG_UPDATE")
  Reg("PLAYERBANKSLOTS_CHANGED"); Reg("PLAYERBANKBAGSLOTS_CHANGED"); Reg("PLAYERREAGENTBANKSLOTS_CHANGED")
  Reg("BANK_TAB_SETTINGS_UPDATED"); Reg("PLAYER_ACCOUNT_BANK_TAB_SLOTS_CHANGED")
  Reg("PLAYER_MONEY"); Reg("PLAYER_LEVEL_UP"); Reg("PLAYER_LOGOUT"); Reg("PLAYER_ENTERING_WORLD")

  HookTooltips()
end

-- Для макроса: /run AuctionPulse_ToggleBanks()
_G.AuctionPulse_ToggleBanks = function() if ns.ToggleBanks then ns.ToggleBanks() end end
