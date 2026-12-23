--[[
    ProtectVehicle - PV_PlayerPicker.lua
    Seletor de jogador: caixa de texto com a lista filtrando enquanto se digita.
    B42.x - Multiplayer.

    A lista junta quem o servidor ja conhece (PV.dbByPlayerID, inclui offline)
    com quem esta online agora. So escolhe nome que esta na lista, entao nao ha
    como errar a grafia; o servidor confere tudo de novo.
--]]

if not isClient() and isServer() then return end

require "ISUI/ISScrollingListBox"
require "ISUI/ISTextEntryBox"
require "UI/PV_UIShared"

PV = PV or {}
PV.UI = PV.UI or {}

local S = PV.UI.S

PV.UI.PlayerPicker = PV.UI.WindowBase:derive("PV.UI.PlayerPicker")

-- ============================================================
-- Dados
-- ============================================================
local function PV_collectPlayers(exclude)
    local online = {}
    local list = getOnlinePlayers and getOnlinePlayers() or nil
    if list then
        for i = 0, list:size() - 1 do
            local pl = list:get(i)
            local name = pl and pl:getUsername()
            if name and name ~= "" then online[name] = true end
        end
    end

    local out, seen = {}, {}
    local function add(name)
        if type(name) ~= "string" or name == "" or name == "__UNKNOWN__" then return end
        if name == exclude or seen[name] then return end
        seen[name] = true
        out[#out + 1] = { name = name, lower = string.lower(name), online = online[name] == true }
    end
    for name in pairs(online) do add(name) end
    for name in pairs(PV.dbByPlayerID or {}) do add(name) end
    return out
end

--- Jogadores que contem o texto: online primeiro, depois quem COMECA com o
--- texto, depois ordem alfabetica.
local function PV_filterPlayers(players, text)
    local out = {}
    for _, p in ipairs(players) do
        local at = text == "" and 1 or string.find(p.lower, text, 1, true)
        if at then out[#out + 1] = { player = p, prefix = at == 1 } end
    end
    table.sort(out, function(a, b)
        local pa, pb = a.player, b.player
        if pa.online ~= pb.online then return pa.online end
        if a.prefix ~= b.prefix then return a.prefix end
        if pa.lower ~= pb.lower then return pa.lower < pb.lower end
        return pa.name < pb.name
    end)
    return out
end

--- Refaz a lista. Chamada tambem quando o DB de jogadores chega do servidor.
function PV.UI.PlayerPicker:reloadPlayers()
    self.players = PV_collectPlayers(self.exclude)
    self:applyFilter(true)
end

--- keep: a lista so foi atualizada, entao mantem a escolha e a rolagem. Ao
--- digitar, nao: a escolha antiga poderia ficar fora da vista.
function PV.UI.PlayerPicker:applyFilter(keep)
    if not self.list or not self.entry then return end

    local previous = keep and self:selectedName() or nil
    local typed = PV.normalizeUsername(self.entry:getInternalText() or "") or ""
    local text = string.lower(typed)
    local matches = PV_filterPlayers(self.players or {}, text)

    self.list:clear()
    local exact, exactCase, kept = 0, 0, 0
    for i, m in ipairs(matches) do
        self.list:addItem(m.player.name, m.player)
        if m.player.name == typed then exactCase = i end
        if m.player.lower == text then exact = i end
        if m.player.name == previous then kept = i end
    end

    -- Pre-seleciona so quando nao ha duvida: nome completo ou um unico resultado.
    local selected = kept
    if exactCase > 0 then selected = exactCase
    elseif exact > 0 then selected = exact
    elseif text ~= "" and #matches == 1 then selected = 1 end
    self.list.selected = selected
    if not keep and self.list.setYScroll then self.list:setYScroll(0) end
    self:updateButtons()
end

function PV.UI.PlayerPicker:selectedName()
    local row = self.list and self.list.items[self.list.selected]
    return row and row.item and row.item.name or nil
end

function PV.UI.PlayerPicker:updateButtons()
    if self.btnOk then self.btnOk:setEnable(self:selectedName() ~= nil) end
end

function PV.UI.PlayerPicker:confirm()
    local name = self:selectedName()
    if not name then return end
    local onPick = self.onPick
    self:close()
    if onPick then onPick(name) end
end

-- ============================================================
-- Construcao
-- ============================================================
function PV.UI.PlayerPicker:drawRow(y, item, alt)
    local h = self.itemheight
    if y + self:getYScroll() + h < 0 or y + self:getYScroll() >= self.height then
        return y + h
    end

    local w, isSel = PV.UI.DrawRowBackground(self, y, item.index, h)
    local tx = S.accentBar + S.space.sm
    -- Folga a direita para a barra de rolagem nao cobrir o estado.
    local right = w - S.space.lg
    if item.item.online then
        local label = getText("IGUI_PV_Picker_Online")
        right = right - S.textW(label, "meta")
        S.text(self, label, right, y + math.floor((h - S.fontH.meta) / 2), "good", "meta")
        right = right - S.space.sm
    end
    S.text(self, S.truncate(item.item.name, right - tx, "body"), tx,
        y + math.floor((h - S.fontH.body) / 2), isSel and "text" or "label", "body")
    return y + h
end

function PV.UI.PlayerPicker:createChildren()
    PV.UI.WindowBase.createChildren(self)

    local GAP = S.space.md
    local btnH = S.btnH
    local entryH = S.snap(S.fontH.body + S.space.sm)
    local cx, cy, cw, ch = self:contentRect()

    self.card = PV.UI.CardPanel:new(cx, cy, cw, ch, getText("IGUI_PV_Picker_Hint"))
    self.card:initialise(); self.card:instantiate()
    self:addChild(self.card)
    local ix, iy, iw, ih = self.card:getInnerRect()

    self.entry = ISTextEntryBox:new("", ix, iy, iw, entryH)
    self.entry:initialise(); self.entry:instantiate()
    PV.UI.StyleTextEntry(self.entry)
    self.entry:setClearButton(true)
    -- Em B42 estes callbacks recebem so o widget: a janela vem pelo closure.
    local win = self
    self.entry.onTextChange = function() win:applyFilter() end
    self.entry.onCommandEntered = function() win:confirm() end
    self.card:addChild(self.entry)

    local listY = iy + entryH + GAP
    local listH = ih - entryH - btnH - GAP * 2
    self.list = ISScrollingListBox:new(ix, listY, iw, listH)   -- rzui-lint: ok (precisa funcionar sem o kit)
    self.list:initialise(); self.list:instantiate()
    PV.UI.ApplyListStyle(self.list)
    self.list.doDrawItem = self.drawRow
    self.list.target = self
    self.list.onmousedown = self.updateButtons
    self.list.onmousedblclick = self.confirm
    self.card:addChild(self.list)

    local btnY = listY + listH + GAP
    local btnW = math.floor((iw - GAP) / 2)
    self.btnOk = PV.UI.Button(ix, btnY, btnW, btnH, getText("UI_Ok"), self, self.confirm,
        { kind = "primary", internal = "btnOk" })
    self.card:addChild(self.btnOk)
    self.btnCancel = PV.UI.Button(ix + btnW + GAP, btnY, iw - btnW - GAP, btnH,
        getText("UI_Cancel"), self, self.close, { internal = "btnCancel" })
    self.card:addChild(self.btnCancel)

    self:reloadPlayers()
end

-- ============================================================
-- Ciclo de vida
-- ============================================================
function PV.UI.PlayerPicker:close()
    if self.entry and self.entry.unfocus then self.entry:unfocus() end
    self:setVisible(false)
    self:removeFromUIManager()
    if PV.UI.PlayerPickerInstance == self then PV.UI.PlayerPickerInstance = nil end
end

function PV.UI.PlayerPicker:new(x, y, w, h, title, exclude, onPick)
    local o = PV.UI.WindowBase.new(self, x, y, w, h, title)
    o.exclude = exclude
    o.onPick = onPick
    o.players = {}
    return o
end

--- Abre o seletor. exclude: nome que nao aparece (ex.: o dono atual).
--- onPick(nome) roda depois de a janela fechar.
function PV.UI.OpenPlayerPicker(title, exclude, onPick)
    if PV.UI.PlayerPickerInstance then PV.UI.PlayerPickerInstance:close() end

    local w = math.floor(360 * S.scale)
    local h = math.floor(400 * S.scale)
    local x = math.floor((getCore():getScreenWidth() - w) / 2)
    local y = math.floor((getCore():getScreenHeight() - h) / 2)

    -- Folga para o botao de fechar: a barra da janela nao corta o titulo.
    title = S.truncate(title, w - math.floor(80 * S.scale), "title")
    local win = PV.UI.PlayerPicker:new(x, y, w, h, title, exclude, onPick)
    win:initialise()
    win:instantiate()
    win:addToUIManager()
    PV.UI.PlayerPickerInstance = win
    if win.entry and win.entry.focus then win.entry:focus() end

    -- O cliente baixa os jogadores so no login: pede de novo para incluir quem
    -- entrou no servidor depois. A resposta chama reloadPlayers.
    ModData.request("PVByPlayerID")
    return win
end
