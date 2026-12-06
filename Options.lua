-- AuctionPulse: настройки, кнопка у миникарты, команды чата
local ADDON, ns = ...
local T = ns.T
local DB

local BD = {
  bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
  edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
  tile = true, tileSize = 16, edgeSize = 16,
  insets = { left = 4, right = 4, top = 4, bottom = 4 },
}

local opt = CreateFrame("Frame", "AuctionPulseOptions", UIParent, "BackdropTemplate")
opt:SetSize(720, 632)
opt:SetPoint("CENTER", UIParent, "CENTER", 0, 30)
opt:SetFrameStrata("DIALOG")
opt:SetToplevel(true)
opt:SetClampedToScreen(true)
opt:SetMovable(true)
opt:EnableMouse(true)
opt:RegisterForDrag("LeftButton")
opt:SetScript("OnDragStart", function() opt:StartMoving() end)
opt:SetScript("OnDragStop", function() opt:StopMovingOrSizing() end)
opt:SetBackdrop(BD)
opt:SetBackdropColor(0.03, 0.03, 0.05, 0.96)
opt:SetBackdropBorderColor(0.85, 0.65, 0.25, 1)
opt:Hide()
table.insert(UISpecialFrames, "AuctionPulseOptions")

local otitle = opt:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
otitle:SetPoint("TOP", opt, "TOP", 0, -14)
otitle:SetText(T("AuctionPulse - настройки"))

local oclose = CreateFrame("Button", nil, opt, "UIPanelCloseButton")
oclose:SetPoint("TOPRIGHT", opt, "TOPRIGHT", -2, -2)
oclose:SetScript("OnClick", function() opt:Hide() end)

local refreshers = {}
local y = -44
local COLX = 0 -- сдвиг колонки: настройки идут в две колонки

local function Section(text)
  local fs = opt:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  fs:SetPoint("TOPLEFT", opt, "TOPLEFT", 16 + COLX, y)
  fs:SetText(text)
  local line = opt:CreateTexture(nil, "ARTWORK")
  line:SetHeight(1)
  line:SetPoint("TOPLEFT", opt, "TOPLEFT", 16 + COLX, y - 16)
  line:SetWidth(328)
  line:SetColorTexture(0.85, 0.65, 0.25, 0.4)
  y = y - 24
end

local function Check(label, key, onChange, x)
  local cb = CreateFrame("CheckButton", nil, opt, "UICheckButtonTemplate")
  cb:SetSize(24, 24)
  cb:SetPoint("TOPLEFT", opt, "TOPLEFT", (x or 18) + COLX, y)
  local fs = opt:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  fs:SetPoint("LEFT", cb, "RIGHT", 2, 1)
  fs:SetText(label)
  cb:SetScript("OnClick", function(self)
    DB[key] = self:GetChecked() and true or false
    if onChange then onChange() end
  end)
  table.insert(refreshers, function() cb:SetChecked(DB[key] and true or false) end)
  return cb
end

local function Stepper(label, get, change, fmt)
  local fs = opt:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  fs:SetPoint("TOPLEFT", opt, "TOPLEFT", 22 + COLX, y - 4)
  fs:SetText(label)
  local minus = CreateFrame("Button", nil, opt, "UIPanelButtonTemplate")
  minus:SetSize(24, 20)
  minus:SetPoint("TOPLEFT", opt, "TOPLEFT", 220 + COLX, y)
  minus:SetText("-")
  local val = opt:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  val:SetPoint("LEFT", minus, "RIGHT", 0, 0)
  val:SetWidth(64)
  val:SetJustifyH("CENTER")
  local plus = CreateFrame("Button", nil, opt, "UIPanelButtonTemplate")
  plus:SetSize(24, 20)
  plus:SetPoint("LEFT", minus, "RIGHT", 64, 0)
  plus:SetText("+")
  local function refresh() val:SetText(fmt(get())) end
  minus:SetScript("OnClick", function() change(-1); refresh() end)
  plus:SetScript("OnClick", function() change(1); refresh() end)
  table.insert(refreshers, refresh)
  y = y - 26
end

local function Clamp(v, lo, hi) if v < lo then return lo elseif v > hi then return hi end return v end
local function Round(v, step) return math.floor(v / step + 0.5) * step end

local function Button(label, w, x, yy, onClick)
  local b = CreateFrame("Button", nil, opt, "UIPanelButtonTemplate")
  b:SetSize(w, 22)
  b:SetPoint("TOPLEFT", opt, "TOPLEFT", x + COLX, yy)
  b:SetText(label)
  b:SetScript("OnClick", onClick)
  return b
end

-- Уведомления
Section(T("Уведомления"))
Check(T("о продаже"), "toastSold"); Check(T("о возврате"), "toastExpired", nil, 130); Check(T("деньги на почте"), "toastMail", nil, 236)
y = y - 26
Check(T("Звук уведомлений"), "sound")
y = y - 28
Stepper(T("Время показа"), function() return DB.toastTime end, function(d)
  DB.toastTime = Clamp((DB.toastTime or 12) + d * 2, 0, 60)
end, function(v) return v == 0 and T("до клика") or (v .. T(" сек")) end)
Stepper(T("Размер уведомлений"), function() return DB.toastScale end, function(d)
  DB.toastScale = Clamp(Round((DB.toastScale or 1) + d * 0.1, 0.1), 0.6, 2)
  ns.ApplyToastScale()
end, function(v) return math.floor(v * 100 + 0.5) .. "%" end)
Button(T("Переместить уведомления"), 196, 18, y - 2, function()
  ns.ToastMoveMode(not ns.moving)
end)
Button(T("Проверка"), 110, 222, y - 2, function() ns.RunDemo() end)
y = y - 36

-- Окно
Section(T("Окно"))
Stepper(T("Размер окна"), function() return DB.scale end, function(d)
  DB.scale = Clamp(Round((DB.scale or 1) + d * 0.1, 0.1), 0.6, 2)
  ns.ApplyLook(); ns.SaveMainPos()
end, function(v) return math.floor(v * 100 + 0.5) .. "%" end)
Stepper(T("Непрозрачность фона"), function() return DB.alpha end, function(d)
  DB.alpha = Clamp(Round((DB.alpha or 0.92) + d * 0.1, 0.01), 0.2, 1)
  ns.ApplyLook()
end, function(v) return math.floor(v * 100 + 0.5) .. "%" end)
Check(T("Закрепить окно (не двигать)"), "locked")
y = y - 26
y = y - 6

-- Аукцион
Section(T("Аукцион"))
Stepper(T("Почта после продажи через"), function() return DB.mailDelay end, function(d)
  DB.mailDelay = Clamp((DB.mailDelay or 60) + d * 5, 0, 240)
end, function(v) return v .. T(" мин") end)
Stepper(T("Хранить завершённые"), function() return DB.keepHours end, function(d)
  DB.keepHours = Clamp((DB.keepHours or 48) + d * 12, 12, 336)
end, function(v) return v .. T(" ч") end)
y = y - 4
Button(T("Очистить завершённые"), 160, 18, y, function() ns.ClearDone(); ns.Render() end)
Button(T("Сбросить положение"), 156, 184, y, function()
  ns.ResetMainPos(); ns.ResetToastPos(); ns.ResetBankPos(); ns.ResetCraftPos()
end)
y = y - 32

-- Банки
Section(T("Банки персонажей"))
Check(T("Подсказка предмета: у кого он лежит"), "tipCounts")
y = y - 26
Check(T("Кнопка банков у миникарты"), "minimapBank", function() ns.UpdateMinimap() end)
y = y - 26
Check(T("Значки у окна банка и у рюкзака"), "bagIcons", function() ns.ApplyBagIcons() end)
y = y - 26
Check(T("Открывать вместе с сумками (и закрывать)"), "bagsAutoOpen")
y = y - 30
Button(T("Открыть банки"), 160, 18, y, function() ns.ToggleBanks(true) end)
Button(T("Подсказки снова"), 156, 184, y, function() ns.ShowHelpAgain() end)

-- Вторая колонка: выгодные рецепты
COLX, y = 360, -44
Section(T("Выгодные рецепты"))
local craftHelp = opt:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
craftHelp:SetPoint("TOPLEFT", opt, "TOPLEFT", 22 + COLX, y)
craftHelp:SetWidth(320)
craftHelp:SetJustifyH("LEFT")
craftHelp:SetSpacing(2)
craftHelp:SetText(T("Откройте окно каждой своей профессии хотя бы раз - аддон запомнит все её рецепты, даже неизученные. Чужие профессии: ссылка на профессию в чате, окно профессии у твинка или AtlasLoot."))
y = y - 58
Check(T("Цены из Auctionator"), "craftAtr", function() if ns.ResetCraftCandidates then ns.ResetCraftCandidates() end; ns.craftDirty = true end)
y = y - 26
Check(T("Цены из Mastercraft"), "craftMc", function() if ns.ResetCraftCandidates then ns.ResetCraftCandidates() end; ns.craftDirty = true end)
y = y - 26
Check(T("Рецепты из AtlasLoot (для чужих профессий)"), "craftAL", function() if ns.ResetCraftMap then ns.ResetCraftMap() end; ns.craftDirty = true end)
y = y - 26
Check(T("Открывать таблицу после скана аукциона"), "craftAutoOpen")
y = y - 26
Check(T("Кнопка рецептов у миникарты"), "minimapCraft", function() ns.UpdateMinimap() end)
y = y - 26
Check(T("Значок у окна аукциона"), "craftAHIcon", function() if ns.ApplyAHIcon then ns.ApplyAHIcon() end end)
y = y - 30
Button(T("Открыть рецепты"), 160, 18, y, function() ns.ToggleCraft(true) end)

local hint = opt:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
hint:SetPoint("BOTTOM", opt, "BOTTOM", 0, 12)
hint:SetText(T("У миникарты: монета - аукционы, сундук - банки, свиток - рецепты.   /apb - банки, /apr - рецепты"))

function ns.RefreshOptions()
  if not DB or not opt:IsShown() then return end
  for _, f in ipairs(refreshers) do f() end
end

opt:SetScript("OnShow", function() ns.RefreshOptions() end)
opt:SetScript("OnHide", function() if ns.moving then ns.ToastMoveMode(false) end end)

function ns.ToggleOptions()
  if opt:IsShown() then opt:Hide() else opt:Show() end
end

------------------------------------------------------------------------
-- Кнопки у миникарты: аукционы и банки
------------------------------------------------------------------------
-- Сделаны так же, как кнопки других аддонов (LibDBIcon): круг с иконкой на краю миникарты
local SHAPES = {
  ROUND = { true, true, true, true }, SQUARE = { false, false, false, false },
  ["CORNER-TOPLEFT"] = { false, false, false, true }, ["CORNER-TOPRIGHT"] = { false, false, true, false },
  ["CORNER-BOTTOMLEFT"] = { false, true, false, false }, ["CORNER-BOTTOMRIGHT"] = { true, false, false, false },
  ["SIDE-LEFT"] = { false, true, false, true }, ["SIDE-RIGHT"] = { true, false, true, false },
  ["SIDE-TOP"] = { false, false, true, true }, ["SIDE-BOTTOM"] = { true, true, false, false },
  ["TRICORNER-TOPLEFT"] = { false, true, true, true }, ["TRICORNER-TOPRIGHT"] = { true, false, true, true },
  ["TRICORNER-BOTTOMLEFT"] = { true, true, false, true }, ["TRICORNER-BOTTOMRIGHT"] = { true, true, true, false },
}

local mmButtons = {}

-- Положение по краю миникарты любого размера и формы (круглой или квадратной)
local function PlaceButton(btn)
  if not DB then return end
  local a = math.rad(DB[btn.angleKey] or btn.defAngle)
  local x, y, q = math.cos(a), math.sin(a), 1
  if x < 0 then q = q + 1 end
  if y > 0 then q = q + 2 end
  local shape = (GetMinimapShape and GetMinimapShape()) or "ROUND"
  local quad = SHAPES[shape] or SHAPES.ROUND
  local w = (Minimap:GetWidth() or 140) / 2 + 5
  local h = (Minimap:GetHeight() or 140) / 2 + 5
  if quad[q] then
    x, y = x * w, y * h
  else
    local dw, dh = math.sqrt(2 * w * w) - 10, math.sqrt(2 * h * h) - 10
    x = math.max(-w, math.min(x * dw, w))
    y = math.max(-h, math.min(y * dh, h))
  end
  btn:ClearAllPoints()
  btn:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

local function PlaceMinimap()
  for _, b in ipairs(mmButtons) do PlaceButton(b) end
end
ns.PlaceMinimap = PlaceMinimap
Minimap:HookScript("OnSizeChanged", function() PlaceMinimap() end)

local function MakeMinimapButton(name, icon, angleKey, defAngle, onClick, onEnter)
  local mm = CreateFrame("Button", name, Minimap)
  mm.angleKey, mm.defAngle = angleKey, defAngle
  mm:SetSize(31, 31)
  mm:SetFrameStrata("MEDIUM")
  if mm.SetFixedFrameStrata then mm:SetFixedFrameStrata(true) end
  mm:SetFrameLevel(8)
  if mm.SetFixedFrameLevel then mm:SetFixedFrameLevel(true) end
  mm:SetClampedToScreen(true)
  mm.bg = mm:CreateTexture(nil, "BACKGROUND")
  mm.bg:SetSize(24, 24)
  mm.bg:SetPoint("CENTER", mm, "CENTER", 0, 0)
  mm.bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
  mm.icon = mm:CreateTexture(nil, "ARTWORK")
  mm.icon:SetSize(19, 19)
  mm.icon:SetPoint("CENTER", mm, "CENTER", 0, 0)
  mm.icon:SetTexture(icon)
  mm.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  mm.ring = mm:CreateTexture(nil, "OVERLAY")
  mm.ring:SetSize(50, 50)
  mm.ring:SetPoint("TOPLEFT", mm, "TOPLEFT", 0, 0)
  mm.ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  mm:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
  mm:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  mm:RegisterForDrag("LeftButton")
  mm:SetScript("OnMouseDown", function() mm.icon:SetPoint("CENTER", mm, "CENTER", 1, -1) end)
  mm:SetScript("OnMouseUp", function() mm.icon:SetPoint("CENTER", mm, "CENTER", 0, 0) end)
  local function Drag()
    local mx, my = Minimap:GetCenter()
    local cx, cy = GetCursorPosition()
    local s = Minimap:GetEffectiveScale()
    cx, cy = cx / s, cy / s
    DB[angleKey] = math.deg(math.atan2(cy - my, cx - mx)) % 360
    PlaceButton(mm)
  end
  mm:SetScript("OnDragStart", function()
    mm:LockHighlight()
    GameTooltip:Hide()
    mm:SetScript("OnUpdate", Drag)
  end)
  mm:SetScript("OnDragStop", function()
    mm:SetScript("OnUpdate", nil)
    mm:UnlockHighlight()
    mm.icon:SetPoint("CENTER", mm, "CENTER", 0, 0)
  end)
  mm:SetScript("OnClick", onClick)
  mm:SetScript("OnEnter", onEnter)
  mm:SetScript("OnLeave", function() GameTooltip:Hide() end)
  table.insert(mmButtons, mm)
  return mm
end

-- Кнопка аукционов
local mm = MakeMinimapButton("AuctionPulseMinimapButton", "Interface\\Icons\\INV_Misc_Coin_02", "mmAngle", 200,
  function(_, button)
    if button == "RightButton" then ns.ToggleOptions() else ns.ShowMain() end
  end,
  function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText("AuctionPulse", 1, 0.82, 0)
    local nA, nS, money, soonest = 0, 0, 0, nil
    for _, e in ipairs(DB.entries) do
      if e.status == "active" then nA = nA + 1
      elseif e.status == "sold" then
        nS = nS + 1
        money = money + ns.Payout(e)
        if e.mailAt and (not soonest or e.mailAt < soonest) then soonest = e.mailAt end
      end
    end
    GameTooltip:AddDoubleLine(T("На аукционе:"), nA, 0.8, 0.8, 0.8, 1, 1, 1)
    GameTooltip:AddDoubleLine(T("Продано, в пути:"), nS, 0.8, 0.8, 0.8, 0.3, 1, 0.4)
    if money > 0 then GameTooltip:AddDoubleLine(T("Едет на почту:"), ns.Money(money), 0.8, 0.8, 0.8, 1, 1, 1) end
    if soonest then GameTooltip:AddDoubleLine(T("Ближайшая почта через:"), ns.Dur(soonest - time()), 0.8, 0.8, 0.8, 0.3, 1, 0.4) end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(T("Левый клик - открыть / закрыть окно аукционов"), 0.6, 1, 0.6)
    GameTooltip:AddLine(T("Правый клик - настройки"), 0.6, 1, 0.6)
    GameTooltip:AddLine(T("Зажмите и тяните - передвинуть эту кнопку"), 0.6, 0.6, 0.6)
    GameTooltip:Show()
  end)

-- Кнопка банков
local mmBank = MakeMinimapButton("AuctionPulseBankMinimapButton", ns.BANK_ICON or "Interface\\Icons\\INV_Box_02", "mmBankAngle", 235,
  function(_, button)
    if button == "RightButton" then ns.ToggleOptions() else ns.ToggleBanks() end
  end,
  function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText(T("AuctionPulse - банки персонажей"), 1, 0.82, 0)
    local n, money = 0, 0
    for _, ch in pairs(ns.BankChars()) do n = n + 1; money = money + (ch.money or 0) end
    GameTooltip:AddDoubleLine(T("Персонажей:"), n, 0.8, 0.8, 0.8, 1, 1, 1)
    GameTooltip:AddDoubleLine(T("Золото у всех:"), ns.Money(money), 0.8, 0.8, 0.8, 1, 1, 1)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(T("Левый клик - банки и сумки всех персонажей"), 0.6, 1, 0.6)
    GameTooltip:AddLine(T("Правый клик - настройки"), 0.6, 1, 0.6)
    GameTooltip:AddLine(T("Зажмите и тяните - передвинуть эту кнопку"), 0.6, 0.6, 0.6)
    GameTooltip:Show()
  end)

-- Кнопка выгодных рецептов
local mmCraft = MakeMinimapButton("AuctionPulseCraftMinimapButton", ns.CRAFT_ICON or "Interface\\Icons\\INV_Scroll_03", "mmCraftAngle", 270,
  function(_, button)
    if button == "RightButton" then ns.ToggleOptions() else ns.ToggleCraft() end
  end,
  function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText(T("AuctionPulse - выгодные рецепты"), 1, 0.82, 0)
    GameTooltip:AddLine(T("Какие рецепты купить на аукционе, чтобы заработать на крафте."), 0.85, 0.85, 0.85, true)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(T("Левый клик - открыть таблицу рецептов"), 0.6, 1, 0.6)
    GameTooltip:AddLine(T("Правый клик - настройки"), 0.6, 1, 0.6)
    GameTooltip:AddLine(T("Зажмите и тяните - передвинуть эту кнопку"), 0.6, 0.6, 0.6)
    GameTooltip:Show()
  end)

function ns.UpdateMinimap()
  DB.minimap = true
  mm:Show()
  if DB.minimapBank == false then mmBank:Hide() else mmBank:Show() end
  if DB.minimapCraft == false then mmCraft:Hide() else mmCraft:Show() end
  PlaceMinimap()
end

------------------------------------------------------------------------
-- Команды и меню аддонов
------------------------------------------------------------------------
SLASH_AUCTIONPULSE1 = "/aht"
SLASH_AUCTIONPULSE2 = "/apulse"
SLASH_AUCTIONPULSE3 = "/auctionpulse"
SlashCmdList.AUCTIONPULSE = function(msg)
  msg = (msg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
  if msg == "bank" or msg == "banks" or msg == "\208\177\208\176\208\189\208\186" then
    ns.ToggleBanks()
  elseif msg == "craft" or msg == "recipes" or msg == "scan" then
    if msg == "scan" then ns.StartCraftScan() else ns.ToggleCraft() end
  elseif msg == "config" or msg == "options" or msg == "settings" then
    ns.ToggleOptions()
  elseif msg == "test" then
    ns.TestToast()
  elseif msg == "move" then
    ns.ToastMoveMode(not ns.moving)
  elseif msg == "reset" then
    ns.ResetMainPos(); ns.ResetToastPos(); ns.ResetBankPos(); ns.ResetCraftPos()
    ns.Print(T("положение окна и уведомлений сброшено"))
  else
    ns.ShowMain()
  end
end

SLASH_AUCTIONPULSEBANK1 = "/apb"
SlashCmdList.AUCTIONPULSEBANK = function() ns.ToggleBanks() end

SLASH_AUCTIONPULSECRAFT1 = "/apr"
SlashCmdList.AUCTIONPULSECRAFT = function(msg)
  if (msg or ""):lower():find("scan") then ns.StartCraftScan() else ns.ToggleCraft() end
end

function AuctionPulse_OnCompartmentClick(_, button)
  if button == "RightButton" then ns.ToggleOptions()
  elseif IsShiftKeyDown() then ns.ToggleBanks()
  else ns.ShowMain() end
end

function ns.InitOptions(db)
  DB = db
  ns.UpdateMinimap()
  -- миникарта окончательно получает размер после входа в мир - ставим кнопку ещё раз
  local f = CreateFrame("Frame")
  f:RegisterEvent("PLAYER_ENTERING_WORLD")
  f:SetScript("OnEvent", function() ns.UpdateMinimap() end)
end
