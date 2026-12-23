#!/usr/bin/env python3
"""Teste offline das acoes de staff no servidor: proteger sem documento e alterar o dono.

Carrega PV_Shared, PV_Permissions, PV_DB e PV_Server REAIS sobre um jogo simulado.

Requisitos: pip install lupa
Uso:  python tools/test_pv_admin_owner_offline.py

NAO substitui o teste no jogo: nao passa pela rede nem pelos menus reais.
"""
import pathlib
import sys

from lupa import LuaRuntime

LUA_DIR = pathlib.Path(__file__).resolve().parents[1] / "Contents/mods/ProtectVehicle/42.20/media/lua"

BOOTSTRAP = """
__store, __sent, __notices, __online, __given, __now = {}, {}, {}, {}, 0, 1000000
ModData = {
    exists = function(k) return __store[k] ~= nil end,
    get = function(k) return __store[k] end,
    create = function(k) __store[k] = {}; return __store[k] end,
    getOrCreate = function(k) __store[k] = __store[k] or {}; return __store[k] end,
    add = function(k, v) __store[k] = v end,
}
function isServer() return true end
function isClient() return false end
function getTimestamp() return __now end
function getTimestampMs() return __now * 1000 end
function getTextOrNull() return nil end
function getText(k) return k end
function ZombRand(a, b) return a end
function getFileWriter() return { write = function() end, close = function() end } end
function getFileReader() return nil end
function getCell() return nil end
function getPlayerFromUsername(n) return __online[n] end
function getOnlinePlayers()
    local list = {}
    for _, p in pairs(__online) do table.insert(list, p) end
    return list
end
function sendServerCommand(a, b, c, d)
    if type(a) == "table" then table.insert(__sent, { to = a.name, cmd = c, args = d })
    else table.insert(__sent, { cmd = b, args = c }) end
end
function instanceItem() return {} end
function sendAddItemToContainer() __given = __given + 1 end
function sendRemoveItemFromContainer() end
__minute = {}
local noop = { Add = function() end, Remove = function() end }
Events = setmetatable({ EveryOneMinute = { Add = function(f) table.insert(__minute, f) end } },
    { __index = function() return noop end })
function __tick() for _, f in ipairs(__minute) do f() end end
SandboxVars = { ProtectVehicle = {
    MaxVehicle = 1, MaxVehicleSupporter = 2, ClaimTimeoutHours = 10,
    RequireVehicleDocumentForClaim = true, ConsumeVehicleDocumentOnClaim = true,
    ReturnDocumentOnUnclaim = true,
} }
function __player(name, level, docs)
    local p = { name = name, docs = docs or 0 }
    local inv = {}
    function inv:getFirstTypeRecurse() if p.docs > 0 then return { getContainer = function() return inv end } end end
    function inv:Remove() p.docs = p.docs - 1 end
    function inv:AddItem() p.docs = p.docs + 1 end
    function p:getInventory() return inv end
    function p:getUsername() return name end
    p.level = level
    function p:getAccessLevel() return p.level end
    function p:getX() return 0 end
    function p:getY() return 0 end
    function p:getZ() return 0 end
    __online[name] = p
    return p
end
local nextVeh = 0
function __vehicle()
    nextVeh = nextVeh + 1
    local id, md, v = nextVeh, {}, {}
    function v:getModData() return md end
    function v:getId() return id end
    function v:getSqlId() return id end
    function v:getX() return 0 end
    function v:getY() return 0 end
    function v:getZ() return 0 end
    function v:isRemovedFromWorld() return false end
    function v:transmitModData() end
    function v:getScript()
        return { getName = function() return "CarNormal" end, getFullName = function() return "Base.CarNormal" end }
    end
    return v
end
"""

STUBS = """
PV.Log = setmetatable({}, { __index = function() return function() end end })
PV.RateLimit = { isAllowed = function() return true end }
PV.Notices = { record = function(u, k, p) table.insert(__notices, u .. ":" .. k) end }
PV.dbByVehicleSQLID, PV.dbByPlayerID = {}, {}
function __cmd(p, c, a) PV.OnClientCommand("ProtectVehicle", c, p, a) end
function __claim(p)
    local before = {}
    for k in pairs(PV.dbByVehicleSQLID) do before[k] = true end
    PV.ServerClaimVehicle(p, __vehicle())
    for k in pairs(PV.dbByVehicleSQLID) do if not before[k] then return k end end
end
function __owner(id) local e = PV.getVehicleDBEntry(id); return e and e.OwnerPlayerID end
function __last(cmd) for i = #__sent, 1, -1 do if __sent[i].cmd == cmd then return __sent[i].args.text end end end
admin, ana, bia = __player("Adm", "admin", 1), __player("Ana", "none", 1), __player("Bia", "none", 0)
"""

lua = LuaRuntime(unpack_returned_tuples=True)
failures = []


def check(expr, msg):
    if not lua.eval(expr):
        failures.append(msg)
        print("FALHOU:", msg)


lua.execute(BOOTSTRAP)
for name in ("shared/PV_Shared", "shared/PV_Permissions", "shared/PV_DB", "server/PV_Locations", "server/PV_Server"):
    lua.execute((LUA_DIR / (name + ".lua")).read_text(encoding="utf-8"))
    if name == "shared/PV_DB":
        lua.execute(STUBS)

# 1) documento
check("__claim(bia) == nil", "jogador comum sem documento nao pode proteger")
lua.execute("a1 = __claim(ana)")
check("a1 ~= nil and ana.docs == 0", "jogador comum com documento protege e consome")
lua.execute("s1 = __claim(admin)")
check("s1 ~= nil and admin.docs == 1", "staff protege sem consumir documento")
lua.execute("admin.docs = 0; s2 = __claim(admin)")
check("s2 ~= nil", "staff protege sem ter documento, acima do limite")

# 2) jogador comum mantem as regras
lua.execute("PV.dbByPlayerID.Off = { LastKnownLogonTime = 1, LastKnownLogoffTime = 1 }")
lua.execute("__cmd(ana, 'transferOwner', { sqlid = a1, targetPlayer = 'Off' })")
check("__owner(a1) == 'Ana' and __last('haloNote') == 'IGUI_PV_Transfer_NotOnline'", "dono comum nao passa para offline")
lua.execute("__cmd(bia, 'transferOwner', { sqlid = a1, targetPlayer = 'Bia' })")
check("__owner(a1) == 'Ana'", "quem nao e dono nem staff nao troca o dono")

# 3) staff
lua.execute("__cmd(admin, 'transferOwner', { sqlid = a1, targetPlayer = 'Ninguem' })")
check("__owner(a1) == 'Ana' and __last('haloNote') == 'IGUI_PV_Transfer_UnknownPlayer'", "nome desconhecido e recusado")
lua.execute("__cmd(admin, 'transferOwner', { sqlid = a1, targetPlayer = 'Off' }); PV.CheckTimeouts()")
check("__owner(a1) == 'Off' and PV.dbByPlayerID.Off[a1] and not PV.dbByPlayerID.Ana[a1]", "staff passa para offline e o prazo nao solta o carro")
check("table.concat(__notices, ' '):find('Ana:IGUI_PV_Notice_AdminTransferOut') ~= nil", "dono antigo e avisado de que foi a staff")
lua.execute("__cmd(admin, 'transferOwner', { sqlid = s1, targetPlayer = 'Bia' })")
lua.execute("__cmd(admin, 'transferOwner', { sqlid = s2, targetPlayer = 'Bia' })")
check("__owner(s1) == 'Bia' and __owner(s2) == 'Bia'", "staff ignora o limite do novo dono")

# 4) documento nao aparece do nada
lua.execute("__cmd(bia, 'unclaim', { sqlid = s1 })")
check("__owner(s1) == nil and __given == 0", "carro protegido por staff nao devolve documento")
lua.execute("ana.docs = 1; a2 = __claim(ana); __cmd(ana, 'unclaim', { sqlid = a2 })")
check("a2 ~= nil and __given == 1", "claim normal continua devolvendo o documento")

# 5) Rebuild
lua.execute("PV.dbByPlayerID.Solo = { LastKnownLogonTime = 5, LastKnownLogoffTime = 6 }; PV.rebuildDB()")
check("PV.dbByPlayerID.Solo and PV.dbByPlayerID.Solo.LastKnownLogoffTime == 6", "Rebuild mantem quem nao tem veiculo")
check("PV.dbByPlayerID.Bia[s2] == true", "Rebuild mantem o indice de veiculos")

# 6) veiculos de staff nao expiram nem tem limite
lua.execute("""
chefe, caio = __player("Chefe", "admin"), __player("Caio", "none", 1)
__cmd(chefe, 'logon', {}); __cmd(caio, 'logon', {})
c1, c2, c3 = __claim(chefe), __claim(chefe), __claim(chefe)
k1 = __claim(caio)
""")
check("c1 and c2 and c3 and k1 and PV.getClaimCount(chefe) == 3", "staff passa do limite e IsStaff nao conta como veiculo")
lua.execute("PV.rebuildDB()")
check("PV.isStaffOwner('Chefe') and not PV.isStaffOwner('Caio')", "Rebuild mantem a marca de staff")
lua.execute("__online.Chefe, __online.Caio = nil, nil; __now = __now + 3600 * 1000; PV.CheckTimeouts()")
check("__owner(c1) == 'Chefe' and __owner(c3) == 'Chefe'", "veiculo de staff offline nao expira")
check("__owner(k1) == nil", "veiculo de jogador comum offline continua expirando")

# carencia de slots vencida
lua.execute("package.preload.ServerShopBalanceCore = function() return {} end")
lua.execute((LUA_DIR / "server/PV_ClaimSlots.lua").read_text(encoding="utf-8"))
lua.execute("""
PV.slotStore = {
    Chefe = { NextId = 1, Rentals = {}, Supporter = false, GraceUntil = 1, GraceSlots = 2 },
    Bia   = { NextId = 1, Rentals = {}, Supporter = false, GraceUntil = 1, GraceSlots = 2 },
}

bia.docs = 0
__cmd(admin, 'transferOwner', { sqlid = __claim(admin), targetPlayer = 'Bia' })
__cmd(admin, 'transferOwner', { sqlid = __claim(admin), targetPlayer = 'Bia' })
biaBefore = PV.getClaimCount(bia)
PV.slotStore.Bia.GraceUntil = 1
PV.Slots.processExpiries()
""")
check("__owner(c1) == 'Chefe' and __owner(c2) == 'Chefe' and __owner(c3) == 'Chefe'", "carencia vencida nao solta veiculo de staff")
check("PV.slotStore.Chefe.GraceUntil == nil", "staff sai da carencia")
check("biaBefore > 1 and PV.getClaimCount(bia) == 1", "carencia vencida continua soltando de jogador comum")

# perdeu / ganhou o cargo ja conectado
lua.execute("__online.Chefe = chefe; chefe.level = 'none'; __tick()")
check("not PV.isStaffOwner('Chefe')", "quem perde o cargo perde a isencao")
lua.execute("__online.Chefe = nil; __tick(); __now = __now + 3600 * 1000; PV.CheckTimeouts()")
check("__owner(c1) == nil", "ex-staff volta a expirar")

print("Falhas: %d" % len(failures) if failures else "Tudo OK")
sys.exit(1 if failures else 0)
