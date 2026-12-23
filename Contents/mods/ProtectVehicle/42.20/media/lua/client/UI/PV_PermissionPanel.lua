--[[
    ProtectVehicle - PV_PermissionPanel.lua
    Permissoes de um veiculo. Dois modos:
      - publicas        (targetPlayer == nil)
      - de um jogador   (targetPlayer == "usuario")

    A lista da esquerda liga e desliga cada permissao (clique na linha); a
    direita explica a que esta selecionada. Nada vai para o servidor antes do
    Salvar, e o servidor confere tudo de novo.

    Visual: padrao do servidor (ver PV_UIStyle.lua). O estado de cada permissao
    e um chip verde/vermelho COM o texto Ligado/Desligado - cor nunca sozinha.
    B42.x
--]]

if not isClient() and isServer() then return end

require "ISUI/ISScrollingListBox"
require "ISUI/ISRichTextPanel"
require "ISUI/ISModalDialog"
require "UI/PV_UIShared"

PV = PV or {}
PV.UI = PV.UI or {}

local S = PV.UI.S

-- ============================================================
-- Permissoes (chave -> rotulo -> descricao)
-- ============================================================
local FLAG_DEFS = {
    { key = "AllowDrive",           label = "UI_PV_Flag_Drive",        desc = "IGUI_PV_FlagDesc_Drive"        },
    { key = "AllowPassenger",       label = "UI_PV_Flag_Passenger",    desc = "IGUI_PV_FlagDesc_Passenger"    },
    { key = "AllowOpeningDoors",    label = "UI_PV_Flag_Doors",        desc = "IGUI_PV_FlagDesc_Doors"        },
    { key = "AllowOpeningTrunk",    label = "UI_PV_Flag_Trunk",        desc = "IGUI_PV_FlagDesc_Trunk"        },
    { key = "AllowContainersAccess",label = "UI_PV_Flag_Containers",   desc = "IGUI_PV_FlagDesc_Containers"   },
    { key = "AllowEnterRV",         label = "UI_PV_Flag_EnterRV",      desc = "IGUI_PV_FlagDesc_EnterRV"      },
    { key = "AllowSiphonFuel",      label = "UI_PV_Flag_Siphon",       desc = "IGUI_PV_FlagDesc_Siphon"       },
    { key = "AllowInflateTires",    label = "UI_PV_Flag_Inflate",      desc = "IGUI_PV_FlagDesc_Inflate"      },
    { key = "AllowDeflateTires",    label = "UI_PV_Flag_Deflate",      desc = "IGUI_PV_FlagDesc_Deflate"      },
    { key = "AllowUninstallParts",  label = "UI_PV_Flag_Uninstall",    desc = "IGUI_PV_FlagDesc_Uninstall"    },
    { key = "AllowTakeEngineParts", label = "UI_PV_Flag_Engine",       desc = "IGUI_PV_FlagDesc_Engine"       },
    { key = "AllowTow",             label = "UI_PV_Flag_Tow",          desc = "IGUI_PV_FlagDesc_Tow"          },
    { key = "AllowScrapVehicle",    label = "UI_PV_Flag_Scrap",        desc = "IGUI_PV_FlagDesc_Scrap"        },
    { key = "AllowViewMechanics",   label = "UI_PV_Flag_Mechanics",    desc = "IGUI_PV_FlagDesc_Mechanics"    },
    { key = "AllowSeeLocation",     label = "UI_PV_Flag_SeeLocation",  desc = "IGUI_PV_FlagDesc_SeeLocation", playerOnly = true },
}
PV.UI.FLAG_DEFS = FLAG_DEFS

--- Permissoes do modo: as "playerOnly" nao podem ser publicas.
local function flagDefsFor(targetPlayer)
    if targetPlayer ~= nil then return FLAG_DEFS end
    local defs = {}
    for _, def in ipairs(FLAG_DEFS) do
        if not def.playerOnly then defs[#defs + 1] = def end
    end
    return defs
end

PV.UI.PermissionPanel = PV.UI.WindowBase:derive("PV.UI.PermissionPanel")

--- Cor de token como "r,g,b" para o marcador <RGB:> do ISRichTextPanel (a
--- unica forma de colorir texto la dentro).
local function rgbTag(name)
    local c = S.color(name)
    return string.format("%.2f,%.2f,%.2f", c.r, c.g, c.b)
end

-- ============================================================
-- Construcao
-- ============================================================
function PV.UI.PermissionPanel:initialise()
    PV.UI.WindowBase.initialise(self)
end

function PV.UI.PermissionPanel:createChildren()
    PV.UI.WindowBase.createChildren(self)

    local GAP = S.space.md
    local isPublic = (self.targetPlayer == nil)
    local entry    = PV.getVehicleDBEntry(self.sqlid)

    -- Nome bonito do carro
    local rawModel = (entry and entry.CarModel) or ""
    local carName  = rawModel
    local idx = string.find(rawModel, "%.")
    if idx then
        local suffix = string.sub(rawModel, idx + 1)
        carName = getTextOrNull("IGUI_VehicleName" .. suffix) or rawModel
    end
    self.carName = carName
    self.modeLabel = isPublic
        and getText("IGUI_PV_PublicPerms_Title")
        or  getText("IGUI_PV_PlayerPerms_Title", self.targetPlayer or "")

    -- Estado atual: publicas efetivas, ou as do jogador
    local flags = {}
    if isPublic then
        flags = PV.getEffectiveFlags and PV.getEffectiveFlags(self.sqlid) or {}
    else
        local al = entry and entry.AllowList
        if al and al[self.targetPlayer] and type(al[self.targetPlayer]) == "table" then
            for k, v in pairs(al[self.targetPlayer]) do flags[k] = v end
        end
    end

    self.flagsWorking = {}
    local flagDefs = flagDefsFor(self.targetPlayer)
    for _, def in ipairs(flagDefs) do
        self.flagsWorking[def.key] = flags[def.key] == true
    end

    local cx, cy, cw, ch = self:contentRect()

    local rowH   = S.rowH("body")
    local btnH   = S.btnH
    local infoH  = PV.UI.CardPanel.heightFor((btnH * 2) + S.space.xs)
    local flagsH = ch - infoH - GAP
    local minFlagsH = PV.UI.CardPanel.heightFor(rowH * 4)
    if flagsH < minFlagsH then flagsH = minFlagsH end

    -- ========================================================
    -- CARTAO DE INFORMACAO (carro + modo + botoes)
    -- ========================================================
    self.cardInfo = PV.UI.CardPanel:new(cx, cy, cw, infoH, getText("UI_PV_Perms_Section_Info"))
    self.cardInfo:initialise(); self.cardInfo:instantiate()
    self:addChild(self.cardInfo)

    local panelRef = self
    self.cardInfo.prerender = function(panel)
        PV.UI.CardPanel.prerender(panel)
        panelRef:drawInfo(panel)
    end

    local ix, iy, iw = self.cardInfo:getInnerRect()

    local btnW = math.floor(140 * S.scale)
    btnW = math.min(btnW, math.floor(iw * 0.4))
    local minBtnW = math.floor(96 * S.scale)
    if btnW < minBtnW then btnW = minBtnW end
    local btnX = ix + iw - btnW

    self.infoGeom = { x = ix, y = iy, textW = math.max(40, btnX - GAP - ix), isPublic = isPublic }

    local function onSaveClick(btn) panelRef:onSave(btn) end
    local function onCloseClick(btn) panelRef:onClose(btn) end

    self.btnSave = PV.UI.Button(btnX, iy, btnW, btnH, getText("IGUI_PV_Save"), self, onSaveClick,
        { kind = "primary", icon = "check", internal = "btnSave" })
    self.cardInfo:addChild(self.btnSave)

    self.btnClose = PV.UI.Button(btnX, iy + btnH + S.space.xs, btnW, btnH,
        getText("IGUI_PV_Close"), self, onCloseClick,
        { icon = "close", internal = "btnClose" })
    self.cardInfo:addChild(self.btnClose)

    -- ========================================================
    -- CARTAO DAS PERMISSOES (lista + descricao)
    -- ========================================================
    local flagsY = cy + infoH + GAP
    self.cardFlags = PV.UI.CardPanel:new(cx, flagsY, cw, flagsH, getText("UI_PV_Perms_Section_Flags"))
    self.cardFlags:initialise(); self.cardFlags:instantiate()
    self:addChild(self.cardFlags)

    local onTxt  = getText("UI_PV_Toggle_On")
    local offTxt = getText("UI_PV_Toggle_Off")
    local chipW  = math.max(S.chipW(onTxt, "check"), S.chipW(offTxt, "minus"))

    -- A coluna da esquerda tem de caber o chip de estado E o nome da permissao;
    -- em idioma de palavra comprida o chip cresce, entao o piso sai dele.
    local fx, fy, fw, fh = self.cardFlags:getInnerRect()
    local minListW = math.max(math.floor(240 * S.scale), chipW + math.floor(160 * S.scale))
    local minDescW = math.floor(200 * S.scale)
    local listW = math.floor(fw * 0.52)
    if listW < minListW then listW = minListW end
    if (fw - listW - GAP) < minDescW then listW = fw - minDescW - GAP end
    local descW = fw - listW - GAP

    self.listFlags = ISScrollingListBox:new(fx, fy, listW, fh)   -- rzui-lint: ok (lista fixa de permissoes)
    self.listFlags:initialise(); self.listFlags:instantiate()
    PV.UI.ApplyListStyle(self.listFlags)
    self.listFlags.itemheight = S.snap(S.fontH.body + S.space.md)

    for _, def in ipairs(flagDefs) do
        local label = getText(def.label)
        local desc  = getTextOrNull(def.desc) or ""
        self.listFlags:addItem(label, {
            key = def.key, label = label, desc = desc,
            value = self.flagsWorking[def.key] == true,
        })
    end

    self.listFlags.doDrawItem = function(list, y, item, alt)
        local h = list.itemheight
        local data = item and item.item or nil
        if not data then return y + h end

        local w, isSel = PV.UI.DrawRowBackground(list, y, item.index, h)

        -- Ligado em verde; desligado NAO e erro, e so ausencia de permissao:
        -- fica neutro para o verde ser o unico sinal que puxa o olho.
        local on = (data.value == true)
        local txt = on and onTxt or offTxt
        local chipH = S.chipH()
        local px = w - chipW - S.space.sm
        S.chip(list, px, y + math.floor((h - chipH) / 2), txt, on and "good" or "dim",
            on and "check" or "minus")

        local tx = S.accentBar + S.space.sm
        S.text(list, S.truncate(data.label or item.text or "", px - tx - S.space.sm, "body"),
            tx, y + math.floor((h - S.fontH.body) / 2), isSel and "text" or "label", "body")

        S.rect(list, tx, y + h - S.border, w - tx - S.space.sm, S.border, "border", 0.5)
        return y + h
    end

    self.listFlags.onMouseDown = function(list, x, y)
        if #list.items == 0 then return end
        local row = list:rowAt(x, y)
        if row < 1 or row > #list.items then return end
        list.selected = row
        getSoundManager():playUISound("UISelectListItem")

        local data = list.items[row].item
        if data then
            data.value = not (data.value == true)
            panelRef.flagsWorking[data.key] = data.value == true
            panelRef:updateFlagDescription()
        end
    end

    self.cardFlags:addChild(self.listFlags)

    -- Descricao
    self.descPanel = ISRichTextPanel:new(fx + listW + GAP, fy, descW, fh)
    self.descPanel:initialise(); self.descPanel:instantiate()
    self.descPanel.background = true
    local content = S.color("content")
    self.descPanel.backgroundColor = { r = content.r, g = content.g, b = content.b, a = content.a }
    self.descPanel.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    pcall(function() self.descPanel:setMargins(S.space.sm, S.space.sm, S.space.sm, S.space.sm) end)
    self.cardFlags:addChild(self.descPanel)

    if #self.listFlags.items > 0 then
        self.listFlags.selected = 1
    end
    self:updateFlagDescription()
end

--- Carro e modo no cartao de informacao. O modo e um chip: publico e um estado
--- de atencao (qualquer um usa), por jogador e informativo.
function PV.UI.PermissionPanel:drawInfo(panel)
    local g = self.infoGeom
    if not g then return end

    S.text(panel, S.truncate(self.carName or "", g.textW, "section"), g.x, g.y, "text", "section")

    local y = g.y + S.snap(S.fontH.section + S.space.xs)
    local label = S.truncate(self.modeLabel or "", g.textW - (2 * S.space.sm) - 20, "body")
    S.chip(panel, g.x, y, label, g.isPublic and "warn" or "info", g.isPublic and "users" or "user")
end

-- ============================================================
-- Salvar
-- ============================================================
function PV.UI.PermissionPanel:onSave(btn)
    local newFlags = {}

    if self.flagsWorking and type(self.flagsWorking) == "table" then
        for k, v in pairs(self.flagsWorking) do
            newFlags[k] = (v == true)
        end
    end

    if self.targetPlayer == nil then
        -- Permissoes publicas: manda so o que mudou, quando da para calcular.
        local delta = newFlags
        if PV.computeFlagsDelta and type(PV.computeFlagsDelta) == "function" then
            local ok, result = pcall(PV.computeFlagsDelta, self.sqlid, newFlags)
            if ok and type(result) == "table" then
                delta = result
            end
        end

        local hasDelta = false
        if type(delta) == "table" then
            for _ in pairs(delta) do hasDelta = true; break end
        end
        if hasDelta then
            sendClientCommand(getPlayer(), "ProtectVehicle", "updateFlags", { sqlid = self.sqlid, delta = delta })
            S.notify(getText("IGUI_PV_Saved"), "good")
        end
    else
        sendClientCommand(getPlayer(), "ProtectVehicle", "updatePlayerFlags", {
            sqlid = self.sqlid,
            targetPlayer = self.targetPlayer,
            flags = newFlags,
        })
        S.notify(getText("IGUI_PV_Saved"), "good")
    end

    self:close()
end

function PV.UI.PermissionPanel:onClose(btn)
    self:close()
end

-- ============================================================
-- Ciclo de vida
-- ============================================================
function PV.UI.PermissionPanel:close()
    PV.UI.WindowBase.close(self)
    self:removeFromUIManager()
end

function PV.UI.PermissionPanel:prerender()
    PV.UI.WindowBase.prerender(self)
end

function PV.UI.PermissionPanel:render()
    PV.UI.WindowBase.render(self)
end

-- ============================================================
-- Construtor
-- targetPlayer: nil = publicas, string = de um jogador
-- ============================================================
function PV.UI.PermissionPanel:new(x, y, width, height, sqlid, targetPlayer)
    local title = (targetPlayer == nil)
        and getText("IGUI_PV_PublicPerms_WindowTitle")
        or  getText("IGUI_PV_PlayerPerms_WindowTitle")

    local o = PV.UI.WindowBase.new(self, x, y, width, height, title)
    o.visibleTarget  = o
    o.moveWithMouse  = true
    o.pin            = true
    o.sqlid          = sqlid
    o.targetPlayer   = targetPlayer
    return o
end

-- ============================================================
-- Abrir
-- ============================================================
local function panelHeight(targetPlayer)
    local infoH = PV.UI.CardPanel.heightFor((S.btnH * 2) + S.space.xs)
    local listH = S.snap(S.fontH.body + S.space.md) * #flagDefsFor(targetPlayer)
    return S.titleBarH() + S.padWindow + infoH + S.space.md
         + PV.UI.CardPanel.heightFor(listH) + S.padWindow
end

function PV.UI.OpenPermissionPanel(sqlid, targetPlayer)
    local sw = getCore():getScreenWidth()
    local sh = getCore():getScreenHeight()

    local width  = math.floor(660 * S.scale)
    local height = panelHeight(targetPlayer)
    width  = math.min(width,  sw - 60)
    height = math.min(height, sh - 60)

    local x = math.floor(sw / 2 - width / 2)
    local y = math.floor(sh / 2 - height / 2)
    local panel = PV.UI.PermissionPanel:new(x, y, width, height, sqlid, targetPlayer)
    panel:initialise()
    panel:addToUIManager()
    panel:setVisible(true)
    return panel
end

-- ============================================================
-- Descricao da permissao selecionada
-- ============================================================
function PV.UI.PermissionPanel:updateFlagDescription()
    if not self.descPanel or not self.listFlags then return end
    local idx = self.listFlags.selected or 0
    local item = (idx > 0 and self.listFlags.items and self.listFlags.items[idx])
        and self.listFlags.items[idx].item or nil
    if not item then
        self.descPanel:setText(getText("UI_PV_Perms_Hint_SelectFlag"))
        self.descPanel:paginate()
        return
    end

    local stateTxt = (item.value == true) and getText("UI_PV_Toggle_On") or getText("UI_PV_Toggle_Off")
    local title = item.label or ""
    local desc  = item.desc  or ""

    local text = "<SIZE:medium><B>" .. title .. "</B></SIZE><LINE>" ..
                 "<RGB:" .. rgbTag(item.value == true and "good" or "dim") .. ">" ..
                 getText("UI_PV_Perms_State", stateTxt) .. "</RGB><LINE><LINE>" ..
                 "<RGB:" .. rgbTag("label") .. ">" .. desc .. "</RGB><LINE><LINE>" ..
                 "<RGB:" .. rgbTag("dim") .. ">" .. getText("UI_PV_Perms_Hint_ClickToggle") .. "</RGB>"

    self.descPanel:setText(text)
    self.descPanel:paginate()
end
