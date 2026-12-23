--[[
    ProtectVehicle - PV_Locations.lua
    Ultima posicao conhecida dos veiculos: guarda, entrega e persistencia.

    Fica num ARQUIVO do servidor, e nao em ModData global: qualquer cliente
    consegue pedir qualquer chave de ModData (ModData.request), entao uma chave
    com a posicao de todos os carros seria um mapa pronto para ladrao. O
    PVByVehicleSQLID continua publico porque o bloqueio de acoes do cliente
    precisa saber dono e permissoes, mas nao leva mais coordenada.

    Quem recebe a posicao de um veiculo: o dono, a staff e o jogador da
    AllowList com a permissao AllowSeeLocation.

    Arquivo: dois, usados em revezamento. Se o servidor cair no meio de uma
    gravacao, o outro continua inteiro.
        PVLocations_<mundo>_1.txt / _2.txt
            PV1 <serie>
            <sqlid> <x> <y> <z> <timestamp>
            END <quantidade>
--]]

if not isServer() then return end

PV = PV or {}
PV.Locations = PV.Locations or {}

local L = PV.Locations

local FLUSH_SECONDS = 15
local SEND_CHUNK = 400

local serial = 0
local dirty = false
local lastFlush = 0

-- ============================================================
-- Arquivo
-- ============================================================
local function fileName(slot)
    local world = "world"
    pcall(function()
        local w = getWorld():getWorld()
        if w and w ~= "" then world = tostring(w) end
    end)
    return "PVLocations_" .. world:gsub("[^%w_%-]", "_") .. "_" .. tostring(slot) .. ".txt"
end

-- B42.23+ guarda no ModStorage; builds antigos, em Zomboid/Lua.
local function modStorage()
    if type(getModStorage) ~= "function" then return nil end
    local ok, storage = pcall(getModStorage)
    return ok and storage or nil
end

local function openReader(name)
    local storage = modStorage()
    local ok, reader
    if storage then
        ok, reader = pcall(function() return storage:reader(name) end)
    else
        ok, reader = pcall(getFileReader, name, false)
    end
    return ok and reader or nil
end

local function openWriter(name)
    local storage = modStorage()
    local ok, writer
    if storage then
        ok, writer = pcall(function() return storage:writer(name) end)
    else
        ok, writer = pcall(getFileWriter, name, true, false)
    end
    return ok and writer or nil
end

--- Le um dos arquivos. Devolve serie e posicoes, ou nil se faltar ou estiver
--- cortado (sem o END com a quantidade certa).
local function readSlot(slot)
    local reader = openReader(fileName(slot))
    if not reader then return nil end

    local fileSerial, complete = nil, false
    local locations, count = {}, 0
    pcall(function()
        local line = reader:readLine()
        fileSerial = line and tonumber(line:match("^PV1 (%d+)")) or nil
        line = fileSerial and reader:readLine() or nil
        while line do
            local total = line:match("^END (%d+)")
            if total then
                complete = tonumber(total) == count
                break
            end
            local id, x, y, z, t = line:match("^(%S+) (%-?%d+) (%-?%d+) (%-?%d+) (%d+)")
            if id then
                locations[PV.canonicalVehicleSqlid(id)] =
                    { x = tonumber(x), y = tonumber(y), z = tonumber(z), t = tonumber(t) }
                count = count + 1
            end
            line = reader:readLine()
        end
    end)
    pcall(function() reader:close() end)
    if not complete then return nil end
    return fileSerial, locations, count
end

--- Grava tudo. Devolve true se o arquivo abriu e recebeu os dados.
function L.flush()
    lastFlush = getTimestamp()
    local nextSerial = serial + 1
    local name = fileName((nextSerial % 2) + 1)
    local writer = openWriter(name)
    if not writer then
        print("[PV][ERROR] Nao foi possivel gravar " .. name .. " (posicao dos veiculos).")
        return false
    end

    local ok, err = pcall(function()
        writer:write("PV1 " .. tostring(nextSerial) .. "\n")
        local count = 0
        local gone = {}
        for sqlid, loc in pairs(PV.vehicleLocations) do
            if PV.getVehicleDBEntry(sqlid) then
                writer:write(tostring(sqlid) .. " " .. loc.x .. " " .. loc.y .. " " .. loc.z .. " " .. loc.t .. "\n")
                count = count + 1
            else
                -- Desprotegido, convertido em titulo ou limpo por outro mod.
                gone[#gone + 1] = sqlid
            end
        end
        writer:write("END " .. tostring(count) .. "\n")
        for _, sqlid in ipairs(gone) do PV.vehicleLocations[sqlid] = nil end
    end)
    pcall(function() writer:close() end)
    if not ok then
        print("[PV][ERROR] Falha ao gravar " .. name .. ": " .. tostring(err))
        return false
    end
    serial = nextSerial
    dirty = false
    return true
end

local function flushIfDue()
    if dirty and (getTimestamp() - lastFlush) >= FLUSH_SECONDS then L.flush() end
end

-- ============================================================
-- Inicializacao (chamada pelo PV.InitDB, com o DB ja normalizado)
--
-- Versoes antigas guardavam a posicao dentro do PVByVehicleSQLID. Ela so e
-- apagada de la depois de o arquivo novo ser gravado E lido de volta.
-- ============================================================
function L.init()
    local s1, l1 = readSlot(1)
    local s2, l2 = readSlot(2)
    if s1 and (not s2 or s1 > s2) then
        serial, PV.vehicleLocations = s1, l1
    elseif s2 then
        serial, PV.vehicleLocations = s2, l2
    else
        serial, PV.vehicleLocations = 0, {}
    end

    local old = {}
    for sqlid, entry in pairs(PV.dbByVehicleSQLID) do
        if entry.LastLocationX ~= nil or entry.LastLocationY ~= nil or entry.LastLocationZ ~= nil
        or entry.LastLocationUpdateDateTime ~= nil then
            old[#old + 1] = entry
            local x, y = tonumber(entry.LastLocationX), tonumber(entry.LastLocationY)
            local t = math.floor(tonumber(entry.LastLocationUpdateDateTime) or 0)
            local current = PV.getVehicleLocation(sqlid)
            if x and y and (not current or t > current.t) then
                PV.vehicleLocations[PV.canonicalVehicleSqlid(sqlid)] = {
                    x = math.floor(x), y = math.floor(y),
                    z = math.floor(tonumber(entry.LastLocationZ) or 0), t = t,
                }
            end
        end
    end
    if #old == 0 then return end

    if not L.flush() or readSlot((serial % 2) + 1) ~= serial then
        print("[PV][ERROR] A posicao dos veiculos continua no ModData: o arquivo novo nao pode ser gravado.")
        return
    end
    for _, entry in ipairs(old) do
        entry.LastLocationX = nil
        entry.LastLocationY = nil
        entry.LastLocationZ = nil
        entry.LastLocationUpdateDateTime = nil
    end
    ModData.add("PVByVehicleSQLID", PV.dbByVehicleSQLID)
    print("[PV] Posicao de " .. tostring(#old) .. " veiculo(s) movida do ModData para arquivo do servidor.")
end

-- ============================================================
-- Entrega
-- ============================================================
function L.canSee(playerObj, entry)
    if not playerObj or type(entry) ~= "table" then return false end
    if PV.isStaffPlayer(playerObj) then return true end
    return PV.isLocationShared(playerObj:getUsername(), entry)
end

local function forEachOnline(fn)
    local players = getOnlinePlayers and getOnlinePlayers() or nil
    if not players then return end
    if type(players) == "table" then
        for _, p in ipairs(players) do fn(p) end
        return
    end
    for i = 0, players:size() - 1 do
        local p = players:get(i)
        if p then fn(p) end
    end
end

local function sendOne(playerObj, sqlid, loc)
    sendServerCommand(playerObj, "ProtectVehicle", "updateCoord",
        { sqlid = sqlid, x = loc.x, y = loc.y, z = loc.z, t = loc.t })
end

--- Registra a posicao e avisa quem pode ver.
function L.set(sqlid, x, y, z, t)
    sqlid = PV.canonicalVehicleSqlid(sqlid)
    local loc = { x = math.floor(x), y = math.floor(y), z = math.floor(z or 0), t = math.floor(t) }
    PV.vehicleLocations[sqlid] = loc
    dirty = true
    flushIfDue()

    local entry = PV.getVehicleDBEntry(sqlid)
    forEachOnline(function(p)
        if L.canSee(p, entry) then sendOne(p, sqlid, loc) end
    end)
end

--- Dono ou permissoes mudaram: entrega a quem passou a ver e limpa (comando sem
--- coordenada) em quem deixou de ver.
function L.syncViewers(sqlid)
    sqlid = PV.canonicalVehicleSqlid(sqlid)
    local entry = PV.getVehicleDBEntry(sqlid)
    local loc = PV.getVehicleLocation(sqlid)
    if not entry or not loc then return end
    forEachOnline(function(p)
        if L.canSee(p, entry) then
            sendOne(p, sqlid, loc)
        else
            sendServerCommand(p, "ProtectVehicle", "updateCoord", { sqlid = sqlid })
        end
    end)
end

--- Todas as posicoes que o jogador pode ver, substituindo o que ele tinha.
--- Em partes: a staff recebe as do servidor inteiro.
function L.sendAll(playerObj)
    local list, first = {}, true
    local function send()
        sendServerCommand(playerObj, "ProtectVehicle", "vehicleLocations", { reset = first, list = list })
        list, first = {}, false
    end
    for sqlid, loc in pairs(PV.vehicleLocations) do
        if L.canSee(playerObj, PV.getVehicleDBEntry(sqlid)) then
            list[#list + 1] = { id = sqlid, x = loc.x, y = loc.y, z = loc.z, t = loc.t }
            if #list >= SEND_CHUNK then send() end
        end
    end
    if first or #list > 0 then send() end
end

Events.EveryOneMinute.Add(flushIfDue)
if Events.OnSave then
    Events.OnSave.Add(function() if dirty then L.flush() end end)
end
