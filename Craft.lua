-- AuctionPulse: выгодные рецепты.
-- 1) База рецептов собирается из самой игры: при открытии окна профессии
--    запоминаются ВСЕ её рецепты (и неизученные): что получается, сколько и из чего.
-- 2) Цены: свой скан всего аукциона, данные Auctionator и Mastercraft (если они есть),
--    цены торговцев (их запоминаем, когда вы открываете торговца).
-- 3) Расчёт: рецепт на аукционе + реагенты дешевле, чем готовая вещь на аукционе.
-- Хранится в AuctionPulseCraft (общая для всех персонажей учётной записи).
local ADDON, ns = ...
local T = ns.T
local S = ns.S
local DB, CDB
local GII = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local GIII = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant

local AH_CUT = 0.05             -- комиссия аукциона с продажи
local GETALL_COOLDOWN = 15 * 60 -- игра разрешает полный скан примерно раз в 15 минут
local CHUNK = 2500              -- строк аукциона за кадр, чтобы игра не подвисала

-- Подкласс предмета «Рецепт» -> линия профессии
local RECIPE_SKILL = {
  [1] = 165, -- кожевничество
  [2] = 197, -- портняжное дело
  [3] = 202, -- инженерное дело
  [4] = 164, -- кузнечное дело
  [5] = 185, -- кулинария
  [6] = 171, -- алхимия
  [7] = 129, -- первая помощь
  [8] = 333, -- наложение чар
  [9] = 356, -- рыбная ловля
  [10] = 755, -- ювелирное дело
  [11] = 773, -- начертание
}
local RECIPE_CLASS = (Enum and Enum.ItemClass and Enum.ItemClass.Recipe) or 9

local SKILL_ICON = {
  [165] = "Interface\\Icons\\INV_Misc_ArmorKit_17", [197] = "Interface\\Icons\\Trade_Tailoring",
  [202] = "Interface\\Icons\\Trade_Engineering", [164] = "Interface\\Icons\\Trade_BlackSmithing",
  [185] = "Interface\\Icons\\INV_Misc_Food_15", [171] = "Interface\\Icons\\Trade_Alchemy",
  [129] = "Interface\\Icons\\Spell_Holy_SealOfSacrifice", [333] = "Interface\\Icons\\Trade_Engraving",
  [356] = "Interface\\Icons\\Trade_Fishing", [755] = "Interface\\Icons\\INV_Misc_Gem_01",
  [773] = "Interface\\Icons\\INV_Inscription_Tradeskill01",
}
ns.SKILL_ICON = SKILL_ICON

local PROF_NAMES = {
  [165] = T("Кожевничество"), [197] = T("Портняжное дело"), [202] = T("Инженерное дело"),
  [164] = T("Кузнечное дело"), [185] = T("Кулинария"), [171] = T("Алхимия"), [129] = T("Первая помощь"),
  [333] = T("Наложение чар"), [356] = T("Рыбная ловля"), [755] = T("Ювелирное дело"), [773] = T("Начертание"),
}
function ns.ProfName(line)
  local p = CDB and CDB.prof[line]
  return (p and p.name) or PROF_NAMES[line] or tostring(line)
end

-- Строчные буквы, включая русские
local function Lower(s)
  s = s:lower()
  s = s:gsub("\208([\144-\159])", function(c) return "\208" .. string.char(c:byte() + 32) end)
  s = s:gsub("\208([\160-\175])", function(c) return "\209" .. string.char(c:byte() - 32) end)
  s = s:gsub("\208\129", "\209\145")
  return s
end
ns.Lower = Lower

local function Norm(s)
  if type(s) ~= "string" then return nil end
  s = Lower(s):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  s = s:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
  return s
end

local function RealmKey()
  return (GetRealmName() or "?") .. "-" .. (UnitFactionGroup("player") or "?")
end

local function MyKey()
  return (UnitName("player") or "?") .. " - " .. (GetRealmName() or "?")
end

------------------------------------------------------------------------
-- 1. База рецептов из окна профессии
------------------------------------------------------------------------
local byName = {}   -- [skillLine] = { [название] = recipeID }
local function IndexSkill(line)
  local p = CDB.prof[line]
  local idx = {}
  if p then
    for id, r in pairs(p.list) do
      if r.n then idx[Norm(r.n)] = id end
      if r.o then
        local on = S(GII, r.o)
        if on then idx[Norm(on)] = idx[Norm(on)] or id end
      end
    end
  end
  byName[line] = idx
  return idx
end

local scanning, scanAt = false, 0
local function ScanProfession()
  local TS = C_TradeSkillUI
  if not CDB or not TS or not TS.GetAllRecipeIDs or not TS.GetRecipeInfo then return end
  if InCombatLockdown and InCombatLockdown() then return end
  if TS.IsNPCCrafting and S(TS.IsNPCCrafting) then return end
  -- чужая профессия (ссылка из чата, гильдия): рецепты запоминаем, «изучено» - нет
  local foreign = (TS.IsTradeSkillLinked and S(TS.IsTradeSkillLinked)) or (TS.IsTradeSkillGuild and S(TS.IsTradeSkillGuild))
  local base = TS.GetBaseProfessionInfo and S(TS.GetBaseProfessionInfo)
  local line = base and tonumber(base.professionID)
  if not line or line == 0 then return end
  local ids = S(TS.GetAllRecipeIDs)
  if type(ids) ~= "table" or #ids == 0 then return end

  local p = CDB.prof[line] or { list = {} }
  CDB.prof[line] = p
  p.name = base.professionName or p.name
  p.at = time()
  local mine = {}
  local n = 0
  for _, id in ipairs(ids) do
    local info = S(TS.GetRecipeInfo, id)
    if type(info) == "table" and info.name then
      local r = p.list[id] or {}
      r.n = info.name
      r.i = info.icon
      local s = TS.GetRecipeSchematic and S(TS.GetRecipeSchematic, id, false)
      if type(s) == "table" then
        r.o = tonumber(s.outputItemID)
        if r.o == 0 then r.o = nil end
        r.q = tonumber(s.quantityMin) or 1
        if r.q < 1 then r.q = 1 end
        local rg = {}
        for _, slot in ipairs(s.reagentSlotSchematics or {}) do
          local basic = not (Enum and Enum.CraftingReagentType) or slot.reagentType == nil
            or slot.reagentType == Enum.CraftingReagentType.Basic
          local re = slot.reagents and slot.reagents[1]
          if basic and re and re.itemID then
            rg[#rg + 1] = { re.itemID, tonumber(slot.quantityRequired) or 1 }
          end
        end
        r.r = rg
      end
      p.list[id] = r
      if info.learned then mine[id] = true end
      n = n + 1
    end
  end
  -- что изучено у этого персонажа (по каждой профессии отдельно)
  if not foreign then
    local key = MyKey()
    CDB.learned[key] = CDB.learned[key] or {}
    CDB.learned[key][line] = mine
  end
  byName[line] = nil
  CDB.map = {} -- соответствие «предмет-рецепт -> рецепт» пересчитаем
  ns.craftDirty = true
  return n
end

local function SoonScan()
  if scanning then return end
  scanning = true
  C_Timer.After(1.2, function()
    scanning = false
    if GetTime() - scanAt < 1 then return end
    scanAt = GetTime()
    ScanProfession()
  end)
end

-- Рецепт из данных AtlasLoot (если он установлен): для профессий, окно которых
-- ещё не открывалось. Реагенты - из игры (GetRecipeSchematic), если она их отдаёт,
-- иначе из AtlasLoot.
local AL_PROF = { [1] = 129, [2] = 164, [3] = 165, [4] = 171, [6] = 185, [8] = 197, [9] = 202,
  [10] = 333, [11] = 356, [14] = 755, [15] = 773 }

local function FromAtlasLoot(itemID, line)
  local AL = _G.AtlasLoot
  local R = AL and AL.Data and AL.Data.Recipe
  local P = AL and AL.Data and AL.Data.Profession
  if not R or not R.GetRecipeData then return nil end
  local d = S(R.GetRecipeData, itemID)
  local spell = type(d) == "table" and tonumber(d[3])
  if not spell or spell == 0 then return nil end
  line = line or AL_PROF[d[1]]
  if not line then return nil end
  local p = CDB.prof[line] or { list = {} }
  if p.list[spell] then return spell, line end -- уже знаем (например, из окна профессии)

  local r = { al = true }
  local TS = C_TradeSkillUI
  local s = TS and TS.GetRecipeSchematic and S(TS.GetRecipeSchematic, spell, false)
  if type(s) == "table" then
    r.o = tonumber(s.outputItemID)
    r.q = tonumber(s.quantityMin) or 1
    local rg = {}
    for _, slot in ipairs(s.reagentSlotSchematics or {}) do
      local re = slot.reagents and slot.reagents[1]
      if re and re.itemID then rg[#rg + 1] = { re.itemID, tonumber(slot.quantityRequired) or 1 } end
    end
    if #rg > 0 then r.r = rg end
  end
  if not r.r then
    local pd = P and P.GetProfessionData and S(P.GetProfessionData, spell)
    if type(pd) == "table" and type(pd[6]) == "table" then
      r.o = r.o or tonumber(pd[1])
      r.q = tonumber(pd[8]) or r.q or 1
      r.r = {}
      for i = 1, #pd[6] do r.r[#r.r + 1] = { pd[6][i], (type(pd[7]) == "table" and pd[7][i]) or 1 } end
    end
  end
  if not r.r or #r.r == 0 then return nil end
  if r.o == 0 then r.o = nil end
  if not r.q or r.q < 1 then r.q = 1 end
  r.n = (C_Spell and C_Spell.GetSpellName and S(C_Spell.GetSpellName, spell)) or S(GetSpellInfo, spell)
    or (r.o and S(GII, r.o)) or ("#" .. spell)
  p.list[spell] = r
  CDB.prof[line] = p
  byName[line] = nil
  return spell, line
end

-- Какой рецепт учит предмет-рецепт с аукциона. nil - не знаем (профессия не открывалась)
function ns.RecipeForItem(itemID)
  if not CDB or not itemID then return nil end
  local m = CDB.map[itemID]
  if m ~= nil then
    if m == false then return nil end
    return m[1], m[2]
  end
  local _, _, _, _, _, class, sub = S(GIII, itemID)
  if class ~= RECIPE_CLASS then CDB.map[itemID] = false; return nil end
  local line = RECIPE_SKILL[sub]
  -- 1) по названию среди рецептов, которые мы видели в окне профессии
  if line and CDB.prof[line] then
    local name = S(GII, itemID)
    if not name then
      if C_Item and C_Item.RequestLoadItemDataByID then S(C_Item.RequestLoadItemDataByID, itemID) end
      return nil, line
    end
    local idx = byName[line] or IndexSkill(line)
    local plain = name:match("^[^:]+:%s*(.+)$") or name
    local id = idx[Norm(plain)] or idx[Norm(name)]
    if id then
      CDB.map[itemID] = { id, line }
      return id, line
    end
  end
  -- 2) данные AtlasLoot
  if DB.craftAL ~= false then
    local id, l = FromAtlasLoot(itemID, line)
    if id then
      CDB.map[itemID] = { id, l }
      return id, l
    end
  end
  return nil, line
end

-- Все ремесленные профессии для списка (даже те, по которым ещё нет данных)
local CRAFT_LINES = { 171, 164, 333, 202, 165, 197, 185, 129 }
function ns.AllCraftProfessions()
  local out, seen = {}, {}
  for _, p in ipairs(ns.CraftProfessions()) do out[#out + 1] = p; seen[p.line] = true end
  for _, line in ipairs(CRAFT_LINES) do
    if not seen[line] then
      out[#out + 1] = { line = line, name = ns.ProfName(line), n = 0, icon = SKILL_ICON[line] }
    end
  end
  table.sort(out, function(a, b) return a.name < b.name end)
  return out
end

function ns.ResetCraftMap() if CDB then CDB.map = {} end end

function ns.KnowsRecipe(line, recipeID)
  local l = CDB and CDB.learned[MyKey()]
  return l and l[line] and l[line][recipeID] or false
end

function ns.CraftProfessions()
  local out = {}
  if not CDB then return out end
  for line, p in pairs(CDB.prof) do
    local n = 0
    for _ in pairs(p.list) do n = n + 1 end
    out[#out + 1] = { line = line, name = ns.ProfName(line), n = n, at = p.at, icon = SKILL_ICON[line] }
  end
  table.sort(out, function(a, b) return a.name < b.name end)
  return out
end

------------------------------------------------------------------------
-- 2. Цены
------------------------------------------------------------------------
local function OwnBook()
  local k = RealmKey()
  CDB.prices[k] = CDB.prices[k] or { items = {} }
  return CDB.prices[k]
end

local function AtrPrice(id)
  local api = Auctionator and Auctionator.API and Auctionator.API.v1
  if not api or not api.GetAuctionPriceByItemID then return nil end
  local p = S(api.GetAuctionPriceByItemID, "AuctionPulse", id)
  if type(p) ~= "number" or p <= 0 then return nil end
  local age = api.GetAuctionAgeByItemID and S(api.GetAuctionAgeByItemID, "AuctionPulse", id)
  -- Auctionator знает только день, а не час: считаем серединой того дня
  return p, time() - ((tonumber(age) or 21) + 0.5) * 86400
end

local function McBooks()
  local db = _G.MastercraftDB
  if type(db) ~= "table" or type(db.prices) ~= "table" then return nil end
  local realm, faction = GetRealmName() or "", UnitFactionGroup("player") or ""
  local out = {}
  for k, book in pairs(db.prices) do
    if type(k) == "string" and type(book) == "table" and type(book.items) == "table"
      and k:sub(-#faction - 1) == "-" .. faction and (realm == "" or k:find(realm, 1, true)) then
      out[#out + 1] = book.items
    end
  end
  return out
end

local mcCache, mcAt
local function McPrice(id)
  if not mcCache or GetTime() - (mcAt or 0) > 30 then mcCache, mcAt = McBooks(), GetTime() end
  if not mcCache then return nil end
  local best, bt
  for _, items in ipairs(mcCache) do
    local e = items[id]
    if type(e) == "table" and tonumber(e.p) and e.p > 0 and (not bt or (e.t or 0) > bt) then
      best, bt = e.p, e.t or 0
    end
  end
  return best, bt
end

-- Цена предмета на аукционе: самая свежая из доступных. -> цена, источник, время
local FRESH = 12 * 3600 -- свой скан считается свежим 12 часов

-- Свой свежий скан видел этот предмет? (полный скан видит всё; быстрый - рецепты и то, что искал)
local function OwnCovers(book, id)
  if not book.at or time() - book.at > FRESH then return false end
  if book.full then return true end
  if book.qset and book.qset[id] then return true end
  if book.recipesCat then
    local _, _, _, _, _, class = S(GIII, id)
    if class == RECIPE_CLASS then return true end
  end
  return false
end

-- Цена на аукционе.
-- kind = "min" - самый дешёвый лот (для покупки рецепта), иначе «рыночная»:
-- без одиночных лотов по смешной цене.
-- -> цена, источник, время, absent (свой свежий скан: сейчас на аукционе этого нет -
--    цена тогда только по истории Auctionator / Mastercraft)
function ns.AHPrice(id, kind)
  if not CDB or not id then return nil end
  local book = OwnBook()
  -- данные других аддонов
  local best, src, at
  if DB.craftAtr ~= false then
    local p, t = AtrPrice(id)
    if p and (not best or t > at) then best, src, at = p, "atr", t end
  end
  if DB.craftMc ~= false then
    local p, t = McPrice(id)
    if p and (not best or (t or 0) > at) then best, src, at = p, "mc", t or 0 end
  end
  -- свой скан: берём его, если он не старше данных других аддонов
  local ownAt = book.at or 0
  local own = book.items[id]
  if own and (not best or ownAt >= at) then
    local p = (kind ~= "min" and book.robust and book.robust[id]) or own
    return p, "own", ownAt, false
  end
  -- свой свежий скан видел: сейчас этого на аукционе нет (если никто не сканировал позже)
  if not own and OwnCovers(book, id) and (not best or ownAt >= at) then
    return best, src, at, true
  end
  return best, src, at, false
end

-- Сколько штук выставлено на аукционе - по тому же источнику, откуда цена.
-- -> количество, «это не всё» (быстрый скан смотрел не все страницы)
function ns.AHCount(id, src, absent)
  if not CDB or not id then return nil end
  if absent then return 0 end
  if src == "own" then
    local book = OwnBook()
    return book.counts and book.counts[id], book.capped and book.capped[id]
  elseif src == "atr" then
    local db = Auctionator and Auctionator.Database and Auctionator.Database.db
    local e = type(db) == "table" and db[tostring(id)]
    if type(e) == "table" and type(e.a) == "table" then
      local day, n
      for d, v in pairs(e.a) do
        d = tonumber(d)
        if d and (not day or d > day) then day, n = d, v end
      end
      return tonumber(n)
    end
  elseif src == "mc" then
    if not mcCache then mcCache, mcAt = McBooks(), GetTime() end
    local best, bt
    for _, items in ipairs(mcCache or {}) do
      local e = items[id]
      if type(e) == "table" and (not bt or (e.t or 0) > bt) then best, bt = e, e.t or 0 end
    end
    if best and type(best.tiers) == "table" then
      local n = 0
      for _, t in ipairs(best.tiers) do n = n + (tonumber(t[2]) or 0) end
      if n > 0 then return n end
    end
  end
  return nil
end

local function VendorPrice(id)
  local v = CDB.vendor[id]
  local api = Auctionator and Auctionator.API and Auctionator.API.v1
  if not v and api and api.GetVendorPriceByItemID then
    local p = S(api.GetVendorPriceByItemID, "AuctionPulse", id)
    if type(p) == "number" and p > 0 then v = p end
  end
  return v
end
ns.VendorPrice = VendorPrice

-- Цена покупки реагента: торговец или аукцион, что дешевле
-- -> цена, источник, «сейчас на аукционе нет, цена по истории»
function ns.BuyPrice(id)
  local ah, src, _, absent = ns.AHPrice(id)
  local v = VendorPrice(id)
  if v and (not ah or absent or v <= ah) then return v, "vendor", false end
  return ah, src, absent
end

-- Запоминаем цены торговцев (только товары без ограничения количества и за золото)
local function ScanMerchant()
  if not CDB or not GetMerchantNumItems then return end
  local n = S(GetMerchantNumItems) or 0
  for i = 1, n do
    local price, qty, avail, extended
    if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
      local info = S(C_MerchantFrame.GetItemInfo, i)
      if info then price, qty, avail, extended = info.price, info.stackCount, info.numAvailable, info.hasExtendedCost end
    else
      local _, _, p, q, a = S(GetMerchantItemInfo, i)
      price, qty, avail = p, q, a
    end
    -- товар за предметы или валюту (жетоны, марки) - не за золото: пропускаем
    if GetMerchantItemCostInfo and (S(GetMerchantItemCostInfo, i) or 0) > 0 then extended = true end
    local id = GetMerchantItemID and S(GetMerchantItemID, i)
    if not id then
      local link = S(GetMerchantItemLink, i)
      id = link and tonumber(link:match("item:(%d+)"))
    end
    if id and price and price > 0 and avail == -1 and not extended then
      local unit = math.floor(price / math.max(1, qty or 1) + 0.5)
      if not CDB.vendor[id] or unit < CDB.vendor[id] then CDB.vendor[id] = unit end
    end
  end
end

------------------------------------------------------------------------
-- 3. Свой скан всего аукциона
------------------------------------------------------------------------
ns.ahOpen = false
local scan -- текущий скан

local function ScanStatus(text, short)
  ns.craftScanText = text
  ns.craftScanShort = short
  ns.craftDirty = true
end

-- Открыт ли аукцион (по событиям и по самому окну - на случай /reload у аукциониста)
function ns.AHIsOpen()
  if ns.ahOpen then return true end
  local f = _G.AuctionFrame or _G.AuctionHouseFrame
  return f and f:IsShown() or false
end

function ns.CraftScanLeft()
  local last = math.max(CDB and CDB.getAllAt or 0, (_G.MastercraftDB and tonumber(_G.MastercraftDB.ahGetAllAny)) or 0)
  local now = time()
  if last <= 0 or last > now + 60 then return 0 end
  return math.max(0, last + GETALL_COOLDOWN - now)
end

-- Три самых дешёвых лота предмета: чтобы один лот по смешной цене не портил расчёт
local function AddLow(lows, id, unit)
  local l = lows[id]
  if not l then lows[id] = { unit }; return end
  if #l < 3 or unit < l[3] then
    l[#l + 1] = unit
    table.sort(l)
    if #l > 3 then l[4] = nil end
  end
end

-- «Рыночная» цена: самый дешёвый лот, если это не явная ошибка продавца
-- (в 4 с лишним раза дешевле следующего). Обычный демпинг вдвое - это реальная цена.
local function Robust(l)
  local p = l[1]
  if l[2] and p < l[2] * 0.22 then
    p = l[2]
    if l[3] and p < l[3] * 0.22 then p = l[3] end
  end
  return p
end

local function RobustAll(lows)
  local out = {}
  for id, l in pairs(lows) do out[id] = Robust(l) end
  return out
end

local function FinishScan(prices, rows, counts, lows)
  local book = OwnBook()
  local n = 0
  for _ in pairs(prices) do n = n + 1 end
  if n == 0 then
    scan = nil
    ScanStatus(T("Аукцион не прислал список - попробуйте позже"))
    return
  end
  book.items = prices
  book.robust = RobustAll(lows or {})
  book.counts = counts or {}
  book.capped = {}
  book.full, book.recipesCat, book.qset = true, nil, nil
  book.at = time()
  if ns.ResetCraftCandidates then ns.ResetCraftCandidates() end
  book.n = n
  scan = nil
  ScanStatus(nil)
  ns.Print(string.format(T("скан аукциона завершён: %d лотов, %d разных предметов"), rows, n))
  if ns.OnCraftScanDone then ns.OnCraftScanDone() end
end

-- Чтение списка по кадрам. get(i) -> itemID, выкуп за всю пачку, количество
local function ReadRows(first, last, get, rows)
  local prices, counts, lows, read = {}, {}, {}, 0
  local co = coroutine.create(function()
    for i = first, last do
      local ok, id, buyout, count = pcall(get, i)
      if ok and id and count and count > 0 and buyout and buyout > 0 then
        read = read + 1
        local unit = math.max(1, math.floor(buyout / count))
        if not prices[id] or unit < prices[id] then prices[id] = unit end
        counts[id] = (counts[id] or 0) + count
        AddLow(lows, id, unit)
      end
      if (i - first + 1) % CHUNK == 0 then
        local pct = math.floor((i - first + 1) * 100 / (last - first + 1))
        ScanStatus(string.format(T("Читаю аукцион: %d%%"), pct), string.format(T("Чтение %d%%"), pct))
        coroutine.yield()
      end
    end
  end)
  local function Step()
    if not scan then return end
    local ok = coroutine.resume(co)
    if not ok then scan = nil; ScanStatus(T("Ошибка чтения аукциона")); return end
    if coroutine.status(co) ~= "dead" then return C_Timer.After(0, Step) end
    FinishScan(prices, read, counts, lows)
  end
  Step()
end

local function ReadReplicate()
  if not scan or scan.reading then return end
  scan.reading = true
  local A = C_AuctionHouse
  local n = S(A.GetNumReplicateItems) or 0
  if n <= 0 then
    -- игра не дала полный список (его недавно брал другой аддон) - сканируем по страницам
    scan = nil
    ScanStatus(nil)
    if ns.StartQuickScan then ns.StartQuickScan(true) end
    return
  end
  local function get(i)
    local _, _, count, _, _, _, _, _, _, buyout, _, _, _, _, _, _, id = A.GetReplicateItemInfo(i)
    return id, buyout, count
  end
  -- на одних клиентах строки с 0, на других с 1
  local base = 0
  if not select(1, S(get, 0)) and select(1, S(get, n)) then base = 1 end
  ReadRows(base, base + n - 1, get, n)
end

local function ReadLegacy()
  if not scan or scan.reading then return end
  scan.reading = true
  local n = S(GetNumAuctionItems, "list") or 0
  if n <= 0 then scan = nil; ScanStatus(T("Аукцион не прислал список - попробуйте позже")); return end
  local function get(i)
    local _, _, count, _, _, _, _, _, _, buyout, _, _, _, _, _, _, id = GetAuctionItemInfo("list", i)
    return id, buyout, count
  end
  ReadRows(1, n, get, n)
end

------------------------------------------------------------------------
-- Быстрый скан (без ограничения 15 минут): обычный поиск по страницам.
-- 1) вся категория «Рецепты»; 2) точный поиск реагентов и результатов
--    только для найденных рецептов ваших профессий.
------------------------------------------------------------------------
local PER_PAGE = 50
local MAX_ITEM_PAGES = 3      -- страниц на один предмет (самые дешёвые обычно на первых)
local QUERY_TIMEOUT = 8
local quick
local quickDriver = CreateFrame("Frame")
quickDriver:Hide()

local function QuickStatus()
  if not quick then return end
  if quick.phase == "recipes" then
    local pages = quick.total and math.max(1, math.ceil(quick.total / PER_PAGE)) or nil
    ScanStatus(string.format(T("Быстрый скан: рецепты, стр. %d%s"), quick.page + 1, pages and ("/" .. pages) or ""),
      string.format(T("Рецепты %d/%s"), quick.page + 1, pages and tostring(pages) or "?"))
  else
    local done, all = math.min(quick.idx, #quick.queue), #quick.queue
    ScanStatus(string.format(T("Быстрый скан: цены %d/%d"), done, all), string.format(T("Цены %d/%d"), done, all))
  end
end

local function QuickFinish()
  local q = quick
  quick = nil
  scan = nil
  quickDriver:Hide()
  -- быстрый скан заменяет прежние свои цены: старые лоты могли уже уйти
  local book = OwnBook()
  local qset = {}
  for _, id in ipairs(q.queue) do qset[id] = true end
  local n = 0
  book.items, book.counts, book.capped = {}, {}, {}
  for id, p in pairs(q.prices) do
    book.items[id] = p
    book.counts[id] = q.counts[id]
    book.capped[id] = q.capped[id]
    n = n + 1
  end
  book.robust = RobustAll(q.lows)
  book.full, book.recipesCat, book.qset = false, true, qset
  book.at = time()
  book.n = 0
  for _ in pairs(book.items) do book.n = book.n + 1 end
  if ns.ResetCraftCandidates then ns.ResetCraftCandidates() end
  ScanStatus(nil)
  ns.Print(string.format(T("быстрый скан завершён: цены %d предметов"), n))
  if ns.OnCraftScanDone then ns.OnCraftScanDone() end
end

-- После страницы рецептов: что ещё нужно узнать (реагенты и результаты)
local function BuildQueue()
  local need, seen = {}, {}
  local function Add(id)
    if id and not seen[id] then
      seen[id] = true
      need[#need + 1] = id
      if C_Item and C_Item.RequestLoadItemDataByID then S(C_Item.RequestLoadItemDataByID, id) end
    end
  end
  for itemID in pairs(quick.prices) do
    local recipeID, line = ns.RecipeForItem(itemID)
    local r = recipeID and CDB.prof[line] and CDB.prof[line].list[recipeID]
    if r then
      Add(r.o)
      for _, rg in ipairs(r.r or {}) do
        if not VendorPrice(rg[1]) then Add(rg[1]) end
      end
    end
  end
  quick.queue = need
  quick.idx = 0
end

-- Страница догрузилась? (игра присылает лоты сразу, а их данные - чуть позже)
local function PageComplete()
  local n = S(GetNumAuctionItems, "list") or 0
  for i = 1, n do
    local name, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, id, hasAll = S(GetAuctionItemInfo, "list", i)
    if not name or not id or hasAll == false then return false end
  end
  return true
end

local function QuickRead()
  local n, total = S(GetNumAuctionItems, "list")
  n = n or 0
  quick.total = total or n
  -- при поиске одного предмета лот без номера, но с его названием - это он
  local wantID, wantName
  if quick.phase == "items" then
    wantID = quick.queue[quick.idx]
    wantName = wantID and S(GII, wantID)
  end
  for i = 1, n do
    local name, _, count, _, _, _, _, _, _, buyout, _, _, _, _, _, _, id = S(GetAuctionItemInfo, "list", i)
    if not id and wantName and name == wantName then id = wantID end
    if id and count and count > 0 and buyout and buyout > 0 then
      local unit = math.max(1, math.floor(buyout / count))
      if not quick.prices[id] or unit < quick.prices[id] then quick.prices[id] = unit end
      quick.counts[id] = (quick.counts[id] or 0) + count
      AddLow(quick.lows, id, unit)
    end
  end
  return n
end

local function QuickSend()
  -- лоты от дешёвых к дорогим, как у Auctionator: первые страницы - самые честные цены
  if SortAuctionSetSort then
    if SortAuctionClearSort then pcall(SortAuctionClearSort, "list") end
    pcall(SortAuctionSetSort, "list", "unitprice")
  end
  if quick.phase == "recipes" then
    local filter = { { classID = RECIPE_CLASS } }
    if not pcall(QueryAuctionItems, "", nil, nil, quick.page, false, nil, false, false, filter) then return false end
  else
    local id = quick.queue[quick.idx]
    local name = id and S(GII, id)
    if not name then return "skip" end
    if not pcall(QueryAuctionItems, name, nil, nil, quick.page, false, nil, false, true, nil) then return false end
  end
  quick.waiting = true
  quick.gotAt = nil
  quick.sentAt = GetTime()
  QuickStatus()
  return true
end

-- Следующий шаг после ответа (или пропуска) текущего запроса
local function QuickAdvance(got)
  if quick.phase == "recipes" then
    if got > 0 and (quick.page + 1) * PER_PAGE < (quick.total or 0) then
      quick.page = quick.page + 1
      return
    end
    quick.phase = "items"
    BuildQueue()
  elseif got > 0 and (quick.page + 1) * PER_PAGE < (quick.total or 0) then
    if quick.page + 1 < MAX_ITEM_PAGES then
      quick.page = quick.page + 1
      return
    end
    -- остальные страницы не смотрим: лотов больше, чем насчитали
    local id = quick.queue[quick.idx]
    if id then quick.capped[id] = true end
  end
  quick.page = 0
  quick.idx = quick.idx + 1
  if quick.idx > #quick.queue then QuickFinish() end
end

quickDriver:SetScript("OnUpdate", function()
  if not quick then quickDriver:Hide(); return end
  if not ns.AHIsOpen() then
    quick, scan = nil, nil
    quickDriver:Hide()
    ScanStatus(nil)
    return
  end
  if quick.waiting then
    local now = GetTime()
    if quick.gotAt then
      -- ответ пришёл: читаем, когда страница догрузилась (или через 3 с - что есть)
      if (PageComplete() and now - quick.gotAt > 0.3) or now - quick.gotAt > 3 then
        quick.waiting, quick.gotAt = false, nil
        QuickAdvance(QuickRead())
      end
    elseif now - quick.sentAt > QUERY_TIMEOUT then
      quick.waiting = false
      QuickAdvance(0)
    end
    return
  end
  if quick.phase == "items" and quick.idx == 0 then quick.idx = 1 end
  if quick.phase == "items" and quick.idx > #quick.queue then QuickFinish(); return end
  if not S(CanSendAuctionQuery) then return end
  local r = QuickSend()
  if r == "skip" then
    QuickAdvance(0)
  elseif r == false then
    quick, scan = nil, nil
    quickDriver:Hide()
    ScanStatus(T("Ошибка чтения аукциона"))
  end
end)

function ns.QuickListUpdate()
  if not quick or not quick.waiting then return false end
  -- не читаем сразу: ждём, пока догрузятся данные лотов (см. обработчик выше)
  quick.gotAt = quick.gotAt or GetTime()
  return true
end

------------------------------------------------------------------------
-- Скан всего аукциона через поиск (новый аукцион, как в Forever).
-- Пустой поиск отдаёт ВСЕ предметы аукциона порциями: у каждого -
-- минимальная цена и сколько штук выставлено. Ограничений по времени нет.
------------------------------------------------------------------------
local browse
local browseDriver = CreateFrame("Frame")
browseDriver:Hide()
local ownSend = false
local PAGE_WAIT = 10

local function BrowseAPI()
  local A = C_AuctionHouse
  return A and A.SendBrowseQuery and A.GetBrowseResults and A.RequestMoreBrowseResults and true or false
end

local function BrowseStatus()
  if not browse then return end
  local est = browse.estimate
  local short
  if est and est > browse.items then
    short = string.format(T("Скан %d/~%d"), browse.items, est)
  else
    short = string.format(T("Скан: %d предм."), browse.items)
  end
  ScanStatus(string.format(T("Сканирую аукцион: прочитано %d предметов"), browse.items), short)
end

local function BrowseCount()
  local n = 0
  for _ in pairs(browse.prices) do n = n + 1 end
  browse.items = n
end

local function BrowseRead(results, reset)
  if reset then browse.prices, browse.counts = {}, {} end
  for _, r in ipairs(results or {}) do
    local k = r.itemKey
    local id = k and k.itemID
    local p = tonumber(r.minPrice)
    if id and p and p > 0 then
      if not browse.prices[id] or p < browse.prices[id] then browse.prices[id] = p end
      browse.counts[id] = (browse.counts[id] or 0) + (tonumber(r.totalQuantity) or 0)
    end
  end
  BrowseCount()
end

local function BrowseFinish(complete)
  local b = browse
  browse = nil
  scan = nil
  browseDriver:Hide()
  if not b or b.items == 0 then
    ScanStatus(T("Аукцион не прислал список - попробуйте позже"))
    return
  end
  local book = OwnBook()
  book.items = b.prices
  book.robust = {}
  book.counts = b.counts
  book.capped = {}
  -- весь аукцион прочитан: чего нет в списке - того сейчас нет на аукционе
  book.full = complete and true or false
  book.recipesCat, book.qset = complete and true or nil, nil
  book.at = time()
  book.n = b.items
  book.browseItems = complete and b.items or book.browseItems
  if ns.ResetCraftCandidates then ns.ResetCraftCandidates() end
  ScanStatus(nil)
  if complete then
    ns.Print(string.format(T("скан аукциона завершён: %d разных предметов"), b.items))
  else
    ns.Print(string.format(T("скан прерван - сохранено %d предметов"), b.items))
  end
  if ns.OnCraftScanDone then ns.OnCraftScanDone() end
end

local function Ready()
  local A = C_AuctionHouse
  return not A.IsThrottledMessageSystemReady or S(A.IsThrottledMessageSystemReady)
end

-- Запросить следующую порцию (или первую), когда аукцион готов принять запрос
local function BrowseAsk()
  if not browse then return end
  browse.ask = true
end

browseDriver:SetScript("OnUpdate", function()
  if not browse then browseDriver:Hide(); return end
  if not ns.AHIsOpen() then
    browse, scan = nil, nil
    browseDriver:Hide()
    ScanStatus(nil)
    ns.Print(T("скан остановлен: аукцион закрыт"))
    return
  end
  local now = GetTime()
  if browse.ask and Ready() then
    browse.ask = false
    browse.sentAt = now
    browse.awaiting = true
    ownSend = true
    local ok
    if browse.gotFirst then
      ok = pcall(C_AuctionHouse.RequestMoreBrowseResults)
    else
      ok = pcall(C_AuctionHouse.SendBrowseQuery, { searchString = "", sorts = {}, filters = {}, itemClassFilters = {} })
    end
    ownSend = false
    if not ok then BrowseFinish(false) end
    return
  end
  if browse.awaiting and now - (browse.sentAt or now) > PAGE_WAIT then
    -- ответ не пришёл: аукцион мог потерять запрос - спрашиваем ещё раз, потом сдаёмся
    browse.awaiting = false
    browse.retries = (browse.retries or 0) + 1
    if browse.retries > 2 then BrowseFinish(false) else BrowseAsk() end
  end
end)

local function OnBrowseEvent(event, added)
  if not browse or not browse.awaiting then return false end
  browse.awaiting = false
  browse.retries = 0
  if event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" then
    browse.gotFirst = true
    BrowseRead(S(C_AuctionHouse.GetBrowseResults), true)
  else
    BrowseRead(type(added) == "table" and added or nil, false)
  end
  BrowseStatus()
  local full = not C_AuctionHouse.HasFullBrowseResults or S(C_AuctionHouse.HasFullBrowseResults)
  if full then BrowseFinish(true) else BrowseAsk() end
  return true
end
ns.OnBrowseEvent = OnBrowseEvent

-- Чужой поиск во время скана (вы что-то ищете на аукционе или другой аддон):
-- список становится другим - скан останавливается, чтобы не сохранить неполные данные
if C_AuctionHouse and hooksecurefunc then
  pcall(hooksecurefunc, C_AuctionHouse, "SendBrowseQuery", function(q)
    if not browse or ownSend then return end
    local same = type(q) == "table" and (q.searchString or "") == ""
      and not (q.filters and #q.filters > 0) and not (q.itemClassFilters and #q.itemClassFilters > 0)
    if not same then
      local items = browse.items
      BrowseFinish(false)
      ns.Print(string.format(T("на аукционе начат другой поиск - скан остановлен (прочитано %d)"), items))
    end
  end)
end

local function StartBrowseScan()
  browse = { prices = {}, counts = {}, items = 0, gotFirst = false,
    estimate = OwnBook().browseItems }
  scan = { kind = "browse" }
  ns.Print(T("сканирую весь аукцион - не закрывайте его и не ищите ничего, пока идёт скан"))
  BrowseStatus()
  BrowseAsk()
  browseDriver:Show()
end

local function StartQuickScan(fromFull)
  -- новый аукцион: скан всего аукциона через поиск
  if BrowseAPI() then return StartBrowseScan() end
  if not (QueryAuctionItems and CanSendAuctionQuery and GetAuctionItemInfo) then
    ns.Print(T("этот клиент игры не умеет сканировать аукцион"))
    return
  end
  quick = { phase = "recipes", page = 0, prices = {}, counts = {}, capped = {}, lows = {}, queue = {}, idx = 0 }
  scan = { kind = "quick" }
  if fromFull then
    ns.Print(T("полный список сейчас недоступен - сканирую по страницам: рецепты и всё, что нужно для крафта"))
  else
    ns.Print(T("сканирую аукцион по страницам: рецепты и всё, что нужно для крафта - не закрывайте аукцион"))
  end
  QuickStatus()
  quickDriver:Show()
end

ns.StartQuickScan = StartQuickScan

-- Остановить скан
function ns.StopCraftScan()
  if not scan then return end
  if browse then BrowseFinish(false); return end
  quick, scan = nil, nil
  quickDriver:Hide()
  ScanStatus(nil)
  ns.Print(T("скан остановлен"))
end

-- Скан: полный список аукциона, если игра его сейчас даёт, иначе - сразу по страницам.
-- Ограничений по времени нет: кнопка работает всегда.
function ns.StartCraftScan(mode)
  if not CDB then return end
  if scan then return end
  if not ns.AHIsOpen() then ns.Print(T("откройте аукцион, чтобы просканировать его")); return end
  local A = C_AuctionHouse
  local hasFull = A and A.ReplicateItems and A.GetNumReplicateItems and A.GetReplicateItemInfo
  if mode == "quick" or not hasFull or ns.CraftScanLeft() > 0 then
    return StartQuickScan()
  end
  scan = { kind = "replicate", started = GetTime() }
  CDB.getAllAt = time()
  ScanStatus(T("Жду ответ аукциона..."), T("Жду ответ..."))
  if not pcall(A.ReplicateItems) then scan = nil; return StartQuickScan(true) end
  -- нет ответа за 10 секунд - игра не даёт полный список: сканируем по страницам
  local s = scan
  C_Timer.After(10, function() if scan == s and not s.reading then ReadReplicate() end end)
end

function ns.CraftScanning() return scan ~= nil end

------------------------------------------------------------------------
-- 4. Расчёт: какие рецепты выгодно купить
------------------------------------------------------------------------
-- Все предметы-рецепты, о которых есть цена (свой скан, Auctionator, Mastercraft)
local candCache, candAt
local function CandidateItems()
  if candCache and GetTime() - candAt < 60 then return candCache end
  local set = {}
  -- свежий свой скан: только рецепты, которые сейчас реально выставлены
  local book = OwnBook()
  if book.at and time() - book.at <= FRESH and (book.full or book.recipesCat) then
    for id in pairs(book.items) do
      local _, _, _, _, _, class = S(GIII, id)
      if class == RECIPE_CLASS then set[id] = true end
    end
    candCache, candAt = set, GetTime()
    return set
  end
  local function Add(id)
    id = tonumber(id)
    if id and not set[id] then
      local _, _, _, _, _, class = S(GIII, id)
      if class == RECIPE_CLASS then set[id] = true end
    end
  end
  for id in pairs(OwnBook().items) do Add(id) end
  if DB.craftAtr ~= false and Auctionator and Auctionator.Database and type(Auctionator.Database.db) == "table" then
    for k in pairs(Auctionator.Database.db) do
      if type(k) == "string" and k:match("^%d+$") then Add(k) end
    end
  end
  if DB.craftMc ~= false then
    if not mcCache or GetTime() - (mcAt or 0) > 30 then mcCache, mcAt = McBooks(), GetTime() end
    for _, items in ipairs(mcCache or {}) do
      for id in pairs(items) do Add(id) end
    end
  end
  candCache, candAt = set, GetTime()
  return set
end
function ns.ResetCraftCandidates() candCache = nil end

-- Себестоимость рецепта: { total, missing, parts = { {id, n, unit, src}, ... } }
function ns.CraftCost(r)
  local total, missing, parts = 0, false, {}
  for _, rg in ipairs(r.r or {}) do
    local id, n = rg[1], rg[2]
    local unit, src, hist = ns.BuyPrice(id)
    parts[#parts + 1] = { id = id, n = n, unit = unit, src = src, hist = hist }
    if unit then total = total + unit * n else missing = true end
  end
  if #parts == 0 then missing = true end
  return total, missing, parts
end

-- Таблица: строка на каждый предмет-рецепт с аукциона
function ns.BuildCraftRows()
  local rows, unknown = {}, {}
  if not CDB then return rows, unknown end
  for itemID in pairs(CandidateItems()) do
    local recipeID, line = ns.RecipeForItem(itemID)
    local price, priceSrc, _, priceAbsent = ns.AHPrice(itemID, "min")
    -- рецепта сейчас нет на аукционе (по свежему скану) - купить его нельзя
    if priceAbsent then price = nil end
    if recipeID and price then
      local r = CDB.prof[line].list[recipeID]
      local cost, missing, parts = ns.CraftCost(r)
      local sell, sellSrc, sellAbsent = nil, nil, false
      if r.o then
        local _
        sell, sellSrc, _, sellAbsent = ns.AHPrice(r.o)
      end
      local q = r.q or 1
      local gross = sell and sell * q or nil
      local profit = (gross and not missing) and math.floor(gross * (1 - AH_CUT) - cost) or nil
      local payback = (profit and profit > 0) and math.ceil(price / profit) or nil
      local margin = (profit and cost > 0) and (profit / cost * 100) or nil
      rows[#rows + 1] = {
        item = itemID, recipe = recipeID, line = line, r = r,
        name = r.n, price = price, cost = (not missing) and cost or nil, parts = parts,
        sell = gross, sellUnit = sell, sellSrc = sellSrc, q = q, profit = profit, payback = payback, margin = margin,
        known = ns.KnowsRecipe(line, recipeID),
      }
      local row = rows[#rows]
      row.recipes, row.recipesCap = ns.AHCount(itemID, priceSrc)
      if r.o then
        if sellAbsent then row.onah = 0
        elseif sellSrc then row.onah, row.onahCap = ns.AHCount(r.o, sellSrc) end
      end
      row.sellHist = sellAbsent and sell ~= nil
      for _, p in ipairs(parts) do if p.hist then row.costHist = true end end
    elseif line and price and not (CDB.prof[line] and next(CDB.prof[line].list)) then
      unknown[line] = (unknown[line] or 0) + 1
    end
  end
  return rows, unknown
end

function ns.CraftCut() return AH_CUT end

-- Список покупок в Auctionator: рецепт + реагенты на n крафтов
function ns.MakeShoppingList(row, crafts)
  local api = Auctionator and Auctionator.API and Auctionator.API.v1
  if not api or not api.CreateShoppingList or not api.ConvertToSearchString then
    ns.Print(T("для списка покупок нужен аддон Auctionator"))
    return
  end
  crafts = crafts or 1
  local terms = {}
  local function Add(id, qty)
    local name = S(GII, id)
    if not name then return end
    local s = S(api.ConvertToSearchString, "AuctionPulse", { searchString = name, isExact = true, quantity = qty })
    if s then terms[#terms + 1] = s end
  end
  if not row.known then Add(row.item, 1) end
  for _, p in ipairs(row.parts or {}) do
    if p.src ~= "vendor" then Add(p.id, p.n * crafts) end
  end
  local listName = "AuctionPulse: " .. (row.name or "?")
  local ok, err = pcall(api.CreateShoppingList, "AuctionPulse", listName, terms)
  if ok then
    ns.Print(string.format(T("список покупок «%s» создан в Auctionator"), listName))
  else
    ns.Print(T("не удалось создать список в Auctionator (возможно, он уже есть)"))
  end
end

------------------------------------------------------------------------
-- События
------------------------------------------------------------------------
local ev = CreateFrame("Frame")
local function Reg(e) pcall(ev.RegisterEvent, ev, e) end
ev:SetScript("OnEvent", function(_, event, a1)
  if not CDB then return end
  if event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_LIST_UPDATE" or event == "TRADE_SKILL_DATA_SOURCE_CHANGED" then
    SoonScan()
  elseif event == "MERCHANT_SHOW" or event == "MERCHANT_UPDATE" then
    ScanMerchant()
  elseif event == "AUCTION_HOUSE_SHOW" then
    ns.ahOpen = true
    ns.craftDirty = true
  elseif event == "AUCTION_HOUSE_CLOSED" then
    ns.ahOpen = false
    if scan and not scan.reading then scan = nil; ScanStatus(nil) end
    ns.craftDirty = true
  elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" or event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" then
    local PIT = Enum and Enum.PlayerInteractionType
    if PIT and a1 == PIT.Auctioneer then
      ns.ahOpen = event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW"
      ns.craftDirty = true
    elseif PIT and a1 == PIT.Merchant and event:find("SHOW") then
      ScanMerchant()
    end
  elseif event == "REPLICATE_ITEM_LIST_UPDATE" then
    -- список приходит частями: читаем через 2 секунды после последней
    local s = scan
    if s and s.kind == "replicate" and not s.reading then
      s.token = {}
      local tok = s.token
      C_Timer.After(2, function() if scan == s and s.token == tok then ReadReplicate() end end)
    end
  elseif event == "AUCTION_ITEM_LIST_UPDATE" then
    if ns.QuickListUpdate() then return end
    local s = scan
    if s and s.kind == "legacy" and not s.reading then
      s.token = {}
      local tok = s.token
      C_Timer.After(2, function() if scan == s and s.token == tok then ReadLegacy() end end)
    end
  elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" or event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
    OnBrowseEvent(event, a1)
  elseif event == "AUCTION_HOUSE_BROWSE_FAILURE" then
    if browse and browse.awaiting then browse.awaiting = false; BrowseAsk() end
  elseif event == "GET_ITEM_INFO_RECEIVED" then
    ns.craftDirty = true
  end
end)

function ns.InitCraft(db)
  DB = db
  if type(AuctionPulseCraft) ~= "table" then AuctionPulseCraft = {} end
  CDB = AuctionPulseCraft
  CDB.prof = CDB.prof or {}
  CDB.learned = CDB.learned or {}
  CDB.prices = CDB.prices or {}
  CDB.vendor = CDB.vendor or {}
  CDB.map = CDB.map or {}
  for _, e in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED",
    "MERCHANT_SHOW", "MERCHANT_UPDATE", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED",
    "PLAYER_INTERACTION_MANAGER_FRAME_SHOW", "PLAYER_INTERACTION_MANAGER_FRAME_HIDE",
    "REPLICATE_ITEM_LIST_UPDATE", "AUCTION_ITEM_LIST_UPDATE", "GET_ITEM_INFO_RECEIVED",
    "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_ADDED", "AUCTION_HOUSE_BROWSE_FAILURE" }) do
    Reg(e)
  end
end

-- Состояние источников для строки статуса в окне
function ns.CraftSources()
  local book = CDB and OwnBook()
  return {
    own = book and book.at, ownN = book and book.n,
    atr = (Auctionator and Auctionator.API and Auctionator.API.v1 and Auctionator.Database) and true or false,
    mc = (McBooks() and #McBooks() > 0) and true or false,
  }
end
