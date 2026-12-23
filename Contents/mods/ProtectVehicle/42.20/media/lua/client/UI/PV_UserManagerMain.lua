--[[
    ProtectVehicle - PV_UserManagerMain.lua
    Janela do jogador: os veiculos que ele protegeu.
      - lista + previa 3D
      - dados do veiculo (nome, local, distancia, protegido em, expira em)
      - liberados: por nome, por safehouse e por faccao (abas)
      - permissoes publicas e por jogador (painel de permissoes)
      - caixa de avisos e slots de protecao
    Atalhos de liberacao rapida saem do clique direito no jogador (PV_Client.lua).

    Visual: padrao do servidor (ver PV_UIStyle.lua). Os dados do veiculo e o
    status de protecao sao desenhados no prerender dos cartoes (nada de ISLabel
    com cor literal), e as abas dos liberados usam a barra de abas do kit.
    B42.x
--]]

if not isClient() and isServer() then return end

require "ISUI/ISScrollingListBox"
require "ISUI/ISTextEntryBox"
require "ISUI/ISModalDialog"
require "ISUI/ISTextBox"
require "UI/PV_UIShared"
require "UI/PV_VehicleMap"
require "UI/PV_PermissionPanel"

PV = PV or {}
PV.UI = PV.UI or {}

local S = PV.UI.S

local USER_WINDOW_LAYOUT_VERSION = 5

-- ============================================================
-- Altura minima da janela
--
-- Os dois cartoes de cima tem a mesma altura, e cada um tem um piso proprio:
-- o de veiculos precisa de 3 linhas de lista mais o rodape (status + os dois
-- botoes), e o de dados precisa das 5 linhas mais o botao de renomear. Como a
-- altura sai da fonte do jogador, o piso e calculado, nunca fixo em pixels.
-- ============================================================
local function userRowHeights()
    local rowH   = S.rowH("body")
    local metaH  = S.rowH("meta")
    local smallB = S.snap(S.fontH.body + S.space.sm)
    return rowH, metaH, smallB
end

local function userMinTopH(showHint)
    local rowH, metaH, smallB = userRowHeights()
    local statusH = rowH + metaH + (showHint and metaH or 0)
    local footerH = statusH + S.space.xs + smallB
    -- As abas fazem o papel do titulo no cartao de veiculos.
    local vehiclesNeed = S.btnH + S.space.xs + (rowH * 3) + S.space.sm + footerH
    local statsNeed    = (rowH * 5) + S.space.sm + smallB
    return math.max(PV.UI.CardPanel.heightFor(vehiclesNeed, false), PV.UI.CardPanel.heightFor(statsNeed))
end

local function userMinHeight()
    local topH = userMinTopH(true)
    local actionH = PV.UI.CardPanel.heightFor(S.btnH, false)
    return S.titleBarH() + (S.padWindow * 2) + (topH * 2) + actionH + (S.space.md * 2)
end

local function PV_getUserWindowDefaults(screenW, screenH)
    local compact = (screenW <= 1600 or screenH <= 900)

    local width, height
    if compact then
        width  = math.min(math.floor(screenW * 0.70), math.floor(1040 * S.scale))
        height = math.min(math.floor(screenH * 0.66), math.floor(640 * S.scale))
    else
        width  = math.min(math.floor(screenW * 0.66), math.floor(1160 * S.scale))
        height = math.min(math.floor(screenH * 0.64), math.floor(680 * S.scale))
    end

    width  = math.max(math.floor(560 * S.scale), width)
    height = math.max(userMinHeight(), height)
    -- Nunca maior que a tela, nem que o piso: com fonte grande o piso pode
    -- passar do que a tela tem, e ai manda a tela.
    if height > screenH - 20 then height = screenH - 20 end

    return {
        compact = compact,
        width = width,
        height = height,
        x = math.floor((screenW - width) / 2),
        y = math.max(20, math.floor((screenH - height) / 2)),
    }
end

local function PV_getOwner(list)
    -- A lista fica dentro de um CardPanel; preferimos a referencia explicita
    -- para o callback nunca cair em nil.
    return list.pvOwner
        or list.joypadParent
        or (list.parent and list.parent.parent)
        or list.parent
end

PV.UI.UserManagerMain = PV.UI.WindowBase:derive("PV.UI.UserManagerMain")

-- ============================================================
-- Lista de veiculos: clique
-- ============================================================
function PV.UI.UserManagerMain:listOnMouseDown(x, y)
    if #self.items == 0 then return end
    local row = self:rowAt(x, y)
    if row > #self.items then row = #self.items end
    if row < 1 then return end
    if row == self.selected then return end
    getSoundManager():playUISound("UISelectListItem")
    self.selected = row

    local owner = PV_getOwner(self)
    if owner and owner.onSelectionChange then
        owner:onSelectionChange()
    end
end

-- ============================================================
-- Liberados: clique (esquerdo e direito so selecionam)
-- ============================================================
function PV.UI.UserManagerMain:allowListOnMouseDown(x, y)
    if #self.items == 0 then return end
    local row = self:rowAt(x, y)
    if row > #self.items then row = #self.items end
    if row < 1 then return end
    getSoundManager():playUISound("UISelectListItem")
    self.selected = row

    local owner = PV_getOwner(self)
    if owner and owner.onAllowListSelectionChange then
        owner:onAllowListSelectionChange()
    end
end

function PV.UI.UserManagerMain:allowListOnRightMouseDown(x, y)
    if #self.items == 0 then return end
    local row = self:rowAt(x, y)
    if row > #self.items then row = #self.items end
    if row < 1 then return end
    self.selected = row

    local owner = PV_getOwner(self)
    if owner and owner.onAllowListSelectionChange then
        owner:onAllowListSelectionChange()
    end
end

-- ============================================================
-- Previa 3D do veiculo
-- ============================================================
local PV_USER_VEHICLE_PREVIEW_ZOOM = 4.6
local PV_USER_VEHICLE_PREVIEW_PAN_Y = 24

local function PV_applyUserVehiclePreviewCamera(scene)
    if not scene or not scene.javaObject then return end

    if scene.setView then
        pcall(function() scene:setView("Right") end)
    else
        pcall(function() scene.javaObject:fromLua1("setView", "Right") end)
    end
    pcall(function() scene.javaObject:fromLua1("setZoom", PV_USER_VEHICLE_PREVIEW_ZOOM) end)

    -- Uma vez por cena. O dragView e cumulativo: repetir empurraria o veiculo
    -- a cada remontagem da previa.
    if not scene._pvUserPreviewPanApplied then
        pcall(function() scene.javaObject:fromLua2("dragView", 0, PV_USER_VEHICLE_PREVIEW_PAN_Y) end)
        scene._pvUserPreviewPanApplied = true
    end
end

function PV.UI.UserManagerMain:setVehiclePreview(sqlid)
    local vEntry = sqlid and PV.getVehicleDBEntry(sqlid)
    self:setVehiclePreviewModel(vEntry and vEntry.CarModel)
end

--- Sem modelo valido a cena e escondida, nunca esvaziada: setVehicleScript com
--- "" (ou com o carro de um mod removido) deixa o script nulo enquanto a thread
--- de render ainda desenha o quadro anterior, e o UI3DScene estoura
--- NullPointerException em getSkinCount().
function PV.UI.UserManagerMain:setVehiclePreviewModel(model)
    local scene = self.vehiclePreview
    if not scene or not scene.javaObject then return end
    model = tostring(model or "")
    local valid = model ~= "" and getScriptManager():getVehicle(model) ~= nil
    if valid then scene.javaObject:fromLua2("setVehicleScript", "pvPreviewVeh", model) end
    scene:setVisible(valid)
end

function PV.UI.UserManagerMain:vehiclePreviewOnRightMouseDown(x, y)
    local views = {"Right","Top","Front","Left","Back"}
    local cur = self.parent.vehiclePreview:getView()
    for i, v in ipairs(views) do
        if v == cur then
            self.parent.vehiclePreview:setView(views[(i % #views) + 1])
            return
        end
    end
end

-- ============================================================
-- "Expira em": texto e cor de estado
-- ============================================================
local function calcExpiryUser(ownerID)
    local timeoutHours = tonumber(SandboxVars.ProtectVehicle and SandboxVars.ProtectVehicle.ClaimTimeoutHours or 0) or 0
    if timeoutHours <= 0 or PV.isStaffOwner(ownerID) then
        return getText("IGUI_PV_Admin_Col_Expiry_Never"), nil
    end
    local pData = PV.dbByPlayerID and PV.dbByPlayerID[ownerID]
    local logoff = pData and pData.LastKnownLogoffTime or nil
    if not logoff then
        return getText("IGUI_PV_Admin_Col_Expiry_Never"), nil
    end
    local now = os.time()
    local expireAt = logoff + timeoutHours * 3600
    local remaining = expireAt - now
    if remaining <= 0 then
        return getText("IGUI_PV_Admin_Col_Expiry_Expired"), "bad"
    end
    local expireDate = os.date("%d-%b-%y %H:%M", expireAt)
    local isOnline = (getPlayerByUsername and getPlayerByUsername(ownerID) ~= nil) or false
    if isOnline then
        return getText("IGUI_PV_Admin_Col_Expiry_Online", expireDate), "good"
    end
    if remaining < 86400 then return expireDate, "warn" end
    return expireDate, nil
end

-- ============================================================
-- Mudou o veiculo selecionado
-- ============================================================
function PV.UI.UserManagerMain:onSelectionChange()
    if not self.btnUnclaim then return end
    local hasItem = (#self.listVehicles.items > 0
                     and self.listVehicles.selected > 0
                     and self.listVehicles.selected <= #self.listVehicles.items)
    if self.subPanel ~= nil then
        self.subPanel:close(); self.subPanel:removeFromUIManager(); self.subPanel = nil
    end

    local rawKey = hasItem and self.listVehicles.items[self.listVehicles.selected].item or nil
    local isDoc  = type(rawKey) == "string" and string.sub(rawKey, 1, 4) == "doc:"

    if isDoc then
        -- Veiculo em forma de titulo (documento): nao ha o que gerenciar.
        self.btnUnclaim:setEnable(false)
        self.btnPublicPerms:setEnable(false)
        if self.btnTransfer then self.btnTransfer:setEnable(false) end
        if self.btnRename then self.btnRename:setEnable(false) end

        local docId    = string.sub(rawKey, 5)
        local docs     = PV.dbDocuments or {}
        local docEntry = docs[docId]

        local function docValidityText(entry)
            if type(entry) ~= "table" then return "-" end
            local ex = tonumber(entry.expiresAt) or 0
            if ex <= 0 then return getText("IGUI_PV_Doc_ValidityNever"), nil end
            if os.time() >= ex then return getText("IGUI_PV_Doc_ExpiredShort"), "bad" end
            return getText("IGUI_PV_Doc_ValidityUntil", os.date("%d-%b-%y %H:%M", ex)), nil
        end
        local function docStatusText(entry)
            local st = tostring(entry and entry.status or "held")
            if st == "listed" then return getText("IGUI_PV_Doc_Status_Listed") end
            if st == "transferred" then return getText("IGUI_PV_Doc_Status_Transferred") end
            if st == "redeemed" then return getText("IGUI_PV_Doc_Status_Redeemed") end
            return getText("IGUI_PV_Doc_Status_Held")
        end

        local validity, validityColor = docValidityText(docEntry)
        local ts = docEntry and docEntry.convertedAt
        self.info = {
            car          = (docEntry and docEntry.vehicleName) or docId,
            location     = docStatusText(docEntry),
            claimed      = ts and os.date("%d-%b-%y %H:%M", ts) or "-",
            expires      = validity,
            expiresColor = validityColor,
            distance     = "-",
        }
        -- Titulo nao tem coordenada viva: updateLocationRows fica fora.
        self.locSqlid = nil
        PV.UI.UpdateMapButton(self.btnMap, nil)

        local docModel = (docEntry and (docEntry.scriptName or docEntry.CarModel)) or ""
        self:setVehiclePreviewModel(docModel)
        if self.listAllowList then self.listAllowList:clear() end
        self:refreshGroupAccess(nil)
        self:onAllowListSelectionChange()
    else
        local sqlid = rawKey
        -- Veiculo compartilhado e so consulta: quem gerencia e o dono.
        local canManage = hasItem and self.vehicleTab ~= "shared"
        self.btnUnclaim:setEnable(canManage)
        self.btnPublicPerms:setEnable(canManage)
        if self.btnTransfer then self.btnTransfer:setEnable(canManage) end
        if self.btnRename then self.btnRename:setEnable(canManage) end
        self:updateInfoPanel(sqlid)
        self:setVehiclePreview(sqlid)
        self:refreshAllowList(sqlid)
        self:refreshGroupAccess(sqlid)
        self:onAllowListSelectionChange()
        self:refreshSharedPerms(sqlid)
    end
end

-- ============================================================
-- Abas dos veiculos: "mine" (meus) / "shared" (compartilhados comigo)
-- ============================================================
function PV.UI.UserManagerMain:setVehicleTab(tab)
    self.vehicleTab = (tab == "shared") and "shared" or "mine"
    self:setAllowTab(self.allowTab)
    self:refreshList()
end

--- O que o jogador pode fazer no veiculo compartilhado selecionado.
function PV.UI.UserManagerMain:refreshSharedPerms(sqlid)
    if not self.listShared then return end
    self.listShared:clear()
    self.sharedScopeText = nil
    if self.vehicleTab ~= "shared" then return end

    local entry = sqlid and PV.getVehicleDBEntry(sqlid)
    local username = getPlayer():getUsername()
    local scope = entry and PV.getSharedScope(username, entry)
    if not scope then return end

    for _, def in ipairs(PV.UI.FLAG_DEFS) do
        if PV.canDoOnShared(username, sqlid, entry, scope, def.key) then
            self.listShared:addItem(getText(def.label), def.key)
        end
    end
    local key = (#self.listShared.items == 0) and "UI_PV_Shared_NoPerms"
        or (scope == "faction" and "UI_PV_Shared_ByFaction")
        or (scope == "safehouse" and "UI_PV_Shared_BySafehouse")
        or "UI_PV_Shared_ByName"
    self.sharedScopeText = getText(key)
end

-- ============================================================
-- Mudou o liberado selecionado
-- ============================================================
function PV.UI.UserManagerMain:onAllowListSelectionChange()
    if not self.btnPlayerPerms then return end
    local hasPlayer = (self.listAllowList ~= nil
                       and #self.listAllowList.items > 0
                       and self.listAllowList.selected > 0
                       and self.listAllowList.selected <= #self.listAllowList.items)
    local onPlayersTab = (self.allowTab == "players" and self.vehicleTab ~= "shared")
    self.btnPlayerPerms:setEnable(hasPlayer and onPlayersTab)
    self.btnRemovePlayer:setEnable(hasPlayer and onPlayersTab)
end

-- ============================================================
-- Abas dos liberados (Por nome / Safehouse / Faccao)
-- ============================================================
function PV.UI.UserManagerMain:setAllowTab(tab)
    if tab ~= "players" and tab ~= "safehouse" and tab ~= "faction" then
        tab = "players"
    end
    self.allowTab = tab

    -- Na aba de compartilhados o cartao mostra o que o jogador pode fazer.
    local shared = self.vehicleTab == "shared"
    if self.allowPanelPlayers then self.allowPanelPlayers:setVisible(tab == "players" and not shared) end
    if self.allowPanelSafehouse then self.allowPanelSafehouse:setVisible(tab == "safehouse" and not shared) end
    if self.allowPanelFaction then self.allowPanelFaction:setVisible(tab == "faction" and not shared) end
    if self.allowTabs then self.allowTabs:setVisible(not shared) end
    if self.sharedPanel then self.sharedPanel:setVisible(shared) end
    if self.cardAllow then
        self.cardAllow.title = getText(shared and "UI_PV_Section_Shared" or "UI_PV_Section_AllowList")
    end
    if self.allowTabs then self.allowTabs:setActive(tab, true) end

    self:onAllowListSelectionChange()
end

-- ============================================================
-- Acesso por grupo (por veiculo): Safehouse / Faccao
-- O titulo do botao e o estado atual (Ligado / Desligado) com o icone, que e
-- como o estado aparece sem usar cor sozinha.
-- ============================================================
function PV.UI.UserManagerMain:refreshGroupAccess(sqlid)
    local entry = (sqlid and PV.getVehicleDBEntry(sqlid)) or nil
    local hasItem = entry ~= nil
    local safehouseAllowed = not (SandboxVars.ProtectVehicle and SandboxVars.ProtectVehicle.AllowSafehouse == false)
    local factionAllowed = not (SandboxVars.ProtectVehicle and SandboxVars.ProtectVehicle.AllowFaction == false)

    local function apply(btn, enabled, available)
        if not btn then return end
        btn:setEnable(hasItem and available)
        if enabled then
            btn:setTitle(getText("UI_PV_Toggle_On"))
            if btn.setIcon then btn:setIcon("check") end
        else
            btn:setTitle(getText("UI_PV_Toggle_Off"))
            if btn.setIcon then btn:setIcon("minus") end
        end
    end

    apply(self.btnToggleSafehouse,   safehouseAllowed and entry and entry.AllowSafehouse == true,   safehouseAllowed)
    apply(self.btnToggleFaction,     factionAllowed and entry and entry.AllowFaction == true,       factionAllowed)
    apply(self.btnToggleSafehouseRV, safehouseAllowed and entry and entry.AllowSafehouseRV == true, safehouseAllowed)
    apply(self.btnToggleFactionRV,   factionAllowed and entry and entry.AllowFactionRV == true,     factionAllowed)
end

--- Envia a troca de um acesso de grupo. `field` e o nome do campo no comando.
function PV.UI.UserManagerMain:sendGroupAccess(entryField, commandField, sandboxKey)
    if SandboxVars.ProtectVehicle and SandboxVars.ProtectVehicle[sandboxKey] == false then return end
    if self.listVehicles.selected < 1 then return end
    local sqlid = self.listVehicles.items[self.listVehicles.selected].item
    local entry = PV.getVehicleDBEntry(sqlid)
    if not entry then return end
    local payload = { sqlid = sqlid }
    payload[commandField] = not (entry[entryField] == true)
    sendClientCommand(getPlayer(), "ProtectVehicle", "setGroupAccess", payload)
end

function PV.UI.UserManagerMain:onToggleSafehouseClick(btn)
    self:sendGroupAccess("AllowSafehouse", "allowSafehouse", "AllowSafehouse")
end

function PV.UI.UserManagerMain:onToggleFactionClick(btn)
    self:sendGroupAccess("AllowFaction", "allowFaction", "AllowFaction")
end

function PV.UI.UserManagerMain:onToggleSafehouseRVClick(btn)
    self:sendGroupAccess("AllowSafehouseRV", "allowSafehouseRV", "AllowSafehouse")
end

function PV.UI.UserManagerMain:onToggleFactionRVClick(btn)
    self:sendGroupAccess("AllowFactionRV", "allowFactionRV", "AllowFaction")
end

-- ============================================================
-- Dados do veiculo
-- ============================================================
function PV.UI.UserManagerMain:updateInfoPanel(sqlid)
    local data = sqlid and PV.getVehicleDBEntry(sqlid)
    if not data then
        self.info = { car = "-", location = "-", claimed = "-", expires = "-", distance = "-" }
        self.locSqlid = nil
        PV.UI.UpdateMapButton(self.btnMap, nil)
        return
    end

    local rawModel = data.CarModel or ""
    local modelName = PV.getVehicleDisplayNameFromModel(rawModel)
    local carName  = PV.getEntryDisplayName(data)
    if carName ~= modelName then
        -- Com apelido, o modelo vai junto: senao o dono perde a referencia de
        -- que carro "Batmovel" e.
        carName = getText("UI_PV_User_CarNameWithNick", carName, modelName)
    end

    local expiryText, expiryColor = calcExpiryUser(data.OwnerPlayerID or "")

    self.info = {
        car          = carName,
        owner        = self.vehicleTab == "shared" and tostring(data.OwnerPlayerID or "?") or nil,
        location     = "?",
        claimed      = data.ClaimDateTime and os.date("%d-%b-%y %H:%M", data.ClaimDateTime) or "?",
        expires      = expiryText,
        expiresColor = expiryColor,
        distance     = "-",
    }

    -- Local e distancia ficam em updateLocationRows: o prerender do painel as
    -- refaz enquanto o jogador anda.
    self.locSqlid = sqlid
    self:updateLocationRows()
end

-- ============================================================
-- Local e distancia
--
-- Separados de updateInfoPanel porque mudam sozinhos: as coordenadas chegam do
-- servidor pelo sync e a distancia muda com o jogador andando. locSqlid = nil
-- (titulo selecionado, ou nada) significa nao mexer nos campos, que nesse caso
-- mostram o estado do documento.
-- ============================================================
function PV.UI.UserManagerMain:updateLocationRows()
    if not self.info then return end
    PV.UI.UpdateMapAllButton(self.btnMapAll)

    local data = self.locSqlid and PV.getVehicleDBEntry(self.locSqlid) or nil
    if not data then return end
    PV.UI.UpdateMapButton(self.btnMap, self.locSqlid)

    local loc = PV.getVehicleLocation(self.locSqlid)
    if not loc then
        local me = getPlayer()
        local hidden = not PV.isStaffPlayer(me) and not PV.isLocationShared(me:getUsername(), data)
        self.info.location = hidden and getText("UI_PV_Shared_LocationHidden") or "?"
        self.info.distance = "-"
        return
    end

    local locText = tostring(loc.x) .. ", " .. tostring(loc.y)
    local age = PV.UI.FormatLocationAge and PV.UI.FormatLocationAge(loc.t)
    if age then locText = locText .. "  (" .. age .. ")" end
    self.info.location = locText

    local dist = PV.UI.FormatDistanceTo and PV.UI.FormatDistanceTo(loc.x, loc.y)
    self.info.distance = dist or "-"
end

--- Desenha os dados do veiculo no cartao (rotulo a esquerda, valor a direita).
function PV.UI.UserManagerMain:drawInfo(panel)
    local g = self.infoGeom
    if not g then return end
    local info = self.info or {}
    local rowH = g.rowH

    local rows = {
        { g.labels.car,      info.car      or "-", nil },
        { g.labels.location, info.location or "-", nil },
        { g.labels.distance, info.distance or "-", nil },
        info.owner and { g.labels.owner, info.owner, nil }
            or { g.labels.claimed, info.claimed or "-", nil },
        { g.labels.expires,  info.expires  or "-", info.expiresColor },
    }

    local y = 0
    for i = 1, #rows do
        S.text(panel, rows[i][1], 0, y, "label", "body")
        S.text(panel, S.truncate(rows[i][2], g.valueW, "body"), g.valueX, y, rows[i][3] or "text", "body")
        y = y + rowH
    end
end

-- ============================================================
-- Liberados por nome
-- ============================================================
function PV.UI.UserManagerMain:refreshAllowList(sqlid)
    if not self.listAllowList then return end
    self.listAllowList:clear()
    if self.vehicleTab == "shared" then return end
    local rentry = sqlid and PV.getVehicleDBEntry(sqlid)
    if not rentry then return end
    local al = rentry.AllowList
    if not al then return end
    for username, _ in pairs(al) do
        self.listAllowList:addItem(username, username)
    end
end

-- ============================================================
-- Lista de veiculos (protegidos + em forma de titulo)
-- ============================================================
function PV.UI.UserManagerMain:refreshList()
    self.listVehicles:clear()
    local username = getPlayer():getUsername()

    if self.vehicleTab == "shared" then
        local found = {}
        for sqlid, entry in pairs(PV.dbByVehicleSQLID or {}) do
            if PV.getSharedScope(username, entry) then
                found[#found + 1] = { sqlid = sqlid,
                    label = PV.getEntryDisplayName(entry) .. " - " .. tostring(entry.OwnerPlayerID) }
            end
        end
        table.sort(found, function(a, b) return a.label < b.label end)
        for _, f in ipairs(found) do self.listVehicles:addItem(f.label, f.sqlid) end

        self:updateClaimStatus()
        self:updateNoticesButton()
        self:updateSlotsButton()
        self:onSelectionChange()
        return
    end

    local function hasDocItemWithId(container, targetDocId)
        if not container or not targetDocId then return false end
        local items = container.getItems and container:getItems() or nil
        if not items then return false end
        for i = 0, items:size() - 1 do
            local it = items:get(i)
            if it then
                local md = it.getModData and it:getModData() or nil
                if md and tostring(md.PV_DocId or "") == tostring(targetDocId) then
                    return true
                end
                local nested = (it.getItemContainer and it:getItemContainer())
                    or (it.getInventory and it:getInventory())
                if nested and hasDocItemWithId(nested, targetDocId) then
                    return true
                end
            end
        end
        return false
    end

    -- Protegidos
    local pData = PV.dbByPlayerID and PV.dbByPlayerID[username]
    if pData then
        for sqlid, _ in pairs(pData) do
            if not PV.isPlayerMetaKey(sqlid) then
                local vData = PV.getVehicleDBEntry(sqlid)
                if vData then
                    self.listVehicles:addItem(PV.getEntryDisplayName(vData), sqlid)
                end
            end
        end
    end

    -- Em forma de titulo (na mao deste jogador, status "held")
    local docs = PV.dbDocuments
    local byPlayer = PV.dbDocumentsByPlayer
    local playerInv = getPlayer() and getPlayer():getInventory() or nil
    if docs and byPlayer and byPlayer[username] then
        for docId in pairs(byPlayer[username]) do
            local docEntry = docs[docId]
            if docEntry
                and docEntry.status == "held"
                and docEntry.ownerName == username
                and hasDocItemWithId(playerInv, docId) then
                local label = (docEntry.vehicleName or docId) .. " " .. getText("IGUI_PV_DocTag")
                -- O prefixo "doc:" e o que faz onSelectionChange distinguir.
                self.listVehicles:addItem(label, "doc:" .. docId)
            end
        end
    end

    self:updateClaimStatus()
    self:updateNoticesButton()
    self:updateSlotsButton()
    self:onSelectionChange()
end

-- ============================================================
-- Caixa de avisos
--
-- O rotulo carrega a contagem de nao lidos e o contorno vira vermelho: e o
-- sinal de "tem coisa nova aqui" sem precisar de janela extra aberta.
-- ============================================================
function PV.UI.UserManagerMain:onNoticesClick()
    if PV.UI.OpenNotices then PV.UI.OpenNotices() end
end

function PV.UI.UserManagerMain:updateNoticesButton()
    if not self.btnNotices then return end
    local unread = tonumber(PV.noticesUnread) or 0
    if unread > 0 then
        self.btnNotices:setTitle(getText("UI_PV_Notice_ButtonCount", tostring(unread)))
        PV.UI.SetButtonKind(self.btnNotices, "primary")
    else
        self.btnNotices:setTitle(getText("UI_PV_Notice_Button"))
        PV.UI.SetButtonKind(self.btnNotices, nil)
    end
end

-- ============================================================
-- Slots de protecao
--
-- Quando a carencia esta correndo o jogador tem horas para agir antes de
-- perder um veiculo, entao o botao avisa no proprio rotulo.
-- ============================================================
function PV.UI.UserManagerMain:onSlotsClick()
    if PV.UI.OpenSlots then PV.UI.OpenSlots() end
end

function PV.UI.UserManagerMain:updateSlotsButton()
    if not self.btnSlots then return end
    local s = PV.mySlots
    if type(s) == "table" and (tonumber(s.grace) or 0) > 0 then
        self.btnSlots:setTitle(getText("UI_PV_Slots_ButtonRisk"))
        PV.UI.SetButtonKind(self.btnSlots, "danger")
    else
        self.btnSlots:setTitle(getText("UI_PV_Slots_Button"))
        PV.UI.SetButtonKind(self.btnSlots, nil)
    end
end

-- ============================================================
-- Status de protecao: quantos veiculos, o limite da role e a dica de upgrade
-- ============================================================
function PV.UI.UserManagerMain:updateClaimStatus()
    local player = getPlayer()
    if not player then return end

    local roleName = PV.getPlayerRoleName(player)
    if not roleName or roleName == "" then roleName = "User" end

    local limit
    if PV.isStaffPlayer(player) then
        limit = getText("UI_PV_User_ClaimLimitUnlimited")
    else
        limit = tostring(PV.getClaimLimit(player))
    end

    self.claimStatus = {
        count = getText("UI_PV_User_ClaimCountLine", tostring(PV.getClaimCount(player)), limit),
        role  = getText("UI_PV_User_RoleLine", roleName),
        hint  = (not PV.isStaffPlayer(player) and not PV.isSupporterPlayer(player))
                and getText("UI_PV_User_ClaimUpgradeHint") or nil,
    }
end

-- ============================================================
-- Botao: desproteger
-- ============================================================
function PV.UI.UserManagerMain:onUnclaimClick(btn)
    if self.listVehicles.selected < 1 then return end
    if self.modDialog ~= nil then
        self.modDialog:close(); self.modDialog:removeFromUIManager(); self.modDialog = nil
    end
    local w, h = 280, 110
    self.modDialog = ISModalDialog:new(
        getCore():getScreenWidth()  / 2 - w / 2,
        getCore():getScreenHeight() / 2 - h / 2,
        w, h, getText("IGUI_PV_ConfirmUnclaim"),
        true, self, PV.UI.UserManagerMain.onConfirmUnclaim,
        getPlayer():getPlayerNum(), nil)
    self.modDialog:initialise()
    self.modDialog:addToUIManager()
end

function PV.UI.UserManagerMain:onConfirmUnclaim(btn)
    if btn.internal == "NO" then return end
    if self.listVehicles.selected < 1 then return end
    local sqlid = self.listVehicles.items[self.listVehicles.selected].item
    if not sqlid then return end

    sendClientCommand(getPlayer(), "ProtectVehicle", "unclaim", { sqlid = sqlid })

    -- O servidor responde com removeVehicle e a lista se refaz; a selecao sai
    -- agora para nao agir duas vezes sobre o mesmo item.
    self.listVehicles.selected = 0
    self:onSelectionChange()
end

-- ============================================================
-- Renomear o veiculo
--
-- Um passo so, sem confirmacao: ao contrario de desproteger e transferir,
-- renomear nao destroi nada e se desfaz renomeando de novo. A caixa ja vem
-- com o apelido atual para o jogador editar em vez de redigitar; apagar tudo
-- e confirmar remove o apelido e devolve o nome do modelo.
-- ============================================================
function PV.UI.UserManagerMain:selectedSqlid()
    if self.listVehicles.selected < 1 then return nil end
    local sqlid = self.listVehicles.items[self.listVehicles.selected].item
    if not sqlid then return nil end
    if type(sqlid) == "string" and string.sub(sqlid, 1, 4) == "doc:" then return nil end
    return sqlid
end

function PV.UI.UserManagerMain:onMapClick(btn)
    local sqlid = self:selectedSqlid()
    if sqlid then PV.UI.ShowVehicleOnMap(sqlid) end
end

function PV.UI.UserManagerMain:onMapAllClick(btn)
    PV.UI.ShowAllVehiclesOnMap()
end

function PV.UI.UserManagerMain:onRenameClick(btn)
    if not ISTextBox then return end
    local sqlid = self:selectedSqlid()
    if not sqlid then return end

    local data = PV.getVehicleDBEntry(sqlid)
    local current = (data and type(data.Nickname) == "string") and data.Nickname or ""

    local w, h = 320, 180
    local modal = ISTextBox:new(
        getCore():getScreenWidth()  / 2 - w / 2,
        getCore():getScreenHeight() / 2 - h / 2,
        w, h, getText("IGUI_PV_Rename_Prompt", tostring(PV.NICKNAME_MAX_CHARS)), current,
        self, PV.UI.UserManagerMain.onRenameEntered,
        getPlayer():getPlayerNum())
    modal:initialise()
    modal:addToUIManager()
end

function PV.UI.UserManagerMain:onRenameEntered(button)
    if not button or button.internal ~= "OK" then return end

    local entry = button.parent and button.parent.entry
    local name = entry and entry:getText() or ""

    local sqlid = self:selectedSqlid()
    if not sqlid then return end

    -- Texto cru mesmo: quem sabe o que vale e o servidor, que saneia de novo.
    sendClientCommand(getPlayer(), "ProtectVehicle", "renameVehicle",
        { sqlid = sqlid, name = tostring(name) })
end

-- ============================================================
-- Transferir propriedade
--
-- Dois passos de proposito: a acao e destrutiva para quem transfere (perde o
-- veiculo e o acesso) e nao tem desfazer. Primeiro pede o nome, depois
-- confirma com o nome do carro e do destinatario na tela. Toda a validacao de
-- verdade acontece no servidor.
-- ============================================================
function PV.UI.UserManagerMain:onTransferClick(btn)
    if not ISTextBox then return end
    local sqlid = self:selectedSqlid()
    if not sqlid then return end

    local w, h = 320, 180
    local modal = ISTextBox:new(
        getCore():getScreenWidth()  / 2 - w / 2,
        getCore():getScreenHeight() / 2 - h / 2,
        w, h, getText("IGUI_PV_Transfer_Prompt"), "",
        self, PV.UI.UserManagerMain.onTransferTargetEntered,
        getPlayer():getPlayerNum())
    modal:initialise()
    modal:addToUIManager()
end

function PV.UI.UserManagerMain:onTransferTargetEntered(button)
    if not button or button.internal ~= "OK" then return end

    local entry = button.parent and button.parent.entry
    local name = entry and entry:getText() or ""
    name = tostring(name):match("^%s*(.-)%s*$")
    if name == "" then return end

    local sqlid = self:selectedSqlid()
    if not sqlid then return end

    local data = PV.getVehicleDBEntry(sqlid)
    local carName = data and PV.getEntryDisplayName(data) or "?"

    self.pendingTransfer = { sqlid = sqlid, target = name }

    if self.modDialog ~= nil then
        self.modDialog:close(); self.modDialog:removeFromUIManager(); self.modDialog = nil
    end
    local w, h = 360, 140
    self.modDialog = ISModalDialog:new(
        getCore():getScreenWidth()  / 2 - w / 2,
        getCore():getScreenHeight() / 2 - h / 2,
        w, h, getText("IGUI_PV_ConfirmTransfer", carName, name),
        true, self, PV.UI.UserManagerMain.onConfirmTransfer,
        getPlayer():getPlayerNum(), nil)
    self.modDialog:initialise()
    self.modDialog:addToUIManager()
end

function PV.UI.UserManagerMain:onConfirmTransfer(btn)
    local pending = self.pendingTransfer
    self.pendingTransfer = nil
    if btn and btn.internal == "NO" then return end
    if not pending or not pending.sqlid or not pending.target then return end

    sendClientCommand(getPlayer(), "ProtectVehicle", "transferOwner",
        { sqlid = pending.sqlid, targetPlayer = pending.target })

    -- O servidor responde com updatePlayerData/updateVehicleData e a lista se
    -- refaz; limpamos a selecao para nao agir sobre um item que saiu.
    self.listVehicles.selected = 0
    self:onSelectionChange()
end

-- ============================================================
-- Botoes de permissoes
-- ============================================================
function PV.UI.UserManagerMain:onPublicPermsClick(btn)
    if self.listVehicles.selected < 1 then return end
    local sqlid = self.listVehicles.items[self.listVehicles.selected].item
    if not sqlid then return end
    if self.subPanel ~= nil then
        self.subPanel:close(); self.subPanel:removeFromUIManager(); self.subPanel = nil
    end
    self.subPanel = PV.UI.OpenPermissionPanel(sqlid, nil)
end

function PV.UI.UserManagerMain:onPlayerPermsClick(btn)
    if self.listVehicles.selected < 1 then return end
    local sqlid = self.listVehicles.items[self.listVehicles.selected].item
    if not sqlid then return end
    if not self.listAllowList or self.listAllowList.selected < 1 then return end
    local targetPlayer = self.listAllowList.items[self.listAllowList.selected].item
    if not targetPlayer then return end
    if self.subPanel ~= nil then
        self.subPanel:close(); self.subPanel:removeFromUIManager(); self.subPanel = nil
    end
    self.subPanel = PV.UI.OpenPermissionPanel(sqlid, targetPlayer)
end

-- ============================================================
-- Liberar / remover jogador
-- ============================================================
function PV.UI.UserManagerMain:onAddPlayerClick(btn)
    if self.listVehicles.selected < 1 then return end
    local sqlid = self.listVehicles.items[self.listVehicles.selected].item
    if not sqlid then return end
    local name = self.inputPlayerName:getInternalText()
    if not name or name == "" then return end
    name = name:match("^%s*(.-)%s*$")
    if name == "" then return end
    sendClientCommand(getPlayer(), "ProtectVehicle", "addToAllowList",
        { sqlid = sqlid, targetPlayer = name })
    self.inputPlayerName:setText("")
end

function PV.UI.UserManagerMain:onRemovePlayerClick(btn)
    if self.listVehicles.selected < 1 then return end
    local sqlid = self.listVehicles.items[self.listVehicles.selected].item
    if not sqlid then return end
    if self.listAllowList.selected < 1 then return end
    local targetPlayer = self.listAllowList.items[self.listAllowList.selected].item
    if not targetPlayer then return end
    sendClientCommand(getPlayer(), "ProtectVehicle", "removeFromAllowList",
        { sqlid = sqlid, targetPlayer = targetPlayer })
end

-- ============================================================
-- initialise / createChildren
-- ============================================================
function PV.UI.UserManagerMain:initialise()
    PV.UI.WindowBase.initialise(self)
end

function PV.UI.UserManagerMain:createChildren()
    PV.UI.WindowBase.createChildren(self)
    self:buildLayout()
end

function PV.UI.UserManagerMain:buildLayout()
    local GAP  = S.space.md
    local btnH = S.btnH
    local rowH = S.rowH("body")

    self.watermarkTexture = getTexture("media/textures/PV_ServerHand_Watermark.png")

    local cx, cy, cw, ch = self:contentRect()

    -- O status de protecao decide se sobra uma linha de dica no pe do cartao
    -- de veiculos, entao e calculado ANTES das alturas.
    self:updateClaimStatus()

    local showHint = (self.claimStatus and self.claimStatus.hint) and true or false

    -- Alturas: previa e liberados tem a mesma altura (pedido do dono).
    local actionH = PV.UI.CardPanel.heightFor(btnH, false)
    local avail   = ch - actionH - (GAP * 2)
    local topH    = math.floor(avail / 2)
    local minTopH = userMinTopH(showHint)
    if topH < minTopH then topH = minTopH end
    local midH = topH

    local leftW  = math.floor(280 * S.scale)
    if leftW > math.floor(cw * 0.42) then leftW = math.floor(cw * 0.42) end
    local rightW = cw - GAP - leftW
    local leftX  = cx
    local rightX = leftX + leftW + GAP

    local win = self

    -- ========================================================
    -- ALTO A ESQUERDA: veiculos (lista + status + avisos/slots)
    -- ========================================================
    self.vehicleTab = self.vehicleTab or "mine"
    self.cardVehicles = PV.UI.CardPanel:new(leftX, cy, leftW, topH, nil)
    self.cardVehicles:initialise(); self.cardVehicles:instantiate()
    self:addChild(self.cardVehicles)

    local vx, vy, vw, vh = self.cardVehicles:getInnerRect()

    self.vehicleTabs = PV.UI.TabBar(vx, vy, vw)
    self.vehicleTabs:setTabs({
        { id = "mine",   label = getText("UI_PV_VehicleTab_Mine") },
        { id = "shared", label = getText("UI_PV_VehicleTab_Shared") },
    })
    self.vehicleTabs:setActive(self.vehicleTab, true)
    self.vehicleTabs:setOnChange(self, function(owner, id) owner:setVehicleTab(id) end)
    self.cardVehicles:addChild(self.vehicleTabs)
    local tabsUsed = self.vehicleTabs.height + S.space.xs
    vy, vh = vy + tabsUsed, vh - tabsUsed

    local metaH = S.rowH("meta")
    local footBtnH = S.snap(S.fontH.body + S.space.sm)
    local statusH = rowH + metaH + (showHint and metaH or 0)
    local footerH = statusH + S.space.xs + footBtnH

    local listH = vh - footerH - S.space.sm
    if listH < rowH then listH = rowH end

    self.listVehicles = ISScrollingListBox:new(vx, vy, vw, listH)   -- rzui-lint: ok (lista curta: veiculos do jogador)
    self.listVehicles.onMouseDown = self.listOnMouseDown
    self.listVehicles:initialise(); self.listVehicles:instantiate()
    PV.UI.ApplyListStyle(self.listVehicles)
    self.listVehicles.doDrawItem = function(list, y, item, alt)
        return PV.UI.DrawSimpleListItem(list, y, item, alt)
    end
    self.listVehicles.pvOwner = self
    self.cardVehicles:addChild(self.listVehicles)

    -- Lista vazia: ilustracao + dica, desenhadas por cima da lista (render roda
    -- depois do fundo dela). Sem o kit S.art nao desenha e so o texto aparece.
    local baseListRender = self.listVehicles.render
    self.listVehicles.render = function(list)
        if baseListRender then baseListRender(list) end
        if #list.items == 0 then win:drawEmptyVehicles(list) end
    end

    -- Status de protecao, desenhado no cartao (nada de ISLabel com cor crua).
    self.statusGeom = { x = vx, y = vy + listH + S.space.sm, w = vw, rowH = rowH, metaH = metaH }
    self.cardVehicles.prerender = function(panel)
        PV.UI.CardPanel.prerender(panel)
        win:drawClaimStatus(panel)
    end

    -- Avisos e Slots, lado a lado na base do cartao. Ficam aqui, e nao na barra
    -- de acoes de baixo, porque sao do JOGADOR e nao do veiculo selecionado:
    -- la em baixo ficariam desabilitados sem selecao.
    local footBtnY = vy + vh - footBtnH
    local footGap = S.space.xs
    local footBtnW = math.floor((vw - footGap) / 2)

    self.btnNotices = PV.UI.Button(vx, footBtnY, footBtnW, footBtnH,
        getText("UI_PV_Notice_Button"), self, self.onNoticesClick,
        { icon = "bell", internal = "btnNotices" })
    self.cardVehicles:addChild(self.btnNotices)

    self.btnSlots = PV.UI.Button(vx + footBtnW + footGap, footBtnY, vw - footBtnW - footGap, footBtnH,
        getText("UI_PV_Slots_Button"), self, self.onSlotsClick,
        { icon = "coin", internal = "btnSlots" })
    self.cardVehicles:addChild(self.btnSlots)

    self:updateClaimStatus()
    self:updateNoticesButton()
    self:updateSlotsButton()

    -- ========================================================
    -- ALTO A DIREITA: previa
    -- ========================================================
    self.cardPreview = PV.UI.CardPanel:new(rightX, cy, rightW, topH, getText("UI_PV_Section_Preview"))
    self.cardPreview:initialise(); self.cardPreview:instantiate()
    self:addChild(self.cardPreview)

    local px, py, pw, ph = self.cardPreview:getInnerRect()

    self.vehiclePreview = ISUI3DScene:new(px, py, pw, ph)
    self.vehiclePreview.onRightMouseDown = self.vehiclePreviewOnRightMouseDown
    self.vehiclePreview:initialise(); self.vehiclePreview:instantiate()
    self.vehiclePreview.javaObject:fromLua1("setDrawGrid", false)
    self.vehiclePreview.javaObject:fromLua1("createVehicle", "pvPreviewVeh")
    self.vehiclePreview:setVisible(false)  -- aparece quando houver modelo
    PV_applyUserVehiclePreviewCamera(self.vehiclePreview)
    self.cardPreview:addChild(self.vehiclePreview)

    -- Nada selecionado = cena 3D vazia: mostra o escudo e o pedido de selecao.
    -- Titulo selecionado = selo do documento no canto (o carro da cena nao
    -- esta no mundo). render do cartao roda depois dos filhos: fica por cima.
    local basePreviewRender = self.cardPreview.render
    self.cardPreview.render = function(panel)
        if basePreviewRender then basePreviewRender(panel) end
        local list = win.listVehicles
        if not list then return end
        if list.selected < 1 or list.selected > #list.items then
            win:drawPreviewEmpty(panel)
        else
            local key = list.items[list.selected].item
            if type(key) == "string" and string.sub(key, 1, 4) == "doc:" then win:drawPreviewDocBadge(panel) end
        end
    end

    -- ========================================================
    -- MEIO A ESQUERDA: dados do veiculo
    -- ========================================================
    local midY = cy + topH + GAP

    self.cardStats = PV.UI.CardPanel:new(leftX, midY, leftW, midH, getText("UI_PV_Section_Stats"))
    self.cardStats:initialise(); self.cardStats:instantiate()
    self:addChild(self.cardStats)

    local sx, sy, sw, sh = self.cardStats:getInnerRect()

    local renameH = S.snap(S.fontH.body + S.space.sm)
    local infoH = sh - renameH - S.space.sm

    self.infoPanel = ISPanel:new(sx, sy, sw, infoH)
    self.infoPanel.background = false
    self.infoPanel.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    self.infoPanel.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    self.infoPanel:initialise(); self.infoPanel:instantiate()

    local labels = {
        car      = getText("UI_PV_User_CarName"),
        location = getText("UI_PV_User_Location"),
        distance = getText("UI_PV_User_Distance"),
        claimed  = getText("UI_PV_User_Claimed"),
        owner    = getText("UI_PV_User_Owner"),
        expires  = getText("UI_PV_User_ExpiresIn"),
    }
    local labelW = 0
    for _, txt in pairs(labels) do
        local w = S.textW(txt, "body")
        if w > labelW then labelW = w end
    end
    local valueX = labelW + S.space.md
    self.infoGeom = {
        labels = labels, rowH = rowH,
        valueX = valueX, valueW = sw - valueX,
    }

    local lastLocRefreshMs = 0
    self.infoPanel.prerender = function(panel)
        -- Distancia e idade mudam enquanto o jogador anda: refaz no maximo 1x
        -- por segundo, nao a cada quadro.
        local nowMs = (getTimestampMs and getTimestampMs()) or 0
        if nowMs - lastLocRefreshMs >= 1000 then
            lastLocRefreshMs = nowMs
            win:updateLocationRows()
        end
        win:drawInfo(panel)
    end
    self.cardStats:addChild(self.infoPanel)

    -- Renomear fica neste cartao, e nao na barra de acoes, por duas razoes: a
    -- barra ja tem cinco botoes espremidos, e aqui o botao fica logo abaixo do
    -- nome que ele muda. "Ver no mapa" divide a linha com ele, sob a localizacao.
    local statBtnGap = S.space.xs
    local statBtnW = math.floor((sw - statBtnGap) / 2)
    self.btnMap = PV.UI.Button(sx, sy + sh - renameH, statBtnW, renameH,
        getText("UI_PV_Map_Show"), self, self.onMapClick,
        { icon = "map_pin", internal = "btnMap" })
    self.btnMap:setEnable(false)
    self.cardStats:addChild(self.btnMap)

    self.btnRename = PV.UI.Button(sx + statBtnW + statBtnGap, sy + sh - renameH,
        sw - statBtnW - statBtnGap, renameH,
        getText("UI_PV_User_Rename"), self, self.onRenameClick,
        { icon = "edit", internal = "btnRename" })
    self.btnRename:setEnable(false)
    self.cardStats:addChild(self.btnRename)

    -- ========================================================
    -- MEIO A DIREITA: liberados (abas)
    -- ========================================================
    self.cardAllow = PV.UI.CardPanel:new(rightX, midY, rightW, midH, getText("UI_PV_Section_AllowList"))
    self.cardAllow:initialise(); self.cardAllow:instantiate()
    self:addChild(self.cardAllow)

    local ax, ay, aw, ah = self.cardAllow:getInnerRect()

    self.allowTab = self.allowTab or "players"
    self.allowTabs = PV.UI.TabBar(ax, ay, aw)
    self.allowTabs:setTabs({
        { id = "players",   label = getText("UI_PV_AllowTab_ByName"),    icon = "user"  },
        { id = "safehouse", label = getText("UI_PV_AllowTab_Safehouse"), icon = "home"  },
        { id = "faction",   label = getText("UI_PV_AllowTab_Faction"),   icon = "users" },
    })
    self.allowTabs:setOnChange(self, function(owner, id) owner:setAllowTab(id) end)
    self.cardAllow:addChild(self.allowTabs)

    local tabH = self.allowTabs.height
    local panelY = ay + tabH
    local panelH = ah - tabH

    -- Cartao de conteudo logo abaixo da barra de abas (regra do kit).
    local function groupPanel()
        local p = ISPanel:new(ax, panelY, aw, panelH)
        p.background = false
        p.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
        p.borderColor = { r = 0, g = 0, b = 0, a = 0 }
        p:initialise(); p:instantiate()
        return p
    end

    -- ---- ABA: por nome ----
    self.allowPanelPlayers = groupPanel()
    self.allowPanelPlayers.prerender = function(panel)
        S.fill(panel, 0, 0, panel.width, panel.height, "card", "content")
        S.outline(panel, 0, 0, panel.width, panel.height, "card", "border")
    end
    self.cardAllow:addChild(self.allowPanelPlayers)

    local inPad = S.space.sm
    local listH2 = panelH - btnH - (inPad * 2) - S.space.sm
    self.listAllowList = ISScrollingListBox:new(inPad, inPad, aw - inPad * 2, listH2)   -- rzui-lint: ok (lista curta: liberados do veiculo)
    self.listAllowList.onMouseDown      = self.allowListOnMouseDown
    self.listAllowList.onRightMouseDown = self.allowListOnRightMouseDown
    self.listAllowList:initialise(); self.listAllowList:instantiate()
    PV.UI.ApplyListStyle(self.listAllowList)
    self.listAllowList.doDrawItem = function(list, y, item, alt)
        return PV.UI.DrawSimpleListItem(list, y, item, alt)
    end
    self.listAllowList.pvOwner = self
    self.allowPanelPlayers:addChild(self.listAllowList)

    local addRowY = inPad + listH2 + S.space.sm
    local addBtnW = math.floor(104 * S.scale)
    local inputW  = aw - (inPad * 2) - addBtnW - S.space.sm

    self.inputPlayerName = ISTextEntryBox:new("", inPad, addRowY, inputW, btnH)
    self.inputPlayerName:initialise(); self.inputPlayerName:instantiate()
    PV.UI.StyleTextEntry(self.inputPlayerName)
    self.inputPlayerName:setMaxTextLength(32)
    self.allowPanelPlayers:addChild(self.inputPlayerName)

    self.btnAddPlayer = PV.UI.Button(inPad + inputW + S.space.sm, addRowY, addBtnW, btnH,
        getText("IGUI_PV_AllowList_Add"), self, self.onAddPlayerClick,
        { kind = "primary", icon = "plus", internal = "btnAdd" })
    self.allowPanelPlayers:addChild(self.btnAddPlayer)

    -- ---- ABAS: safehouse e faccao ----
    local toggleW = math.floor(104 * S.scale)

    --- Monta uma aba de grupo: duas linhas (acesso e interior de RV), cada uma
    --- com o rotulo a esquerda e o botao de estado a direita.
    local function buildGroupTab(labelKeyMain, labelKeyRV, handlerMain, handlerRV)
        local panel = groupPanel()
        local rows = {
            { label = getText(labelKeyMain) },
            { label = getText(labelKeyRV) },
        }
        panel.prerender = function(p)
            S.fill(p, 0, 0, p.width, p.height, "card", "content")
            S.outline(p, 0, 0, p.width, p.height, "card", "border")
            local y = inPad
            for i = 1, #rows do
                S.text(p, S.truncate(rows[i].label, p.width - toggleW - (inPad * 2) - S.space.sm, "body"),
                    inPad, y + math.floor((btnH - S.fontH.body) / 2), "text", "body")
                y = y + btnH + S.space.sm
            end
        end
        self.cardAllow:addChild(panel)

        local btnMain = PV.UI.Button(aw - toggleW - inPad, inPad, toggleW, btnH,
            getText("UI_PV_Toggle_Off"), self, handlerMain, { icon = "minus" })
        panel:addChild(btnMain)

        local btnRV = PV.UI.Button(aw - toggleW - inPad, inPad + btnH + S.space.sm, toggleW, btnH,
            getText("UI_PV_Toggle_Off"), self, handlerRV, { icon = "minus" })
        panel:addChild(btnRV)

        return panel, btnMain, btnRV
    end

    self.allowPanelSafehouse, self.btnToggleSafehouse, self.btnToggleSafehouseRV =
        buildGroupTab("UI_PV_AllowOpt_Safehouse", "UI_PV_AllowOpt_SafehouseRV",
            self.onToggleSafehouseClick, self.onToggleSafehouseRVClick)

    self.allowPanelFaction, self.btnToggleFaction, self.btnToggleFactionRV =
        buildGroupTab("UI_PV_AllowOpt_Faction", "UI_PV_AllowOpt_FactionRV",
            self.onToggleFactionClick, self.onToggleFactionRVClick)

    -- ---- Veiculo compartilhado: o que eu posso fazer (so leitura) ----
    self.sharedPanel = ISPanel:new(ax, ay, aw, ah)
    self.sharedPanel.background = false
    self.sharedPanel.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    self.sharedPanel.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    self.sharedPanel:initialise(); self.sharedPanel:instantiate()
    self.sharedPanel.prerender = function(panel)
        S.fill(panel, 0, 0, panel.width, panel.height, "card", "content")
        S.outline(panel, 0, 0, panel.width, panel.height, "card", "border")
        S.text(panel, S.truncate(win.sharedScopeText or getText("UI_PV_User_PickVehicle"),
            panel.width - inPad * 2, "body"), inPad, inPad, "label", "body")
    end
    self.cardAllow:addChild(self.sharedPanel)

    self.listShared = ISScrollingListBox:new(inPad, inPad + rowH, aw - inPad * 2, ah - rowH - inPad * 2)   -- rzui-lint: ok (lista curta: permissoes)
    self.listShared.onMouseDown = function() end
    self.listShared:initialise(); self.listShared:instantiate()
    PV.UI.ApplyListStyle(self.listShared)
    self.listShared.doDrawItem = function(list, y, item, alt)
        return PV.UI.DrawSimpleListItem(list, y, item, alt)
    end
    self.sharedPanel:addChild(self.listShared)

    self:setAllowTab(self.allowTab)

    -- ========================================================
    -- BASE: barra de acoes
    -- ========================================================
    local actY = midY + midH + GAP
    self.cardActions = PV.UI.CardPanel:new(cx, actY, cw, actionH, nil)
    self.cardActions:initialise(); self.cardActions:instantiate()
    self:addChild(self.cardActions)

    local bx, by, bw = self.cardActions:getInnerRect()
    local gap = S.space.sm
    local nBtns = 6
    local usable = bw - (nBtns - 1) * gap
    local baseW  = math.floor(usable / nBtns)
    local extra  = usable - (baseW * nBtns)

    local x = bx
    local btnIndex = 1
    local function addBtn(label, internal, kind, icon, handler)
        local wBtn = baseW
        if btnIndex == nBtns then wBtn = baseW + extra end
        btnIndex = btnIndex + 1
        local btn = PV.UI.Button(x, by, wBtn, btnH, label, self, handler,
            { kind = kind, icon = icon, internal = internal, tooltip = label })
        btn:setEnable(false)
        self.cardActions:addChild(btn)
        x = x + wBtn + gap
        return btn
    end

    self.btnUnclaim      = addBtn(getText("UI_PV_User_Unclaim"),       "btnUnclaim",      "danger", "unlink", self.onUnclaimClick)
    self.btnTransfer     = addBtn(getText("UI_PV_User_Transfer"),      "btnTransfer",     "danger", "swap",   self.onTransferClick)
    self.btnRemovePlayer = addBtn(getText("IGUI_PV_AllowList_Remove"), "btnRemovePlayer", "danger", "minus",  self.onRemovePlayerClick)
    self.btnPlayerPerms  = addBtn(getText("UI_PV_User_Manage"),        "btnPlayerPerms",  nil,      "user",   self.onPlayerPermsClick)
    self.btnPublicPerms  = addBtn(getText("IGUI_PV_PublicPerms"),      "btnPublicPerms",  nil,      "users",  self.onPublicPermsClick)

    -- Unico da barra que nao depende da selecao.
    self.btnMapAll       = addBtn(getText("UI_PV_Map_ShowAll"),        "btnMapAll",       nil,      "map_pin", self.onMapAllClick)

    self:refreshList()
    PV.UI.UpdateMapAllButton(self.btnMapAll)
end

--- Status de protecao no pe do cartao de veiculos.
function PV.UI.UserManagerMain:drawClaimStatus(panel)
    local g = self.statusGeom
    local st = self.claimStatus
    if not (g and st) then return end

    local y = g.y
    S.text(panel, S.truncate(st.count or "", g.w, "body"), g.x, y, "text", "body")
    y = y + g.rowH
    S.text(panel, S.truncate(st.role or "", g.w, "meta"), g.x, y, "label", "meta")
    if st.hint then
        y = y + g.metaH
        S.text(panel, S.truncate(st.hint, g.w, "meta"), g.x, y, "dim", "meta")
    end
end

--- Ilustracao centrada com titulo e dica embaixo (estado vazio). A imagem
--- encolhe para caber; sem espaco (ou sem o kit) ficam so os textos.
local function drawEmptyState(ui, art, title, hint, x, y, w, h)
    local titleH = S.fontH.body
    local hintLines = {}
    if hint then
        local cur = ""
        for word in tostring(hint):gmatch("%S+") do
            local try = (cur == "") and word or (cur .. " " .. word)
            if cur ~= "" and S.textW(try, "meta") > w - (2 * S.space.sm) then
                hintLines[#hintLines + 1] = cur
                cur = word
            else
                cur = try
            end
        end
        if cur ~= "" then hintLines[#hintLines + 1] = cur end
        while #hintLines > 2 do table.remove(hintLines) end
    end
    local textH = titleH + (#hintLines * S.fontH.meta) + (#hintLines > 0 and S.space.xs or 0)
    local size = math.min(96, h - textH - S.space.md * 2, w - S.space.md * 2)
    local hasArt = size >= 32 and S.hasArt(art)
    local total = textH + (hasArt and (size + S.space.sm) or 0)
    local ty = y + math.floor((h - total) / 2)
    if hasArt then
        S.art(ui, art, x + math.floor((w - size) / 2), ty, size)
        ty = ty + size + S.space.sm
    end
    local cx = x + math.floor(w / 2)
    S.text(ui, S.truncate(title, w - (2 * S.space.sm), "body"), cx, ty, "label", "body", "center")
    ty = ty + titleH + S.space.xs
    for _, line in ipairs(hintLines) do
        S.text(ui, S.truncate(line, w - (2 * S.space.sm), "meta"), cx, ty, "dim", "meta", "center")
        ty = ty + S.fontH.meta
    end
end

function PV.UI.UserManagerMain:drawEmptyVehicles(list)
    if self.vehicleTab == "shared" then
        drawEmptyState(list, "vehicles/vaga_vazia", getText("UI_PV_Shared_EmptyTitle"),
            getText("UI_PV_Shared_EmptyHint"), 0, 0, list.width, list.height)
        return
    end
    drawEmptyState(list, "vehicles/vaga_vazia", getText("UI_PV_User_EmptyTitle"),
        getText("UI_PV_User_EmptyHint", getText("IGUI_PV_ContextMenu_ClaimVehicle")), 0, 0, list.width, list.height)
end

--- Selo "Titulo" no canto da previa: ilustracao do documento + chip com o
--- texto da etiqueta da lista. Sem o kit, so o chip.
function PV.UI.UserManagerMain:drawPreviewDocBadge(panel)
    local px, py, pw, ph = panel:getInnerRect()
    local label = tostring(getText("IGUI_PV_DocTag")):gsub("[%[%]]", "")
    local size = math.min(math.floor(64 * S.scale), math.floor(ph * 0.4))
    local x, y = px + S.space.xs, py + S.space.xs
    if size >= 32 and S.art(panel, "vehicles/titulo", x, y, size) then
        S.chip(panel, x, y + size + S.space.xs, S.truncate(label, pw - (2 * S.space.sm), "body"), "label")
    else
        S.chip(panel, x, y, S.truncate(label, pw - (2 * S.space.sm), "body"), "label")
    end
end

function PV.UI.UserManagerMain:drawPreviewEmpty(panel)
    local px, py, pw, ph = panel:getInnerRect()
    drawEmptyState(panel, "vehicles/protegido", getText("UI_PV_User_PickVehicle"), nil, px, py, pw, ph)
end

-- ============================================================
-- Ciclo de vida
-- ============================================================
function PV.UI.UserManagerMain:saveWindowState()
    local player = getPlayer and getPlayer()
    if not player then return end
    local md = player:getModData()
    md.PV_WindowSizes = md.PV_WindowSizes or {}
    md.PV_WindowSizes.user = {
        w = self.width,
        h = self.height,
        x = self.x,
        y = self.y,
        layoutVersion = USER_WINDOW_LAYOUT_VERSION,
        screenW = getCore():getScreenWidth(),
        screenH = getCore():getScreenHeight(),
    }
end

function PV.UI.UserManagerMain:close()
    self:saveWindowState()
    PV.UI.WindowBase.close(self)
    if self.subPanel  ~= nil then self.subPanel:close();  self.subPanel:removeFromUIManager();  self.subPanel  = nil end
    if self.modDialog ~= nil then self.modDialog:close(); self.modDialog:removeFromUIManager(); self.modDialog = nil end
    if PV.UI.UserInstance then PV.UI.UserInstance = nil end
    self:removeFromUIManager()
end

function PV.UI.UserManagerMain:prerender()
    -- B42: o onResize() nao e chamado de forma confiavel pelo pegador do Java.
    local w, h = self.width, self.height
    if self._pvPrevW == nil then
        self._pvPrevW, self._pvPrevH = w, h
    elseif w ~= self._pvPrevW or h ~= self._pvPrevH then
        self._pvPrevW, self._pvPrevH = w, h
        self._pvResizeCooldown = 2
    elseif self._pvResizeCooldown and self._pvResizeCooldown > 0 then
        self._pvResizeCooldown = self._pvResizeCooldown - 1
        if self._pvResizeCooldown == 0 then
            if self.cardVehicles then self:removeChild(self.cardVehicles); self.cardVehicles = nil end
            if self.cardPreview  then self:removeChild(self.cardPreview);  self.cardPreview  = nil end
            if self.cardStats    then self:removeChild(self.cardStats);    self.cardStats    = nil end
            if self.cardAllow    then self:removeChild(self.cardAllow);    self.cardAllow    = nil end
            if self.cardActions  then self:removeChild(self.cardActions);  self.cardActions  = nil end
            self:buildLayout()
            self:saveWindowState()
        end
    end

    PV.UI.WindowBase.prerender(self)

    if not self.watermarkTexture then return end
    if self.isCollapsed then return end

    local cx, cy, cw, ch = self:contentRect()
    PV.UI.DrawCenteredWatermark(self, self.watermarkTexture, cx, cy, cw, ch, 0.07, 0.82)
end

function PV.UI.UserManagerMain:render()
    PV.UI.WindowBase.render(self)
    PV.UI.DrawResizeGrip(self)
end

-- ============================================================
-- Construtor
-- ============================================================
function PV.UI.UserManagerMain:new(x, y, width, height)
    local o = PV.UI.WindowBase.new(self, x, y, width, height, getText("UI_PV_User_Title"))
    o.visibleTarget   = o
    o.moveWithMouse   = true
    o.pin             = true
    o.subPanel        = nil
    o.modDialog       = nil
    o.info            = { car = "-", location = "-", claimed = "-", expires = "-", distance = "-" }
    o:setResizable(true)
    o.minimumWidth  = math.floor(560 * S.scale)
    o.minimumHeight = userMinHeight()
    return o
end

-- ============================================================
-- Abrir (instancia unica)
-- ============================================================
function PV.UI.OpenUserManager()
    if PV.UI.UserInstance ~= nil then PV.UI.UserInstance:close() end
    local screenW = getCore():getScreenWidth()
    local screenH = getCore():getScreenHeight()
    local minW = math.floor(560 * S.scale)
    local minH = math.min(userMinHeight(), screenH - 20)
    local defaults = PV_getUserWindowDefaults(screenW, screenH)
    local width = defaults.width
    local height = defaults.height
    local x = defaults.x
    local y = defaults.y

    -- Retoma o tamanho e a posicao da ultima vez, se o layout for o mesmo e
    -- couberem na tela.
    local player = getPlayer and getPlayer()
    if player then
        local md = player:getModData()
        md.PV_WindowSizes = md.PV_WindowSizes or {}
        local saved = md.PV_WindowSizes.user
        if saved then
            local sameLayout = saved.layoutVersion == USER_WINDOW_LAYOUT_VERSION
            local screenShrank = (saved.screenW and saved.screenW > screenW)
                or (saved.screenH and saved.screenH > screenH)
            local oversizedForCompact = defaults.compact and (
                (saved.w and saved.w > math.floor(defaults.width * 1.08)) or
                (saved.h and saved.h > math.floor(defaults.height * 1.08))
            )

            if sameLayout and not screenShrank and not oversizedForCompact then
                width  = math.max(minW, math.min(saved.w or width,  screenW - 20))
                height = math.max(minH, math.min(saved.h or height, screenH - 20))
                x = saved.x and math.max(0, math.min(saved.x, screenW - width))  or x
                y = saved.y and math.max(0, math.min(saved.y, screenH - height)) or y
            else
                md.PV_WindowSizes.user = {
                    w = width,
                    h = height,
                    x = x,
                    y = y,
                    layoutVersion = USER_WINDOW_LAYOUT_VERSION,
                    screenW = screenW,
                    screenH = screenH,
                }
            end
        end
    end
    PV.UI.UserInstance = PV.UI.UserManagerMain:new(x, y, width, height)
    PV.UI.UserInstance:initialise()
    PV.UI.UserInstance:addToUIManager()
    PV.UI.UserInstance:setVisible(true)
end
