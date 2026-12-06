-- AuctionPulse: окно "Банки персонажей" - содержимое банков и сумок всех ваших
-- персонажей, доступно в любом месте мира.
local ADDON, ns = ...
local T = ns.T
local DB
local S = ns.S
local GII = (C_Item and C_Item.GetItemInfo) or GetItemInfo

local TITLE_H, FOOT_H, LEFT_W, TOP_H = 30, 26, 170, 30
local CELL, GAP, CHAR_H = 37, 5, 34
local BD = {
  bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
  edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
  tile = true, tileSize = 16, edgeSize = 16,
  insets = { left = 4, right = 4, top = 4, bottom = 4 },
}
local BANK_ICON = "Interface\\Icons\\INV_Box_02"
ns.BANK_ICON = BANK_ICON

local function Tip(frame, title, text)
  frame:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(title, 1, 0.82, 0)
    if text then GameTooltip:AddLine(text, 0.85, 0.85, 0.85, true) end
    GameTooltip:Show()
  end)
  frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- Строчные буквы, включая русские (string.lower их не трогает)
local function Lower(s)
  s = s:lower()
  s = s:gsub("\208([\144-\159])", function(c) return "\208" .. string.char(c:byte() + 32) end)
  s = s:gsub("\208([\160-\175])", function(c) return "\209" .. string.char(c:byte() - 32) end)
  s = s:gsub("\208\129", "\209\145")
  return s
end

local function Ago(ts)
  if not ts then return T("никогда") end
  return ns.Clock(ts)
end

------------------------------------------------------------------------
-- Окно
------------------------------------------------------------------------
-- Рамка как у банка Blizzard (с портретом); если шаблона нет - простая рамка
local bf, styled
for _, tpl in ipairs({ "ButtonFrameTemplate", "PortraitFrameTemplate" }) do
  local ok, f = pcall(CreateFrame, "Frame", "AuctionPulseBankFrame", UIParent, tpl)
  if ok and f then bf, styled = f, true; break end
end
if not bf then
  bf = CreateFrame("Frame", "AuctionPulseBankFrame", UIParent, "BackdropTemplate")
  bf:SetBackdrop(BD)
end
ns.bankFrame = bf
-- отступ сверху до содержимого: под портретом или под нашим заголовком
local TOP = styled and 62 or (TITLE_H + 4)
bf:SetSize(620, 440)
bf:SetPoint("CENTER", UIParent, "CENTER", -120, 40)
bf:SetFrameStrata("MEDIUM")
bf:SetToplevel(true)
bf:SetClampedToScreen(true)
bf:SetMovable(true)
bf:SetResizable(true)
bf:EnableMouse(true)
bf:Hide()
table.insert(UISpecialFrames, "AuctionPulseBankFrame")
if bf.SetResizeBounds then
  bf:SetResizeBounds(460, 300, 1400, 1100)
elseif bf.SetMinResize then
  bf:SetMinResize(460, 300); bf:SetMaxResize(1400, 1100)
end

local function SavePos()
  local l, t = bf:GetLeft(), bf:GetTop()
  if not l or not t or not DB then return end
  DB.bankPos = { x = l, y = t }
  bf:ClearAllPoints()
  bf:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l, t)
end
local function DragStart() if not DB.locked then bf:StartMoving() end end
local function DragStop() bf:StopMovingOrSizing(); SavePos() end
bf:RegisterForDrag("LeftButton")
bf:SetScript("OnDragStart", DragStart)
bf:SetScript("OnDragStop", DragStop)

local TITLE = T("Банки персонажей")
local toAuc, subtitle

if styled then
  -- заголовок, портрет и крестик - от шаблона Blizzard
  if bf.SetTitle then pcall(bf.SetTitle, bf, TITLE)
  else
    local tt = bf.TitleText or (bf.TitleContainer and bf.TitleContainer.TitleText) or _G["AuctionPulseBankFrameTitleText"]
    if tt then tt:SetText(TITLE) end
  end
  local ok = bf.SetPortraitToUnit and pcall(bf.SetPortraitToUnit, bf, "player")
  if not ok then
    local por = bf.portrait or bf.Portrait or (bf.PortraitContainer and bf.PortraitContainer.portrait)
      or _G["AuctionPulseBankFramePortrait"]
    if por and SetPortraitTexture then pcall(SetPortraitTexture, por, "player") end
  end
  local cb = bf.CloseButton or _G["AuctionPulseBankFrameCloseButton"]
  if cb then cb:SetScript("OnClick", function() ns.ToggleBanks(false) end) end
  if bf.Inset then bf.Inset:Hide() end

  subtitle = bf:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  subtitle:SetPoint("TOPLEFT", bf, "TOPLEFT", 64, -34)
  subtitle:SetJustifyH("LEFT")
  subtitle:SetWordWrap(false)

  toAuc = CreateFrame("Button", nil, bf)
  toAuc:SetSize(22, 22)
  toAuc:SetPoint("TOPRIGHT", bf, "TOPRIGHT", -10, -31)
else
  local bar = CreateFrame("Frame", nil, bf)
  bar:SetPoint("TOPLEFT", bf, "TOPLEFT", 4, -4)
  bar:SetPoint("TOPRIGHT", bf, "TOPRIGHT", -4, -4)
  bar:SetHeight(TITLE_H - 4)
  bar:EnableMouse(true)
  bar:RegisterForDrag("LeftButton")
  bar:SetScript("OnDragStart", DragStart)
  bar:SetScript("OnDragStop", DragStop)
  local barBg = bar:CreateTexture(nil, "BACKGROUND")
  barBg:SetAllPoints(bar)
  barBg:SetColorTexture(0.3, 0.22, 0.06, 0.45)
  local logo = bar:CreateTexture(nil, "ARTWORK")
  logo:SetSize(18, 18)
  logo:SetPoint("LEFT", bar, "LEFT", 5, 0)
  logo:SetTexture(BANK_ICON)
  logo:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  local title = bar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("LEFT", logo, "RIGHT", 6, 0)
  title:SetText(TITLE)
  local close = CreateFrame("Button", nil, bar, "UIPanelCloseButton")
  close:SetSize(24, 24)
  close:SetPoint("RIGHT", bar, "RIGHT", 2, 0)
  close:SetScript("OnClick", function() ns.ToggleBanks(false) end)
  toAuc = CreateFrame("Button", nil, bar)
  toAuc:SetSize(16, 16)
  toAuc:SetPoint("RIGHT", close, "LEFT", -4, 0)
  subtitle = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  subtitle:SetPoint("LEFT", title, "RIGHT", 10, 0)
  subtitle:SetPoint("RIGHT", toAuc, "LEFT", -8, 0)
  subtitle:SetJustifyH("LEFT")
  subtitle:SetWordWrap(false)
end
toAuc:SetNormalTexture("Interface\\Icons\\INV_Misc_Coin_02")
toAuc:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
toAuc:SetScript("OnClick", function() ns.ShowMain() end)
Tip(toAuc, T("Мои аукционы"), T("Открыть / закрыть окно ваших лотов."))

------------------------------------------------------------------------
-- Левая колонка: персонажи
------------------------------------------------------------------------
local left = CreateFrame("Frame", nil, bf)
left:SetPoint("TOPLEFT", bf, "TOPLEFT", styled and 10 or 8, -TOP)
left:SetPoint("BOTTOMLEFT", bf, "BOTTOMLEFT", 8, FOOT_H + 8)
left:SetWidth(LEFT_W)
-- Вдавленная панель, как в окнах Blizzard
local function Inset(target)
  local ok, f = pcall(CreateFrame, "Frame", nil, bf, "InsetFrameTemplate")
  if not ok or not f then return nil end
  f:SetPoint("TOPLEFT", target, "TOPLEFT", -3, 3)
  f:SetPoint("BOTTOMRIGHT", target, "BOTTOMRIGHT", 3, -3)
  f:SetFrameLevel(math.max(1, bf:GetFrameLevel() + 1))
  return f
end
local leftInset = styled and Inset(left)
if not leftInset then
  local leftBg = left:CreateTexture(nil, "BACKGROUND")
  leftBg:SetAllPoints(left)
  leftBg:SetColorTexture(0, 0, 0, 0.25)
  local sep = bf:CreateTexture(nil, "ARTWORK")
  sep:SetWidth(1)
  sep:SetPoint("TOPLEFT", left, "TOPRIGHT", 3, 0)
  sep:SetPoint("BOTTOMLEFT", left, "BOTTOMRIGHT", 3, 0)
  sep:SetColorTexture(0.9, 0.7, 0.25, 0.35)
end

local lscroll = CreateFrame("ScrollFrame", nil, left)
lscroll:SetAllPoints(left)
local lchild = CreateFrame("Frame", nil, lscroll)
lchild:SetSize(LEFT_W, 10)
lscroll:SetScrollChild(lchild)
lscroll:EnableMouseWheel(true)
lscroll:SetScript("OnMouseWheel", function(self, d)
  local max = math.max(0, lchild:GetHeight() - self:GetHeight())
  self:SetVerticalScroll(math.min(max, math.max(0, self:GetVerticalScroll() - d * CHAR_H)))
end)

local charBtns = {}

local function CharTooltip(self)
  local e = self.data
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  if e.key == "*" then
    GameTooltip:SetText(T("Все персонажи"), 1, 0.82, 0)
    GameTooltip:AddLine(T("Всё, что лежит у всех ваших персонажей вместе."), 0.85, 0.85, 0.85, true)
  elseif e.key == "warband" then
    GameTooltip:SetText(T("Банк отряда"), 0.4, 0.8, 1)
    local w = ns.BankWarband()
    if w then
      GameTooltip:AddDoubleLine(T("Занято ячеек:"), w.used .. " / " .. w.total, 0.8, 0.8, 0.8, 1, 1, 1)
      GameTooltip:AddDoubleLine(T("Обновлено:"), Ago(w.at), 0.8, 0.8, 0.8, 1, 1, 1)
    end
  else
    local ch = e.ch
    GameTooltip:SetText(ns.ColoredName(ch))
    GameTooltip:AddLine((ch.realm or "") .. (ch.level and ("  -  " .. ch.level .. T(" ур.")) or ""), 0.7, 0.7, 0.7)
    if ch.money then GameTooltip:AddDoubleLine(T("Золото:"), ns.Money(ch.money), 0.8, 0.8, 0.8, 1, 1, 1) end
    if ch.bank then
      GameTooltip:AddDoubleLine(T("Банк, занято ячеек:"), ch.bank.used .. " / " .. ch.bank.total, 0.8, 0.8, 0.8, 1, 1, 1)
      GameTooltip:AddDoubleLine(T("Банк обновлён:"), Ago(ch.bank.at), 0.8, 0.8, 0.8, 1, 1, 1)
    else
      GameTooltip:AddLine(T("Банк ещё не просмотрен: зайдите этим персонажем и откройте банк."), 1, 0.5, 0.3, true)
    end
    if ch.bags then
      GameTooltip:AddDoubleLine(T("Сумки, занято:"), ch.bags.used .. " / " .. ch.bags.total, 0.8, 0.8, 0.8, 1, 1, 1)
    end
    if e.key ~= ns.MyBankKey() then
      GameTooltip:AddLine(" ")
      GameTooltip:AddLine(T("Shift + правый клик - забыть персонажа (если удалён)"), 0.5, 0.5, 0.5, true)
    end
  end
  GameTooltip:Show()
end

local function CreateCharBtn()
  local b = CreateFrame("Button", nil, lchild)
  b:SetHeight(CHAR_H - 2)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b.sel = b:CreateTexture(nil, "BACKGROUND")
  b.sel:SetAllPoints(b)
  b.sel:SetColorTexture(1, 0.82, 0.2, 0.18)
  b.hl = b:CreateTexture(nil, "HIGHLIGHT")
  b.hl:SetAllPoints(b)
  b.hl:SetColorTexture(1, 0.85, 0.4, 0.08)
  b.name = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  b.name:SetPoint("TOPLEFT", b, "TOPLEFT", 6, -3)
  b.name:SetPoint("RIGHT", b, "RIGHT", -4, 0)
  b.name:SetJustifyH("LEFT")
  b.name:SetWordWrap(false)
  b.sub = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  b.sub:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 6, 3)
  b.sub:SetPoint("RIGHT", b, "RIGHT", -4, 0)
  b.sub:SetJustifyH("LEFT")
  b.sub:SetWordWrap(false)
  b:SetScript("OnEnter", CharTooltip)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  b:SetScript("OnClick", function(self, button)
    local key = self.data.key
    if button == "RightButton" and IsShiftKeyDown() then
      if key ~= "*" and key ~= "warband" and ns.ForgetChar(key) then
        GameTooltip:Hide()
        if DB.bankSel == key then DB.bankSel = "*" end
        ns.Print(T("персонаж ") .. key .. T(" забыт"))
        ns.RenderBanks()
      end
      return
    end
    DB.bankSel = key
    ns.RenderBanks()
  end)
  return b
end

------------------------------------------------------------------------
-- Правая часть: поиск, режим, сетка предметов
------------------------------------------------------------------------
local right = CreateFrame("Frame", nil, bf)
right:SetPoint("TOPLEFT", left, "TOPRIGHT", 10, 0)
right:SetPoint("BOTTOMRIGHT", bf, "BOTTOMRIGHT", -8, FOOT_H + 8)

if styled then Inset(right) end

-- Поиск: поле поиска Blizzard, как в банке и сумках
local search, searchHint
do
  local ok, sb = pcall(CreateFrame, "EditBox", "AuctionPulseBankSearch", bf, "SearchBoxTemplate")
  if ok and sb then
    search = sb
    local ins = sb.Instructions or _G["AuctionPulseBankSearchInstructions"]
    if ins then ins:SetText(T("Поиск предмета")) end
  else
    search = CreateFrame("EditBox", "AuctionPulseBankSearch", bf, "InputBoxTemplate")
    searchHint = search:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    searchHint:SetPoint("LEFT", search, "LEFT", 2, 0)
    searchHint:SetText(T("Поиск предмета..."))
    search:HookScript("OnEditFocusGained", function() searchHint:Hide() end)
    search:HookScript("OnEditFocusLost", function(self) if self:GetText() == "" then searchHint:Show() end end)
  end
end
search:SetSize(170, 20)
if styled then
  search:SetPoint("RIGHT", toAuc, "LEFT", -8, 0)
else
  search:SetPoint("TOPLEFT", right, "TOPLEFT", 8, -4)
end
search:SetAutoFocus(false)
search:SetMaxLetters(60)
search:HookScript("OnEscapePressed", function(self) self:SetText(""); self:ClearFocus() end)
search:HookScript("OnEnterPressed", function(self) self:ClearFocus() end)
search:HookScript("OnTextChanged", function(self)
  if searchHint then
    if self:GetText() ~= "" then searchHint:Hide() elseif not self:HasFocus() then searchHint:Show() end
  end
  ns.RenderBanks()
end)
if styled and subtitle then subtitle:SetPoint("RIGHT", search, "LEFT", -10, 0) end

local MODES = {
  { key = "bank", label = T("Банк"),  tip = T("Только то, что лежит в банке.") },
  { key = "bags", label = T("Сумки"), tip = T("Только то, что в сумках персонажа.") },
  { key = "all",  label = T("Всё"),   tip = T("Сумки и банк персонажа.") },
}

-- Вкладки снизу окна, как «Банк / Реагенты» у Blizzard; без шаблона - кнопки сверху
local tabs, modeBtns = {}, {}
if styled then
  for i, m in ipairs(MODES) do
    local t
    for _, tpl in ipairs({ "PanelTabButtonTemplate", "CharacterFrameTabButtonTemplate" }) do
      local ok, f = pcall(CreateFrame, "Button", "AuctionPulseBankFrameTab" .. i, bf, tpl)
      if ok and f then t = f; t.tpl = tpl; break end
    end
    if not t then tabs = {}; break end
    t:SetID(i)
    t:SetText(m.label)
    t.key = m.key
    if i == 1 then
      t:SetPoint("TOPLEFT", bf, "BOTTOMLEFT", 11, 2)
    else
      t:SetPoint("LEFT", tabs[i - 1], "RIGHT", t.tpl == "PanelTabButtonTemplate" and 3 or -15, 0)
    end
    t:SetScript("OnClick", function(self)
      DB.bankMode = self.key
      if PlaySound and SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_TAB then pcall(PlaySound, SOUNDKIT.IG_CHARACTER_INFO_TAB) end
      ns.RenderBanks()
    end)
    if PanelTemplates_TabResize then pcall(PanelTemplates_TabResize, t, 0) end
    tabs[i] = t
  end
  if #tabs == #MODES then
    bf.Tabs = tabs
    bf.numTabs = #tabs
    if PanelTemplates_SetNumTabs then pcall(PanelTemplates_SetNumTabs, bf, #tabs) end
  end
end
local useTabs = #tabs == #MODES
if not useTabs then
  for _, t in ipairs(tabs) do t:Hide() end
  local prev
  for i = #MODES, 1, -1 do
    local m = MODES[i]
    local b = CreateFrame("Button", nil, right, "UIPanelButtonTemplate")
    b:SetSize(62, 20)
    if prev then b:SetPoint("RIGHT", prev, "LEFT", -2, 0) else b:SetPoint("TOPRIGHT", right, "TOPRIGHT", -4, -4) end
    b:SetText(m.label)
    b.key = m.key
    b:SetScript("OnClick", function() DB.bankMode = m.key; ns.RenderBanks() end)
    Tip(b, m.label, m.tip)
    modeBtns[m.key] = b
    prev = b
  end
end
-- верхняя строка с кнопками нужна только без вкладок
local GTOP = (useTabs or styled) and 4 or TOP_H
if styled and not useTabs then
  -- кнопки режимов встают в строку под заголовком, сетка начинается ниже
  GTOP = TOP_H
end

local function ShowMode(mode, warband)
  if useTabs then
    for i, m in ipairs(MODES) do
      if m.key == mode then
        if PanelTemplates_SetTab then pcall(PanelTemplates_SetTab, bf, i) end
      end
      if warband and m.key ~= "bank" then
        if PanelTemplates_DisableTab then pcall(PanelTemplates_DisableTab, bf, i) end
      else
        if PanelTemplates_EnableTab then pcall(PanelTemplates_EnableTab, bf, i) end
      end
    end
    -- PanelTemplates_EnableTab снимает выделение - выделяем выбранную ещё раз
    for i, m in ipairs(MODES) do
      if m.key == mode and PanelTemplates_SelectTab then pcall(PanelTemplates_SelectTab, tabs[i]) end
    end
  else
    for k, b in pairs(modeBtns) do
      if k == mode then b:LockHighlight() else b:UnlockHighlight() end
      if warband and k ~= "bank" then b:Disable() else b:Enable() end
    end
  end
end

local gscroll = CreateFrame("ScrollFrame", nil, right)
gscroll:SetPoint("TOPLEFT", right, "TOPLEFT", 4, -GTOP)
gscroll:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", -8, 0)
local gchild = CreateFrame("Frame", nil, gscroll)
gchild:SetSize(300, 10)
gscroll:SetScrollChild(gchild)

local track = right:CreateTexture(nil, "ARTWORK")
track:SetWidth(4)
track:SetPoint("TOPRIGHT", right, "TOPRIGHT", 0, -GTOP)
track:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", 0, 0)
track:SetColorTexture(1, 1, 1, 0.06)
local thumb = right:CreateTexture(nil, "OVERLAY")
thumb:SetWidth(4)
thumb:SetColorTexture(0.9, 0.7, 0.25, 0.7)

local function UpdateScrollbar()
  local viewH, fullH = gscroll:GetHeight() or 0, gchild:GetHeight() or 0
  local max = math.max(0, fullH - viewH)
  local cur = gscroll:GetVerticalScroll() or 0
  if cur > max then gscroll:SetVerticalScroll(max); cur = max end
  if max <= 0 or viewH <= 0 then thumb:Hide(); track:Hide(); return end
  track:Show()
  local th = math.max(20, viewH * viewH / fullH)
  thumb:SetHeight(th)
  thumb:ClearAllPoints()
  thumb:SetPoint("TOPRIGHT", track, "TOPRIGHT", 0, -((viewH - th) * cur / max))
  thumb:Show()
end

gscroll:EnableMouseWheel(true)
gscroll:SetScript("OnMouseWheel", function(self, d)
  local max = math.max(0, gchild:GetHeight() - self:GetHeight())
  self:SetVerticalScroll(math.min(max, math.max(0, self:GetVerticalScroll() - d * (CELL + GAP) * 2)))
  UpdateScrollbar()
end)

local empty = gscroll:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
empty:SetPoint("TOPLEFT", gscroll, "TOPLEFT", 10, -40)
empty:SetPoint("TOPRIGHT", gscroll, "TOPRIGHT", -10, -40)
empty:SetJustifyH("CENTER")

-- Подвал
local footLine = bf:CreateTexture(nil, "ARTWORK")
footLine:SetHeight(1)
footLine:SetPoint("BOTTOMLEFT", bf, "BOTTOMLEFT", 8, FOOT_H + 4)
footLine:SetPoint("BOTTOMRIGHT", bf, "BOTTOMRIGHT", -8, FOOT_H + 4)
footLine:SetColorTexture(0.9, 0.7, 0.25, 0.35)
local foot = bf:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
foot:SetPoint("BOTTOMLEFT", bf, "BOTTOMLEFT", 10, 12)
foot:SetPoint("RIGHT", bf, "RIGHT", -26, 0)
foot:SetJustifyH("LEFT")
foot:SetWordWrap(false)

local grip = CreateFrame("Button", nil, bf)
grip:SetSize(16, 16)
grip:SetPoint("BOTTOMRIGHT", bf, "BOTTOMRIGHT", -4, 4)
grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
ns.ResizeGrip(grip, bf, 460, 300, 1400, 1100,
  function() return not DB.locked end,
  function()
    DB.bankW, DB.bankH = bf:GetWidth(), bf:GetHeight()
    SavePos()
    ns.RenderBanks()
  end, 620, 440)
bf:HookScript("OnShow", function() ns.FitToScreen(bf) end)

------------------------------------------------------------------------
-- Ячейки предметов
------------------------------------------------------------------------
local cells, secHeads = {}, {}

local function CellTooltip(self)
  local it = self.item
  if not it then return end
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  -- подсказка с разбивкой по персонажам показывается всегда, даже если
  -- в настройках она выключена для обычных предметов
  GameTooltip.apForce = true
  local ok = false
  if it.l and it.l:find("item:") then ok = pcall(GameTooltip.SetHyperlink, GameTooltip, it.l) end
  if not ok then ok = pcall(GameTooltip.SetItemByID, GameTooltip, it.id) end
  GameTooltip.apForce = nil
  if not ok then
    GameTooltip:SetText(it.name or (T("Предмет #") .. it.id), 1, 1, 1)
    ns.AddOwnerLines(GameTooltip, it.id)
  end
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine(T("Shift + клик - ссылка в чат"), 0.5, 0.5, 0.5)
  GameTooltip:Show()
end

-- Ячейка как в сумках и банке Blizzard (шаблон ItemButton), иначе своя похожая
local cellN = 0
local function CreateCell()
  cellN = cellN + 1
  local name = "AuctionPulseBankCell" .. cellN
  local ok, c = pcall(CreateFrame, "ItemButton", name, gchild)
  if not ok or not c then ok, c = pcall(CreateFrame, "Button", name, gchild, "ItemButtonTemplate") end
  if ok and c then
    c.tpl = true
    c.cnt = c.Count or _G[name .. "Count"]
    c.iconTex = c.icon or c.Icon or _G[name .. "IconTexture"]
  else
    c = CreateFrame("Button", name, gchild)
    c.iconTex = c:CreateTexture(nil, "ARTWORK")
    c.iconTex:SetPoint("TOPLEFT", c, "TOPLEFT", 1, -1)
    c.iconTex:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -1, 1)
    c.qb = c:CreateTexture(nil, "OVERLAY")
    c.qb:SetAllPoints(c.iconTex)
    c.qb:SetTexture("Interface\\Common\\WhiteIconFrame")
    c.cnt = c:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    c.cnt:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -3, 3)
    c:SetNormalTexture("Interface\\Buttons\\UI-Quickslot2")
    local nt = c:GetNormalTexture()
    if nt then
      nt:ClearAllPoints()
      nt:SetPoint("TOPLEFT", c, "TOPLEFT", -15, 15)
      nt:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", 15, -15)
    end
    c:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    c:SetPushedTexture("Interface\\Buttons\\UI-Quickslot-Depress")
  end
  c:SetSize(CELL, CELL)
  -- фон пустой ячейки, как в банке
  c.slotBg = c:CreateTexture(nil, "BACKGROUND", nil, -8)
  c.slotBg:SetPoint("TOPLEFT", c, "TOPLEFT", -1, 1)
  c.slotBg:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", 1, -1)
  c.slotBg:SetTexture("Interface\\PaperDoll\\UI-Backpack-EmptySlot")
  if c.RegisterForClicks then c:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
  c:SetScript("OnEnter", CellTooltip)
  c:SetScript("OnLeave", function() GameTooltip:Hide() end)
  c:SetScript("OnClick", function(self)
    if self.item and self.item.l and (IsShiftKeyDown() or IsControlKeyDown()) then
      pcall(HandleModifiedItemClick, self.item.l)
    end
  end)
  return c
end

local function FillCell(c, it, text)
  local tex = it.i or "Interface\\Icons\\INV_Misc_QuestionMark"
  if c.tpl and SetItemButtonTexture then
    pcall(SetItemButtonTexture, c, tex)
  elseif c.iconTex then
    c.iconTex:SetTexture(tex)
  end
  if c.cnt then
    c.cnt:SetText(text or "")
    if text then c.cnt:Show() else c.cnt:Hide() end
  end
  if c.tpl and SetItemButtonQuality then
    pcall(SetItemButtonQuality, c, it.q, it.l)
  elseif c.tpl and c.IconBorder then
    if it.q and it.q >= 2 then
      local r, g, b = ns.QColor(it.q)
      c.IconBorder:SetVertexColor(r, g, b); c.IconBorder:Show()
    else
      c.IconBorder:Hide()
    end
  elseif c.qb then
    if it.q and it.q >= 2 then
      local r, g, b = ns.QColor(it.q)
      c.qb:SetVertexColor(r, g, b); c.qb:Show()
    else
      c.qb:Hide()
    end
  end
end

local function ShortCount(n)
  if n >= 100000 then return math.floor(n / 1000) .. T("к") end
  if n >= 10000 then return string.format(T("%.1fк"), n / 1000) end
  return tostring(n)
end

------------------------------------------------------------------------
-- Отрисовка
------------------------------------------------------------------------
local function SortedChars()
  local list, myRealm = {}, GetRealmName()
  for key, ch in pairs(ns.BankChars()) do list[#list + 1] = { key = key, ch = ch } end
  local mine = ns.MyBankKey()
  table.sort(list, function(a, b)
    if a.key == mine then return true end
    if b.key == mine then return false end
    local ra, rb = (a.ch.realm == myRealm) and 0 or 1, (b.ch.realm == myRealm) and 0 or 1
    if ra ~= rb then return ra < rb end
    if (a.ch.realm or "") ~= (b.ch.realm or "") then return (a.ch.realm or "") < (b.ch.realm or "") end
    return (a.ch.name or "") < (b.ch.name or "")
  end)
  return list
end

local function Collect(sel, mode)
  local agg = {}
  local function AddLoc(loc)
    if not loc or not loc.items then return end
    for id, it in pairs(loc.items) do
      local a = agg[id]
      if a then
        a.c = a.c + it.c
      else
        agg[id] = { id = id, c = it.c, l = it.l, i = it.i, q = it.q }
      end
    end
  end
  local function AddChar(ch)
    if not ch then return end
    if mode ~= "bags" then AddLoc(ch.bank) end
    if mode ~= "bank" then AddLoc(ch.bags) end
  end
  local chars = ns.BankChars()
  if sel == "*" then
    for _, ch in pairs(chars) do AddChar(ch) end
    if mode ~= "bags" then AddLoc(ns.BankWarband()) end
  elseif sel == "warband" then
    AddLoc(ns.BankWarband())
  else
    AddChar(chars[sel])
  end
  return agg
end

local function RenderChars(entries)
  local y = 0
  for i, e in ipairs(entries) do
    local b = charBtns[i] or CreateCharBtn()
    charBtns[i] = b
    b.data = e
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", lchild, "TOPLEFT", 0, -y)
    b:SetPoint("TOPRIGHT", lchild, "TOPRIGHT", 0, -y)
    if e.key == "*" then
      b.name:SetText(T("Все персонажи"))
      b.name:SetTextColor(1, 0.82, 0)
      b.sub:SetText(T("банки и сумки всех вместе"))
    elseif e.key == "warband" then
      b.name:SetText(T("Банк отряда"))
      b.name:SetTextColor(0.4, 0.8, 1)
      b.sub:SetText(T("обновлён ") .. Ago(e.w and e.w.at))
    else
      local ch = e.ch
      b.name:SetText(ns.ColoredName(ch) .. (e.key == ns.MyBankKey() and T(" |cffaaaaaa(вы)|r") or ""))
      b.name:SetTextColor(1, 1, 1)
      local s = ch.realm or ""
      if not ch.bank then s = T("|cffff8040банк не открывался|r") end
      b.sub:SetText(s)
    end
    if DB.bankSel == e.key then b.sel:Show() else b.sel:Hide() end
    b:Show()
    y = y + CHAR_H
  end
  for i = #entries + 1, #charBtns do charBtns[i]:Hide() end
  lchild:SetHeight(math.max(1, y))
  lchild:SetWidth(LEFT_W)
end

function ns.RenderBanks()
  if not DB then return end
  ns.bankDirty = false
  if not bf:IsShown() then return end

  -- список персонажей
  local entries = { { key = "*" } }
  for _, x in ipairs(SortedChars()) do entries[#entries + 1] = x end
  local w = ns.BankWarband()
  if w then entries[#entries + 1] = { key = "warband", w = w } end
  local chars = ns.BankChars()
  local sel = DB.bankSel or "*"
  if sel ~= "*" and not (sel == "warband" and w) and not chars[sel] then sel = "*" end
  DB.bankSel = sel
  RenderChars(entries)

  local mode = DB.bankMode or "bank"
  if sel == "warband" then mode = "bank" end
  ShowMode(mode, sel == "warband")

  -- предметы (для одного персонажа в режиме «Всё» - два раздела: сумки и банк)
  local q = search:GetText() or ""
  q = (q ~= "") and Lower(q) or nil
  local secs
  if mode == "all" and sel ~= "*" and sel ~= "warband" then
    local ch = chars[sel]
    secs = {
      { title = T("Сумки"), agg = Collect(sel, "bags"), none = not ch.bags and T("ещё не просмотрены") },
      { title = T("Банк"), agg = Collect(sel, "bank"),
        none = not ch.bank and T("ещё не просмотрен - откройте банк этим персонажем") },
    }
  else
    secs = { { agg = Collect(sel, mode) } }
  end

  local width = gscroll:GetWidth() or 300
  if width < CELL then width = 300 end
  local cols = math.max(1, math.floor((width + GAP) / (CELL + GAP)))
  local kinds, total, shownCount, ci, hi, y = 0, 0, 0, 0, 0, 0
  for _, sec in ipairs(secs) do
    local list, sk, st = {}, 0, 0
    for id, it in pairs(sec.agg) do
      local name, _, quality, _, _, _, _, _, _, icon = S(GII, it.l or id)
      it.name = name or (it.l and ns.NameFromLink(it.l))
      it.i = it.i or icon
      if it.q == nil then it.q = quality end
      if not it.i then it.i = S(C_Item and C_Item.GetItemIconByID, id) or S(GetItemIcon, id) end
      sk = sk + 1
      st = st + it.c
      if not q or (it.name and Lower(it.name):find(q, 1, true)) then list[#list + 1] = it end
    end
    kinds, total = kinds + sk, total + st
    table.sort(list, function(a, b)
      local qa, qb = a.q or 1, b.q or 1
      if qa ~= qb then return qa > qb end
      if (a.name or "") ~= (b.name or "") then return (a.name or "") < (b.name or "") end
      return a.id < b.id
    end)
    if sec.title then
      hi = hi + 1
      local h = secHeads[hi]
      if not h then
        h = gchild:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        h:SetJustifyH("LEFT")
        secHeads[hi] = h
      end
      h:ClearAllPoints()
      h:SetPoint("TOPLEFT", gchild, "TOPLEFT", 2, -y - 2)
      local info = sec.none and (" |cffff8040" .. sec.none .. "|r") or (" |cffaaaaaa" .. st .. T(" шт.|r"))
      h:SetText(sec.title .. info)
      h:Show()
      y = y + 22
    end
    for i, it in ipairs(list) do
      ci = ci + 1
      local c = cells[ci] or CreateCell()
      cells[ci] = c
      c.item = it
      local col, row = (i - 1) % cols, math.floor((i - 1) / cols)
      c:ClearAllPoints()
      c:SetPoint("TOPLEFT", gchild, "TOPLEFT", col * (CELL + GAP), -(y + row * (CELL + GAP)))
      FillCell(c, it, it.c > 1 and ShortCount(it.c) or nil)
      c:Show()
    end
    shownCount = shownCount + #list
    y = y + math.ceil(#list / cols) * (CELL + GAP) + (sec.title and 8 or 0)
  end
  for i = ci + 1, #cells do cells[i]:Hide(); cells[i].item = nil end
  for i = hi + 1, #secHeads do secHeads[i]:Hide() end
  gchild:SetWidth(width)
  gchild:SetHeight(math.max(1, y))

  -- пусто
  if shownCount > 0 or #secs > 1 and not q then
    empty:Hide()
  else
    local text
    if q then
      text = T("Ничего не найдено по запросу «") .. search:GetText() .. "»"
    elseif sel ~= "*" and sel ~= "warband" and mode ~= "bags" and not chars[sel].bank then
      text = T("Банк этого персонажа ещё не просмотрен.\n\n|cffaaaaaaЗайдите им в игру и один раз откройте банк -\nпосле этого его содержимое будет видно отсюда\nс любого персонажа и в любом месте мира.|r")
    else
      text = T("Здесь пусто.\n\n|cffaaaaaaБанк запоминается, когда персонаж открывает его.\nСумки запоминаются сами при входе в игру.|r")
    end
    empty:SetText(text)
    empty:Show()
  end

  -- заголовок и подвал
  local modeName = (mode == "bank" and T("банк")) or (mode == "bags" and T("сумки")) or T("банк и сумки")
  if sel == "*" then
    subtitle:SetText(T("|cffaaaaaaвсе персонажи - ") .. modeName .. "|r")
    local money = 0
    for _, ch in pairs(chars) do money = money + (ch.money or 0) end
    foot:SetText(T("Персонажей: ") .. (#entries - 1 - (w and 1 or 0)) .. T("    Видов предметов: ") .. kinds
      .. T("    Всего штук: ") .. total .. T("    Золото у всех: ") .. ns.Money(money))
  elseif sel == "warband" then
    subtitle:SetText(T("|cff66ccffбанк отряда|r"))
    foot:SetText(T("Ячеек: ") .. w.used .. " / " .. w.total .. T("    Обновлён: ") .. Ago(w.at))
  else
    local ch = chars[sel]
    subtitle:SetText(ns.ColoredName(ch) .. " |cffaaaaaa- " .. modeName .. "|r")
    local parts = {}
    if ch.bank then parts[#parts + 1] = T("Банк: ") .. ch.bank.used .. "/" .. ch.bank.total .. T(" ячеек, обновлён ") .. Ago(ch.bank.at) end
    if ch.bags then parts[#parts + 1] = T("Сумки: ") .. ch.bags.used .. "/" .. ch.bags.total end
    if ch.money then parts[#parts + 1] = T("Золото: ") .. ns.Money(ch.money) end
    foot:SetText(table.concat(parts, "    "))
  end
  UpdateScrollbar()
end

gscroll:SetScript("OnSizeChanged", function() if bf:IsShown() then ns.bankDirty = true end end)

-- Подгрузка названий и иконок предметов других персонажей
local evf = CreateFrame("Frame")
pcall(evf.RegisterEvent, evf, "GET_ITEM_INFO_RECEIVED")
evf:SetScript("OnEvent", function() if bf:IsShown() then ns.bankDirty = true end end)

------------------------------------------------------------------------
-- Управление окном
------------------------------------------------------------------------
function ns.ToggleBanks(show)
  if not DB then return end
  if show == nil then show = not bf:IsShown() end
  DB.bankShown = show
  if show then
    bf:Show()
    if ns.bankOpen and ns.ScanBank then ns.ScanBank() end
    ns.RenderBanks()
  else
    bf:Hide()
  end
end

-- Открыть окно сразу на нужном персонаже (из значков у банка и рюкзака)
function ns.OpenBanksFor(key, mode)
  if not DB then return end
  DB.bankSel = key or "*"
  if mode then DB.bankMode = mode end
  if search:GetText() ~= "" then search:SetText("") end
  ns.ToggleBanks(true)
end

function ns.ApplyBankLook()
  if not DB then return end
  bf:SetScale(DB.scale or 1)
  if not styled and bf.SetBackdropColor then
    bf:SetBackdropColor(0.03, 0.03, 0.05, math.max(DB.alpha or 0.92, 0.85))
    bf:SetBackdropBorderColor(0.85, 0.65, 0.25, 1)
  end
end

function ns.ResetBankPos()
  if not DB then return end
  DB.bankPos = nil
  bf:ClearAllPoints()
  bf:SetPoint("CENTER", UIParent, "CENTER", -120, 40)
  SavePos()
end

bf:SetScript("OnHide", function() if DB then DB.bankShown = false end end)
bf:SetScript("OnShow", function() ns.bankDirty = true end)

function ns.InitBankUI(db)
  DB = db
  bf:SetSize(DB.bankW or 620, DB.bankH or 440)
  ns.ApplyBankLook()
  if DB.bankPos and DB.bankPos.x then
    bf:ClearAllPoints()
    bf:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", DB.bankPos.x, DB.bankPos.y)
  end
  if DB.bankShown then bf:Show() end
end
