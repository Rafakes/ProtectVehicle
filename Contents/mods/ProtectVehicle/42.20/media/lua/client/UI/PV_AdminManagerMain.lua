--[[
    ProtectVehicle - PV_AdminManagerMain.lua
    Painel de administracao: todos os veiculos protegidos do servidor.

    Lista o que esta no PV.dbByVehicleSQLID (o cliente admin recebe o DB pelo
    sync do mod), filtra por dono e por veiculo e age sobre o selecionado. Toda
    acao e um pedido ao servidor, que confere a permissao de novo.

    Visual: padrao do servidor (ver PV_UIStyle.lua). As colunas sao cortadas com
    "..." na largura de cada uma (em vez de recorte por stencil) e o estado da
    coluna "Expira em" vem em cor de estado junto do texto.
    B42.x
--]]

if not isClient() and isServer() then return end

require "ISUI/ISScrollingListBox"
require "ISUI/ISTextEntryBox"
require "ISUI/ISModalDialog"
require "UI/PV_UIShared"
require "UI/PV_PlayerPicker"
require "UI/PV_VehicleMap"

PV = PV or {}
PV.UI = PV.UI or {}

local S = PV.UI.S

local function PV_getOwner(list)
    return list.pvOwner
        or list.joypadParent
        or (list.parent and list.parent.parent)
        or list.parent
end

PV.UI.AdminManagerMain = PV.UI.WindowBase:derive("PV.UI.AdminManagerMain")

-- ============================================================
-- Lista: clique
-- ============================================================
function PV.UI.AdminManagerMain:listOnMouseDown(x, y)
    if #self.items == 0 then return end
    local row = self:rowAt(x, y)
    if row > #self.items then row = #self.items end
    if row < 1 then return end
    if row == self.selected then return end
    getSoundManager():playUISound("UISelectListItem")
    self.selected = row
    if self.onmousedown then
        self.onmousedown(self.target, self.items[self.selected].item)
    end

    local owner = PV_getOwner(self)
    if owner and owner.onSelectionChange then
        owner:onSelectionChange()
    end
end

-- ============================================================
-- Mudou a selecao
-- ============================================================
function PV.UI.AdminManagerMain:onSelectionChange()
    -- Os botoes podem ainda nao existir se createChildren nao terminou.
    if not self.btnLocate or not self.btnTpToVehicle or not self.btnUnclaim
    or not self.btnPermissions or not self.btnChangeOwner or not self.btnRebuild then return end

    local hasSelection = (#self.listData.items > 0 and self.listData.selected > 0
                          and self.listData.selected <= #self.listData.items)
    self.btnLocate:setEnable(hasSelection)
    self.btnTpToVehicle:setEnable(hasSelection)
    PV.UI.UpdateMapButton(self.btnMap,
        hasSelection and self.listData.items[self.listData.selected].item.sqlid or nil)
    self.btnUnclaim:setEnable(hasSelection)
    self.btnPermissions:setEnable(hasSelection)
    self.btnChangeOwner:setEnable(hasSelection)
    self.btnRebuild:setEnable(true)

    if self.subPanel ~= nil then
        self.subPanel:close()
        self.subPanel:removeFromUIManager()
        self.subPanel = nil
    end
    if self.modDialog ~= nil then
        self.modDialog:close()
        self.modDialog:removeFromUIManager()
        self.modDialog = nil
    end
end

-- ============================================================
-- Colunas
-- Cada coluna tem inicio e largura; o texto e cortado na largura, que e o que
-- o padrao do servidor pede para coluna fixa.
-- ============================================================
local COL_FRACTIONS = { 0.20, 0.14, 0.22, 0.15, 0.14, 0.15 }

local function PV_makeAdminColumns(totalWidth)
    local inset = S.space.sm
    local usable = math.max(0, totalWidth - inset * 2)
    local cols = {}
    local x = inset
    for i = 1, #COL_FRACTIONS do
        local w = math.floor(usable * COL_FRACTIONS[i])
        if i == #COL_FRACTIONS then w = (inset + usable) - x end
        cols[i] = { x = x, w = math.max(0, w - S.space.xs) }
        x = x + w
    end
    return cols
end

local function PV_columnTitles()
    return {
        getText("IGUI_PV_Admin_Col_Owner"),
        getText("IGUI_PV_Admin_Col_ID"),
        getText("IGUI_PV_Admin_Col_Car"),
        getText("IGUI_PV_Admin_Col_Loc"),
        getText("IGUI_PV_Admin_Col_Date"),
        getText("IGUI_PV_Admin_Col_Expiry"),
    }
end

-- ============================================================
-- Linha da lista
-- ============================================================
function PV.UI.AdminManagerMain:drawRow(y, item, alt)
    local h = self.itemheight
    if y + self:getYScroll() + h < 0 or y + self:getYScroll() >= self.height then
        return y + h
    end

    local data = item and item.item
    if not data then return y + h end

    local w, isSel = PV.UI.DrawRowBackground(self, y, item.index, h)
    local cols = self.pvColumns or {}
    local ty = y + math.floor((h - S.fontH.body) / 2)
    local base = isSel and "text" or "label"

    local cells = {
        { data.ownerID or "", base },
        { tostring(data.sqlid or ""), base },
        { data.carName or "", base },
        { data.location or "", base },
        { data.claimedDate or "", base },
        { data.expiry or "", data.expiryColor or base },
    }

    for i = 1, #cells do
        local col = cols[i]
        if col and col.w > 0 then
            S.text(self, S.truncate(cells[i][1], col.w, "body"), col.x, ty, cells[i][2], "body")
        end
    end

    S.rect(self, 0, y + h - S.border, w, S.border, "border", 0.4)
    return y + h
end

-- ============================================================
-- Filtros
-- Em B42 o ISTextEntryBox.onTextChange e chamado como onTextChange(widgetSelf)
-- e nao passa o dono, por isso os closures abaixo capturam o painel.
-- ============================================================
local function PV_getTextEntryValue(entry)
    if not entry then return "" end
    local ok, value = pcall(function() return entry:getInternalText() end)
    if ok and value ~= nil then return tostring(value) end
    ok, value = pcall(function() return entry:getText() end)
    if ok and value ~= nil then return tostring(value) end
    return ""
end

local function PV_buildFilterCallback(panel)
    return function(_widget)
        if panel and panel.applyFilters then panel:applyFilters() end
    end
end

function PV.UI.AdminManagerMain:storeFilterState()
    if self.textFilterOwner then self._filterOwnerText = PV_getTextEntryValue(self.textFilterOwner) end
    if self.textFilterCar then self._filterCarText = PV_getTextEntryValue(self.textFilterCar) end
end

function PV.UI.AdminManagerMain:applyFilters()
    if not self.listData then return end

    self:storeFilterState()
    local filterOwner = string.lower(self._filterOwnerText or "")
    local filterCar = string.lower(self._filterCarText or "")

    local selectedSqlid = nil
    if self.listData.selected and self.listData.selected > 0 and self.listData.items[self.listData.selected] then
        local selectedItem = self.listData.items[self.listData.selected].item
        selectedSqlid = selectedItem and selectedItem.sqlid or nil
    end

    self.listData:clear()
    local selectedIndex = 0
    for _, v in ipairs(self.varData or {}) do
        local matchOwner = (filterOwner == "") or string.find(string.lower(v.ownerID or ""), filterOwner, 1, true)
        local matchCar = (filterCar == "") or string.find(string.lower(v.carName or ""), filterCar, 1, true)
        if matchOwner and matchCar then
            self.listData:addItem(v.ownerID, v)
            if selectedSqlid ~= nil and tostring(v.sqlid or "") == tostring(selectedSqlid) then
                selectedIndex = #self.listData.items
            end
        end
    end

    self.listData.selected = selectedIndex
    self:onSelectionChange()
end

-- ============================================================
-- Carrega a lista do DB
-- ============================================================
function PV.UI.AdminManagerMain:initList()
    self.varData = {}
    if not PV.dbByVehicleSQLID then
        self:applyFilters()
        return
    end

    local timeoutHours = (SandboxVars.ProtectVehicle and SandboxVars.ProtectVehicle.ClaimTimeoutHours) or 0
    local now          = getTimestamp and getTimestamp() or os.time()

    local function calcExpiry(ownerID)
        if timeoutHours <= 0 or PV.isStaffOwner(ownerID) then
            return getText("IGUI_PV_Admin_Col_Expiry_Never"), nil
        end
        local pData   = PV.dbByPlayerID and PV.dbByPlayerID[ownerID]
        local logoff  = pData and pData.LastKnownLogoffTime or nil
        if not logoff then
            return getText("IGUI_PV_Admin_Col_Expiry_Never"), nil
        end
        local expireAt  = logoff + timeoutHours * 3600
        local remaining = expireAt - now
        if remaining <= 0 then
            return getText("IGUI_PV_Admin_Col_Expiry_Expired"), "bad"
        end
        local expireDate = os.date("%d-%b-%y %H:%M", expireAt)
        local isOnline = (getPlayerByUsername and getPlayerByUsername(ownerID) ~= nil) or false
        if isOnline then
            return getText("IGUI_PV_Admin_Col_Expiry_Online", expireDate), "good"
        end
        -- Menos de um dia para expirar: atencao.
        if remaining < 86400 then return expireDate, "warn" end
        return expireDate, nil
    end

    local temp = {}
    for sqlid, data in pairs(PV.dbByVehicleSQLID) do
        local carName = PV.getEntryDisplayName(data)
        local loc = ""
        local pos = PV.getVehicleLocation(sqlid)
        if pos then
            loc = tostring(pos.x) .. ", " .. tostring(pos.y)
        end
        local claimedDate = data.ClaimDateTime and os.date("%d-%b-%y %H:%M", data.ClaimDateTime) or ""
        local expiry, expiryColor = calcExpiry(data.OwnerPlayerID or "")
        table.insert(temp, {
            sqlid        = sqlid,
            ownerID      = data.OwnerPlayerID or "?",
            carName      = carName,
            location     = loc,
            claimedDate  = claimedDate,
            expiry       = expiry,
            expiryColor  = expiryColor,
        })
    end

    table.sort(temp, function(a, b)
        if a.ownerID == b.ownerID then return (a.carName or "") < (b.carName or "") end
        return (a.ownerID or "") < (b.ownerID or "")
    end)

    self.varData = temp
    self:applyFilters()
end

-- ============================================================
-- Botoes
-- ============================================================
function PV.UI.AdminManagerMain:btnOnClick(btn)
    if self.listData.selected < 1 or self.listData.selected > #self.listData.items then return end
    local entry = self.listData.items[self.listData.selected].item
    if not entry then return end

    if btn.internal == "btnLocate" then
        sendClientCommand(getPlayer(), "ProtectVehicle", "adminLocate", { sqlid = entry.sqlid })

    elseif btn.internal == "btnMap" then
        PV.UI.ShowVehicleOnMap(entry.sqlid)

    elseif btn.internal == "btnTpToVehicle" then
        sendClientCommand(getPlayer(), "ProtectVehicle", "adminTpToVehicle", { sqlid = entry.sqlid })

    elseif btn.internal == "btnUnclaim" then
        if self.modDialog ~= nil then
            self.modDialog:close(); self.modDialog:removeFromUIManager(); self.modDialog = nil
        end
        local w, h = 300, 110
        self.modDialog = ISModalDialog:new(
            getCore():getScreenWidth() / 2 - w / 2, getCore():getScreenHeight() / 2 - h / 2,
            w, h, getText("UI_PV_Admin_ConfirmUnclaim", entry.ownerID),
            true, self, PV.UI.AdminManagerMain.onConfirmUnclaim,
            getPlayer():getPlayerNum(), nil)
        self.modDialog:initialise()
        self.modDialog:addToUIManager()

    elseif btn.internal == "btnPermissions" then
        if self.subPanel ~= nil then
            self.subPanel:close(); self.subPanel:removeFromUIManager(); self.subPanel = nil
        end
        self.subPanel = PV.UI.OpenPermissionPanel(entry.sqlid, nil)

    elseif btn.internal == "btnChangeOwner" then
        PV.UI.OpenChangeOwner(entry.sqlid)

    elseif btn.internal == "btnRebuild" then
        sendClientCommand(getPlayer(), "ProtectVehicle", "adminRebuildDB", {})
        S.notify(getText("IGUI_PV_Admin_RebuildSent"), "good")
    end
end

function PV.UI.AdminManagerMain:onConfirmUnclaim(btn)
    if btn.internal == "NO" then return end
    if self.listData.selected < 1 then return end
    local entry = self.listData.items[self.listData.selected].item
    if not entry then return end

    sendClientCommand(getPlayer(), "ProtectVehicle", "unclaim", { sqlid = entry.sqlid })

    -- O servidor responde com "removeVehicle" e a lista se refaz; a selecao sai
    -- agora para nao agir duas vezes sobre o mesmo item.
    self.listData.selected = 0
    self:onSelectionChange()
end

-- ============================================================
-- Alterar o dono (staff)
--
-- Usado pelo painel e pelo menu do veiculo. Escolhe o jogador e confirma com
-- carro, dono atual e novo dono. O sqlid fica preso no pedido: a lista pode se
-- refazer ou mudar de selecao com a caixa aberta sem trocar o carro alvo.
-- ============================================================
local function PV_onChangeOwnerConfirmed(request, button)
    if not button or button.internal ~= "YES" then return end
    sendClientCommand(getPlayer(), "ProtectVehicle", "transferOwner",
        { sqlid = request.sqlid, targetPlayer = request.target })
end

local function PV_onChangeOwnerPicked(request, name)
    local data = PV.getVehicleDBEntry(request.sqlid)
    if not data then return end
    request.target = name

    local w, h = 380, 150
    local modal = ISModalDialog:new(
        getCore():getScreenWidth() / 2 - w / 2, getCore():getScreenHeight() / 2 - h / 2,
        w, h, getText("IGUI_PV_Admin_ConfirmChangeOwner",
            tostring(PV.getEntryDisplayName(data) or "?"), tostring(data.OwnerPlayerID or "?"), name),
        true, request, PV_onChangeOwnerConfirmed, getPlayer():getPlayerNum())
    modal:initialise()
    modal:addToUIManager()
end

function PV.UI.OpenChangeOwner(sqlid)
    if not sqlid or not PV.isStaffPlayer(getPlayer()) then return end
    local data = PV.getVehicleDBEntry(sqlid)
    if not data then return end

    local request = { sqlid = sqlid }
    PV.UI.OpenPlayerPicker(
        getText("IGUI_PV_Admin_ChangeOwner") .. " - " .. tostring(PV.getEntryDisplayName(data) or "?"),
        data.OwnerPlayerID,
        function(name) PV_onChangeOwnerPicked(request, name) end)
end

-- ============================================================
-- initialise / createChildren
-- ============================================================
function PV.UI.AdminManagerMain:initialise()
    PV.UI.WindowBase.initialise(self)
end

function PV.UI.AdminManagerMain:blockForeignOwnerSearch()
    -- O BetterSafehouse injeta uma linha de busca de dono em qualquer janela
    -- parecida com painel de admin que tenha botao de teleporte. Marcamos esta
    -- como ja tratada e removemos o que outro mod tenha conseguido injetar.
    self._BS_ownerSearchInstalled = true
    self._BS_ownerSearchInstalling = nil

    local injected = {
        "_BS_ownerSearchLabel",
        "_BS_ownerSearchEntry",
        "_BS_ownerSearchClearBtn",
    }

    for _, key in ipairs(injected) do
        local child = rawget(self, key)
        if child then
            pcall(function()
                if child.removeFromUIManager then child:removeFromUIManager() end
            end)
            pcall(function()
                if child.parent and child.parent.removeChild then
                    child.parent:removeChild(child)
                elseif self.removeChild then
                    self:removeChild(child)
                end
            end)
            self[key] = nil
        end
    end

    if self.listData and self._BS_ownerSearchOrigY then
        local origY = self._BS_ownerSearchOrigY
        local origH = self._BS_ownerSearchOrigH
        if origY then pcall(function() self.listData:setY(origY) end) end
        if origH then pcall(function() self.listData:setHeight(origH) end) end
    end

    self._BS_ownerSearchOrigY = nil
    self._BS_ownerSearchOrigH = nil
    self._BS_ownerSearchListBox = nil
    self._BS_ownerSearchAllItems = nil
    self._BS_ownerSearchBaselineCount = nil
    self._BS_ownerSearchIsFiltering = nil
end

function PV.UI.AdminManagerMain:createChildren()
    PV.UI.WindowBase.createChildren(self)
    self:blockForeignOwnerSearch()
    self:buildLayout()
end

function PV.UI.AdminManagerMain:buildLayout()
    self:storeFilterState()

    local GAP = S.space.md
    local cx, cy, cw, ch = self:contentRect()

    local rowH      = S.rowH("body")
    local btnH      = S.btnH
    local filterH   = S.snap(S.fontH.body + S.space.sm)
    local labelH    = S.rowH("meta")

    -- Cartao de controles: rotulo + caixa + fileira de botoes
    local controlsH = PV.UI.CardPanel.heightFor(labelH + filterH + GAP + btnH)
    local minListH  = PV.UI.CardPanel.heightFor(rowH * 4)
    local listCardH = ch - controlsH - GAP
    if listCardH < minListH then listCardH = minListH end

    -- ========================================================
    -- LISTA
    -- ========================================================
    self.cardList = PV.UI.CardPanel:new(cx, cy, cw, listCardH, getText("UI_PV_Admin_Section_List"))
    self.cardList:initialise(); self.cardList:instantiate()
    self:addChild(self.cardList)

    local lx, ly, lw, lh = self.cardList:getInnerRect()
    local colHeaderH = S.rowH("meta")

    local listY = ly + colHeaderH
    local listH = lh - colHeaderH

    self.listData = ISScrollingListBox:new(lx, listY, lw, listH)   -- rzui-lint: ok (RZUI.List exige caminho sem o kit; proximo passo)
    self.listData:initialise(); self.listData:instantiate()
    self.listData.joypadParent = self
    self.listData.doDrawItem   = self.drawRow
    self.listData.onMouseDown  = self.listOnMouseDown
    PV.UI.ApplyListStyle(self.listData)
    self.listData.pvOwner = self
    -- Colunas proprias: o cabecalho e a busca embutidos do B42 ficam de fora.
    self.listData.drawColumns = false
    self.listData.pvColumns = PV_makeAdminColumns(lw)

    -- Cabecalho das colunas, desenhado acima da lista mas dentro do cartao.
    self.listHeader = ISPanel:new(lx, ly, lw, colHeaderH)
    self.listHeader:initialise(); self.listHeader:instantiate()
    self.listHeader.background = false
    self.listHeader.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    self.listHeader.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    local win = self
    self.listHeader.prerender = function(panel)
        local cols = win.listData and win.listData.pvColumns or {}
        local titles = PV_columnTitles()
        local ty = math.floor((panel.height - S.fontH.meta) / 2)
        for i = 1, #titles do
            local col = cols[i]
            if col and col.w > 0 then
                S.text(panel, S.truncate(titles[i], col.w, "meta"), col.x, ty, "dim", "meta")
            end
        end
        S.rect(panel, 0, panel.height - S.border, panel.width, S.border, "border", 0.8)
    end
    self.cardList:addChild(self.listHeader)
    self.cardList:addChild(self.listData)

    -- ========================================================
    -- CONTROLES (filtros + acoes)
    -- ========================================================
    local controlsY = cy + listCardH + GAP
    self.cardControls = PV.UI.CardPanel:new(cx, controlsY, cw, controlsH, getText("UI_PV_Admin_Section_Controls"))
    self.cardControls:initialise(); self.cardControls:instantiate()
    self:addChild(self.cardControls)

    local ccx, ccy, ccw = self.cardControls:getInnerRect()

    local groupGap = S.space.lg
    local groupsW  = math.max(0, ccw - groupGap)
    local group1W  = math.floor(groupsW / 2)
    local group2W  = groupsW - group1W
    local boxY     = ccy + labelH

    self.filterGeom = {
        x1 = ccx, x2 = ccx + group1W + groupGap,
        y = ccy, w1 = group1W, w2 = group2W,
    }
    self.cardControls.prerender = function(panel)
        PV.UI.CardPanel.prerender(panel)
        local g = win.filterGeom
        if not g then return end
        S.text(panel, S.truncate(getText("IGUI_PV_Admin_Filter_Owner"), g.w1, "meta"),
            g.x1, g.y, "label", "meta")
        S.text(panel, S.truncate(getText("IGUI_PV_Admin_Filter_Car"), g.w2, "meta"),
            g.x2, g.y, "label", "meta")
    end

    self.textFilterOwner = ISTextEntryBox:new(self._filterOwnerText or "", ccx, boxY, group1W, filterH)
    self.textFilterOwner:initialise(); self.textFilterOwner:instantiate()
    PV.UI.StyleTextEntry(self.textFilterOwner)
    self.textFilterOwner.onTextChange = PV_buildFilterCallback(self)
    self.textFilterOwner:setClearButton(true)
    self.cardControls:addChild(self.textFilterOwner)

    self.textFilterCar = ISTextEntryBox:new(self._filterCarText or "",
        ccx + group1W + groupGap, boxY, group2W, filterH)
    self.textFilterCar:initialise(); self.textFilterCar:instantiate()
    PV.UI.StyleTextEntry(self.textFilterCar)
    self.textFilterCar.onTextChange = PV_buildFilterCallback(self)
    self.textFilterCar:setClearButton(true)
    self.cardControls:addChild(self.textFilterCar)

    -- Fileira de acoes
    local btnY = boxY + filterH + GAP
    local gap = S.space.sm
    local nBtns = 7
    local usable = ccw - (nBtns - 1) * gap
    local baseW  = math.floor(usable / nBtns)
    local extra  = usable - (baseW * nBtns)

    local bx = ccx
    local btnIndex = 1
    local function addBtn(label, internal, kind, icon)
        local w = baseW
        if btnIndex == nBtns then w = baseW + extra end
        btnIndex = btnIndex + 1
        local b = PV.UI.Button(bx, btnY, w, btnH, label, self, self.btnOnClick,
            { kind = kind, icon = icon, internal = internal, tooltip = label })
        b:setEnable(false)
        self.cardControls:addChild(b)
        bx = bx + w + gap
        return b
    end

    self.btnLocate      = addBtn(getText("IGUI_PV_Admin_Locate"),             "btnLocate",      nil,       "refresh")
    self.btnMap         = addBtn(getText("UI_PV_Map_Show"),                   "btnMap",         nil,       "map_pin")
    self.btnTpToVehicle = addBtn(getText("IGUI_PV_Admin_TeleportToVehicle"),  "btnTpToVehicle", nil,       "run")
    self.btnUnclaim     = addBtn(getText("IGUI_PV_Admin_ForceUnclaim"),       "btnUnclaim",     "danger",  "unlink")
    self.btnPermissions = addBtn(getText("IGUI_PV_Admin_Permissions"),        "btnPermissions", nil,       "lock")
    self.btnChangeOwner = addBtn(getText("IGUI_PV_Admin_ChangeOwner"),        "btnChangeOwner", "danger",  "swap")
    self.btnRebuild     = addBtn(getText("IGUI_PV_Admin_Rebuild"),            "btnRebuild",     "primary", "wrench")
    self.btnRebuild:setEnable(true)

    self:initList()
    self:onSelectionChange()
    self:blockForeignOwnerSearch()
end

function PV.UI.AdminManagerMain:saveWindowState()
    local player = getPlayer and getPlayer()
    if not player then return end
    local md = player:getModData()
    md.PV_WindowSizes = md.PV_WindowSizes or {}
    md.PV_WindowSizes.admin = { w = self.width, h = self.height, x = self.x, y = self.y }
end

function PV.UI.AdminManagerMain:close()
    self:saveWindowState()
    PV.UI.WindowBase.close(self)
    if self.subPanel  ~= nil then self.subPanel:close();  self.subPanel:removeFromUIManager();  self.subPanel  = nil end
    if self.modDialog ~= nil then self.modDialog:close(); self.modDialog:removeFromUIManager(); self.modDialog = nil end
    if PV.UI.AdminInstance then PV.UI.AdminInstance = nil end
    self:removeFromUIManager()
end

function PV.UI.AdminManagerMain:prerender()
    self:blockForeignOwnerSearch()

    -- B42: o onResize() nao e chamado de forma confiavel pelo pegador do Java.
    -- Detectamos a mudanca aqui e remontamos depois de 2 quadros estaveis.
    local w, h = self.width, self.height
    if self._pvPrevW == nil then
        self._pvPrevW, self._pvPrevH = w, h
    elseif w ~= self._pvPrevW or h ~= self._pvPrevH then
        self._pvPrevW, self._pvPrevH = w, h
        self._pvResizeCooldown = 2
    elseif self._pvResizeCooldown and self._pvResizeCooldown > 0 then
        self._pvResizeCooldown = self._pvResizeCooldown - 1
        if self._pvResizeCooldown == 0 then
            self:storeFilterState()
            if self.cardList     then self:removeChild(self.cardList);     self.cardList     = nil end
            if self.cardControls then self:removeChild(self.cardControls); self.cardControls = nil end
            self:buildLayout()
            self:saveWindowState()
        end
    end

    PV.UI.WindowBase.prerender(self)
end

function PV.UI.AdminManagerMain:render()
    PV.UI.WindowBase.render(self)
    PV.UI.DrawResizeGrip(self)
end

-- ============================================================
-- Construtor
-- ============================================================
function PV.UI.AdminManagerMain:new(x, y, width, height)
    local o = PV.UI.WindowBase.new(self, x, y, width, height, getText("IGUI_PV_Admin_Title"))
    o.visibleTarget   = o
    o.moveWithMouse   = true
    o.pin             = true
    o.varData         = {}
    o.subPanel        = nil
    o.modDialog       = nil
    o._BS_ownerSearchInstalled = true
    o:setResizable(true)
    o.minimumWidth  = math.floor(680 * S.scale)
    o.minimumHeight = math.floor(440 * S.scale)
    return o
end

function PV.UI.OpenAdminManager()
    if PV.UI.AdminInstance ~= nil then PV.UI.AdminInstance:close() end
    local screenW = getCore():getScreenWidth()
    local screenH = getCore():getScreenHeight()

    local minW = math.floor(680 * S.scale)
    local minH = math.floor(440 * S.scale)

    local width  = math.min(1100, screenW - 40)
    local height = math.min(700, screenH - 60)
    if height < 500 then height = math.max(480, screenH - 40) end
    local x = math.floor(screenW / 2 - width  / 2)
    local y = math.max(20, math.floor(screenH / 2 - height / 2))

    -- Retoma o tamanho e a posicao da ultima vez, se couberem na tela.
    local player = getPlayer and getPlayer()
    if player then
        local saved = player:getModData().PV_WindowSizes and player:getModData().PV_WindowSizes.admin
        if saved then
            width  = math.max(minW, math.min(saved.w or width,  screenW - 20))
            height = math.max(minH, math.min(saved.h or height, screenH - 20))
            x = saved.x and math.max(0, math.min(saved.x, screenW - width))  or x
            y = saved.y and math.max(0, math.min(saved.y, screenH - height)) or y
        end
    end
    PV.UI.AdminInstance = PV.UI.AdminManagerMain:new(x, y, width, height)
    PV.UI.AdminInstance:initialise()
    PV.UI.AdminInstance:addToUIManager()
    PV.UI.AdminInstance:setVisible(true)
end
