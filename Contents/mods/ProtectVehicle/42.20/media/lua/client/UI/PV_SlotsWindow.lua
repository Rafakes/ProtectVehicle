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
local WIN_W = 560     -- largura da janela antes da escala da fonte

-- ============================================================
-- Aviso de vencimento (coluna da direita do cartao "Alugar")
--
-- O jogador precisa saber, ANTES de alugar, o que acontece se nao renovar:
-- carencia de SlotGraceHours e depois o veiculo protegido mais recente perde
-- a protecao (ver PV_ClaimSlots.lua). O texto quebra em linhas; a altura do
-- cartao e reservada com o pior caso de horas (3 digitos) para nunca vazar.
-- ============================================================
local function noticeBody(hours)
    hours = tonumber(hours) or 24
    if hours <= 0 then return getText("UI_PV_Slots_ExpiryNowBody") end
    return getText("UI_PV_Slots_ExpiryBody", tostring(math.floor(hours)))
end

--- Horas em texto curto: dias inteiros viram "12 dias", o resto "30 h".
local function durationText(hours)
    hours = math.floor(tonumber(hours) or 0)
    if hours >= 24 and hours % 24 == 0 then
        local d = hours / 24
        if d == 1 then return getText("UI_PV_Slots_OneDay") end
        return getText("UI_PV_Slots_NDays", tostring(d))
    end
    return getText("UI_PV_Slots_NHours", tostring(hours))
end

--- Prazo de inatividade (ClaimTimeoutHours). Vem no payload; sem ele (servidor
--- antigo) cai no sandbox sincronizado com o cliente.
local function claimTimeoutHours(s)
    local h = s and tonumber(s.claimTimeoutHours)
    if h == nil then
        local sv = SandboxVars and SandboxVars.ProtectVehicle
        h = tonumber(sv and sv.ClaimTimeoutHours) or 0
    end
    return h
end

--- Os blocos do aviso, na ordem em que aparecem: { titulo, corpo }.
--- O de inatividade existe porque o jogador tende a achar que pagar o slot
--- segura o carro mesmo sem entrar no servidor, e nao segura: o prazo de
--- ClaimTimeoutHours conta do ultimo logoff e ignora o aluguel.
--- `worst` = true monta com os maiores numeros possiveis, para reservar altura.
local function noticeBlocks(s, worst)
    local blocks = {
        { getText("UI_PV_Slots_ExpiryTitle"), noticeBody(worst and 168 or (s and s.graceHours)) },
    }
    local timeout = worst and 99999 or claimTimeoutHours(s)
    -- Staff nao perde protecao por inatividade.
    if timeout > 0 and (worst or not PV.isStaffPlayer(getPlayer())) then
        blocks[#blocks + 1] = { getText("UI_PV_Slots_InactiveTitle"),
            getText("UI_PV_Slots_InactiveBody", worst and getText("UI_PV_Slots_NDays", "999") or durationText(timeout)) }
    end
    return blocks
end

--- Quebra `str` em linhas de no maximo `maxW` px (palavra inteira).
local function wrapText(str, maxW, fontName)
    local lines, cur = {}, ""
    for word in tostring(str or ""):gmatch("%S+") do
        local try = (cur == "") and word or (cur .. " " .. word)
        if cur ~= "" and S.textW(try, fontName) > maxW then
            lines[#lines + 1] = cur
            cur = word
        else
            cur = try
        end
    end
    if cur ~= "" then lines[#lines + 1] = cur end
    for i = 1, #lines do lines[i] = S.truncate(lines[i], maxW, fontName) end
    return lines
end

--- Onde fica cada coisa dentro do cartao "Alugar", a partir da largura
--- interna `bw`. Usada no calculo da altura e no desenho, para os dois
--- concordarem. Sem largura para a coluna, o aviso desce para baixo dos botoes.
local function buyGeometry(bw)
    local G = {}
    local gap = S.space.md

    G.btnW = math.floor(160 * S.scale)
    if G.btnW > math.floor(bw * 0.5) then G.btnW = math.floor(bw * 0.5) end
    G.labelX = G.btnW + gap

    -- Coluna do preco medida com o maior valor plausivel.
    local priceW = S.textW(getText("UI_PV_Slots_RentPrice", "00000 zPoints", "30"), "body")
    G.labelW = priceW

    G.noticeX = G.labelX + priceW + gap * 2
    G.noticeW = bw - G.noticeX
    G.side = G.noticeW >= math.floor(150 * S.scale)
    if not G.side then
        G.labelW = bw - G.labelX
        G.noticeX = 0
        G.noticeW = bw
    end
    G.dividerX = G.labelX + priceW + gap

    G.lineH = S.fontH.body + 2
    return G
end

--- Altura do aviso (titulo + corpo quebrado de cada bloco) na largura da geometria.
local function noticeHeight(G, blocks)
    local h = 0
    for i, b in ipairs(blocks) do
        if i > 1 then h = h + S.space.md end
        h = h + S.snap(S.fontH.body + S.space.xs) + (#wrapText(b[2], G.noticeW, "body") * G.lineH)
    end
    return h
end

local function layoutMetrics(winW)
    local L = {}

    L.gap       = S.space.md
    L.rowH      = S.rowH("body")
    L.btnH      = S.btnH
    L.lineH     = S.btnH + S.space.xs
    L.headlineH = S.snap(S.fontH.section + S.space.xs)
    L.chipH     = S.chipH()

    -- 1. Seu limite: manchete + 3 linhas + chip de carencia
    L.limitH = PV.UI.CardPanel.heightFor(L.headlineH + S.space.xs + (L.rowH * 3) + L.chipH)
    -- 2. Alugar: 2 botoes + nota, com o aviso de vencimento ao lado (ou
    --    embaixo, se a janela for estreita demais para a coluna)
    local btnsH = (L.btnH * 2) + S.space.xs + L.gap + L.rowH
    local bw = (winW or math.floor(WIN_W * S.scale)) - (2 * S.padWindow) - (2 * S.pad)
    local G = buyGeometry(bw)
    local nH = noticeHeight(G, noticeBlocks(nil, true))
    local buyInner = G.side and math.max(btnsH, nH) or (btnsH + L.gap + nH)
    L.buyH   = PV.UI.CardPanel.heightFor(buyInner)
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
    local L = layoutMetrics(self.width)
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

    local bx, by, bw, bh = self.cardBuy:getInnerRect()
    local G = buyGeometry(bw)
    local buyBtnW = G.btnW
    local btnsBottom = by + (L.btnH * 2) + S.space.xs

    self.buyGeom = {
        x = bx, y = by, h = bh, btnW = buyBtnW,
        labelX = bx + G.labelX,
        labelW = G.labelW,
        noteY = btnsBottom + GAP,
        noteW = G.side and (G.dividerX - GAP) or bw,
        side = G.side,
        dividerX = bx + G.dividerX,
        noticeX = bx + G.noticeX,
        noticeY = G.side and by or (btnsBottom + GAP + L.rowH + GAP),
        noticeW = G.noticeW,
        lineH = G.lineH,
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
    local ix, iy, iw, ih = panel:getInnerRect()
    local s = slots()

    -- Garagem (ilustracao do kit) encostada a direita; o texto encolhe para
    -- nao passar por baixo dela. Sem o kit, ou sem largura, fica so o texto.
    local artSize = math.min(ih or 0, math.floor(88 * S.scale))
    if artSize >= 40 and iw - artSize - S.space.md >= math.floor(220 * S.scale) and S.hasArt("vehicles/garagem") then
        S.art(panel, "vehicles/garagem", ix + iw - artSize, iy + math.floor(((ih or artSize) - artSize) / 2), artSize)
        iw = iw - artSize - S.space.md
    end

    if not s then
        S.text(panel, getText("UI_PV_Slots_Loading"), ix, iy, "label", "section")
        return
    end

    local base   = tonumber(s.base) or 0
    local rented = tonumber(s.rented) or 0
    local grace  = tonumber(s.grace) or 0
    local used   = tonumber(s.used) or 0
    local total  = PV.isStaffPlayer(getPlayer()) and getText("UI_PV_User_ClaimLimitUnlimited")
                   or (base + rented + grace)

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

    self:drawExpiryNotice(panel, s)
end

--- O que acontece se o aluguel vencer sem renovar. Fica sempre visivel:
--- e a regra que pode custar um veiculo, entao o jogador ve antes de pagar.
function PV.UI.SlotsWindow:drawExpiryNotice(panel, s)
    local g = self.buyGeom
    if not g then return end

    if g.side then
        S.rect(panel, g.dividerX, g.y, S.border, g.h, "border", 0.8)
    end

    local x, y, w = g.noticeX, g.noticeY, g.noticeW
    local maxY = g.y + g.h
    local iconSize = 16

    for i, b in ipairs(noticeBlocks(s, false)) do
        if i > 1 then y = y + S.space.md end
        if y + S.fontH.body > maxY then break end

        local titleX = x
        if S.icon(panel, "warning", x, y + math.floor((S.fontH.body - iconSize) / 2), iconSize, "warn") then
            titleX = x + iconSize + S.space.xs
        end
        S.text(panel, S.truncate(b[1], x + w - titleX, "body"), titleX, y, "warn", "body")
        y = y + S.snap(S.fontH.body + S.space.xs)

        for _, line in ipairs(wrapText(b[2], w, "body")) do
            if y + S.fontH.body > maxY then break end
            S.text(panel, line, x, y, "label", "body")
            y = y + g.lineH
        end
    end
end

function PV.UI.SlotsWindow:drawRentals(panel)
    local L = self.L
    local s = slots() or {}
    local rentals = (type(s.rentals) == "table") and s.rentals or {}

    if #rentals == 0 then
        -- Chave de vaga (ilustracao do kit) ao lado do aviso; sem o kit, so o texto.
        local size = math.min(panel.height, math.floor(56 * S.scale))
        local tx, ty = 0, 0
        if size >= 32 and S.art(panel, "vehicles/chave", 0, 0, size, nil, 0.9) then
            tx = size + S.space.sm
            ty = math.floor((size - S.fontH.body) / 2)
        end
        S.text(panel, S.truncate(getText("UI_PV_Slots_NoRentals"), panel.width - tx, "body"), tx, ty, "dim", "body")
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
        local w = math.floor(WIN_W * S.scale)
        local L = layoutMetrics(w)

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
