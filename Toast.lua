-- AuctionPulse: всплывающие уведомления (перемещаемые)
local ADDON, ns = ...
local T = ns.T
local DB

local W, H, GAP, MAX = 310, 62, 6, 4
local BD = {
  bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
  edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
  tile = true, tileSize = 16, edgeSize = 14,
  insets = { left = 3, right = 3, top = 3, bottom = 3 },
}

local KIND = {
  sold      = { title = T("Продано!"),                        r = 0.35, g = 1,    b = 0.45, sound = "LOOT_WINDOW_COIN_SOUND" },
  mail      = { title = T("Деньги пришли на почту"),          r = 1,    g = 0.82, b = 0,    sound = "LOOT_WINDOW_COIN_SOUND" },
  expired   = { title = T("Не продано - вернулось на почту"), r = 1,    g = 0.5,  b = 0.3,  sound = "TELL_MESSAGE" },
  summary   = { title = T("Пока вас не было"),               r = 1,    g = 0.82, b = 0,    sound = "TELL_MESSAGE" },
  test      = { title = T("Продано! (пример)"),              r = 0.35, g = 1,    b = 0.45, sound = "LOOT_WINDOW_COIN_SOUND" },
}

local QC = {
  [0] = { 0.62, 0.62, 0.62 }, [1] = { 1, 1, 1 }, [2] = { 0.12, 1, 0 }, [3] = { 0, 0.44, 0.87 },
  [4] = { 0.64, 0.21, 0.93 }, [5] = { 1, 0.5, 0 }, [6] = { 0.9, 0.8, 0.5 }, [7] = { 0, 0.8, 1 },
}
function ns.QColor(q)
  local c = QC[q or 1] or QC[1]
  return c[1], c[2], c[3]
end

------------------------------------------------------------------------
-- Якорь (место, где появляются уведомления)
------------------------------------------------------------------------
local anchor = CreateFrame("Frame", "AuctionPulseToastAnchor", UIParent, "BackdropTemplate")
anchor:SetSize(W, H)
anchor:SetPoint("TOP", UIParent, "TOP", 0, -150)
anchor:SetFrameStrata("HIGH")
anchor:SetClampedToScreen(true)
anchor:SetMovable(true)
anchor:EnableMouse(false)
anchor:RegisterForDrag("LeftButton")
anchor:SetBackdrop(BD)
anchor:SetBackdropColor(0.1, 0.4, 0.1, 0)
anchor:SetBackdropBorderColor(0.3, 1, 0.4, 0)

anchor.label = anchor:CreateFontString(nil, "OVERLAY", "GameFontNormal")
anchor.label:SetPoint("TOP", anchor, "TOP", 0, -10)
anchor.label:SetText(T("Здесь появляются уведомления\n|cffccccccПеретащите мышкой в удобное место|r"))
anchor.label:Hide()

anchor.done = CreateFrame("Button", nil, anchor, "UIPanelButtonTemplate")
anchor.done:SetSize(90, 20)
anchor.done:SetPoint("TOP", anchor, "BOTTOM", 0, -4)
anchor.done:SetText(T("Готово"))
anchor.done:Hide()

local function SaveAnchor()
  local p, _, rp, x, y = anchor:GetPoint(1)
  DB.toastPos = { p = p, rp = rp, x = x, y = y }
end
anchor:SetScript("OnDragStart", function() anchor:StartMoving() end)
anchor:SetScript("OnDragStop", function() anchor:StopMovingOrSizing(); SaveAnchor() end)

function ns.ToastMoveMode(on)
  ns.moving = on
  anchor:EnableMouse(on)
  if on then
    anchor:SetBackdropColor(0.05, 0.3, 0.08, 0.6)
    anchor:SetBackdropBorderColor(0.3, 1, 0.4, 1)
    anchor.label:Show(); anchor.done:Show()
  else
    anchor:SetBackdropColor(0, 0, 0, 0)
    anchor:SetBackdropBorderColor(0, 0, 0, 0)
    anchor.label:Hide(); anchor.done:Hide()
  end
end
anchor.done:SetScript("OnClick", function() ns.ToastMoveMode(false) end)

function ns.ResetToastPos()
  DB.toastPos = nil
  anchor:ClearAllPoints()
  anchor:SetPoint("TOP", UIParent, "TOP", 0, -150)
end

function ns.ApplyToastScale()
  anchor:SetScale(DB.toastScale or 1)
end

------------------------------------------------------------------------
-- Сами уведомления
------------------------------------------------------------------------
local active, pool = {}, {}

local function Layout()
  for i, t in ipairs(active) do
    t:ClearAllPoints()
    t:SetPoint("TOP", anchor, "TOP", 0, -(i - 1) * (H + GAP))
  end
end

local function Release(t)
  if GameTooltip:IsOwned(t) then GameTooltip:Hide() end
  t:Hide()
  for i, x in ipairs(active) do
    if x == t then table.remove(active, i); break end
  end
  table.insert(pool, t)
  Layout()
end

local function DetailText(t)
  local e, kind = t.entry, t.kind
  if t.opts and t.opts.text then return t.opts.text end
  if not e then return "" end
  if kind == "sold" or kind == "test" then
    local s = "|cff33ff33+" .. ns.Money(ns.Payout(e)) .. "|r"
    if e.mailAt then
      local left = e.mailAt - time()
      if left > 0 then
        s = s .. T("  |cffccccccна почте через ") .. (e.mailApprox and "~" or "") .. ns.Dur(left) .. "|r"
      else
        s = s .. T("  |cffcccccc- уже на почте|r")
      end
    end
    return s
  elseif kind == "mail" then
    return "|cffffd100+" .. ns.Money(ns.Payout(e)) .. T("|r  |cffcccccc- заберите на почте|r")
  elseif kind == "expired" then
    return T("|cffccccccСрок аукциона") .. (e.duration and (" (" .. e.duration .. T(" ч)")) or "") .. T(" истёк|r")
  end
  return ""
end

local function CreateToast()
  local t = CreateFrame("Button", nil, anchor, "BackdropTemplate")
  t:SetSize(W, H)
  t:SetBackdrop(BD)
  t:SetBackdropColor(0.03, 0.03, 0.05, 0.94)
  t:RegisterForClicks("LeftButtonUp", "RightButtonUp")

  t.slot = t:CreateTexture(nil, "BORDER")
  t.slot:SetSize(44, 44)
  t.slot:SetPoint("LEFT", t, "LEFT", 9, 0)
  t.slot:SetColorTexture(0, 0, 0, 0.7)

  t.icon = t:CreateTexture(nil, "ARTWORK")
  t.icon:SetSize(42, 42)
  t.icon:SetPoint("CENTER", t.slot, "CENTER")
  t.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

  t.qb = t:CreateTexture(nil, "OVERLAY")
  t.qb:SetSize(42, 42)
  t.qb:SetPoint("CENTER", t.icon, "CENTER")
  t.qb:SetTexture("Interface\\Common\\WhiteIconFrame")

  t.cnt = t:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
  t.cnt:SetPoint("BOTTOMRIGHT", t.icon, "BOTTOMRIGHT", -2, 2)

  t.title = t:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  t.title:SetPoint("TOPLEFT", t.slot, "TOPRIGHT", 10, -1)
  t.title:SetPoint("RIGHT", t, "RIGHT", -10, 0)
  t.title:SetJustifyH("LEFT")

  t.name = t:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  t.name:SetPoint("TOPLEFT", t.title, "BOTTOMLEFT", 0, -3)
  t.name:SetPoint("RIGHT", t, "RIGHT", -10, 0)
  t.name:SetJustifyH("LEFT")
  t.name:SetWordWrap(false)

  t.detail = t:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  t.detail:SetPoint("TOPLEFT", t.name, "BOTTOMLEFT", 0, -3)
  t.detail:SetPoint("RIGHT", t, "RIGHT", -10, 0)
  t.detail:SetJustifyH("LEFT")
  t.detail:SetWordWrap(false)

  t.life = t:CreateTexture(nil, "OVERLAY")
  t.life:SetHeight(2)
  t.life:SetPoint("BOTTOMLEFT", t, "BOTTOMLEFT", 4, 4)

  t.flash = t:CreateTexture(nil, "OVERLAY")
  t.flash:SetPoint("TOPLEFT", t, "TOPLEFT", 3, -3)
  t.flash:SetPoint("BOTTOMRIGHT", t, "BOTTOMRIGHT", -3, 3)
  t.flash:SetColorTexture(1, 1, 1, 1)
  t.flash:SetBlendMode("ADD")

  t:SetScript("OnEnter", function(self)
    self.hover = true
    self:SetAlpha(1)
    if self.entry then
      ns.EntryTooltip(self, self.entry, "ANCHOR_BOTTOM")
    else
      GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
      GameTooltip:SetText("AuctionPulse", 1, 0.82, 0)
      GameTooltip:AddLine(T("Левый клик - открыть окно аукционов"), 0.8, 0.8, 0.8)
      GameTooltip:AddLine(T("Правый клик - закрыть уведомление"), 0.8, 0.8, 0.8)
      GameTooltip:Show()
    end
  end)
  t:SetScript("OnLeave", function(self)
    self.hover = false
    GameTooltip:Hide()
  end)
  t:SetScript("OnClick", function(self, button)
    if button == "LeftButton" then
      if IsShiftKeyDown() and self.entry and self.entry.link then
        pcall(HandleModifiedItemClick, self.entry.link)
        return
      end
      if self.opts and self.opts.onClick then self.opts.onClick() else ns.ShowMain(true) end
    end
    Release(self)
  end)

  t:SetScript("OnUpdate", function(self, el)
    if not self.hover then self.age = self.age + el end
    local a = math.min(1, self.age / 0.25)
    local dur = self.dur or 0
    if dur > 0 then
      local left = dur - self.age
      if left <= 0 then Release(self); return end
      a = math.min(a, left / 0.6)
      self.life:SetWidth(math.max(1, (W - 8) * left / dur))
    end
    if self.hover then a = 1 end
    self:SetAlpha(a)
    self.flash:SetAlpha(math.max(0, 0.3 - self.age * 0.6))
    self.tick = (self.tick or 0) + el
    if self.tick >= 1 then
      self.tick = 0
      self.detail:SetText(DetailText(self))
    end
  end)
  return t
end

-- kind: sold / mail / expired / summary / test
function ns.Toast(kind, e, opts)
  if not DB then return end
  local k = KIND[kind] or KIND.summary
  local t = table.remove(pool) or CreateToast()
  table.insert(active, 1, t)
  while #active > MAX do Release(active[#active]) end

  t.kind, t.entry, t.opts = kind, e, opts
  t.age, t.tick, t.hover = 0, 0, false
  t.dur = DB.toastTime or 12

  t:SetBackdropBorderColor(k.r, k.g, k.b, 1)
  t.title:SetText((opts and opts.title) or k.title)
  t.title:SetTextColor(k.r, k.g, k.b)
  t.life:SetColorTexture(k.r, k.g, k.b, 0.8)
  if t.dur > 0 then t.life:Show() else t.life:Hide() end

  if e then
    t.icon:SetTexture(e.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
    local r, g, b = ns.QColor(e.q)
    t.name:SetText(e.name or T("Неизвестный предмет"))
    t.name:SetTextColor(r, g, b)
    if e.q and e.q >= 2 then t.qb:SetVertexColor(r, g, b); t.qb:Show() else t.qb:Hide() end
    if (e.count or 1) > 1 then t.cnt:SetText(e.count) else t.cnt:SetText("") end
  else
    t.icon:SetTexture((opts and opts.icon) or "Interface\\Icons\\INV_Letter_15")
    t.name:SetText((opts and opts.name) or T("Аукцион"))
    t.name:SetTextColor(1, 1, 1)
    t.qb:Hide()
    t.cnt:SetText("")
  end
  t.detail:SetText(DetailText(t))
  t:SetAlpha(0)
  t:Show()
  Layout()

  if DB.sound and SOUNDKIT and SOUNDKIT[k.sound] then pcall(PlaySound, SOUNDKIT[k.sound]) end
end

function ns.TestToast()
  local e = {
    name = T("Тестовая вещь"), icon = "Interface\\Icons\\INV_Chest_Cloth_21", q = 3, count = 1,
    buyout = 125000, deposit = 1500, cut = 0.05, duration = 8, status = "sold",
    postedAt = time() - 3600, soldAt = time(), mailAt = time() + (DB.mailDelay or 60) * 60,
  }
  -- настоящая вещь из сумки выглядит лучше, если она есть
  local CC = C_Container
  if CC and CC.GetContainerItemInfo then
    for bag = 0, 4 do
      for slot = 1, (ns.S(CC.GetContainerNumSlots, bag) or 0) do
        local info = ns.S(CC.GetContainerItemInfo, bag, slot)
        if info and info.hyperlink and (info.quality or 0) >= 2 then
          e.link, e.icon, e.q, e.itemID = info.hyperlink, info.iconFileID, info.quality, info.itemID
          e.name = ns.NameFromLink(info.hyperlink)
          break
        end
      end
      if e.link then break end
    end
  end
  ns.Toast("test", e)
end

function ns.InitToasts(db)
  DB = db
  if DB.toastPos and DB.toastPos.p then
    anchor:ClearAllPoints()
    anchor:SetPoint(DB.toastPos.p, UIParent, DB.toastPos.rp or DB.toastPos.p, DB.toastPos.x or 0, DB.toastPos.y or 0)
  end
  ns.ApplyToastScale()
end
