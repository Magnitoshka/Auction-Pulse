-- AuctionPulse: главное окно со списком лотов
local ADDON, ns = ...
local T = ns.T
local DB

local TITLE_H, FOOT_H, HEAD_H, ROW_H = 30, 24, 22, 46
local BD = {
  bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
  edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
  tile = true, tileSize = 16, edgeSize = 16,
  insets = { left = 4, right = 4, top = 4, bottom = 4 },
}

local function Tip(frame, title, text)
  frame:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(title, 1, 0.82, 0)
    if text then GameTooltip:AddLine(text, 0.85, 0.85, 0.85, true) end
    GameTooltip:Show()
  end)
  frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

------------------------------------------------------------------------
-- Подсказка по лоту (как у предмета в сумке + данные аукциона)
------------------------------------------------------------------------
function ns.EntryTooltip(owner, e, anchorPoint)
  GameTooltip:SetOwner(owner, anchorPoint or "ANCHOR_RIGHT")
  local ok = false
  if e.link then ok = pcall(GameTooltip.SetHyperlink, GameTooltip, e.link) end
  if not ok and e.itemID then ok = pcall(GameTooltip.SetItemByID, GameTooltip, e.itemID) end
  if not ok then GameTooltip:SetText(e.name or T("Неизвестный предмет"), 1, 1, 1) end

  local M, t = ns.Money, time()
  local g, w = 0.8, 1
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine(T("Ваш лот на аукционе"), 1, 0.82, 0)
  if (e.count or 1) > 1 then GameTooltip:AddDoubleLine(T("Количество:"), e.count .. T(" шт."), g, g, g, w, w, w) end
  if e.bid and e.bid > 0 and e.bid ~= e.buyout then GameTooltip:AddDoubleLine(T("Начальная ставка:"), M(e.bid), g, g, g, w, w, w) end
  if e.buyout and e.buyout > 0 then GameTooltip:AddDoubleLine(T("Цена выкупа:"), M(e.buyout), g, g, g, w, w, w) end
  if e.deposit and e.deposit > 0 then GameTooltip:AddDoubleLine(T("Залог (вернётся при продаже):"), M(e.deposit), g, g, g, w, w, w) end
  if ns.Price(e) > 0 then
    local pct = math.floor((e.cut or 0.05) * 100 + 0.5)
    GameTooltip:AddDoubleLine(T("Комиссия аукциона (") .. pct .. "%):", "-" .. M(ns.CutAmount(e)), g, g, g, 1, 0.5, 0.5)
    if e.actual then
      GameTooltip:AddDoubleLine(T("Пришло на почту:"), M(e.actual), g, g, g, 0.3, 1, 0.4)
    else
      GameTooltip:AddDoubleLine(T("Придёт на почту при продаже:"), M(ns.Payout(e)), g, g, g, 0.3, 1, 0.4)
    end
  elseif e.status == "sold" or e.status == "mail" then
    GameTooltip:AddLine(T("Цена неизвестна: лот выставлен до установки аддона"), 0.6, 0.6, 0.6, true)
  end
  if e.postedAt and not e.imported then
    GameTooltip:AddDoubleLine(T("Выставлено:"), ns.Clock(e.postedAt) .. (e.duration and (T(" на ") .. e.duration .. T(" ч")) or ""), g, g, g, w, w, w)
  end

  local st = e.status
  if st == "active" then
    if e.expiresAt then
      GameTooltip:AddDoubleLine(T("Вернётся на почту через:"),
        (e.approx and "~" or "") .. ns.Dur(e.expiresAt - t) .. T(" (в ") .. ns.Clock(e.expiresAt) .. ")", g, g, g, 1, 0.82, 0)
      GameTooltip:AddLine(T("Если вещь не купят, она вернётся вам на почту."), 0.6, 0.6, 0.6, true)
    else
      GameTooltip:AddLine(T("Срок аукциона неизвестен - откройте аукцион, чтобы уточнить."), 0.6, 0.6, 0.6, true)
    end
  elseif st == "sold" then
    GameTooltip:AddDoubleLine(T("Продано:"), ns.Clock(e.soldAt), g, g, g, 0.3, 1, 0.4)
    if e.mailAt then
      GameTooltip:AddDoubleLine(T("Деньги на почте через:"),
        (e.mailApprox and "~" or "") .. ns.Dur(e.mailAt - t) .. T(" (в ") .. ns.Clock(e.mailAt) .. ")", g, g, g, 0.3, 1, 0.4)
    end
    if e.bid and e.buyout and e.bid < e.buyout then
      GameTooltip:AddLine(T("Если вещь ушла по ставке, а не по выкупу, сумма будет меньше."), 0.6, 0.6, 0.6, true)
    end
  elseif st == "mail" then
    GameTooltip:AddDoubleLine(T("Деньги пришли на почту:"), ns.Clock(e.endedAt), g, g, g, 1, 0.82, 0)
  elseif st == "expired" then
    GameTooltip:AddDoubleLine(T("Не продано, вернулось на почту:"), ns.Clock(e.endedAt), g, g, g, 1, 0.5, 0.3)
  elseif st == "cancelled" then
    GameTooltip:AddDoubleLine(T("Снято вами, вернулось на почту:"), ns.Clock(e.endedAt), g, g, g, 1, 0.5, 0.3)
  elseif st == "gone" then
    GameTooltip:AddLine(T("Лота больше нет на аукционе: его купили (деньги уже пришли) или сняли."), 0.6, 0.6, 0.6, true)
  end
  if e.demo then
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(T("Это пример для проверки аддона. Ваши настоящие лоты он не трогает и скоро исчезнет сам."), 0.4, 0.8, 1, true)
  end
  if owner.isRow then
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(T("Shift + клик - ссылка в чат.  Shift + правый клик - убрать из списка"), 0.5, 0.5, 0.5, true)
  end
  GameTooltip:Show()
end

------------------------------------------------------------------------
-- Окно
------------------------------------------------------------------------
local main = CreateFrame("Frame", "AuctionPulseFrame", UIParent, "BackdropTemplate")
ns.main = main
main:SetSize(360, 400)
main:SetPoint("CENTER", UIParent, "CENTER", 380, 60)
main:SetFrameStrata("MEDIUM")
main:SetToplevel(true)
main:SetClampedToScreen(true)
main:SetMovable(true)
main:SetResizable(true)
main:EnableMouse(true)
main:SetBackdrop(BD)
main:Hide()
if main.SetResizeBounds then
  main:SetResizeBounds(300, 150, 800, 1000)
elseif main.SetMinResize then
  main:SetMinResize(300, 150); main:SetMaxResize(800, 1000)
end

function ns.SaveMainPos()
  local l, t = main:GetLeft(), main:GetTop()
  if not l or not t then return end
  DB.pos = { x = l, y = t }
  main:ClearAllPoints()
  main:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l, t)
end

-- Заголовок
local bar = CreateFrame("Frame", nil, main)
bar:SetPoint("TOPLEFT", main, "TOPLEFT", 4, -4)
bar:SetPoint("TOPRIGHT", main, "TOPRIGHT", -4, -4)
bar:SetHeight(TITLE_H - 4)
bar:EnableMouse(true)
bar:RegisterForDrag("LeftButton")
-- Окно можно тянуть за любое место: заголовок, фон, строки с вещами
local function DragStart() if not DB.locked then main:StartMoving() end end
local function DragStop() main:StopMovingOrSizing(); ns.SaveMainPos() end
bar:SetScript("OnDragStart", DragStart)
bar:SetScript("OnDragStop", DragStop)
main:RegisterForDrag("LeftButton")
main:SetScript("OnDragStart", DragStart)
main:SetScript("OnDragStop", DragStop)

local barBg = bar:CreateTexture(nil, "BACKGROUND")
barBg:SetAllPoints(bar)
barBg:SetColorTexture(0.3, 0.22, 0.06, 0.45)
local barLine = bar:CreateTexture(nil, "ARTWORK")
barLine:SetHeight(1)
barLine:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 0, 0)
barLine:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 0, 0)
barLine:SetColorTexture(0.9, 0.7, 0.25, 0.6)

local logo = bar:CreateTexture(nil, "ARTWORK")
logo:SetSize(18, 18)
logo:SetPoint("LEFT", bar, "LEFT", 5, 0)
logo:SetTexture("Interface\\Icons\\INV_Misc_Coin_02")
logo:SetTexCoord(0.08, 0.92, 0.08, 0.92)

local title = bar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
title:SetPoint("LEFT", logo, "RIGHT", 6, 0)
title:SetText(T("Мои аукционы"))

local close = CreateFrame("Button", nil, bar, "UIPanelCloseButton")
close:SetSize(24, 24)
close:SetPoint("RIGHT", bar, "RIGHT", 2, 0)
close:SetScript("OnClick", function() ns.ShowMain(false) end)

local minBtn = CreateFrame("Button", nil, bar)
minBtn:SetSize(16, 16)
minBtn:SetPoint("RIGHT", close, "LEFT", -2, 0)
minBtn:SetHighlightTexture("Interface\\Buttons\\UI-PlusButton-Hilight", "ADD")
minBtn:SetScript("OnClick", function() ns.ToggleMin() end)
Tip(minBtn, T("Свернуть / развернуть"), T("Свёрнутое окно показывает только самое важное. Можно также дважды щёлкнуть по заголовку."))

local gear = CreateFrame("Button", nil, bar)
gear:SetSize(16, 16)
gear:SetPoint("RIGHT", minBtn, "LEFT", -5, 0)
gear:SetNormalTexture("Interface\\Icons\\INV_Misc_Gear_01")
gear:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
gear:SetScript("OnClick", function() ns.ToggleOptions() end)
Tip(gear, T("Настройки"), T("Уведомления, размер окна, задержка почты и другое."))

local bankBtn = CreateFrame("Button", nil, bar)
bankBtn:SetSize(16, 16)
bankBtn:SetPoint("RIGHT", gear, "LEFT", -5, 0)
bankBtn:SetNormalTexture("Interface\\Icons\\INV_Box_02")
bankBtn:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
bankBtn:SetScript("OnClick", function() ns.ToggleBanks() end)
Tip(bankBtn, T("Банки персонажей"), T("Что лежит в банках и сумках всех ваших персонажей - смотреть можно где угодно, не подходя к банку."))

local craftBtn = CreateFrame("Button", nil, bar)
craftBtn:SetSize(16, 16)
craftBtn:SetPoint("RIGHT", bankBtn, "LEFT", -5, 0)
craftBtn:SetNormalTexture("Interface\\Icons\\INV_Scroll_03")
craftBtn:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
craftBtn:SetScript("OnClick", function() ns.ToggleCraft() end)
Tip(craftBtn, T("Выгодные рецепты"), T("Какие рецепты купить на аукционе, чтобы заработать на крафте."))

local summary = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
summary:SetPoint("LEFT", title, "RIGHT", 8, 0)
summary:SetPoint("RIGHT", craftBtn, "LEFT", -6, 0)
summary:SetJustifyH("LEFT")
summary:SetWordWrap(false)

bar:SetScript("OnMouseDown", function(_, button)
  if button ~= "LeftButton" then return end
  local now = GetTime()
  if bar.lastClick and now - bar.lastClick < 0.35 then
    bar.lastClick = nil
    ns.ToggleMin()
  else
    bar.lastClick = now
  end
end)

-- Список с прокруткой
local scroll = CreateFrame("ScrollFrame", nil, main)
scroll:SetPoint("TOPLEFT", main, "TOPLEFT", 8, -(TITLE_H + 4))
scroll:SetPoint("BOTTOMRIGHT", main, "BOTTOMRIGHT", -14, FOOT_H + 8)
local child = CreateFrame("Frame", nil, scroll)
child:SetSize(300, 10)
scroll:SetScrollChild(child)

local track = main:CreateTexture(nil, "ARTWORK")
track:SetWidth(4)
track:SetPoint("TOPRIGHT", main, "TOPRIGHT", -7, -(TITLE_H + 4))
track:SetPoint("BOTTOMRIGHT", main, "BOTTOMRIGHT", -7, FOOT_H + 8)
track:SetColorTexture(1, 1, 1, 0.06)
local thumb = main:CreateTexture(nil, "OVERLAY")
thumb:SetWidth(4)
thumb:SetColorTexture(0.9, 0.7, 0.25, 0.7)

local function UpdateScrollbar()
  local viewH, fullH = scroll:GetHeight() or 0, child:GetHeight() or 0
  local max = math.max(0, fullH - viewH)
  local cur = scroll:GetVerticalScroll() or 0
  if cur > max then scroll:SetVerticalScroll(max); cur = max end
  if max <= 0 or viewH <= 0 or DB.minimized then thumb:Hide(); track:Hide(); return end
  track:Show()
  local th = math.max(20, viewH * viewH / fullH)
  thumb:SetHeight(th)
  thumb:ClearAllPoints()
  thumb:SetPoint("TOPRIGHT", track, "TOPRIGHT", 0, -((viewH - th) * cur / max))
  thumb:Show()
end

scroll:SetScript("OnSizeChanged", function(_, w) child:SetWidth(w); UpdateScrollbar() end)
scroll:EnableMouseWheel(true)
scroll:SetScript("OnMouseWheel", function(_, delta)
  local max = math.max(0, child:GetHeight() - scroll:GetHeight())
  local v = math.min(max, math.max(0, scroll:GetVerticalScroll() - delta * 46))
  scroll:SetVerticalScroll(v)
  UpdateScrollbar()
end)

local empty = scroll:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
empty:SetPoint("TOPLEFT", scroll, "TOPLEFT", 10, -30)
empty:SetPoint("TOPRIGHT", scroll, "TOPRIGHT", -10, -30)
empty:SetJustifyH("CENTER")
empty:SetText(T("Пока нет лотов.\n\n|cffaaaaaaВыставьте вещь на аукцион - она сразу\nпоявится здесь с таймером.\n\nХотите посмотреть, как это выглядит?\nНажмите «Проверка» внизу окна.|r"))

-- Подвал
local footLine = main:CreateTexture(nil, "ARTWORK")
footLine:SetHeight(1)
footLine:SetPoint("BOTTOMLEFT", main, "BOTTOMLEFT", 8, FOOT_H + 4)
footLine:SetPoint("BOTTOMRIGHT", main, "BOTTOMRIGHT", -8, FOOT_H + 4)
footLine:SetColorTexture(0.9, 0.7, 0.25, 0.35)

-- Кнопка проверки работы аддона
local testBtn = CreateFrame("Button", nil, main, "UIPanelButtonTemplate")
testBtn:SetSize(84, 20)
testBtn:SetPoint("BOTTOMRIGHT", main, "BOTTOMRIGHT", -22, 6)
testBtn:SetText(T("Проверка"))
testBtn:SetScript("OnClick", function() ns.RunDemo() end)
testBtn:SetScript("OnEnter", function(self)
  GameTooltip:SetOwner(self, "ANCHOR_TOP")
  GameTooltip:SetText(T("Проверить, как работает аддон"), 1, 0.82, 0)
  GameTooltip:AddLine(T("Появятся две примерные вещи из ваших сумок:"), 0.85, 0.85, 0.85, true)
  GameTooltip:AddLine(T("- сразу: уведомление «Продано!»"), 0.3, 1, 0.4)
  GameTooltip:AddLine(T("- через 30 сек: «Деньги пришли на почту»"), 1, 0.82, 0)
  GameTooltip:AddLine(T("- через 45 сек: «Не продано - вернулось на почту»"), 1, 0.5, 0.3)
  GameTooltip:AddLine(T("Ваши настоящие лоты это не трогает. Примеры исчезнут сами."), 0.6, 0.6, 0.6, true)
  GameTooltip:Show()
end)
testBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

local foot = main:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
foot:SetPoint("BOTTOMLEFT", main, "BOTTOMLEFT", 10, 11)
foot:SetPoint("RIGHT", testBtn, "LEFT", -6, 0)
foot:SetJustifyH("LEFT")
foot:SetWordWrap(false)

local grip = CreateFrame("Button", nil, main)
grip:SetSize(16, 16)
grip:SetPoint("BOTTOMRIGHT", main, "BOTTOMRIGHT", -4, 4)
grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
ns.ResizeGrip(grip, main, 300, 150, 800, 1000,
  function() return not DB.locked and not DB.minimized end,
  function()
    DB.w, DB.h = main:GetWidth(), main:GetHeight()
    ns.SaveMainPos()
    UpdateScrollbar()
  end, 360, 400)
main:HookScript("OnShow", function() ns.FitToScreen(main) end)

------------------------------------------------------------------------
-- Строки и заголовки разделов
------------------------------------------------------------------------
local rows, heads = {}, {}

local function CreateRow()
  local r = CreateFrame("Button", nil, child)
  r.isRow = true
  r:SetHeight(ROW_H - 3)
  r:RegisterForClicks("LeftButtonUp", "RightButtonUp")

  r.bg = r:CreateTexture(nil, "BACKGROUND")
  r.bg:SetAllPoints(r)
  r.bg:SetColorTexture(1, 1, 1, 0.035)
  r.hl = r:CreateTexture(nil, "HIGHLIGHT")
  r.hl:SetAllPoints(r)
  r.hl:SetColorTexture(1, 0.85, 0.4, 0.10)

  r.slot = r:CreateTexture(nil, "BORDER")
  r.slot:SetSize(38, 38)
  r.slot:SetPoint("LEFT", r, "LEFT", 3, 0)
  r.slot:SetColorTexture(0, 0, 0, 0.7)
  r.icon = r:CreateTexture(nil, "ARTWORK")
  r.icon:SetSize(36, 36)
  r.icon:SetPoint("CENTER", r.slot, "CENTER")
  r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  r.qb = r:CreateTexture(nil, "OVERLAY")
  r.qb:SetSize(36, 36)
  r.qb:SetPoint("CENTER", r.icon, "CENTER")
  r.qb:SetTexture("Interface\\Common\\WhiteIconFrame")
  r.cnt = r:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
  r.cnt:SetPoint("BOTTOMRIGHT", r.icon, "BOTTOMRIGHT", -1, 2)

  r.name = r:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  r.name:SetPoint("TOPLEFT", r.slot, "TOPRIGHT", 8, -3)
  r.name:SetPoint("RIGHT", r, "RIGHT", -112, 0)
  r.name:SetJustifyH("LEFT")
  r.name:SetWordWrap(false)

  r.sub = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.sub:SetPoint("BOTTOMLEFT", r.slot, "BOTTOMRIGHT", 8, 3)
  r.sub:SetPoint("RIGHT", r, "RIGHT", -112, 0)
  r.sub:SetJustifyH("LEFT")
  r.sub:SetWordWrap(false)

  r.time = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  r.time:SetPoint("TOPRIGHT", r, "TOPRIGHT", -6, -5)
  r.time:SetJustifyH("RIGHT")
  r.note = r:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  r.note:SetPoint("TOPRIGHT", r.time, "BOTTOMRIGHT", 0, -2)
  r.note:SetJustifyH("RIGHT")

  r.bar = CreateFrame("StatusBar", nil, r)
  r.bar:SetSize(100, 5)
  r.bar:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -6, 5)
  r.bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
  r.bar:SetMinMaxValues(0, 1)
  r.barBg = r.bar:CreateTexture(nil, "BACKGROUND")
  r.barBg:SetAllPoints(r.bar)
  r.barBg:SetColorTexture(0, 0, 0, 0.7)

  r:RegisterForDrag("LeftButton")
  r:SetScript("OnDragStart", function() GameTooltip:Hide(); DragStart() end)
  r:SetScript("OnDragStop", DragStop)
  r:SetScript("OnEnter", function(self) if self.entry then ns.EntryTooltip(self, self.entry) end end)
  r:SetScript("OnLeave", function() GameTooltip:Hide() end)
  r:SetScript("OnClick", function(self, button)
    local e = self.entry
    if not e then return end
    if button == "RightButton" and IsShiftKeyDown() then
      GameTooltip:Hide()
      ns.RemoveEntry(e)
      ns.Render()
    elseif button == "LeftButton" and e.link and (IsShiftKeyDown() or IsControlKeyDown()) then
      pcall(HandleModifiedItemClick, e.link)
    end
  end)
  return r
end

local function CreateHead()
  local h = CreateFrame("Button", nil, child)
  h:SetHeight(HEAD_H)
  h.hl = h:CreateTexture(nil, "HIGHLIGHT")
  h.hl:SetAllPoints(h)
  h.hl:SetColorTexture(1, 0.85, 0.4, 0.07)
  h.arrow = h:CreateTexture(nil, "ARTWORK")
  h.arrow:SetSize(14, 14)
  h.arrow:SetPoint("LEFT", h, "LEFT", 2, 0)
  h.text = h:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  h.text:SetPoint("LEFT", h.arrow, "RIGHT", 5, 0)
  h.right = h:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  h.right:SetPoint("RIGHT", h, "RIGHT", -4, 0)
  h.line = h:CreateTexture(nil, "ARTWORK")
  h.line:SetHeight(1)
  h.line:SetPoint("BOTTOMLEFT", h, "BOTTOMLEFT", 0, 0)
  h.line:SetPoint("BOTTOMRIGHT", h, "BOTTOMRIGHT", 0, 0)
  h:RegisterForDrag("LeftButton")
  h:SetScript("OnDragStart", function() GameTooltip:Hide(); DragStart() end)
  h:SetScript("OnDragStop", DragStop)
  h:SetScript("OnClick", function(self)
    if self.key == "done" and IsShiftKeyDown() then
      ns.ClearDone()
    else
      DB.collapsed[self.key] = not DB.collapsed[self.key]
    end
    ns.Render()
  end)
  h:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(self.tipTitle or "", 1, 0.82, 0)
    GameTooltip:AddLine(T("Клик - свернуть / развернуть раздел"), 0.8, 0.8, 0.8)
    if self.key == "done" then GameTooltip:AddLine(T("Shift + клик - очистить завершённые"), 0.8, 0.8, 0.8) end
    GameTooltip:Show()
  end)
  h:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return h
end

local SECTIONS = {
  { key = "sold",   title = T("Продано - едет на почту"), r = 0.35, g = 1,    b = 0.45 },
  { key = "active", title = T("На аукционе"),             r = 1,    g = 0.82, b = 0 },
  { key = "done",   title = T("Завершено"),               r = 0.75, g = 0.75, b = 0.75 },
}

local function GroupOf(e)
  if e.status == "sold" then return "sold" end
  if e.status == "active" then return "active" end
  return "done"
end

local function FillRow(r)
  local e = r.entry
  r.icon:SetTexture(e.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
  local cr, cg, cb = ns.QColor(e.q)
  r.name:SetText(e.name or T("Неизвестный предмет"))
  r.name:SetTextColor(cr, cg, cb)
  if e.q and e.q >= 2 then r.qb:SetVertexColor(cr, cg, cb); r.qb:Show() else r.qb:Hide() end
  if (e.count or 1) > 1 then r.cnt:SetText(e.count) else r.cnt:SetText("") end
  local done = ns.IsDone(e)
  r.icon:SetDesaturated(done and e.status ~= "mail")
  r.icon:SetAlpha(done and 0.75 or 1)
end

local function UpdateRow(r, t)
  local e = r.entry
  local M = ns.Money
  local st = e.status
  if st == "active" then
    r.sub:SetText(e.buyout and e.buyout > 0 and (T("Выкуп: ") .. M(e.buyout))
      or (e.bid and e.bid > 0 and (T("Ставка: ") .. M(e.bid))) or T("|cff888888Цена неизвестна|r"))
    if e.expiresAt then
      local left = e.expiresAt - t
      local total = e.span or (e.duration and e.duration * 3600) or math.max(left, 1)
      r.time:SetText((e.approx and "~" or "") .. ns.Dur(left))
      if left < 900 then r.time:SetTextColor(1, 0.3, 0.3)
      elseif left < 3600 then r.time:SetTextColor(1, 0.6, 0.2)
      else r.time:SetTextColor(1, 1, 1) end
      r.note:SetText(T("до возврата"))
      r.bar:SetValue(math.max(0, math.min(1, left / total)))
      r.bar:SetStatusBarColor(1, 0.75, 0.15)
      r.bar:Show()
    else
      r.time:SetText("?")
      r.time:SetTextColor(0.7, 0.7, 0.7)
      r.note:SetText(T("срок неизвестен"))
      r.bar:Hide()
    end
  elseif st == "sold" then
    r.sub:SetText("|cff33ff33+" .. M(ns.Payout(e)) .. T("|r |cffaaaaaaна почту|r"))
    local left = (e.mailAt or t) - t
    local total = math.max(1, (e.mailAt or t) - (e.soldAt or t))
    r.time:SetText((e.mailApprox and "~" or "") .. ns.Dur(left))
    r.time:SetTextColor(0.35, 1, 0.45)
    r.note:SetText(T("до почты"))
    r.bar:SetValue(math.max(0, math.min(1, 1 - left / total)))
    r.bar:SetStatusBarColor(0.25, 0.9, 0.35)
    r.bar:Show()
  else
    r.bar:Hide()
    r.note:SetText(ns.Clock(e.endedAt))
    if st == "mail" then
      r.sub:SetText("|cffffd100+" .. M(ns.Payout(e)) .. "|r")
      r.time:SetText(T("на почте"))
      r.time:SetTextColor(1, 0.82, 0)
    elseif st == "expired" then
      r.sub:SetText(T("|cff999999Не продано|r"))
      r.time:SetText(T("вернулось"))
      r.time:SetTextColor(1, 0.5, 0.3)
    elseif st == "cancelled" then
      r.sub:SetText(T("|cff999999Снято вами|r"))
      r.time:SetText(T("вернулось"))
      r.time:SetTextColor(1, 0.5, 0.3)
    else
      r.sub:SetText(T("|cff999999Купили или сняли|r"))
      r.time:SetText(T("снято"))
      r.time:SetTextColor(0.7, 0.7, 0.7)
    end
  end
end

local function Counts()
  local nA, nS, soonest, inTransit, onAH = 0, 0, nil, 0, 0
  for _, e in ipairs(DB.entries) do
    if e.status == "active" then
      nA = nA + 1
      onAH = onAH + ns.Payout(e)
    elseif e.status == "sold" then
      nS = nS + 1
      inTransit = inTransit + ns.Payout(e)
      if e.mailAt and (not soonest or e.mailAt < soonest) then soonest = e.mailAt end
    end
  end
  return nA, nS, soonest, inTransit, onAH
end

local function UpdateHeader()
  if not DB.minimized then summary:SetText(""); return end
  local nA, nS, soonest = Counts()
  local s = "|cffffd100" .. nA .. T("|r на АХ")
  if nS > 0 then s = s .. "  |cff33ff33" .. nS .. T(" продано|r") end
  if soonest then s = s .. T("  |cffccccccпочта ") .. ns.Dur(soonest - time()) .. "|r" end
  summary:SetText(s)
end

function ns.UpdateTimes()
  if not DB or not main:IsShown() then return end
  local t = time()
  if not DB.minimized then
    for _, r in ipairs(rows) do
      if r:IsShown() and r.entry then UpdateRow(r, t) end
    end
  end
  UpdateHeader()
end

function ns.Render()
  if not DB then return end
  ns.dirty = false
  if not main:IsShown() then return end
  local t = time()
  local groups = { sold = {}, active = {}, done = {} }
  for _, e in ipairs(DB.entries) do table.insert(groups[GroupOf(e)], e) end
  table.sort(groups.sold, function(a, b) return (a.mailAt or 0) < (b.mailAt or 0) end)
  table.sort(groups.active, function(a, b) return (a.expiresAt or 9e9) < (b.expiresAt or 9e9) end)
  table.sort(groups.done, function(a, b) return (a.endedAt or 0) > (b.endedAt or 0) end)

  local y, ri, hi = 0, 0, 0
  for _, s in ipairs(SECTIONS) do
    local list = groups[s.key]
    if #list > 0 then
      hi = hi + 1
      local h = heads[hi] or CreateHead()
      heads[hi] = h
      h.key, h.tipTitle = s.key, s.title
      h:ClearAllPoints()
      h:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)
      h:SetPoint("TOPRIGHT", child, "TOPRIGHT", 0, -y)
      h.text:SetText(s.title .. "  |cffaaaaaa" .. #list .. "|r")
      h.text:SetTextColor(s.r, s.g, s.b)
      h.line:SetColorTexture(s.r, s.g, s.b, 0.35)
      local sum = 0
      if s.key ~= "done" then for _, e in ipairs(list) do sum = sum + ns.Payout(e) end end
      h.right:SetText(sum > 0 and ns.Money(sum) or "")
      local collapsed = DB.collapsed[s.key]
      h.arrow:SetTexture(collapsed and "Interface\\Buttons\\UI-PlusButton-Up" or "Interface\\Buttons\\UI-MinusButton-Up")
      h:Show()
      y = y + HEAD_H + 3
      if not collapsed then
        for _, e in ipairs(list) do
          ri = ri + 1
          local r = rows[ri] or CreateRow()
          rows[ri] = r
          r.entry = e
          r:ClearAllPoints()
          r:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)
          r:SetPoint("TOPRIGHT", child, "TOPRIGHT", 0, -y)
          FillRow(r)
          UpdateRow(r, t)
          r:Show()
          y = y + ROW_H
        end
      end
      y = y + 6
    end
  end
  for i = ri + 1, #rows do rows[i]:Hide(); rows[i].entry = nil end
  for i = hi + 1, #heads do heads[i]:Hide() end
  child:SetHeight(math.max(1, y))
  if ri == 0 and hi == 0 then empty:Show() else empty:Hide() end

  local nA, nS, _, inTransit, onAH = Counts()
  local parts = {}
  if nS > 0 then parts[#parts + 1] = T("В пути: |cff33ff33") .. ns.Money(inTransit) .. "|r" end
  if nA > 0 then parts[#parts + 1] = T("На аукционе: ") .. ns.Money(onAH) end
  foot:SetText(#parts > 0 and table.concat(parts, "    ") or T("|cff888888Нет активных лотов|r"))
  UpdateHeader()
  UpdateScrollbar()
end

------------------------------------------------------------------------
-- Управление окном
------------------------------------------------------------------------
function ns.ApplyMinimized()
  if DB.minimized then
    scroll:Hide(); foot:Hide(); footLine:Hide(); grip:Hide(); track:Hide(); thumb:Hide(); testBtn:Hide()
    main:SetHeight(TITLE_H + 4)
    minBtn:SetNormalTexture("Interface\\Buttons\\UI-PlusButton-Up")
    minBtn:SetPushedTexture("Interface\\Buttons\\UI-PlusButton-Down")
  else
    scroll:Show(); foot:Show(); footLine:Show(); grip:Show(); testBtn:Show()
    main:SetHeight(DB.h or 400)
    minBtn:SetNormalTexture("Interface\\Buttons\\UI-MinusButton-Up")
    minBtn:SetPushedTexture("Interface\\Buttons\\UI-MinusButton-Down")
  end
  ns.Render()
end

function ns.ToggleMin()
  ns.SaveMainPos()
  DB.minimized = not DB.minimized
  ns.ApplyMinimized()
end

function ns.ShowMain(show)
  if show == nil then show = not main:IsShown() end
  DB.shown = show
  if show then main:Show(); ns.Render() else main:Hide() end
  if ns.RefreshOptions then ns.RefreshOptions() end
end

function ns.ApplyLook()
  main:SetScale(DB.scale or 1)
  main:SetBackdropColor(0.03, 0.03, 0.05, DB.alpha or 0.92)
  main:SetBackdropBorderColor(0.85, 0.65, 0.25, 1)
  if ns.ApplyBankLook then ns.ApplyBankLook() end
end

function ns.ResetMainPos()
  DB.pos = nil
  main:ClearAllPoints()
  main:SetPoint("CENTER", UIParent, "CENTER", 380, 60)
  ns.SaveMainPos()
end

function ns.InitUI(db)
  DB = db
  main:SetWidth(DB.w or 360)
  ns.ApplyLook()
  if DB.pos and DB.pos.x then
    main:ClearAllPoints()
    main:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", DB.pos.x, DB.pos.y)
  end
  if DB.shown then main:Show() end
  ns.ApplyMinimized()
end
