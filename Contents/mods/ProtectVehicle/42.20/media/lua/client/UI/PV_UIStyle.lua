--[[
    ProtectVehicle - PV_UIStyle.lua
    Camada de estilo da interface (client-only).

    A interface deste mod segue o padrao do servidor Refugio Z (kit RZ_UIKit):
    base escura neutra, cantos arredondados, vermelho SO em detalhe, verde e
    amarelo so como estado. Nada de cor, fonte ou espacamento literal nos
    arquivos de janela: tudo passa por PV.UI.S (tokens).

    DEPENDENCIA SOFT. O mod e publico na Workshop e tem de funcionar sem o kit:
      - com RZ_UIKit ativo  -> desenho do kit (RZUI.Draw / Window / Button / TabBar)
      - sem o kit           -> mesmas chamadas, desenho reto com a paleta de
                               emergencia aqui embaixo (o visual antigo do mod)
    A checagem de ativacao vem ANTES do require: um require que falha marca o
    mod com [ERRORS] mesmo dentro de pcall.
--]]

if isServer() and not isClient() then return end

require "ISUI/ISPanel"
require "ISUI/ISButton"
require "ISUI/ISCollapsableWindow"

PV = PV or {}
PV.UI = PV.UI or {}

PV.UI.KIT_ID = "RZ_UIKit"

-- ============================================================
-- Gate do kit
-- nil = "nao da para saber" (API ausente): tenta carregar.
-- ============================================================
local function kitMaybeActive()
    if not getActivatedMods then return nil end
    local ok, res = pcall(function()
        local mods = getActivatedMods()
        if not mods then return nil end
        for i = 0, mods:size() - 1 do
            if mods:get(i) == PV.UI.KIT_ID then return true end
        end
        return false
    end)
    if not ok then return nil end
    return res
end

if kitMaybeActive() ~= false then
    pcall(require, "RZUI/Tokens")
    pcall(require, "RZUI/Draw")
    pcall(require, "RZUI/Icons")
    pcall(require, "RZUI/Window")
    pcall(require, "RZUI/Button")
    pcall(require, "RZUI/TabBar")
    pcall(require, "RZUI/Toast")
    pcall(require, "RZUI/Art")
end

local KIT = (RZUI and RZUI.T and RZUI.T.color and RZUI.Draw and RZUI.Draw.fill
             and RZUI.Window and RZUI.Button and RZUI.TabBar) and true or false

-- ============================================================
-- Tokens
-- ============================================================
local function rgb(r, g, b, a) return { r = r, g = g, b = b, a = a or 1 } end

-- Paleta de emergencia: SO vale quando o kit nao esta ativo. Mesmos nomes de
-- token do kit, nos tons que o mod usava antes dele existir.
local FALLBACK_COLOR = {
    window    = rgb(0.10, 0.10, 0.12, 0.96),
    title     = rgb(0.14, 0.14, 0.17, 0.98),
    content   = rgb(0.07, 0.07, 0.09, 0.65),
    card      = rgb(0.12, 0.12, 0.15, 0.96),
    hover     = rgb(0.19, 0.19, 0.23, 1.00),
    border    = rgb(0.28, 0.28, 0.31, 1.00),
    btn       = rgb(0.19, 0.19, 0.21, 1.00),
    btnHover  = rgb(0.25, 0.25, 0.28, 1.00),
    btnDown   = rgb(0.14, 0.14, 0.16, 1.00),
    text      = rgb(0.94, 0.94, 0.95, 1.00),
    label     = rgb(0.72, 0.72, 0.75, 1.00),
    dim       = rgb(0.50, 0.50, 0.54, 1.00),
    accent    = rgb(0.82, 0.14, 0.18, 1.00),
    accentHot = rgb(0.95, 0.28, 0.26, 1.00),
    info      = rgb(0.40, 0.65, 0.95, 1.00),
    good      = rgb(0.36, 0.78, 0.42, 1.00),
    warn      = rgb(0.95, 0.78, 0.25, 1.00),
    bad       = rgb(0.95, 0.28, 0.26, 1.00),
}

local FALLBACK_FONT = {
    title   = UIFont.Medium,    -- rzui-lint: ok (tabela de fontes sem o kit)
    section = UIFont.Medium,    -- rzui-lint: ok (tabela de fontes sem o kit)
    body    = UIFont.Small,     -- rzui-lint: ok (tabela de fontes sem o kit)
    meta    = UIFont.NewSmall,  -- rzui-lint: ok (tabela de fontes sem o kit)
}

local S = {}
PV.UI.S = S
S.kit = KIT

S.font = KIT and RZUI.T.font or FALLBACK_FONT

if KIT then
    S.fontH = RZUI.T.fontH
else
    local tm = getTextManager()
    S.fontH = {
        title   = tm:getFontHeight(S.font.title),
        section = tm:getFontHeight(S.font.section),
        body    = tm:getFontHeight(S.font.body),
        meta    = tm:getFontHeight(S.font.meta),
    }
end

S.space      = KIT and RZUI.T.space or { xs = 4, sm = 8, md = 12, lg = 16 }
S.pad        = KIT and RZUI.T.pad or 12
S.padWindow  = KIT and RZUI.T.padWindow or 16
S.rowPad     = KIT and RZUI.T.rowPad or 8
S.btnH       = KIT and RZUI.T.btnH or 28
S.border     = KIT and RZUI.T.border or 1
S.accentLine = KIT and RZUI.T.accentLine or 2
S.accentBar  = KIT and RZUI.T.accentBar or 3

--- Arredonda para cima ao multiplo de 4 (grade do padrao).
function S.snap(n)
    if KIT then return RZUI.T.snap(n) end
    return math.ceil(n / 4) * 4
end

--- Escala de largura (botoes, colunas). O padrao nao escala padding nem grade;
--- larguras em px continuam acompanhando o tamanho de fonte do jogador.
S.scale = (PV.getUIFontScale and PV.getUIFontScale()) or 1

--- Altura de linha de lista para a fonte do token.
function S.rowH(fontName)
    return S.snap((S.fontH[fontName or "body"] or S.fontH.body) + S.rowPad)
end

--- Altura da barra de titulo, SEM precisar da janela montada: as janelas que
--- nascem com a altura do conteudo precisam dela antes do :new().
function S.titleBarH()
    if KIT then return S.snap(S.fontH.title + S.space.md) end
    return math.max(16, S.fontH.title + 1)
end

--- Tabela {r,g,b,a} do token (aceita tabela, que devolve inalterada).
function S.color(name)
    if type(name) == "table" then return name end
    if KIT then return RZUI.T.color[name] or RZUI.T.color.text end
    return FALLBACK_COLOR[name] or FALLBACK_COLOR.text
end

--- Componentes na ordem do drawRect: a, r, g, b.
function S.comps(name, alphaMul)
    local c = S.color(name)
    return (c.a or 1) * (alphaMul or 1), c.r, c.g, c.b
end
S.rgba = S.comps

-- ============================================================
-- Primitivas de desenho
-- Com o kit: cantos arredondados de verdade. Sem ele: retangulo reto, mesma
-- assinatura, para as janelas nao terem dois caminhos de codigo.
-- ============================================================
function S.fill(ui, x, y, w, h, shape, color, alphaMul)
    if w <= 0 or h <= 0 then return end
    if KIT then return RZUI.Draw.fill(ui, x, y, w, h, shape, color, alphaMul) end
    ui:drawRect(x, y, w, h, S.comps(color, alphaMul))
end

function S.outline(ui, x, y, w, h, shape, color, alphaMul)
    if w <= 0 or h <= 0 then return end
    if KIT then return RZUI.Draw.outline(ui, x, y, w, h, shape, color, alphaMul) end
    ui:drawRectBorder(x, y, w, h, S.comps(color, alphaMul))
end

function S.panel(ui, x, y, w, h, shape, fillColor, borderColor)
    S.fill(ui, x, y, w, h, shape, fillColor)
    if borderColor then S.outline(ui, x, y, w, h, shape, borderColor) end
end

function S.rect(ui, x, y, w, h, color, alphaMul)
    if w <= 0 or h <= 0 then return end
    ui:drawRect(x, y, w, h, S.comps(color, alphaMul))
end

--- Linha de destaque vermelha de 2 px. E um DETALHE: nunca engrossar.
function S.accentLineAt(ui, x, y, w)
    if KIT then return RZUI.Draw.accentLine(ui, x, y, w) end
    ui:drawRect(x, y, w, S.accentLine, S.comps("accent"))   -- rzui-lint: ok (detalhe de 2 px)
end

--- align: "left" (padrao) | "center" | "right".
function S.text(ui, str, x, y, color, fontName, align, alphaMul)
    if KIT then return RZUI.Draw.text(ui, str, x, y, color, fontName, align, alphaMul) end
    local a, r, g, b = S.comps(color or "text", alphaMul)
    local font = S.font[fontName or "body"] or S.font.body
    if align == "center" then
        ui:drawTextCentre(str, x, y, r, g, b, a, font)
    elseif align == "right" then
        ui:drawTextRight(str, x, y, r, g, b, a, font)
    else
        ui:drawText(str, x, y, r, g, b, a, font)
    end
end

function S.textW(str, fontName)
    if KIT then return RZUI.Draw.textW(tostring(str), fontName) end
    return getTextManager():MeasureStringX(S.font[fontName or "body"] or S.font.body, tostring(str))
end

--- Corta com "..." sem partir caractere UTF-8. Use antes de texto em coluna fixa.
function S.truncate(str, maxW, fontName)
    str = (str == nil) and "" or tostring(str)
    if KIT then return RZUI.Draw.truncate(str, maxW, fontName) end
    local tm = getTextManager()
    local font = S.font[fontName or "body"] or S.font.body
    if tm:MeasureStringX(font, str) <= maxW then return str end
    local ell = "..."
    local ew = tm:MeasureStringX(font, ell)
    if maxW <= ew then return "" end
    local s = str
    while #s > 0 and (tm:MeasureStringX(font, s) + ew) > maxW do
        s = string.sub(s, 1, #s - 1)
    end
    -- byte de continuacao UTF-8 solto no fim cortaria um acento ao meio
    while #s > 0 do
        local b = string.byte(s, #s)
        if b >= 0x80 and b <= 0xBF then
            s = string.sub(s, 1, #s - 1)
        else
            if b >= 0xC0 then s = string.sub(s, 1, #s - 1) end
            break
        end
    end
    return s .. ell
end

--- Icone do kit. Sem kit (ou nome errado) nao desenha nada e devolve false.
function S.icon(ui, name, x, y, size, color, alphaMul)
    if not (KIT and RZUI.Icons) then return false end
    return RZUI.Icons.draw(ui, name, x, y, size or 16, color or "text", alphaMul)
end

--- Ilustracao colorida do kit (RZUI.Art: "vehicles/protegido", "vehicles/garagem"...).
--- Sem o kit, ou sem o PNG, nada e desenhado e devolve false: quem chama segue o
--- layout sem a imagem. h omitido = quadrada; tint (0-1) so escurece.
function S.art(ui, name, x, y, w, h, alphaMul, tint)
    if not (KIT and RZUI.Art and RZUI.Art.draw) then return false end
    return RZUI.Art.draw(ui, name, x, y, w, h, alphaMul, tint)
end

--- true se a ilustracao existe (kit ativo e PNG presente): para reservar espaco.
function S.hasArt(name)
    return (KIT and RZUI.Art and RZUI.Art.get and RZUI.Art.get(name)) and true or false
end

--- Chip de estado: fundo da cor a 18%, contorno e texto na cor. A cor nunca
--- aparece sozinha (sempre com o texto do estado). Devolve largura e altura.
function S.chip(ui, x, y, text, color, iconName)
    if KIT and RZUI.Draw.chip then return RZUI.Draw.chip(ui, x, y, text, color, iconName) end
    local h = S.snap(S.fontH.body + 4)
    local w = S.textW(text, "body") + 2 * S.space.sm
    S.fill(ui, x, y, w, h, "chip", color, 0.18)
    S.outline(ui, x, y, w, h, "chip", color, 0.9)
    S.text(ui, text, x + S.space.sm, y + math.floor((h - S.fontH.body) / 2), color, "body")
    return w, h
end

--- Largura de um chip sem desenhar (para reservar espaco na linha).
function S.chipW(text, iconName)
    local iconW = (iconName and KIT) and (16 + S.space.xs) or 0
    return S.textW(text, "body") + 2 * S.space.sm + iconW
end

function S.chipH()
    return S.snap(S.fontH.body + 4)
end

--- Aviso rapido: toast do servidor quando houver, senao a nota de halo do jogo.
function S.notify(text, kind)
    if KIT and RZUI.Toast and RZUI.Toast.show then
        RZUI.Toast.show(text, kind)
        return
    end
    local pl = getPlayer and getPlayer()
    if not pl then return end
    local c = S.color(kind == "bad" and "bad" or (kind == "warn" and "warn" or "good"))
    pl:setHaloNote(text, c.r, c.g, c.b, 300)
end

-- ============================================================
-- Botao
-- Mapa de papel -> tipo do kit: o corpo e sempre neutro; o vermelho do botao
-- principal e so o contorno.
--   "primary" acao principal da tela (salvar, alugar, adicionar)
--   "danger"  acao destrutiva (desproteger, transferir, remover, limpar)
--   nil       tudo o mais
-- ============================================================
function PV.UI.Button(x, y, w, h, title, target, onclick, opts)
    opts = opts or {}
    local btn
    if KIT then
        btn = RZUI.Button:new(x, y, w, h, title or "", target, onclick,
            { kind = opts.kind or "neutral", icon = opts.icon })
    else
        btn = ISButton:new(x, y, w, h, title or "", target, onclick)
        btn.font = S.font.body
        PV.UI.ApplyButtonStyle(btn, opts.kind)
    end
    if opts.internal then btn.internal = opts.internal end
    if opts.tooltip then btn.tooltip = opts.tooltip end
    btn:initialise(); btn:instantiate()
    return btn
end

--- Troca o papel de um botao ja criado (ex.: avisos com nao lidos).
function PV.UI.SetButtonKind(btn, kind)
    if not btn then return end
    if KIT and btn.setKind then
        btn:setKind(kind or "neutral")
        return
    end
    PV.UI.ApplyButtonStyle(btn, kind)
end

--- Visual de um ISButton sem o kit.
function PV.UI.ApplyButtonStyle(btn, kind)
    if not btn or KIT then return end
    local body = S.color("btn")
    local borderName = "border"
    if kind == "primary" then borderName = "accent"
    elseif kind == "danger" then borderName = "bad" end
    local bd = S.color(borderName)
    local hover = S.color("btnHover")
    local txt = S.color(kind == "danger" and "bad" or "text")

    btn.backgroundColor = { r = body.r, g = body.g, b = body.b, a = body.a }
    btn.backgroundColorMouseOver = { r = hover.r, g = hover.g, b = hover.b, a = hover.a }
    btn.borderColor = { r = bd.r, g = bd.g, b = bd.b, a = bd.a }
    btn.backgroundColorDisabled = { r = body.r * 0.6, g = body.g * 0.6, b = body.b * 0.6, a = 1 }
    btn.textColor = { r = txt.r, g = txt.g, b = txt.b, a = 1 }
end

-- ============================================================
-- Janela
-- Com o kit a moldura e a do servidor; sem ele, a moldura do jogo pintada com
-- os mesmos tokens. Mesma assinatura nas duas pontas:
--     local o = PV.UI.WindowBase.new(self, x, y, w, h, titulo)
-- ============================================================
if KIT then
    PV.UI.WindowBase = RZUI.Window
else
    PV.UI.WindowBase = ISCollapsableWindow:derive("PV_WindowBase")
    local WB = PV.UI.WindowBase

    function WB:new(x, y, width, height, title)
        local o = ISCollapsableWindow.new(self, x, y, width, height)
        o.title = title
        o.titleBarFont = S.font.title
        o.resizable = false
        o.drawFrame = true
        o.background = true
        local bg, bd = S.color("window"), S.color("border")
        o.backgroundColor = { r = bg.r, g = bg.g, b = bg.b, a = bg.a }
        o.borderColor = { r = bd.r, g = bd.g, b = bd.b, a = bd.a }
        return o
    end

    function WB:contentRect()
        local th = self:titleBarHeight()
        local p = S.padWindow
        return p, th + p, self.width - 2 * p, self.height - th - 2 * p
    end
end

--- Pegador de redimensionar: com o kit o vanilla nao desenha o dele
--- (drawFrame desligado), entao marcamos o canto com tres riscos finos.
function PV.UI.DrawResizeGrip(win)
    if not KIT then return end
    if not win.resizable or win.isCollapsed then return end
    local size = 10
    local x = win.width - size - 2
    local y = win.height - size - 2
    for i = 0, 2 do
        local off = i * 4
        S.rect(win, x + off, y + size - 2, size - off - 2, 1, "border", 0.9)
        S.rect(win, x + size - 2, y + off, 1, size - off - 2, "border", 0.9)
    end
end

-- ============================================================
-- Cartao (secao dentro da janela)
-- Tres camadas de fundo no maximo: janela -> cartao -> elemento.
-- ============================================================
PV.UI.CardPanel = ISPanel:derive("PV.UI.CardPanel")

function PV.UI.CardPanel:new(x, y, w, h, title)
    local o = ISPanel:new(x, y, w, h)
    setmetatable(o, self)
    self.__index = self

    o.title = title
    o.drawHeader = (title ~= nil)
    o.padding = S.pad
    o.headerH = S.snap(S.fontH.section + S.space.sm)
    o.background = false
    o.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    o.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    o.moveWithMouse = false
    return o
end

--- Altura de um cartao que precisa caber `innerH` px de conteudo.
function PV.UI.CardPanel.heightFor(innerH, withTitle)
    local head = (withTitle ~= false) and S.snap(S.fontH.section + S.space.sm) or 0
    return head + S.pad + innerH + S.pad
end

function PV.UI.CardPanel:getInnerRect()
    local pad = self.padding
    local top = pad + (self.drawHeader and self.headerH or 0)
    return pad, top, self.width - pad * 2, self.height - top - pad
end

function PV.UI.CardPanel:prerender()
    local w, h = self.width, self.height
    S.fill(self, 0, 0, w, h, "card", "card")
    S.outline(self, 0, 0, w, h, "card", "border")

    if self.drawHeader then
        local ty = math.floor((self.headerH - S.fontH.section) / 2)
        S.text(self, S.truncate(self.title, w - self.padding * 2, "section"),
            self.padding, ty, "text", "section")
        S.rect(self, self.padding, self.headerH - S.border, w - self.padding * 2, S.border, "border", 0.8)
    end
end

-- ============================================================
-- Abas
-- Com o kit: RZUI.TabBar (topo arredondado, indicador vermelho, selo).
-- Sem ele: fileira de botoes, o ativo com contorno de destaque.
-- API comum: setTabs, setOnChange, setActive, getActive, setBadge.
-- ============================================================
local FallbackTabBar = ISPanel:derive("PV_FallbackTabBar")

function FallbackTabBar:new(x, y, width)
    local o = ISPanel:new(x, y, width, S.btnH)
    setmetatable(o, self)
    self.__index = self
    o.background = false
    o.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    o.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    o.tabs = {}
    o.buttons = {}
    o.active = nil
    return o
end

function FallbackTabBar:onTabClick(btn)
    self:setActive(btn.internal)
end

function FallbackTabBar:setTabs(tabs)
    for _, b in ipairs(self.buttons) do self:removeChild(b) end
    self.buttons = {}
    self.tabs = tabs or {}

    local n = #self.tabs
    if n == 0 then return end
    local gap = S.space.xs
    local usable = self.width - (n - 1) * gap
    local each = math.floor(usable / n)
    local x = 0
    for i, tab in ipairs(self.tabs) do
        local w = (i == n) and (self.width - x) or each
        local b = PV.UI.Button(x, 0, w, self.height, tab.label or "", self, self.onTabClick,
            { internal = tab.id })
        self:addChild(b)
        self.buttons[i] = b
        x = x + w + gap
    end
    if not self.active and self.tabs[1] then self.active = self.tabs[1].id end
    self:restyle()
end

function FallbackTabBar:restyle()
    for i, tab in ipairs(self.tabs) do
        local b = self.buttons[i]
        if b then
            PV.UI.SetButtonKind(b, (tab.id == self.active) and "primary" or nil)
            local label = tab.label or ""
            if tab.badge and tab.badge > 0 then
                label = label .. " (" .. tostring(tab.badge) .. ")"
            end
            b:setTitle(label)
        end
    end
end

function FallbackTabBar:setOnChange(target, fn)
    self.onChangeTarget = target
    self.onChangeFn = fn
end

function FallbackTabBar:getActive() return self.active end

function FallbackTabBar:setActive(id, silent)
    if self.active == id then return end
    self.active = id
    self:restyle()
    if not silent and self.onChangeFn then
        for _, tab in ipairs(self.tabs) do
            if tab.id == id then
                self.onChangeFn(self.onChangeTarget, id, tab)
                break
            end
        end
    end
end

function FallbackTabBar:setBadge(id, count)
    for _, tab in ipairs(self.tabs) do
        if tab.id == id then tab.badge = count end
    end
    self:restyle()
end

--- Barra de abas de largura `width` em (x, y). Altura: S.btnH.
function PV.UI.TabBar(x, y, width)
    local bar
    if KIT then
        bar = RZUI.TabBar:new(x, y, width)
    else
        bar = FallbackTabBar:new(x, y, width)
    end
    bar:initialise(); bar:instantiate()
    return bar
end

--- Caixa de texto (ISTextEntryBox) com as cores do padrao. O widget e o do
--- jogo: so o fundo, o contorno e a fonte mudam.
function PV.UI.StyleTextEntry(entry)
    if not entry then return end
    local bg, bd, txt = S.color("content"), S.color("border"), S.color("text")
    entry.font = S.font.body
    entry.backgroundColor = { r = bg.r, g = bg.g, b = bg.b, a = 1 }
    entry.borderColor = { r = bd.r, g = bd.g, b = bd.b, a = bd.a }
    if entry.setTextColor then
        pcall(function() entry:setTextColor(txt.r, txt.g, txt.b, 1) end)
    end
end

-- ============================================================
-- Listas (ISScrollingListBox)
--
-- As listas deste mod sao curtas (veiculos do jogador, liberados, 14
-- permissoes), entao continuam no ISScrollingListBox do jogo com a linha
-- desenhada pelos tokens: selecao = barra vermelha de 3 px + elevacao neutra.
-- A lista do painel de admin pode crescer com o servidor; trocar por
-- RZUI.List e o proximo passo (precisa de um caminho sem o kit).
-- ============================================================
function PV.UI.ApplyListStyle(list)
    if not list then return end
    list.drawBorder = false
    list.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    list:setFont(S.font.body, 4)
    list.itemheight = S.rowH("body")
end

--- Fundo da linha (selecao, hover) no padrao do servidor. Devolve a largura da
--- lista e se a linha esta selecionada / sob o mouse.
function PV.UI.DrawRowBackground(list, y, index, h)
    local w = list:getWidth()
    local isSel = (list.selected == index)
    local isHover = (list.mouseoverselected == index) and not isSel

    if isSel then
        S.fill(list, 0, y + 1, w, h - 2, "chip", "hover")
        S.rect(list, 0, y + 1, S.accentBar, h - 2, "accent")
    elseif isHover then
        S.fill(list, 0, y + 1, w, h - 2, "chip", "hover", 0.5)
    end
    return w, isSel, isHover
end

--- Linha simples: so o rotulo, cortado na largura da lista.
function PV.UI.DrawSimpleListItem(list, y, item, alt)
    local h = list.itemheight or S.rowH("body")
    local w, isSel = PV.UI.DrawRowBackground(list, y, item.index, h)

    local tx = S.accentBar + S.space.sm
    local ty = y + math.floor((h - S.fontH.body) / 2)
    S.text(list, S.truncate(item.text or "", w - tx - S.space.sm, "body"), tx, ty,
        isSel and "text" or "label", "body")

    return y + h
end

return S
