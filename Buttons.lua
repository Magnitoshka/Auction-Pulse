-- AuctionPulse: значки у окна банка и у рюкзака. Клик - список персонажей,
-- выбор персонажа - окно с его сумками и банком.
local ADDON, ns = ...
local T = ns.T
local DB

------------------------------------------------------------------------
-- Меню выбора персонажа
------------------------------------------------------------------------
local BD = {
  bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
  edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
  tile = true, tileSize = 16, edgeSize = 14,
  insets = { left = 3, right = 3, top = 3, bottom = 3 },
}
local ROW_H, MENU_W = 22, 210

local menu = CreateFrame("Frame", "AuctionPulseCharMenu", UIParent, "BackdropTemplate")
menu:SetSize(MENU_W, 40)
menu:SetFrameStrata("FULLSCREEN_DIALOG")
menu:SetClampedToScreen(true)
menu:EnableMouse(true)
menu:SetBackdrop(BD)
menu:SetBackdropColor(0.03, 0.03, 0.05, 0.97)
menu:SetBackdropBorderColor(0.85, 0.65, 0.25, 1)
menu:Hide()
table.insert(UISpecialFrames, "AuctionPulseCharMenu")

local mtitle = menu:CreateFontString(nil, "OVERLAY", "GameFontNormal")
mtitle:SetPoint("TOPLEFT", menu, "TOPLEFT", 10, -8)
mtitle:SetText(T("Чей инвентарь и банк показать?"))

local rows = {}
local function CreateRow()
  local b = CreateFrame("Button", nil, menu)
  b:SetHeight(ROW_H)
  b.hl = b:CreateTexture(nil, "HIGHLIGHT")
  b.hl:SetAllPoints(b)
  b.hl:SetColorTexture(1, 0.85, 0.4, 0.15)
  b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  b.text:SetPoint("LEFT", b, "LEFT", 8, 0)
  b.text:SetJustifyH("LEFT")
  b.right = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  b.right:SetPoint("RIGHT", b, "RIGHT", -6, 0)
  b:SetScript("OnClick", function(self)
    menu:Hide()
    ns.OpenBanksFor(self.key, self.mode)
  end)
  return b
end

local function SortedKeys()
  local list, myRealm, mine = {}, GetRealmName(), ns.MyBankKey()
  for key, ch in pairs(ns.BankChars()) do list[#list + 1] = { key = key, ch = ch } end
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

function ns.ShowCharMenu(owner, side)
  if menu:IsShown() and menu.owner == owner then menu:Hide(); return end
  menu.owner = owner
  local entries = {}
  local myRealm = GetRealmName()
  for _, x in ipairs(SortedKeys()) do
    local ch = x.ch
    local label = ns.ColoredName(ch)
    if x.key == ns.MyBankKey() then label = label .. T(" |cffaaaaaa(вы)|r") end
    local right = (ch.realm ~= myRealm and ch.realm) or (ch.bank and "" or T("|cffff8040банк ?|r"))
    entries[#entries + 1] = { key = x.key, mode = "all", text = label, right = right }
  end
  entries[#entries + 1] = { key = "*", mode = "all", text = T("|cffffd100Все персонажи вместе|r"), right = "" }
  if ns.BankWarband() then
    entries[#entries + 1] = { key = "warband", mode = "bank", text = T("|cff66ccffБанк отряда|r"), right = "" }
  end
  local y = 28
  for i, e in ipairs(entries) do
    local b = rows[i] or CreateRow()
    rows[i] = b
    b.key, b.mode = e.key, e.mode
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", menu, "TOPLEFT", 4, -y)
    b:SetPoint("TOPRIGHT", menu, "TOPRIGHT", -4, -y)
    b.text:SetText(e.text)
    b.right:SetText(e.right or "")
    b:Show()
    y = y + ROW_H
  end
  for i = #entries + 1, #rows do rows[i]:Hide() end
  menu:SetHeight(y + 8)
  menu:ClearAllPoints()
  if side == "left" then
    menu:SetPoint("TOPRIGHT", owner, "TOPLEFT", -2, 0)
  else
    menu:SetPoint("TOPLEFT", owner, "TOPRIGHT", 2, 0)
  end
  menu:Show()
end

-- Клик мимо меню - закрыть
local closer = CreateFrame("Frame")
pcall(closer.RegisterEvent, closer, "GLOBAL_MOUSE_DOWN")
closer:SetScript("OnEvent", function()
  if menu:IsShown() and not menu:IsMouseOver() and not (menu.owner and menu.owner:IsMouseOver()) then
    menu:Hide()
  end
end)

------------------------------------------------------------------------
-- Значки
------------------------------------------------------------------------
local function MakeIcon(name, side, tipText)
  local b = CreateFrame("Button", name, UIParent)
  b:SetSize(34, 34)
  b:SetFrameStrata("HIGH")
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints(b)
  b.bg:SetColorTexture(0, 0, 0, 0.7)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetPoint("TOPLEFT", b, "TOPLEFT", 2, -2)
  b.icon:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -2, 2)
  b.icon:SetTexture(ns.BANK_ICON or "Interface\\Icons\\INV_Box_02")
  b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  b.border = b:CreateTexture(nil, "OVERLAY")
  b.border:SetAllPoints(b)
  b.border:SetTexture("Interface\\Common\\WhiteIconFrame")
  b.border:SetVertexColor(0.95, 0.75, 0.3)
  b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
  b:SetPushedTexture("Interface\\Buttons\\UI-Quickslot-Depress")
  b:SetScript("OnClick", function(self, button)
    if self.help then self.help:Dismiss() end
    if button == "RightButton" then
      ns.OpenBanksFor(ns.MyBankKey(), "all")
    else
      ns.ShowCharMenu(self, side)
    end
  end)
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, side == "left" and "ANCHOR_LEFT" or "ANCHOR_RIGHT")
    GameTooltip:SetText(T("AuctionPulse - банки персонажей"), 1, 0.82, 0)
    GameTooltip:AddLine(tipText, 0.85, 0.85, 0.85, true)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(T("Левый клик - выбрать персонажа"), 0.6, 1, 0.6)
    GameTooltip:AddLine(T("Правый клик - текущий персонаж"), 0.6, 1, 0.6)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  b:SetScript("OnHide", function(self) if menu.owner == self then menu:Hide() end end)
  b:Hide()
  return b
end

local bankIcon = MakeIcon("AuctionPulseBankIcon", "right",
  T("Посмотреть инвентарь и банк любого вашего персонажа."))
local bagIcon = MakeIcon("AuctionPulseBagIcon", "left",
  T("Посмотреть сумки и банк любого вашего персонажа - где бы вы ни были."))
bagIcon:SetSize(18, 18)

-- 1) Справа от окна банка
local function AttachBank()
  local f = _G.BankFrame
  if not f or bankIcon.host == f then return end
  bankIcon.host = f
  bankIcon:SetParent(f)
  bankIcon:SetFrameStrata("HIGH")
  bankIcon:ClearAllPoints()
  bankIcon:SetPoint("TOPLEFT", f, "TOPRIGHT", 4, -6)
  bankIcon:Show()
end

-- 2) Слева от рюкзака (отдельные сумки или "все сумки в одной")
local function IsBackpackFrame(f)
  if not f or not f.IsShown or not f:IsShown() then return false end
  if f == _G.ContainerFrameCombinedBags then return true end
  local ok, id = pcall(f.GetID, f)
  return ok and id == 0
end

local function FindBackpack()
  if IsBackpackFrame(_G.ContainerFrameCombinedBags) then return _G.ContainerFrameCombinedBags end
  for i = 1, (NUM_CONTAINER_FRAMES or 13) do
    local f = _G["ContainerFrame" .. i]
    if IsBackpackFrame(f) then return f end
  end
end

-- Открыть окно банков вместе с сумками (настройка) и закрыть вместе с ними
local bagsWereOpen = false
local function AutoOpen(open)
  if not DB or open == bagsWereOpen then return end
  bagsWereOpen = open
  if not DB.bagsAutoOpen then return end
  local bf = ns.bankFrame
  if open then
    if bf and not bf:IsShown() then
      ns.autoOpened = true
      ns.OpenBanksFor(DB.bankSel or "*", "bags")
    end
  elseif ns.autoOpened then
    ns.autoOpened = false
    if bf and bf:IsShown() then ns.ToggleBanks(false) end
  end
end

local function UpdateBagIcon()
  local f = FindBackpack()
  AutoOpen(f ~= nil)
  if DB and DB.bagIcons == false then bagIcon:Hide(); return end
  if f then
    do
      bagIcon.host = f
      bagIcon:ClearAllPoints()
      -- в полоске с деньгами внизу рюкзака, слева (там пусто)
      local name = f.GetName and f:GetName()
      local money = f.MoneyFrame or (name and _G[name .. "MoneyFrame"])
      local y = 14
      if money and money.GetCenter and f.GetBottom then
        local _, my = money:GetCenter()
        local fb = f:GetBottom()
        if my and fb then y = my - fb end
      end
      bagIcon:SetPoint("LEFT", f, "BOTTOMLEFT", 12, y)
    end
    bagIcon:Show()
  else
    bagIcon.host = nil
    bagIcon:Hide()
  end
end

local function Later() if C_Timer and C_Timer.After then C_Timer.After(0, UpdateBagIcon) else UpdateBagIcon() end end

local function HookBagFrames()
  local list = { _G.ContainerFrameCombinedBags }
  for i = 1, (NUM_CONTAINER_FRAMES or 13) do list[#list + 1] = _G["ContainerFrame" .. i] end
  for _, f in pairs(list) do
    if f and f.HookScript and not f.apHooked then
      f.apHooked = true
      f:HookScript("OnShow", Later)
      f:HookScript("OnHide", Later)
    end
  end
end

function ns.ApplyBagIcons()
  if not DB then return end
  if DB.bagIcons == false then
    bankIcon:Hide()
    bagIcon:Hide()
  else
    AttachBank()
    if bankIcon.host then bankIcon:Show() end
    UpdateBagIcon()
  end
end


------------------------------------------------------------------------
-- Подсказка при первом появлении кнопки: свечение, прыгающая стрелка
-- и табличка «Понятно». Один раз на учётную запись.
------------------------------------------------------------------------
local HBD = {
  bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
  edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
  tile = true, tileSize = 16, edgeSize = 16,
  insets = { left = 4, right = 4, top = 4, bottom = 4 },
}

-- dir = "up": табличка над кнопкой, стрелка вниз; "down": под кнопкой, стрелка вверх
local function AttachHelp(icon, key, text, dir, titleText)
  local h = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
  h:SetFrameStrata("FULLSCREEN_DIALOG")
  h:SetClampedToScreen(true)
  h:EnableMouse(true)
  h:SetWidth(250)
  h:SetBackdrop(HBD)
  h:SetBackdropColor(0.05, 0.04, 0.02, 0.96)
  h:SetBackdropBorderColor(1, 0.82, 0.2, 1)
  h:Hide()

  local title = h:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("TOPLEFT", h, "TOPLEFT", 12, -11)
  title:SetWidth(226)
  title:SetJustifyH("LEFT")
  title:SetText(titleText or T("Новое: банки персонажей"))

  local body = h:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  body:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
  body:SetWidth(226)
  body:SetJustifyH("LEFT")
  body:SetSpacing(2)
  body:SetText(text)

  local ok = CreateFrame("Button", nil, h, "UIPanelButtonTemplate")
  ok:SetSize(110, 22)
  ok:SetPoint("BOTTOMRIGHT", h, "BOTTOMRIGHT", -10, 9)
  ok:SetText(T("Понятно"))

  -- свечение вокруг кнопки
  local glow = h:CreateTexture(nil, "OVERLAY")
  glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
  glow:SetBlendMode("ADD")
  glow:SetVertexColor(1, 0.85, 0.3)

  local arrow = h:CreateTexture(nil, "OVERLAY")
  arrow:SetTexture("Interface\\Buttons\\UI-MicroStream-Yellow")
  arrow:SetSize(32, 32)
  if dir == "down" then arrow:SetTexCoord(0, 1, 1, 0) end

  local function Place(bounce)
    arrow:ClearAllPoints()
    h:ClearAllPoints()
    if dir == "down" then
      arrow:SetPoint("TOP", icon, "BOTTOM", 0, -2 - bounce)
      h:SetPoint("TOP", icon, "BOTTOM", 0, -30)
    else
      arrow:SetPoint("BOTTOM", icon, "TOP", 0, 2 + bounce)
      h:SetPoint("BOTTOM", icon, "TOP", 0, 30)
    end
  end

  function h:Dismiss()
    ns.SetHelpFlag(key)
    self:Hide()
  end
  ok:SetScript("OnClick", function() h:Dismiss() end)

  function h:Try()
    if ns.GetHelpFlag(key) or not icon:IsVisible() then return end
    local w = icon:GetWidth() or 20
    glow:ClearAllPoints()
    glow:SetPoint("CENTER", icon, "CENTER", 0, 0)
    glow:SetSize(w * 2.1, w * 2.1)
    h:SetHeight(11 + (title:GetStringHeight() or 14) + 6 + (body:GetStringHeight() or 30) + 12 + 22 + 10)
    h.t = 0
    Place(0)
    h:Show()
  end

  h:SetScript("OnUpdate", function(self, el)
    if not icon:IsVisible() then self:Hide(); return end
    self.t = (self.t or 0) + el
    Place(math.abs(math.sin(self.t * 4)) * 6)
    glow:SetAlpha(0.45 + 0.45 * math.abs(math.sin(self.t * 3)))
  end)

  icon.help = h
  icon:HookScript("OnShow", function()
    if C_Timer and C_Timer.After then C_Timer.After(0.2, function() h:Try() end) else h:Try() end
  end)
  icon:HookScript("OnHide", function() h:Hide() end)
  return h
end

AttachHelp(bagIcon, "bag",
  T("Нажмите на этот сундучок, чтобы посмотреть сумки и банк любого вашего персонажа - где бы вы ни были, не подходя к банку."),
  "up")
AttachHelp(bankIcon, "bank",
  T("Этот сундучок показывает банки и сумки всех ваших персонажей. Банк каждого персонажа запоминается, когда он его открывает."),
  "down")

------------------------------------------------------------------------
-- 3) Значок «Выгодные рецепты» справа от окна аукциона
------------------------------------------------------------------------
local ahIcon = CreateFrame("Button", "AuctionPulseAHIcon", UIParent)
ahIcon:SetSize(34, 34)
ahIcon:SetFrameStrata("HIGH")
ahIcon:RegisterForClicks("LeftButtonUp", "RightButtonUp")
do
  local bg = ahIcon:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints(ahIcon)
  bg:SetColorTexture(0, 0, 0, 0.7)
  local ic = ahIcon:CreateTexture(nil, "ARTWORK")
  ic:SetPoint("TOPLEFT", ahIcon, "TOPLEFT", 2, -2)
  ic:SetPoint("BOTTOMRIGHT", ahIcon, "BOTTOMRIGHT", -2, 2)
  ic:SetTexture(ns.CRAFT_ICON or "Interface\\Icons\\INV_Scroll_03")
  ic:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  local border = ahIcon:CreateTexture(nil, "OVERLAY")
  border:SetAllPoints(ahIcon)
  border:SetTexture("Interface\\Common\\WhiteIconFrame")
  border:SetVertexColor(0.95, 0.75, 0.3)
end
ahIcon:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
ahIcon:SetPushedTexture("Interface\\Buttons\\UI-Quickslot-Depress")
ahIcon:SetScript("OnClick", function(self, button)
  if self.help then self.help:Dismiss() end
  if button == "RightButton" then ns.StartCraftScan() else ns.ToggleCraft() end
end)
ahIcon:SetScript("OnEnter", function(self)
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  GameTooltip:SetText(T("AuctionPulse - выгодные рецепты"), 1, 0.82, 0)
  GameTooltip:AddLine(T("Какие рецепты купить на аукционе, чтобы заработать на крафте."), 0.85, 0.85, 0.85, true)
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine(T("Левый клик - открыть таблицу рецептов"), 0.6, 1, 0.6)
  GameTooltip:AddLine(T("Правый клик - сканировать аукцион"), 0.6, 1, 0.6)
  local left = ns.CraftScanLeft and ns.CraftScanLeft() or 0
  if left > 0 then GameTooltip:AddLine(string.format(T("Полный скан снова через %s, быстрый - сейчас"), ns.Dur(left)), 1, 0.5, 0.3) end
  GameTooltip:Show()
end)
ahIcon:SetScript("OnLeave", function() GameTooltip:Hide() end)
ahIcon:Hide()

function ns.ApplyAHIcon()
  if not DB then return end
  local f = _G.AuctionHouseFrame or _G.AuctionFrame
  if DB.craftAHIcon == false or not f then ahIcon:Hide(); return end
  if ahIcon.host ~= f then
    ahIcon.host = f
    ahIcon:SetParent(f)
    ahIcon:SetFrameStrata("HIGH")
    ahIcon:ClearAllPoints()
    ahIcon:SetPoint("TOPLEFT", f, "TOPRIGHT", 4, -6)
  end
  ahIcon:Show()
end

AttachHelp(ahIcon, "craft",
  T("Здесь видно, какие рецепты купить на аукционе, чтобы заработать на крафте. Правый клик - просканировать аукцион."),
  "down", T("Новое: выгодные рецепты"))

-- Приветствие при самом первом входе: подсказывает открыть сумки
local function Welcome()
  if not DB or ns.GetHelpFlag("intro") or ns.GetHelpFlag("bag") then return end
  ns.SetHelpFlag("intro")
  ns.Toast("summary", nil, {
    title = T("Новое: банки персонажей"),
    name = "AuctionPulse",
    icon = ns.BANK_ICON,
    text = T("Откройте сумки - внизу рюкзака появилась кнопка"),
    onClick = function() if OpenAllBags then pcall(OpenAllBags) elseif ToggleBackpack then pcall(ToggleBackpack) end end,
  })
end

function ns.ShowHelpAgain()
  ns.ResetHelp()
  if bagIcon.help and bagIcon:IsVisible() then bagIcon.help:Try() end
  if bankIcon.help and bankIcon:IsVisible() then bankIcon.help:Try() end
  if ahIcon.help and ahIcon:IsVisible() then ahIcon.help:Try() end
  ns.Print(T("подсказки покажутся снова, когда появятся кнопки"))
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
pcall(ev.RegisterEvent, ev, "BANKFRAME_OPENED")
pcall(ev.RegisterEvent, ev, "BAG_OPEN")
pcall(ev.RegisterEvent, ev, "AUCTION_HOUSE_SHOW")
pcall(ev.RegisterEvent, ev, "PLAYER_INTERACTION_MANAGER_FRAME_SHOW")
ev:SetScript("OnEvent", function(_, event, a1)
  if not DB then return end
  if event == "AUCTION_HOUSE_SHOW" or event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" then
    local PIT = Enum and Enum.PlayerInteractionType
    if event == "AUCTION_HOUSE_SHOW" or (PIT and a1 == PIT.Auctioneer) then
      if C_Timer and C_Timer.After then C_Timer.After(0, ns.ApplyAHIcon) else ns.ApplyAHIcon() end
    end
    if event ~= "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" then return end
  end
  if event == "PLAYER_LOGIN" then
    HookBagFrames()
    if C_Timer and C_Timer.After then C_Timer.After(6, Welcome) end
  end
  if event == "BANKFRAME_OPENED" then
    -- открытие банка открывает и сумки - проверяем оба места
    HookBagFrames()
  end
  ns.ApplyBagIcons()
  Later()
end)

function ns.InitButtons(db)
  DB = db
end
