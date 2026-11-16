--[[
    ProtectVehicle - PV_UIShared.lua
    Ajudantes de interface (client-only): formatacao de distancia, direcao,
    idade de coordenada, corte de texto e marca-d'agua.

    O ESTILO (cores, fontes, grade, botoes, abas, cartoes, moldura de janela)
    fica em PV_UIStyle.lua, que segue o padrao do servidor (kit RZ_UIKit).
    Este arquivo so o carrega e cuida do que e texto/numero.
    B42.x - Multiplayer safe (UI only).
--]]

if isServer() and not isClient() then return end

require "UI/PV_UIStyle"

PV = PV or {}
PV.UI = PV.UI or {}

local S = PV.UI.S

-- ============================================================
-- Texturas
-- ============================================================
function PV.UI.GetTextureSize(texture)
    if not texture then return 0, 0 end

    local okW, w = pcall(function()
        if texture.getWidthOrig then return texture:getWidthOrig() end
        if texture.getWidth then return texture:getWidth() end
        return 0
    end)
    local okH, h = pcall(function()
        if texture.getHeightOrig then return texture:getHeightOrig() end
        if texture.getHeight then return texture:getHeight() end
        return 0
    end)

    return (okW and w) or 0, (okH and h) or 0
end

function PV.UI.DrawCenteredWatermark(host, texture, areaX, areaY, areaW, areaH, alpha, scale, tint)
    if not host or not texture then return end
    if areaW <= 0 or areaH <= 0 then return end

    local texW, texH = PV.UI.GetTextureSize(texture)
    if texW <= 0 or texH <= 0 then return end

    local fit = math.min(areaW / texW, areaH / texH)
    local drawScale = (scale or 1) * fit
    local drawW = math.floor(texW * drawScale)
    local drawH = math.floor(texH * drawScale)
    if drawW <= 0 or drawH <= 0 then return end

    local x = areaX + math.floor((areaW - drawW) / 2)
    local y = areaY + math.floor((areaH - drawH) / 2)

    tint = tint or { r = 1, g = 1, b = 1 }   -- rzui-lint: ok (tingimento neutro de textura)
    host:drawTextureScaled(texture, x, y, drawW, drawH, alpha or 0.1, tint.r or 1, tint.g or 1, tint.b or 1)
end

-- ============================================================
-- Corta texto em uma largura, com reticencias
--
-- Delegado ao estilo (que usa o kit quando ele esta ativo). Mantido com este
-- nome porque o mod inteiro ja chamava assim.
-- ============================================================
function PV.UI.TruncateText(text, maxW, fontName)
    return S.truncate(text, maxW, fontName or "body")
end

-- ============================================================
-- Localizacao: distancia, direcao e idade da ultima coordenada
-- ============================================================

-- Direcao de 8 pontos. No PZ, +x e leste e +y e sul.
-- Cada letra vem traduzida (EN N/S/E/W, PT N/S/L/O), entao as diagonais
-- saem certas so montando NS .. EW.
local function PV_dir8(dx, dy)
    local ax, ay = math.abs(dx), math.abs(dy)
    if ax < 1 and ay < 1 then return nil end

    local ns = (dy < 0) and getText("UI_PV_Dir_N") or getText("UI_PV_Dir_S")
    local ew = (dx > 0) and getText("UI_PV_Dir_E") or getText("UI_PV_Dir_W")

    if ax <= ay * 0.5 then return ns end
    if ay <= ax * 0.5 then return ew end
    return ns .. ew
end

--- "142 tiles NO" a partir do jogador, ou nil quando nao da para calcular.
function PV.UI.FormatDistanceTo(x, y)
    x, y = tonumber(x), tonumber(y)
    if not (x and y) then return nil end

    local pl = getPlayer()
    if not pl then return nil end

    local dx = x - pl:getX()
    local dy = y - pl:getY()
    local dist = math.floor(math.sqrt((dx * dx) + (dy * dy)) + 0.5)

    local dir = PV_dir8(dx, dy)
    if not dir then return getText("UI_PV_User_DistanceHere") end
    return getText("UI_PV_User_DistanceValue", tostring(dist), dir)
end

--- "ha 5 min" para um timestamp em segundos, ou nil.
--- Coordenada velha engana: o carro pode ter sido movido depois.
function PV.UI.FormatLocationAge(timestamp)
    local ts = tonumber(timestamp)
    if not ts or ts <= 0 then return nil end

    local now = (getTimestamp and getTimestamp()) or os.time()
    local secs = now - ts
    if secs < 0 then secs = 0 end

    if secs < 60 then return getText("UI_PV_User_LocAge_Now") end
    if secs < 3600 then return getText("UI_PV_User_LocAge_Min", tostring(math.floor(secs / 60))) end
    if secs < 86400 then return getText("UI_PV_User_LocAge_Hour", tostring(math.floor(secs / 3600))) end
    return getText("UI_PV_User_LocAge_Day", tostring(math.floor(secs / 86400)))
end
