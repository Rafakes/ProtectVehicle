--[[
    ProtectVehicle - PV_NoticesWindow.lua
    Caixa de avisos do dono (janela).
    B42.x - Multiplayer.

    Lista o que aconteceu com os veiculos do jogador, inclusive enquanto ele
    estava offline. Os dados vem do servidor pelo comando "pvNotices" e ficam
    em PV.notices; esta janela so desenha.

    Nao e um painel por veiculo: os avisos sao do JOGADOR. Por isso vive em
    janela propria, e nao como aba dentro do painel de permissoes, onde as
    abas existentes (Por nome / Safehouse / Faccao) sao todas por veiculo.

    Os avisos sao marcados como lidos no FECHAR, nao no abrir: assim o
    destaque dos novos continua visivel enquanto o jogador le a lista.

    Visual: padrao do servidor (ver PV_UIStyle.lua). O que ainda nao foi lido
    leva a barra vermelha de 3 px a esquerda - o vermelho e so esse detalhe.
--]]

if not isClient() and isServer() then return end

require "ISUI/ISScrollingListBox"
require "ISUI/ISButton"
require "ISUI/ISLabel"
require "ISUI/ISModalDialog"
require "UI/PV_UIShared"

PV = PV or {}
PV.UI = PV.UI or {}

local S = PV.UI.S

PV.UI.NoticesWindow = PV.UI.WindowBase:derive("PV.UI.NoticesWindow")

-- ============================================================
-- Monta a linha de um aviso
--
-- Guardamos a chave de traducao, nao a frase: o texto e montado aqui, no
-- idioma de quem esta lendo.
-- ============================================================
local function noticeText(item)
    if type(item) ~= "table" or type(item.key) ~= "string" then return "?" end

    local p1 = item.p1 ~= nil and tostring(item.p1) or ""
    local p2 = item.p2 ~= nil and tostring(item.p2) or ""
    local text = getText(item.key, p1, p2)

    local n = tonumber(item.n) or 1
    if n > 1 then
        text = text .. " " .. getText("UI_PV_Notice_Count", tostring(n))
    end
    return text
end

--- Tempo relativo ("agora", "ha 5 min"). Evita fuso e formato de data.
local function noticeAge(item)
    local age = PV.UI.FormatLocationAge and PV.UI.FormatLocationAge(item and item.t)
    return age or "-"
end

-- ============================================================
-- Construcao
-- ============================================================
function PV.UI.NoticesWindow:createChildren()
    PV.UI.WindowBase.createChildren(self)
    self:buildLayout()
end

function PV.UI.NoticesWindow:buildLayout()
    local GAP = S.space.md
    local btnH = S.btnH
    local rowH = S.rowH("body")

    local cx, cy, cw, ch = self:contentRect()

    -- Sem titulo no cartao: a barra da janela ja diz "Avisos", e repetir
    -- rouba uma linha de lista.
    self.card = PV.UI.CardPanel:new(cx, cy, cw, ch, nil)
    self.card:initialise(); self.card:instantiate()
    self:addChild(self.card)

    local ix, iy, iw, ih = self.card:getInnerRect()

    local listH = ih - btnH - GAP

    self.listNotices = ISScrollingListBox:new(ix, iy, iw, listH)   -- rzui-lint: ok (lista curta: caixa do jogador)
    self.listNotices:initialise(); self.listNotices:instantiate()
    self.listNotices.pvOwner = self
    PV.UI.ApplyListStyle(self.listNotices)
    self.listNotices.itemheight = rowH

    -- Coluna de tempo a esquerda, texto a direita. A largura sai da medida das
    -- proprias chaves traduzidas: uma string fixa em portugues cortaria o
    -- texto em qualquer outro idioma.
    local timeW = 0
    for _, sample in ipairs({
        getText("UI_PV_User_LocAge_Now"),
        getText("UI_PV_User_LocAge_Min", "000"),
        getText("UI_PV_User_LocAge_Hour", "00"),
        getText("UI_PV_User_LocAge_Day", "000"),
    }) do
        local w = S.textW(sample, "meta")
        if w > timeW then timeW = w end
    end
    timeW = timeW + S.space.md

    self.listNotices.doDrawItem = function(list, y, item, alt)
        local h = list.itemheight
        local data = item.item
        local unread = data and data.read ~= true

        -- A barra de nao lido ocupa o mesmo lugar da barra de selecao: desenha
        -- o fundo sem ela e pinta uma unica barra, para o alfa nao dobrar.
        local w = list:getWidth()
        local isSel = (list.selected == item.index)
        local isHover = (list.mouseoverselected == item.index) and not isSel
        if isSel then
            S.fill(list, 0, y + 1, w, h - 2, "chip", "hover")
        elseif isHover then
            S.fill(list, 0, y + 1, w, h - 2, "chip", "hover", 0.5)
        end
        if unread or isSel then
            S.rect(list, 0, y + 1, S.accentBar, h - 2, "accent")
        end

        local tx = S.accentBar + S.space.sm
        local textY = y + math.floor((h - S.fontH.body) / 2)
        local metaY = y + math.floor((h - S.fontH.meta) / 2)

        S.text(list, noticeAge(data), tx, metaY, "dim", "meta")

        local textX = tx + timeW
        local avail = w - textX - S.space.sm
        S.text(list, S.truncate(item.text or "", avail, "body"), textX, textY,
            unread and "text" or "label", "body")

        return y + h
    end

    self.card:addChild(self.listNotices)

    -- Rodape: resumo a esquerda, limpar a caixa a direita.
    local btnY = iy + listH + GAP
    local btnW = math.floor(132 * S.scale)
    local col = S.color("label")

    self.lblEmpty = ISLabel:new(ix, btnY + math.floor((btnH - rowH) / 2), rowH, "",
        col.r, col.g, col.b, 1, S.font.body, true)
    self.lblEmpty:initialise(); self.lblEmpty:instantiate()
    self.card:addChild(self.lblEmpty)
    self.summaryW = iw - btnW - GAP

    self.btnClear = PV.UI.Button(ix + iw - btnW, btnY, btnW, btnH,
        getText("UI_PV_Notice_Clear"), self, self.onClearClick,
        { kind = "danger", icon = "trash", internal = "btnClear" })
    self.card:addChild(self.btnClear)

    self:refreshList()
end

-- ============================================================
-- Dados
-- ============================================================
function PV.UI.NoticesWindow:refreshList()
    if not self.listNotices then return end

    self.listNotices:clear()

    local items = (type(PV.notices) == "table") and PV.notices or {}

    -- O servidor manda do mais antigo pro mais novo; a leitura quer o
    -- contrario.
    local unread = 0
    for i = #items, 1, -1 do
        local it = items[i]
        if type(it) == "table" then
            self.listNotices:addItem(noticeText(it), it)
            if it.read ~= true then unread = unread + 1 end
        end
    end

    local total = #self.listNotices.items
    if self.lblEmpty then
        local txt = total == 0
            and getText("UI_PV_Notice_Empty")
            or getText("UI_PV_Notice_Summary", tostring(total), tostring(unread))
        self.lblEmpty:setName(S.truncate(txt, self.summaryW or self.width, "body"))
    end
    if self.btnClear then self.btnClear:setEnable(total > 0) end
end

function PV.UI.NoticesWindow:onClearClick()
    if not self.listNotices or #self.listNotices.items == 0 then return end
    if self.modDialog ~= nil then
        self.modDialog:close(); self.modDialog:removeFromUIManager(); self.modDialog = nil
    end
    local w, h = 300, 110
    self.modDialog = ISModalDialog:new(
        getCore():getScreenWidth()  / 2 - w / 2,
        getCore():getScreenHeight() / 2 - h / 2,
        w, h, getText("UI_PV_Notice_ConfirmClear"),
        true, self, PV.UI.NoticesWindow.onConfirmClear,
        getPlayer():getPlayerNum(), nil)
    self.modDialog:initialise()
    self.modDialog:addToUIManager()
end

function PV.UI.NoticesWindow:onConfirmClear(btn)
    if btn and btn.internal == "NO" then return end
    self.modDialog = nil
    local pl = getPlayer()
    if not pl then return end
    sendClientCommand(pl, "ProtectVehicle", "noticesClear", {})
end

-- ============================================================
-- Ciclo de vida
-- ============================================================
function PV.UI.NoticesWindow:close()
    -- Marcar no fechar, e nao no abrir, deixa o destaque dos novos visivel
    -- durante a leitura.
    local pl = getPlayer()
    if pl then
        sendClientCommand(pl, "ProtectVehicle", "noticesMarkRead", {})
    end

    self:setVisible(false)
    self:removeFromUIManager()
    if PV.UI.NoticesInstance == self then PV.UI.NoticesInstance = nil end
end

function PV.UI.NoticesWindow:new(x, y, width, height)
    local o = PV.UI.WindowBase.new(self, x, y, width, height, getText("UI_PV_Notice_Title"))
    o:setWantKeyEvents(true)
    return o
end

function PV.UI.OpenNotices()
    if PV.UI.NoticesInstance then
        PV.UI.NoticesInstance:setVisible(true)
        PV.UI.NoticesInstance:bringToTop()
        PV.UI.NoticesInstance:refreshList()
        return PV.UI.NoticesInstance
    end

    local w = math.floor(480 * S.scale)
    local h = math.floor(380 * S.scale)
    local x = math.floor((getCore():getScreenWidth() - w) / 2)
    local y = math.floor((getCore():getScreenHeight() - h) / 2)

    local win = PV.UI.NoticesWindow:new(x, y, w, h)
    win:initialise()
    win:instantiate()
    win:addToUIManager()
    PV.UI.NoticesInstance = win

    -- Pede a caixa de novo: garante lista fresca se o jogador abriu depois de
    -- muito tempo conectado.
    local pl = getPlayer()
    if pl then
        sendClientCommand(pl, "ProtectVehicle", "noticesRequest", {})
    end

    return win
end
