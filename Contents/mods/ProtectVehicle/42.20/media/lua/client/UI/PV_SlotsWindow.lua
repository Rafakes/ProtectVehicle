--[[
    ProtectVehicle - PV_SlotsWindow.lua
    Slots de protecao: limite da role e aluguel com pontos.
    B42.x - Multiplayer.

    Desenha o que o servidor mandou em PV.mySlots (comando "pvSlots"). Nenhuma
    decisao de preco, limite ou saldo acontece aqui: tudo isso e conferido de
    novo no servidor quando o botao e clicado. O cliente so pinta e pede.

    As linhas de aluguel tem botoes de verdade (renovar, auto-renovar), entao
    nao cabem numa lista de rolagem: os botoes sao filhos de um painel e
    refeitos a cada atualizacao; o texto de cada linha e desenhado no
    prerender do painel, a partir de PV.mySlots.

    Visual: padrao do servidor (ver PV_UIStyle.lua). Texto do cartao desenhado
    direto (sem ISLabel) porque so assim da para cortar na largura, usar os
    tokens de cor e por chip de estado na carencia.
--]]

if not isClient() and isServer() then return end

require "ISUI/ISButton"
require "UI/PV_UIShared"

PV = PV or {}
PV.UI = PV.UI or {}

local S = PV.UI.S

PV.UI.SlotsWindow = PV.UI.WindowBase:derive("PV.UI.SlotsWindow")

-- ============================================================
-- Medidas
--
-- A janela e as caixas saem do mesmo calculo. Filhos de ISUIElement nao sao
-- recortados pelo pai: o que passa da altura da caixa continua sendo
-- desenhado e acaba escondido atras da caixa seguinte, que e pintada depois.
-- Por isso cada altura aqui soma TUDO que vai dentro (CardPanel.heightFor
-- acrescenta a faixa do titulo e o padding).
-- ============================================================
local LIST_ROWS = 3   -- linhas de aluguel visiveis sem apertar a janela

local function layoutMetrics()
    local L = {}

    L.gap       = S.space.md
    L.rowH      = S.rowH("body")
    L.btnH      = S.btnH
    L.lineH     = S.btnH + S.space.xs
    L.headlineH = S.snap(S.fontH.section + S.space.xs)
    L.chipH     = S.chipH()

    -- 1. Seu limite: manchete + 3 linhas + chip de carencia
    L.limitH = PV.UI.CardPanel.heightFor(L.headlineH + S.space.xs + (L.rowH * 3) + L.chipH)
    -- 2. Alugar: 2 botoes + nota
    L.buyH   = PV.UI.CardPanel.heightFor((L.btnH * 2) + S.space.xs + L.gap + L.rowH)
    -- 3. Meus alugueis: altura desejada; a real sai do que sobrar na janela
    L.listH  = PV.UI.CardPanel.heightFor(L.lineH * LIST_ROWS)

    L.footH  = L.rowH
    L.totalH = S.titleBarH() + S.padWindow
             + L.limitH + L.gap + L.buyH + L.gap + L.listH + L.gap + L.footH
             + S.padWindow

    return L
end

-- ============================================================
-- Formatacao
-- ============================================================
local function fmtPoints(v)
    v = tonumber(v) or 0
    if v == math.floor(v) then return tostring(math.floor(v)) end
    return string.format("%.2f", v)
end

--- Quanto falta para vencer, em texto curto.
local function remainingText(expires)
    local now = (getTimestamp and getTimestamp()) or 0
    local secs = (tonumber(expires) or 0) - now
    if secs <= 0 then return getText("UI_PV_Slots_Expired") end
    if secs < 3600 then
        return getText("UI_PV_Slots_LeftMin", tostring(math.floor(secs / 60)))
    end
    if secs < 86400 then
        return getText("UI_PV_Slots_LeftHour", tostring(math.floor(secs / 3600)))
    end
    return getText("UI_PV_Slots_LeftDay", tostring(math.floor(secs / 86400)))
end

local function slotsText(n)
    n = tonumber(n) or 0
    if n == 1 then return getText("UI_PV_Slots_OneSlot") end
    return getText("UI_PV_Slots_NSlots", tostring(n))
end

local function slots()
    return (type(PV.mySlots) == "table") and PV.mySlots or nil
end

-- ============================================================
-- Construcao
-- ============================================================
function PV.UI.SlotsWindow:createChildren()
    PV.UI.WindowBase.createChildren(self)
    self:buildLayout()
end

function PV.UI.SlotsWindow:buildLayout()
    local L = layoutMetrics()
    local GAP = L.gap

    self.L = L

    local cx, cy, cw, ch = self:contentRect()
    self.footY = cy + ch - L.footH

    -- ========================================================
    -- 1. Seu limite (so texto: desenhado no prerender do cartao)
    -- ========================================================
    self.cardLimit = PV.UI.CardPanel:new(cx, cy, cw, L.limitH, getText("UI_PV_Slots_SectionLimit"))
    self.cardLimit:initialise(); self.cardLimit:instantiate()
    self:addChild(self.cardLimit)

    local win = self
    self.cardLimit.prerender = function(panel)
        PV.UI.CardPanel.prerender(panel)
        win:drawLimit(panel)
    end

    -- ========================================================
    -- 2. Alugar
    -- ========================================================
    local buyY = cy + L.limitH + GAP
    self.cardBuy = PV.UI.CardPanel:new(cx, buyY, cw, L.buyH, getText("UI_PV_Slots_SectionRent"))
    self.cardBuy:initialise(); self.cardBuy:instantiate()
    self:addChild(self.cardBuy)

    self.cardBuy.prerender = function(panel)
        PV.UI.CardPanel.prerender(panel)
        win:drawBuy(panel)
    end

    local bx, by, bw = self.cardBuy:getInnerRect()
    local buyBtnW = math.floor(160 * S.scale)
    if buyBtnW > math.floor(bw * 0.5) then buyBtnW = math.floor(bw * 0.5) end

    self.buyGeom = {
        x = bx, y = by, btnW = buyBtnW,
        labelX = bx + buyBtnW + GAP,
        labelW = bw - buyBtnW - GAP,
        noteY = by + (L.btnH * 2) + S.space.xs + GAP,
        noteW = bw,
    }

    self.buyButtons = {}
    for i = 1, 2 do
        local yy = by + ((i - 1) * (L.btnH + S.space.xs))
        local btn = PV.UI.Button(bx, yy, buyBtnW, L.btnH, "", self, self.onRentClick,
            { kind = "primary", icon = "coin", internal = "pack" .. i })
        btn.pvPack = i
        self.cardBuy:addChild(btn)
        self.buyButtons[i] = btn
    end

    -- ========================================================
    -- 3. Meus alugueis
    -- ========================================================
    local listY = buyY + L.buyH + GAP
    local listH = self.footY - GAP - listY
    local minListH = PV.UI.CardPanel.heightFor(L.lineH)
    if listH < minListH then listH = minListH end

    self.cardRentals = PV.UI.CardPanel:new(cx, listY, cw, listH, getText("UI_PV_Slots_SectionMine"))
    self.cardRentals:initialise(); self.cardRentals:instantiate()
    self:addChild(self.cardRentals)

    local rx, ry, rw, rh = self.cardRentals:getInnerRect()
    self.rentalsBox = ISPanel:new(rx, ry, rw, rh)
    self.rentalsBox.background = false
    self.rentalsBox.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    self.rentalsBox.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    self.rentalsBox:initialise(); self.rentalsBox:instantiate()
    self.rentalsBox.prerender = function(panel)
        win:drawRentals(panel)
    end
    self.cardRentals:addChild(self.rentalsBox)
    self.rentalRows = {}

    -- ========================================================
    -- 4. Rodape: saldo (desenhado no prerender) e atualizar
    -- ========================================================
    local refreshW = math.floor(112 * S.scale)
    self.btnRefresh = PV.UI.Button(cx + cw - refreshW, self.footY - S.space.xs, refreshW, L.btnH,
        getText("UI_PV_Slots_Refresh"), self, self.onRefreshClick,
        { icon = "refresh", internal = "btnRefresh" })
    self:addChild(self.btnRefresh)
    self.balanceW = cw - refreshW - GAP

    self:refreshAll()
end

-- ============================================================
-- Desenho do conteudo
-- ============================================================
function PV.UI.SlotsWindow:drawLimit(panel)
    local L = self.L
    local ix, iy, iw = panel:getInnerRect()
    local s = slots()

    if not s then
        S.text(panel, getText("UI_PV_Slots_Loading"), ix, iy, "label", "section")
        return
    end

    local base   = tonumber(s.base) or 0
    local rented = tonumber(s.rented) or 0
    local grace  = tonumber(s.grace) or 0
    local used   = tonumber(s.used) or 0
    local total  = base + rented + grace

    local y = iy
    S.text(panel, S.truncate(getText("UI_PV_Slots_Headline", tostring(total), tostring(used)), iw, "section"),
        ix, y, "text", "section")
    y = y + L.headlineH + S.space.xs

    -- Os dois patamares aparecem sempre: o jogador precisa ver quanto vale ser
    -- apoiador mesmo quando nao e. O ativo fica em `text`, o outro em `dim`.
    local isSup = (s.supporter == true)

    S.text(panel, S.truncate(getText("UI_PV_Slots_TierBase", tostring(s.tierBase or 0)), iw, "body"),
        ix, y, isSup and "dim" or "text", "body")
    y = y + L.rowH

    S.text(panel, S.truncate(getText("UI_PV_Slots_TierSupporter", tostring(s.tierSupporter or 0)), iw, "body"),
        ix, y, isSup and "text" or "dim", "body")
    y = y + L.rowH

    S.text(panel, S.truncate(getText("UI_PV_Slots_RentedLine", tostring(rented), tostring(s.maxRented or 0)), iw, "body"),
        ix, y, "label", "body")
    y = y + L.rowH

    -- Aviso de carencia: e a unica coisa nesta janela que pode custar um
    -- veiculo ao jogador, entao vira chip de estado com o prazo na frente.
    if grace > 0 then
        local txt = getText("UI_PV_Slots_GraceWarn", remainingText(s.graceUntil))
        S.chip(panel, ix, y, S.truncate(txt, iw - (2 * S.space.sm) - 20, "body"), "bad", "warning")
    end
end

function PV.UI.SlotsWindow:drawBuy(panel)
    local g = self.buyGeom
    local L = self.L
    local s = slots()
    if not (g and s) then return end

    local currency = tostring(s.currency or "zPoints")
    local packs = (type(s.packs) == "table") and s.packs or {}

    for i = 1, 2 do
        local p = packs[i]
        if p then
            local y = g.y + ((i - 1) * (L.btnH + S.space.xs))
            local txt = getText("UI_PV_Slots_RentPrice",
                fmtPoints(p.price) .. " " .. currency, tostring(s.days or 7))
            S.text(panel, S.truncate(txt, g.labelW, "body"), g.labelX,
                y + math.floor((L.btnH - S.fontH.body) / 2), "label", "body")
        end
    end

    if s.enabled ~= true then
        S.text(panel, S.truncate(getText("UI_PV_Slots_Unavailable"), g.noteW, "body"),
            g.x, g.noteY, "warn", "body")
    end
end

function PV.UI.SlotsWindow:drawRentals(panel)
    local L = self.L
    local s = slots() or {}
    local rentals = (type(s.rentals) == "table") and s.rentals or {}

    if #rentals == 0 then
        S.text(panel, getText("UI_PV_Slots_NoRentals"), 0, 0, "dim", "body")
        return
    end

    local maxRows = self.maxRentalRows or 0
    local textW = self.rentalTextW or panel.width

    for i = 1, math.min(#rentals, maxRows) do
        local r = rentals[i]
        local y = (i - 1) * L.lineH
        local txt = slotsText(r.slots) .. "  " .. getText("UI_PV_Slots_Dot") .. "  " .. remainingText(r.expires)
        S.text(panel, S.truncate(txt, textW, "body"), 0,
            y + math.floor((L.btnH - S.fontH.body) / 2), "text", "body")
    end

    if #rentals > maxRows then
        S.text(panel, getText("UI_PV_Slots_More", tostring(#rentals - maxRows)), 0,
            maxRows * L.lineH, "dim", "body")
    end
end

function PV.UI.SlotsWindow:prerender()
    PV.UI.WindowBase.prerender(self)
    if self.isCollapsed then return end

    local s = slots()
    if not (s and self.footY) then return end

    local cx = select(1, self:contentRect())
    local txt = getText("UI_PV_Slots_Balance", tostring(s.currency or "zPoints"), fmtPoints(s.balance))
    S.text(self, S.truncate(txt, self.balanceW or self.width, "body"), cx,
        self.footY + math.floor((self.L.footH - S.fontH.body) / 2), "text", "body")
end

function PV.UI.SlotsWindow:render()
    PV.UI.WindowBase.render(self)
end

-- ============================================================
-- Atualizacao
-- ============================================================
function PV.UI.SlotsWindow:refreshAll()
    local s = slots()
    if not s then return end

    local rented   = tonumber(s.rented) or 0
    local currency = tostring(s.currency or "zPoints")
    local packs    = (type(s.packs) == "table") and s.packs or {}
    local canRent  = (s.enabled == true)

    for i = 1, 2 do
        local p = packs[i]
        local btn = self.buyButtons and self.buyButtons[i]
        if btn then
            if p then
                btn:setTitle(getText("UI_PV_Slots_RentBtn", slotsText(p.slots)))
                local fits = (rented + (tonumber(p.slots) or 0)) <= (tonumber(s.maxRented) or 0)
                local affords = (tonumber(s.balance) or 0) >= (tonumber(p.price) or 0)
                btn:setEnable(canRent and fits and affords)
                btn:setVisible(true)
                btn.tooltip = getText("UI_PV_Slots_RentPrice",
                    fmtPoints(p.price) .. " " .. currency, tostring(s.days or 7))
            else
                btn:setVisible(false)
            end
        end
    end

    self:rebuildRentalRows()
end

--- Refaz os botoes das linhas de aluguel. Cada linha tem botoes proprios,
--- entao o painel e esvaziado e montado de novo em vez de atualizado no lugar.
--- O texto da linha fica no prerender do painel (drawRentals).
function PV.UI.SlotsWindow:rebuildRentalRows()
    local box = self.rentalsBox
    if not box then return end

    for _, child in ipairs(self.rentalRows) do
        box:removeChild(child)
    end
    self.rentalRows = {}

    local L = self.L
    local s = slots() or {}
    local rentals = (type(s.rentals) == "table") and s.rentals or {}
    if #rentals == 0 then
        self.maxRentalRows = 0
        return
    end

    local maxRows = math.floor(box.height / L.lineH)
    if maxRows < 0 then maxRows = 0 end
    self.maxRentalRows = maxRows

    local renewW = math.floor(96 * S.scale)
    local autoW  = math.floor(124 * S.scale)
    self.rentalTextW = box.width - autoW - renewW - (S.space.sm * 2)

    for i = 1, math.min(#rentals, maxRows) do
        local r = rentals[i]
        local y = (i - 1) * L.lineH

        local btnRenew = PV.UI.Button(box.width - autoW - renewW - S.space.sm, y, renewW, L.btnH,
            getText("UI_PV_Slots_Renew"), self, self.onRenewClick,
            { icon = "refresh", internal = "renew" })
        btnRenew.pvRentalId = r.id
        btnRenew:setEnable((tonumber(s.balance) or 0) >= (tonumber(r.price) or 0))
        box:addChild(btnRenew)
        self.rentalRows[#self.rentalRows + 1] = btnRenew

        local on = (r.auto == true)
        local autoLabel = getText("UI_PV_Slots_Auto") .. ": " ..
            (on and getText("UI_PV_Toggle_On") or getText("UI_PV_Toggle_Off"))
        local btnAuto = PV.UI.Button(box.width - autoW, y, autoW, L.btnH,
            autoLabel, self, self.onAutoClick,
            { icon = on and "check" or "minus", internal = "auto" })
        btnAuto.pvRentalId = r.id
        btnAuto.pvAuto = on
        box:addChild(btnAuto)
        self.rentalRows[#self.rentalRows + 1] = btnAuto
    end
end

-- ============================================================
-- Acoes: todas so pedem. Preco, limite e saldo sao conferidos no servidor.
-- ============================================================
function PV.UI.SlotsWindow:onRentClick(btn)
    local pl = getPlayer()
    if not pl or not btn or not btn.pvPack then return end
    sendClientCommand(pl, "ProtectVehicle", "slotsRent", { pack = btn.pvPack })
end

function PV.UI.SlotsWindow:onRenewClick(btn)
    local pl = getPlayer()
    if not pl or not btn or not btn.pvRentalId then return end
    sendClientCommand(pl, "ProtectVehicle", "slotsRenew", { id = btn.pvRentalId })
end

function PV.UI.SlotsWindow:onAutoClick(btn)
    local pl = getPlayer()
    if not pl or not btn or not btn.pvRentalId then return end
    sendClientCommand(pl, "ProtectVehicle", "slotsAuto",
        { id = btn.pvRentalId, enabled = not (btn.pvAuto == true) })
end

function PV.UI.SlotsWindow:onRefreshClick()
    local pl = getPlayer()
    if pl then sendClientCommand(pl, "ProtectVehicle", "slotsRequest", {}) end
end

-- ============================================================
-- Ciclo de vida
-- ============================================================
function PV.UI.SlotsWindow:close()
    self:setVisible(false)
    self:removeFromUIManager()
    if PV.UI.SlotsInstance == self then PV.UI.SlotsInstance = nil end
end

function PV.UI.SlotsWindow:new(x, y, width, height)
    local o = PV.UI.WindowBase.new(self, x, y, width, height, getText("UI_PV_Slots_Title"))
    o.rentalRows = {}
    return o
end

function PV.UI.OpenSlots()
    if PV.UI.SlotsInstance then
        PV.UI.SlotsInstance:setVisible(true)
        PV.UI.SlotsInstance:bringToTop()
        PV.UI.SlotsInstance:refreshAll()
    else
        local L = layoutMetrics()
        local w = math.floor(560 * S.scale)

        -- A altura e a do conteudo, nao um numero fixo: com fonte grande as
        -- caixas crescem e um valor fixo cortaria as ultimas linhas.
        local h = L.totalH

        -- Nunca maior que a tela: janela que passa da borda esconde o rodape
        -- e nao da para arrastar de volta. Quem encolhe e a lista de alugueis.
        local maxH = math.floor(getCore():getScreenHeight() * 0.9)
        if h > maxH then h = maxH end

        local x = math.floor((getCore():getScreenWidth() - w) / 2)
        local y = math.floor((getCore():getScreenHeight() - h) / 2)

        local win = PV.UI.SlotsWindow:new(x, y, w, h)
        win:initialise()
        win:instantiate()
        win:addToUIManager()
        PV.UI.SlotsInstance = win
    end

    -- O saldo muda fora daqui (loja, recompensas): sempre pede o estado atual
    -- ao abrir, em vez de confiar no que chegou da ultima vez.
    local pl = getPlayer()
    if pl then sendClientCommand(pl, "ProtectVehicle", "slotsRequest", {}) end

    return PV.UI.SlotsInstance
end
