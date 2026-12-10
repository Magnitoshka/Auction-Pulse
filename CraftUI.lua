-- AuctionPulse: окно «Выгодные рецепты» - таблица с сортировкой по колонкам.
local ADDON, ns = ...
local T = ns.T
local S = ns.S
local DB
local GII = (C_Item and C_Item.GetItemInfo) or GetItemInfo

local ROW_H, HEAD_H, TOP, FOOT_H = 24, 22, 64, 44
local CRAFT_ICON = "Interface\\Icons\\INV_Scroll_03"
ns.CRAFT_ICON = CRAFT_ICON

local BD = {
  bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
  edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
  tile = true, tileSize = 16, edgeSize = 16,
  insets = { left = 4, right = 4, top = 4, bottom = 4 },
}

------------------------------------------------------------------------
-- Окно (рамка как у окон Blizzard, если шаблон есть)
------------------------------------------------------------------------
local cf, styled
for _, tpl in ipairs({ "ButtonFrameTemplate", "PortraitFrameTemplate" }) do
  local ok, f = pcall(CreateFrame, "Frame", "AuctionPulseCraftFrame", UIParent, tpl)
  if ok and f then cf, styled = f, true; break end
end
if not cf then
  cf = CreateFrame("Frame", "AuctionPulseCraftFrame", UIParent, "BackdropTemplate")
  cf:SetBackdrop(BD)
  cf:SetBackdropColor(0.03, 0.03, 0.05, 0.95)
  cf:SetBackdropBorderColor(0.85, 0.65, 0.25, 1)
end
ns.craftFrame = cf
cf:SetSize(1000, 520)
cf:SetPoint("CENTER")
cf:SetFrameStrata("MEDIUM")
cf:SetToplevel(true)
cf:SetClampedToScreen(true)
cf:SetMovable(true)
cf:SetResizable(true)
cf:EnableMouse(true)
cf:Hide()
table.insert(UISpecialFrames, "AuctionPulseCraftFrame")
if cf.SetResizeBounds then cf:SetResizeBounds(900, 340, 1800, 1200)
elseif cf.SetMinResize then cf:SetMinResize(900, 340); cf:SetMaxResize(1800, 1200) end

local function SavePos()
  local l, t = cf:GetLeft(), cf:GetTop()
  if not l or not t or not DB then return end
  DB.craftPos = { x = l, y = t }
  cf:ClearAllPoints()
  cf:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l, t)
end
cf:RegisterForDrag("LeftButton")
cf:SetScript("OnDragStart", function() if not DB.locked then cf:StartMoving() end end)
cf:SetScript("OnDragStop", function() cf:StopMovingOrSizing(); SavePos() end)

local TITLE = T("Выгодные рецепты")
if styled then
  if cf.SetTitle then pcall(cf.SetTitle, cf, TITLE)
  else
    local tt = cf.TitleText or (cf.TitleContainer and cf.TitleContainer.TitleText) or _G["AuctionPulseCraftFrameTitleText"]
    if tt then tt:SetText(TITLE) end
  end
  local ok = cf.SetPortraitToAsset and pcall(cf.SetPortraitToAsset, cf, CRAFT_ICON)
  if not ok then
    local por = cf.portrait or cf.Portrait or (cf.PortraitContainer and cf.PortraitContainer.portrait)
      or _G["AuctionPulseCraftFramePortrait"]
    if por then
      if SetPortraitToTexture then pcall(SetPortraitToTexture, por, CRAFT_ICON) else por:SetTexture(CRAFT_ICON) end
    end
  end
  local cb = cf.CloseButton or _G["AuctionPulseCraftFrameCloseButton"]
  if cb then cb:SetScript("OnClick", function() ns.ToggleCraft(false) end) end
  if cf.Inset then cf.Inset:Hide() end
else
  local title = cf:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("TOP", cf, "TOP", 0, -10)
  title:SetText(TITLE)
  local close = CreateFrame("Button", nil, cf, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", cf, "TOPRIGHT", -2, -2)
  close:SetScript("OnClick", function() ns.ToggleCraft(false) end)
  TOP = 40
end

local function Tip(frame, title, text)
  frame:HookScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(title, 1, 0.82, 0)
    if text then GameTooltip:AddLine(text, 0.85, 0.85, 0.85, true) end
    GameTooltip:Show()
  end)
  frame:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

------------------------------------------------------------------------
-- Панель фильтров
------------------------------------------------------------------------
local bar = CreateFrame("Frame", nil, cf)
bar:SetPoint("TOPLEFT", cf, "TOPLEFT", styled and 62 or 10, -(styled and 30 or 30))
bar:SetPoint("TOPRIGHT", cf, "TOPRIGHT", -10, -(styled and 30 or 30))
bar:SetHeight(26)

-- Профессия
local profBtn = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
profBtn:SetSize(190, 22)
profBtn:SetPoint("LEFT", bar, "LEFT", 0, 0)

local menu = CreateFrame("Frame", "AuctionPulseCraftProfMenu", cf, "BackdropTemplate")
menu:SetFrameStrata("FULLSCREEN_DIALOG")
menu:SetBackdrop(BD)
menu:SetBackdropColor(0.03, 0.03, 0.05, 0.97)
menu:SetBackdropBorderColor(0.85, 0.65, 0.25, 1)
menu:SetWidth(230)
menu:EnableMouse(true)
menu:Hide()
local menuRows = {}

local function ShowProfMenu()
  if menu:IsShown() then menu:Hide(); return end
  local list = { { line = 0, name = T("Все профессии") } }
  for _, p in ipairs(ns.AllCraftProfessions()) do list[#list + 1] = p end
  local y = 6
  for i, p in ipairs(list) do
    local b = menuRows[i]
    if not b then
      b = CreateFrame("Button", nil, menu)
      b:SetHeight(22)
      b.hl = b:CreateTexture(nil, "HIGHLIGHT"); b.hl:SetAllPoints(b); b.hl:SetColorTexture(1, 0.85, 0.4, 0.15)
      b.icon = b:CreateTexture(nil, "ARTWORK"); b.icon:SetSize(16, 16); b.icon:SetPoint("LEFT", b, "LEFT", 6, 0)
      b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
      b.text:SetPoint("LEFT", b.icon, "RIGHT", 6, 0)
      b.right = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
      b.right:SetPoint("RIGHT", b, "RIGHT", -8, 0)
      b:SetScript("OnClick", function(self)
        DB.craftProf = self.line
        menu:Hide()
        ns.RenderCraft()
      end)
      menuRows[i] = b
    end
    b.line = p.line
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", menu, "TOPLEFT", 4, -y)
    b:SetPoint("TOPRIGHT", menu, "TOPRIGHT", -4, -y)
    b.icon:SetTexture(p.icon or CRAFT_ICON)
    b.text:SetText(p.name)
    if p.line ~= 0 and (p.n or 0) == 0 then
      b.text:SetTextColor(0.6, 0.6, 0.6)
      b.right:SetText(T("нет данных"))
    else
      b.text:SetTextColor(1, 1, 1)
      b.right:SetText(p.n and string.format(T("%d рец."), p.n) or "")
    end
    b:Show()
    y = y + 22
  end
  for i = #list + 1, #menuRows do menuRows[i]:Hide() end
  menu:SetHeight(y + 6)
  menu:ClearAllPoints()
  menu:SetPoint("TOPLEFT", profBtn, "BOTTOMLEFT", 0, -2)
  menu:Show()
end
profBtn:SetScript("OnClick", ShowProfMenu)
Tip(profBtn, T("Профессия"), T("Показать рецепты одной профессии или всех сразу."))

local function Check(label, key, x, tip)
  local c = CreateFrame("CheckButton", nil, bar, "UICheckButtonTemplate")
  c:SetSize(24, 24)
  c:SetPoint("LEFT", bar, "LEFT", x, 0)
  local fs = c.text or c.Text or c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  fs:ClearAllPoints()
  fs:SetPoint("LEFT", c, "RIGHT", 2, 1)
  fs:SetFontObject("GameFontHighlightSmall")
  fs:SetText(label)
  c:SetScript("OnClick", function(self) DB[key] = self:GetChecked() and true or false; ns.RenderCraft() end)
  c.key = key
  if tip then Tip(c, label, tip) end
  return c
end
local chkProfit = Check(T("Только прибыльные"), "craftOnlyProfit", 200, T("Скрыть рецепты, на которых нельзя заработать или не хватает цен."))
local chkKnown = Check(T("Скрыть изученные"), "craftHideKnown", 335, T("Скрыть рецепты, которые этот персонаж уже знает."))

-- Скан
local scanBtn = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
scanBtn:SetSize(170, 22)
scanBtn:SetPoint("RIGHT", bar, "RIGHT", 0, 0)
scanBtn:SetText(T("Сканировать аукцион"))
scanBtn:SetScript("OnClick", function()
  if ns.CraftScanning() then ns.StopCraftScan() else ns.StartCraftScan() end
  ns.RenderCraft()
end)
scanBtn:SetScript("OnEnter", function(self)
  GameTooltip:SetOwner(self, "ANCHOR_TOP")
  GameTooltip:SetText(T("Сканировать аукцион"), 1, 0.82, 0)
  GameTooltip:AddLine(T("Работает в любой момент: читает весь аукцион - цену и количество каждого предмета."), 0.85, 0.85, 0.85, true)
  GameTooltip:AddLine(T("Прогресс виден на кнопке, повторный клик - остановить. Пока идёт скан, не ищите ничего на аукционе."), 0.6, 0.6, 0.6, true)
  GameTooltip:Show()
end)
scanBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

-- Поиск
local search
do
  local ok, sb = pcall(CreateFrame, "EditBox", "AuctionPulseCraftSearch", bar, "SearchBoxTemplate")
  if ok and sb then
    search = sb
    local ins = sb.Instructions or _G["AuctionPulseCraftSearchInstructions"]
    if ins then ins:SetText(T("Поиск рецепта")) end
  else
    search = CreateFrame("EditBox", "AuctionPulseCraftSearch", bar, "InputBoxTemplate")
  end
end
search:SetSize(160, 20)
search:SetPoint("RIGHT", scanBtn, "LEFT", -12, 0)
search:SetAutoFocus(false)
search:HookScript("OnTextChanged", function() ns.RenderCraft() end)
search:HookScript("OnEscapePressed", function(self) self:SetText(""); self:ClearFocus() end)
search:HookScript("OnEnterPressed", function(self) self:ClearFocus() end)

------------------------------------------------------------------------
-- Таблица
------------------------------------------------------------------------
local area = CreateFrame("Frame", nil, cf)
area:SetPoint("TOPLEFT", cf, "TOPLEFT", 12, -TOP)
area:SetPoint("BOTTOMRIGHT", cf, "BOTTOMRIGHT", -12, FOOT_H + 6)
if styled then
  local ok, inset = pcall(CreateFrame, "Frame", nil, cf, "InsetFrameTemplate")
  if ok and inset then
    inset:SetPoint("TOPLEFT", area, "TOPLEFT", -3, 3)
    inset:SetPoint("BOTTOMRIGHT", area, "BOTTOMRIGHT", 3, -3)
    inset:SetFrameLevel(math.max(1, cf:GetFrameLevel() + 1))
  end
end

-- Колонки: ключ, заголовок, ширина (0 - тянется), подсказка
local COLS = {
  { k = "name",    t = T("Рецепт"),      w = 0 },
  { k = "price",   t = T("Цена рецепта"), w = 104, tip = T("Сколько стоит сам рецепт на аукционе.") },
  { k = "recipes", t = T("Рецептов"),    w = 66,  tip = T("Сколько таких рецептов сейчас выставлено на аукционе.") },
  { k = "cost",    t = T("Реагенты"),    w = 104, tip = T("Сколько стоят реагенты на один крафт: у торговца или на аукционе - что дешевле.") },
  { k = "sell",    t = T("Продажа"),     w = 104, tip = T("Цена того, что получится за один крафт, на аукционе.") },
  { k = "onah",    t = T("Вещей на АХ"), w = 78,  tip = T("Сколько таких готовых вещей уже продаётся на аукционе - ваши конкуренты. Меньше - легче продать.") },
  { k = "profit",  t = T("Прибыль"),     w = 108, tip = T("Сколько вы заработаете с одного крафта: продажа минус комиссия аукциона 5% минус реагенты.") },
  { k = "payback", t = T("Окупится"),    w = 76,  tip = T("Сколько крафтов нужно, чтобы вернуть деньги за рецепт.") },
  { k = "margin",  t = T("Маржа"),       w = 60,  tip = T("Прибыль в процентах от стоимости реагентов.") },
}
local COL = {}
for i, c in ipairs(COLS) do COL[c.k] = i end

local head = CreateFrame("Frame", nil, area)
head:SetPoint("TOPLEFT", area, "TOPLEFT", 0, 0)
head:SetPoint("TOPRIGHT", area, "TOPRIGHT", -8, 0)
head:SetHeight(HEAD_H)
local headBg = head:CreateTexture(nil, "BACKGROUND")
headBg:SetAllPoints(head)
headBg:SetColorTexture(0.25, 0.18, 0.05, 0.55)
local headLine = head:CreateTexture(nil, "ARTWORK")
headLine:SetHeight(1)
headLine:SetPoint("BOTTOMLEFT", head, "BOTTOMLEFT")
headLine:SetPoint("BOTTOMRIGHT", head, "BOTTOMRIGHT")
headLine:SetColorTexture(0.9, 0.7, 0.25, 0.6)

local headBtns = {}
for i, c in ipairs(COLS) do
  local b = CreateFrame("Button", nil, head)
  b:SetHeight(HEAD_H)
  b.text = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  b.text:SetText(c.t)
  b.arrow = b:CreateTexture(nil, "OVERLAY")
  b.arrow:SetSize(9, 8)
  b.arrow:SetTexture("Interface\\Buttons\\UI-SortArrow")
  b.arrow:Hide()
  if c.k == "name" then
    b.text:SetPoint("LEFT", b, "LEFT", 32, 0)
    b.arrow:SetPoint("LEFT", b.text, "RIGHT", 4, 0)
  else
    b.text:SetPoint("RIGHT", b, "RIGHT", -8, 0)
    b.arrow:SetPoint("RIGHT", b.text, "LEFT", -3, 0)
  end
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints(b)
  hl:SetColorTexture(1, 0.85, 0.4, 0.12)
  b.col = c
  b:SetScript("OnClick", function(self)
    local k = self.col.k
    if DB.craftSort == k then
      DB.craftDesc = not DB.craftDesc
    else
      DB.craftSort = k
      DB.craftDesc = (k ~= "name" and k ~= "price" and k ~= "cost" and k ~= "payback" and k ~= "onah" and k ~= "recipes")
    end
    ns.RenderCraft()
  end)
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(self.col.t, 1, 0.82, 0)
    if self.col.tip then GameTooltip:AddLine(self.col.tip, 0.85, 0.85, 0.85, true) end
    GameTooltip:AddLine(T("Клик - сортировать"), 0.6, 1, 0.6)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  headBtns[i] = b
end

local list = CreateFrame("Frame", nil, area)
list:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -2)
list:SetPoint("BOTTOMRIGHT", area, "BOTTOMRIGHT", -8, 0)
list:EnableMouseWheel(true)

local track = area:CreateTexture(nil, "ARTWORK")
track:SetWidth(4)
track:SetPoint("TOPRIGHT", area, "TOPRIGHT", -1, -(HEAD_H + 2))
track:SetPoint("BOTTOMRIGHT", area, "BOTTOMRIGHT", -1, 0)
track:SetColorTexture(1, 1, 1, 0.06)
local thumb = area:CreateTexture(nil, "OVERLAY")
thumb:SetWidth(4)
thumb:SetColorTexture(0.9, 0.7, 0.25, 0.7)

local empty = list:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
empty:SetPoint("TOPLEFT", list, "TOPLEFT", 20, -50)
empty:SetPoint("TOPRIGHT", list, "TOPRIGHT", -20, -50)
empty:SetJustifyH("CENTER")
empty:SetSpacing(3)

-- Подвал
local foot = cf:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
foot:SetPoint("BOTTOMLEFT", cf, "BOTTOMLEFT", 14, 26)
foot:SetPoint("RIGHT", cf, "RIGHT", -24, 0)
foot:SetJustifyH("LEFT")
foot:SetWordWrap(false)
local foot2 = cf:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
foot2:SetPoint("BOTTOMLEFT", cf, "BOTTOMLEFT", 14, 10)
foot2:SetPoint("RIGHT", cf, "RIGHT", -24, 0)
foot2:SetJustifyH("LEFT")
foot2:SetWordWrap(false)

local grip = CreateFrame("Button", nil, cf)
grip:SetSize(16, 16)
grip:SetPoint("BOTTOMRIGHT", cf, "BOTTOMRIGHT", -4, 4)
grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
ns.ResizeGrip(grip, cf, 900, 340, 1800, 1200,
  function() return not DB.locked end,
  function()
    DB.craftW, DB.craftH = cf:GetWidth(), cf:GetHeight()
    SavePos()
    ns.RenderCraft()
  end, 1000, 520)
cf:HookScript("OnShow", function() ns.FitToScreen(cf) end)

------------------------------------------------------------------------
-- Строки
------------------------------------------------------------------------
local rowsUI, data, offset = {}, {}, 0

local SRC = { own = T("свой скан"), atr = "Auctionator", mc = "Mastercraft", vendor = T("торговец") }

local function MoneyOr(v, size)
  if v == nil then return "|cff777777?|r" end
  return ns.Money(v, size or 11)
end

local function HideCompare()
  for _, t in ipairs(GameTooltip.shoppingTooltips or {}) do t:Hide() end
  for _, n in ipairs({ "ShoppingTooltip1", "ShoppingTooltip2", "ShoppingTooltip3" }) do
    local t = _G[n]
    if t and t:GetOwner() == GameTooltip then t:Hide() end
  end
end

-- Подсказка строки: стандартная подсказка рецепта (как в сумках - с данными
-- других аддонов), а внизу коротко расчёт AuctionPulse
local function RowTooltip(self, owner)
  local d = self.d
  if not d then return end
  GameTooltip:SetOwner(owner or self, "ANCHOR_RIGHT")
  -- без окна сравнения «Используется» с надетой вещью
  if GameTooltip.supportsItemComparison ~= nil then
    self.savedCompare = GameTooltip.supportsItemComparison
    GameTooltip.supportsItemComparison = false
  end
  local _, link = S(GII, d.item)
  local ok = false
  if link then ok = pcall(GameTooltip.SetHyperlink, GameTooltip, link) end
  if not ok then ok = pcall(GameTooltip.SetItemByID, GameTooltip, d.item) end
  if not ok then GameTooltip:SetText(d.name, 1, 0.82, 0) end

  GameTooltip:AddLine(" ")
  GameTooltip:AddLine(T("AuctionPulse - выгодные рецепты"), 1, 0.82, 0)
  if d.known then GameTooltip:AddLine(T("Этот персонаж уже знает рецепт"), 0.3, 1, 0.3) end
  GameTooltip:AddDoubleLine(T("Реагенты на один крафт:"), MoneyOr(d.cost), 0.8, 0.8, 0.8, 1, 1, 1)
  if d.costHist then
    local hist = {}
    for _, p in ipairs(d.parts or {}) do
      if p.hist then hist[#hist + 1] = S(GII, p.id) or ("#" .. p.id) end
    end
    GameTooltip:AddLine("* " .. T("Сейчас нет на аукционе, цена по прошлым данным: ") .. table.concat(hist, ", "), 1, 0.6, 0.25, true)
  end
  local miss = {}
  for _, p in ipairs(d.parts or {}) do
    if not p.unit then miss[#miss + 1] = S(GII, p.id) or ("#" .. p.id) end
  end
  if #miss > 0 then
    GameTooltip:AddLine(T("Нет цены: ") .. table.concat(miss, ", "), 1, 0.4, 0.3, true)
  end
  if d.r.o then
    local sellText = d.sell and (ns.Money(d.sell, 11) .. (d.q > 1 and (" |cff888888(" .. d.q .. " x " .. ns.Money(d.sellUnit, 10) .. ")|r") or ""))
      or ("|cffff6040" .. T("нет цены") .. "|r")
    GameTooltip:AddDoubleLine(T("Продажа на аукционе:"), sellText, 0.8, 0.8, 0.8, 1, 1, 1)
    if d.sellHist then
      GameTooltip:AddLine("* " .. T("Таких вещей сейчас на аукционе нет - конкурентов нет, цена по прошлым данным"), 1, 0.6, 0.25, true)
    end
    if d.onah then
      GameTooltip:AddDoubleLine(T("Таких вещей уже на аукционе:"), d.onah .. (d.onahCap and "+" or ""), 0.8, 0.8, 0.8, 1, 1, 1)
    end
  else
    GameTooltip:AddLine(T("Этот рецепт ничего не создаёт - продать результат нельзя"), 1, 0.5, 0.3, true)
  end
  if d.recipes then
    GameTooltip:AddDoubleLine(T("Таких рецептов выставлено:"), d.recipes .. (d.recipesCap and "+" or ""), 0.8, 0.8, 0.8, 1, 1, 1)
  end
  if d.profit then
    local good = d.profit > 0
    GameTooltip:AddDoubleLine(T("Прибыль с крафта:"), (good and "+" or "-") .. ns.Money(math.abs(d.profit), 12),
      1, 0.82, 0, good and 0.3 or 1, good and 1 or 0.4, good and 0.3 or 0.4)
    if d.payback then
      GameTooltip:AddDoubleLine(T("Рецепт окупится за:"), string.format(T("%d крафтов"), d.payback), 0.8, 0.8, 0.8, 1, 1, 1)
    end
  end
  GameTooltip:AddLine(T("Shift + клик - ссылка в чат, правый клик - список покупок в Auctionator"), 0.5, 0.5, 0.5, true)
  GameTooltip:Show()
  HideCompare()
end

local colsReady = false
local function LayoutRow(r)
  if not colsReady then return end
  for i, c in ipairs(COLS) do
    local fs = r.cells[i]
    fs:ClearAllPoints()
    if i == 1 then
      fs:SetPoint("LEFT", r, "LEFT", c.x + 32, 0)
      fs:SetWidth(c.cw - 54)
      if r.hit then r.hit:SetWidth(c.x + c.cw) end
      r.prof:ClearAllPoints()
      r.prof:SetPoint("RIGHT", r, "LEFT", c.x + c.cw - 4, 0)
    else
      fs:SetPoint("RIGHT", r, "LEFT", c.x + c.cw - 8, 0)
      fs:SetWidth(c.cw - 10)
    end
  end
end

local function CreateRow(i)
  local r = CreateFrame("Button", nil, list)
  r:SetHeight(ROW_H)
  r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  r.bg = r:CreateTexture(nil, "BACKGROUND")
  r.bg:SetAllPoints(r)
  r.hl = r:CreateTexture(nil, "HIGHLIGHT")
  r.hl:SetAllPoints(r)
  r.hl:SetColorTexture(1, 0.85, 0.4, 0.12)
  r.icon = r:CreateTexture(nil, "ARTWORK")
  r.icon:SetSize(ROW_H - 4, ROW_H - 4)
  r.icon:SetPoint("LEFT", r, "LEFT", 4, 0)
  r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  r.check = r:CreateTexture(nil, "OVERLAY")
  r.check:SetSize(14, 14)
  r.check:SetPoint("BOTTOMRIGHT", r.icon, "BOTTOMRIGHT", 4, -3)
  r.check:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
  r.cells = {}
  for c = 1, #COLS do
    local fs = r:CreateFontString(nil, "OVERLAY", c == 1 and "GameFontHighlight" or "GameFontHighlightSmall")
    fs:SetWordWrap(false)
    fs:SetJustifyH(c == 1 and "LEFT" or "RIGHT")
    r.cells[c] = fs
  end
  r.prof = r:CreateTexture(nil, "ARTWORK")
  r.prof:SetSize(14, 14)
  -- подсказка рецепта - только над иконкой и названием (первая колонка)
  local hit = CreateFrame("Button", nil, r)
  hit:SetPoint("TOPLEFT", r, "TOPLEFT", 0, 0)
  hit:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 0, 0)
  hit:SetWidth(200)
  hit:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  hit:SetScript("OnClick", function(_, button)
    local f = r:GetScript("OnClick")
    if f then f(r, button) end
  end)
  hit:SetScript("OnEnter", function()
    r:LockHighlight()
    RowTooltip(r, hit)
  end)
  hit:SetScript("OnLeave", function()
    r:UnlockHighlight()
    GameTooltip:Hide()
    if r.savedCompare ~= nil then
      GameTooltip.supportsItemComparison = r.savedCompare
      r.savedCompare = nil
    end
  end)
  r.hit = hit
  -- игра может показать сравнение снова (например, при нажатии Shift) - сразу прячем
  r:SetScript("OnUpdate", function(self)
    if GameTooltip:GetOwner() == hit and hit:IsMouseOver() then HideCompare() end
  end)
  r:SetScript("OnClick", function(self, button)
    local d = self.d
    if not d then return end
    if button == "RightButton" then
      ns.MakeShoppingList(d, 1)
    elseif IsShiftKeyDown() or IsControlKeyDown() then
      local _, link = S(GII, d.item)
      if link then pcall(HandleModifiedItemClick, link) end
    end
  end)
  rowsUI[i] = r
  LayoutRow(r)
  return r
end

local function Layout()
  local w = list:GetWidth() or 600
  local fixed = 0
  for _, c in ipairs(COLS) do fixed = fixed + c.w end
  local nameW = math.max(160, w - fixed)
  local x = 0
  for i, c in ipairs(COLS) do
    local cw = (c.w == 0) and nameW or c.w
    local b = headBtns[i]
    b:ClearAllPoints()
    b:SetPoint("LEFT", head, "LEFT", x, 0)
    b:SetWidth(cw)
    c.x, c.cw = x, cw
    x = x + cw
  end
  colsReady = true
  for _, r in ipairs(rowsUI) do LayoutRow(r) end
end

local function VisibleRows()
  return math.max(1, math.floor((list:GetHeight() or 200) / ROW_H))
end

local function UpdateScroll()
  local vis = VisibleRows()
  local max = math.max(0, #data - vis)
  if offset > max then offset = max end
  if offset < 0 then offset = 0 end
  if max <= 0 then thumb:Hide(); track:Hide(); return end
  track:Show()
  local h = list:GetHeight()
  local th = math.max(20, h * vis / #data)
  thumb:SetHeight(th)
  thumb:ClearAllPoints()
  thumb:SetPoint("TOPRIGHT", track, "TOPRIGHT", 0, -((h - th) * offset / max))
  thumb:Show()
end

local function DrawRows()
  local vis = VisibleRows()
  UpdateScroll()
  for i = 1, vis do
    local r = rowsUI[i] or CreateRow(i)
    local d = data[offset + i]
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -(i - 1) * ROW_H)
    r:SetPoint("TOPRIGHT", list, "TOPRIGHT", 0, -(i - 1) * ROW_H)
    if d then
      r.d = d
      local _, link, quality, _, _, _, _, _, _, icon = S(GII, d.item)
      local _, _, oq = S(GII, d.r.o or 0)
      r.icon:SetTexture(icon or (C_Item and C_Item.GetItemIconByID and S(C_Item.GetItemIconByID, d.item)) or CRAFT_ICON)
      if d.known then r.check:Show() else r.check:Hide() end
      local qr, qg, qb = ns.QColor(oq or quality or 1)
      r.cells[1]:SetText(d.name)
      r.cells[1]:SetTextColor(qr, qg, qb)
      r.prof:SetTexture(ns.SKILL_ICON[d.line] or CRAFT_ICON)
      local function Cnt(n, cap)
        if n == nil then return "|cff777777?|r" end
        return tostring(n) .. (cap and "+" or "")
      end
      r.cells[COL.price]:SetText(MoneyOr(d.price))
      r.cells[COL.recipes]:SetText(Cnt(d.recipes, d.recipesCap))
      local star = "|cffff9040*|r"
      r.cells[COL.cost]:SetText(MoneyOr(d.cost) .. ((d.cost and d.costHist) and star or ""))
      r.cells[COL.sell]:SetText(d.r.o and (MoneyOr(d.sell) .. ((d.sell and d.sellHist) and star or "")) or "|cff777777-|r")
      if not d.r.o then
        r.cells[COL.onah]:SetText("|cff777777-|r")
      elseif d.onah then
        local n = d.onah
        local col = (n <= 5 and "|cff40ff40") or (n <= 30 and "|cffffd100") or "|cffff8040"
        r.cells[COL.onah]:SetText(col .. n .. (d.onahCap and "+" or "") .. "|r")
      else
        r.cells[COL.onah]:SetText("|cff777777?|r")
      end
      if d.profit then
        local txt = ns.Money(math.abs(d.profit), 11)
        r.cells[COL.profit]:SetText(d.profit >= 0 and ("|cff40ff40+" .. txt .. "|r") or ("|cffff5050-" .. txt .. "|r"))
      else
        r.cells[COL.profit]:SetText("|cff777777?|r")
      end
      r.cells[COL.payback]:SetText(d.payback and string.format(T("%d кр."), d.payback) or "|cff777777-|r")
      if d.margin then
        local m = math.floor(d.margin + 0.5)
        r.cells[COL.margin]:SetText((m >= 0 and "|cff40ff40" or "|cffff5050") .. m .. "%|r")
      else
        r.cells[COL.margin]:SetText("|cff777777-|r")
      end
      r.bg:SetColorTexture(1, 1, 1, ((offset + i) % 2 == 0) and 0.035 or 0)
      r:Show()
    else
      r.d = nil
      r:Hide()
    end
  end
  for i = vis + 1, #rowsUI do rowsUI[i]:Hide() end
end

list:SetScript("OnMouseWheel", function(_, d)
  offset = offset - d * 3
  DrawRows()
end)
list:SetScript("OnSizeChanged", function() if cf:IsShown() then Layout(); DrawRows() end end)

------------------------------------------------------------------------
-- Данные и сортировка
------------------------------------------------------------------------
local function SortRows(rows)
  local k = DB.craftSort or "profit"
  local desc = DB.craftDesc
  if desc == nil then desc = true end
  table.sort(rows, function(a, b)
    local va, vb = a[k], b[k]
    if k == "name" then va, vb = ns.Lower(a.name or ""), ns.Lower(b.name or "") end
    if va == nil and vb == nil then return (a.name or "") < (b.name or "") end
    if va == nil then return false end
    if vb == nil then return true end
    if va == vb then return (a.name or "") < (b.name or "") end
    if desc then return va > vb end
    return va < vb
  end)
end

function ns.RenderCraft()
  ns.craftDirty = false
  if not DB or not cf:IsShown() then return end
  local all, unknown = ns.BuildCraftRows()
  local prof = DB.craftProf or 0
  local q = search:GetText() or ""
  q = (q ~= "") and ns.Lower(q) or nil
  data = {}
  for _, d in ipairs(all) do
    local ok = true
    if prof ~= 0 and d.line ~= prof then ok = false end
    if ok and DB.craftOnlyProfit and not (d.profit and d.profit > 0) then ok = false end
    if ok and DB.craftHideKnown and d.known then ok = false end
    if ok and q and not ns.Lower(d.name or ""):find(q, 1, true) then ok = false end
    if ok then data[#data + 1] = d end
  end
  SortRows(data)

  -- профессия на кнопке
  local profName = T("Все профессии")
  if prof ~= 0 then profName = ns.ProfName(prof) end
  profBtn:SetText(profName .. " |TInterface\\ChatFrame\\ChatFrameExpandArrow:12:12:0:-1|t")
  chkProfit:SetChecked(DB.craftOnlyProfit and true or false)
  chkKnown:SetChecked(DB.craftHideKnown and true or false)

  -- стрелка сортировки
  for _, b in ipairs(headBtns) do
    if b.col.k == (DB.craftSort or "profit") then
      b.arrow:Show()
      if DB.craftDesc == false then b.arrow:SetTexCoord(0, 0.5625, 1, 0) else b.arrow:SetTexCoord(0, 0.5625, 0, 1) end
      b.text:SetTextColor(1, 1, 1)
    else
      b.arrow:Hide()
      b.text:SetTextColor(1, 0.82, 0)
    end
  end

  -- кнопка скана
  if ns.CraftScanning() then
    -- прогресс прямо на кнопке; клик - остановить
    scanBtn:Enable()
    scanBtn:SetText(ns.craftScanShort or T("Сканирую..."))
  else
    scanBtn:SetText(T("Сканировать аукцион"))
    if ns.AHIsOpen() then scanBtn:Enable() else scanBtn:Disable() end
  end

  -- пусто
  local profs = ns.CraftProfessions()
  local src = ns.CraftSources()
  if #data > 0 then
    empty:Hide()
  else
    local text
    local profKnown = false
    for _, p in ipairs(profs) do if p.line == prof and p.n > 0 then profKnown = true end end
    if prof ~= 0 and not profKnown then
      text = string.format(T("Нет данных о рецептах: %s."), ns.ProfName(prof)) .. "\n\n|cffaaaaaa" ..
        T("Чтобы аддон узнал рецепты профессии, которой у вас нет:\n- кликните по ссылке на эту профессию в чате (её часто дают в канале торговли),\n- или откройте окно этой профессии у своего твинка,\n- или установите AtlasLoot - рецепты появятся сами после скана аукциона.") .. "|r"
    elseif #profs == 0 then
      text = T("База рецептов пока пуста.") .. "\n\n|cffaaaaaa" ..
        T("Откройте окно своей профессии (например, Кожевничество) -\nаддон запомнит все её рецепты, даже неизученные.\nПотом откройте это окно снова.") .. "|r"
    elseif not src.own and not src.atr and not src.mc then
      text = T("Нет цен аукциона.") .. "\n\n|cffaaaaaa" ..
        T("Откройте аукцион и нажмите «Сканировать аукцион»,\nили просканируйте его в Auctionator или Mastercraft.") .. "|r"
    elseif #all == 0 then
      text = T("На аукционе нет рецептов ваших профессий.") .. "\n\n|cffaaaaaa" ..
        T("Просканируйте аукцион ещё раз позже - рецепты появляются и исчезают.") .. "|r"
    else
      text = T("Ничего не найдено - попробуйте снять фильтры.")
    end
    empty:SetText(text)
    empty:Show()
  end

  -- подвал: источники цен и база рецептов
  local parts = {}
  if src.own then
    parts[#parts + 1] = string.format(T("свой скан %s"), ns.Clock(src.own))
    if time() - src.own > 12 * 3600 then
      parts[#parts] = parts[#parts] .. " |cffff9040(" .. T("устарел - просканируйте аукцион") .. ")|r"
    end
  else
    parts[#parts + 1] = "|cff888888" .. T("свой скан: нет") .. "|r"
  end
  parts[#parts + 1] = "Auctionator " .. (src.atr and "|TInterface\\RaidFrame\\ReadyCheck-Ready:12:12|t" or "|cff888888-|r")
  parts[#parts + 1] = "Mastercraft " .. (src.mc and "|TInterface\\RaidFrame\\ReadyCheck-Ready:12:12|t" or "|cff888888-|r")
  local status = ns.craftScanText and ("  |cffffd100" .. ns.craftScanText .. "|r") or ""
  local profit = 0
  for _, d in ipairs(all) do if d.profit and d.profit > 0 then profit = profit + 1 end end
  foot:SetText(T("Цены: ") .. table.concat(parts, "   |cff666666|||r   ") .. "    " ..
    string.format(T("Рецептов на аукционе: %d, выгодных: |cff40ff40%d|r"), #all, profit) .. status)

  local db = {}
  for _, p in ipairs(profs) do db[#db + 1] = p.name .. " " .. p.n end
  local miss = {}
  for line, n in pairs(unknown) do
    local nm = ns.ProfName(line)
    miss[#miss + 1] = nm .. " (" .. n .. ")"
  end
  local t2 = (#db > 0) and (T("В базе: ") .. table.concat(db, ", ")) or T("База рецептов пуста")
  if #miss > 0 then
    t2 = t2 .. "    |cffff9040" .. T("Не открывались: ") .. table.concat(miss, ", ") .. "|r"
  end
  foot2:SetText(t2 .. "    |cff666666" .. T("Прибыль - после комиссии аукциона 5%") .. ",  |cffff9040*|r " .. T("цена по прошлым данным") .. "|r")

  Layout()
  DrawRows()
end

-- Обновление раз в полсекунды, если что-то поменялось (подгрузка названий, скан)
local acc = 0
cf:SetScript("OnUpdate", function(_, el)
  acc = acc + el
  if acc < 0.5 then return end
  acc = 0
  if ns.craftDirty then ns.RenderCraft() end
end)

------------------------------------------------------------------------
-- Управление окном
------------------------------------------------------------------------
function ns.ToggleCraft(show)
  if not DB then return end
  if show == nil then show = not cf:IsShown() end
  if show then
    cf:Show()
    offset = 0
    ns.RenderCraft()
  else
    cf:Hide()
    menu:Hide()
  end
end

function ns.OnCraftScanDone()
  if not DB then return end
  local rows = ns.BuildCraftRows()
  local good = 0
  for _, d in ipairs(rows) do if d.profit and d.profit > 0 then good = good + 1 end end
  if DB.craftAutoOpen ~= false then ns.ToggleCraft(true) else ns.craftDirty = true end
  if ns.Toast then
    ns.Toast("summary", nil, {
      title = T("Скан аукциона завершён"),
      name = "AuctionPulse",
      icon = CRAFT_ICON,
      text = string.format(T("Выгодных рецептов: %d"), good),
      onClick = function() ns.ToggleCraft(true) end,
    })
  end
end

function ns.ResetCraftPos()
  if not DB then return end
  DB.craftPos = nil
  cf:ClearAllPoints()
  cf:SetPoint("CENTER")
end

function ns.InitCraftUI(db)
  DB = db
  cf:SetSize(math.max(DB.craftW or 1000, 900), DB.craftH or 520)
  cf:SetScale(DB.scale or 1)
  if DB.craftPos and DB.craftPos.x then
    cf:ClearAllPoints()
    cf:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", DB.craftPos.x, DB.craftPos.y)
  end
end

_G.AuctionPulse_ToggleCraft = function() ns.ToggleCraft() end
