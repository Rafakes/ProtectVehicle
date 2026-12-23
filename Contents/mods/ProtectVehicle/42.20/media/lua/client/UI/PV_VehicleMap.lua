--[[
    ProtectVehicle - PV_VehicleMap.lua
    "Ver no mapa" (um veiculo) e "Todos no mapa": abrem o mapa-mundi do jogo na
    ultima posicao conhecida, com um marcador e o nome de cada veiculo.

    O marcador e so desenho: nao vira anotacao no mapa do jogador e some quando
    o mapa fecha. A posicao e lida a cada quadro, entao ele acompanha o
    updateCoord do servidor com o mapa aberto.
    B42.x
--]]

if not isClient() and isServer() then return end

pcall(require, "ISUI/Maps/ISWorldMap")
require "UI/PV_UIShared"

PV = PV or {}
PV.UI = PV.UI or {}

local S = PV.UI.S

local MAP_ZOOM = 18
local MIN_ZOOM = 10
local PIN_SIZE = 32
local MAX_LABELS = 6
local PIN_TEXTURE = "media/ui/LootableMaps/map_steeringwheel.png"

-- Lista de sqlid marcados no mapa; focus.fit = falta ajustar o zoom.
local focus = nil

local function mapAllowed()
    return ISWorldMap ~= nil and ISWorldMap.IsAllowed ~= nil and ISWorldMap.IsAllowed() == true
end

local function vehiclePosition(sqlid)
    local data = sqlid and PV.getVehicleDBEntry(sqlid)
    local loc = data and PV.getVehicleLocation(sqlid)
    if not loc then return nil end
    return loc, data
end

--- Motivo (texto) para nao dar para ver no mapa, ou nil quando da.
function PV.UI.VehicleMapProblem(sqlid)
    if not mapAllowed() then return getText("UI_PV_Map_Disabled") end
    if not vehiclePosition(sqlid) then
        local data, player = PV.getVehicleDBEntry(sqlid), getPlayer()
        if data and not PV.isStaffPlayer(player) and not PV.isLocationShared(player:getUsername(), data) then
            return getText("UI_PV_Map_NotShared")
        end
        return getText("UI_PV_Map_NoPosition")
    end
    return nil
end

--- Habilita o botao conforme o veiculo; desabilitado, a dica diz o motivo.
function PV.UI.UpdateMapButton(btn, sqlid)
    if not btn then return end
    local problem = sqlid and PV.UI.VehicleMapProblem(sqlid) or nil
    btn:setEnable(sqlid ~= nil and problem == nil)
    btn.tooltip = problem or getText("UI_PV_Map_Show")
end

-- Mesma regra da tecla de mapa do jogo (ISWorldMap.ToggleWorldMap): com
-- "mapa precisa de luz" no servidor, o botao nao pode ser um atalho.
local function tooDarkForMap(player)
    if not (ISWorldMap.NeedsLight and ISWorldMap.NeedsLight()) then return false end
    if isAdmin() or getDebug() then return false end
    if not player:tooDarkToRead() then return false end
    local vehicle = player:getVehicle()
    if vehicle and (vehicle:hasLiveBattery() or vehicle:getBatteryCharge() > 0) then return false end
    return true
end

local function openMap(sqlids)
    local player = getPlayer()
    if not player then return end
    if tooDarkForMap(player) then
        S.notify(getText("ContextMenu_TooDark"), "warn")
        return
    end

    local minX, minY, maxX, maxY
    for _, sqlid in ipairs(sqlids) do
        local loc = vehiclePosition(sqlid)
        if loc then
            minX, maxX = math.min(minX or loc.x, loc.x), math.max(maxX or loc.x, loc.x)
            minY, maxY = math.min(minY or loc.y, loc.y), math.max(maxY or loc.y, loc.y)
        end
    end
    focus = sqlids
    focus.fit = true
    ISWorldMap.ShowWorldMap(player:getPlayerNum(), (minX + maxX) / 2, (minY + maxY) / 2, MAP_ZOOM)
end

function PV.UI.ShowVehicleOnMap(sqlid)
    local problem = PV.UI.VehicleMapProblem(sqlid)
    if problem then
        S.notify(problem, "warn")
        return
    end
    openMap({ sqlid })
end

--- Todos os veiculos do jogador, e os compartilhados que ele pode ver.
function PV.UI.LocatedVehicles()
    local username = getPlayer():getUsername()
    local found = {}
    for sqlid in pairs(PV.vehicleLocations) do
        local entry = PV.getVehicleDBEntry(sqlid)
        if entry and PV.isLocationShared(username, entry) then found[#found + 1] = sqlid end
    end
    return found
end

function PV.UI.ShowAllVehiclesOnMap()
    local sqlids = PV.UI.LocatedVehicles()
    if not mapAllowed() then
        S.notify(getText("UI_PV_Map_Disabled"), "warn")
    elseif #sqlids == 0 then
        S.notify(getText("UI_PV_Map_NoneLocated"), "warn")
    else
        openMap(sqlids)
    end
end

--- Botao "Todos no mapa": nao depende da selecao.
function PV.UI.UpdateMapAllButton(btn)
    if not btn then return end
    local problem = nil
    if not mapAllowed() then
        problem = getText("UI_PV_Map_Disabled")
    elseif #PV.UI.LocatedVehicles() == 0 then
        problem = getText("UI_PV_Map_NoneLocated")
    end
    btn:setEnable(problem == nil)
    btn.tooltip = problem or getText("UI_PV_Map_ShowAll")
end

-- Um numero de zoom dobra a escala: afasta so o quanto falta para caber tudo.
local function fitZoom(map, points)
    local minX, minY, maxX, maxY
    for _, p in ipairs(points) do
        minX, maxX = math.min(minX or p.ux, p.ux), math.max(maxX or p.ux, p.ux)
        minY, maxY = math.min(minY or p.uy, p.uy), math.max(maxY or p.uy, p.uy)
    end
    local excess = math.max((maxX - minX) / (map:getWidth() * 0.7), (maxY - minY) / (map:getHeight() * 0.7))
    if excess > 1 then
        map.mapAPI:setZoom(math.max(MIN_ZOOM, map.mapAPI:getZoomF() - math.log(excess) / math.log(2)))
    end
end

local function drawPin(map, group)
    local half = math.floor(PIN_SIZE / 2)
    local pad = S.space.xs
    local box = PIN_SIZE + pad * 2
    local bx, by = group.ux - half - pad, group.uy - half - pad
    S.fill(map, bx, by, box, box, "chip", "window")
    S.outline(map, bx, by, box, box, "chip", "accent")
    local tex = getTexture(PIN_TEXTURE)
    if tex then
        local c = S.color("text")
        map:drawTextureScaled(tex, group.ux - half, group.uy - half, PIN_SIZE, PIN_SIZE, 1, c.r, c.g, c.b)
    end

    -- Um cartao so com os nomes de todos os veiculos deste ponto.
    local lines, lw = {}, 0
    for i, label in ipairs(group.labels) do
        if i > MAX_LABELS then
            lines[#lines + 1] = "+" .. tostring(#group.labels - MAX_LABELS)
            break
        end
        lines[#lines + 1] = label
    end
    for _, line in ipairs(lines) do lw = math.max(lw, S.textW(line, "body")) end
    lw = lw + S.space.sm * 2
    local lh = S.fontH.body * #lines + pad * 2
    local lx, ly = bx + box + pad, group.uy - math.floor(lh / 2)
    S.fill(map, lx, ly, lw, lh, "chip", "window")
    S.outline(map, lx, ly, lw, lh, "chip", "border")
    for i, line in ipairs(lines) do
        S.text(map, line, lx + S.space.sm, ly + pad + (i - 1) * S.fontH.body, "text", "body")
    end
end

local function drawMarkers(map)
    if not focus or not map.mapAPI then return end
    local username = getPlayer():getUsername()
    local points = {}
    for _, sqlid in ipairs(focus) do
        local loc, data = vehiclePosition(sqlid)
        if loc then
            -- A idade vai junto: o carro pode ter saido dali depois. No carro
            -- de outra pessoa, o nome do dono tambem.
            local label = tostring(PV.getEntryDisplayName(data) or "?")
            if data.OwnerPlayerID ~= username then label = label .. " - " .. tostring(data.OwnerPlayerID) end
            local age = PV.UI.FormatLocationAge(loc.t)
            if age then label = label .. "  (" .. age .. ")" end
            -- A coordenada salva e o canto do tile: +0.5 aponta para o meio.
            points[#points + 1] = {
                ux = math.floor(map.mapAPI:worldToUIX(loc.x + 0.5, loc.y + 0.5)),
                uy = math.floor(map.mapAPI:worldToUIY(loc.x + 0.5, loc.y + 0.5)),
                label = label,
            }
        end
    end
    if focus.fit then
        focus.fit = false
        if #points > 1 then fitZoom(map, points) return end   -- desenha no proximo quadro
    end

    -- Carros juntos (garagem) dividem o mesmo marcador.
    local groups = {}
    for _, p in ipairs(points) do
        local group = nil
        for _, g in ipairs(groups) do
            if math.abs(g.ux - p.ux) < PIN_SIZE and math.abs(g.uy - p.uy) < PIN_SIZE then group = g break end
        end
        if not group then
            group = { ux = p.ux, uy = p.uy, labels = {} }
            groups[#groups + 1] = group
        end
        group.labels[#group.labels + 1] = p.label
    end

    local w, h = map:getWidth(), map:getHeight()
    for _, g in ipairs(groups) do
        if g.ux > -PIN_SIZE and g.uy > -PIN_SIZE and g.ux < w + PIN_SIZE and g.uy < h + PIN_SIZE then
            drawPin(map, g)
        end
    end
end

-- O original roda primeiro; erro no nosso desenho nao derruba o mapa.
if ISWorldMap and not PV.UI._vehicleMapInstalled then
    PV.UI._vehicleMapInstalled = true

    local originalRender = ISWorldMap.render
    function ISWorldMap:render()
        originalRender(self)
        if not focus then return end
        local ok, err = pcall(drawMarkers, self)
        if not ok then
            focus = nil
            print("[PV] Erro no marcador do mapa: " .. tostring(err))
        end
    end

    local originalClose = ISWorldMap.close
    function ISWorldMap:close()
        focus = nil
        originalClose(self)
    end
end
