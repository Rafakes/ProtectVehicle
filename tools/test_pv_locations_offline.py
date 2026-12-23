#!/usr/bin/env python3
"""Teste offline da posicao dos veiculos: arquivo do servidor e quem recebe.

Usa o jogo simulado do test_pv_admin_owner_offline.py com PV_Shared, PV_Permissions,
PV_DB, PV_Locations e PV_Server REAIS, e confere:
  1) a posicao sai do ModData para o arquivo, e so se o arquivo puder ser relido;
  2) reiniciar recupera as posicoes; arquivo cortado cai para o anterior;
  3) nenhum comando para todos nem o ModData leva coordenada;
  4) recebem: dono, staff e quem tem AllowSeeLocation; perder o acesso limpa.

Requisitos: pip install lupa
Uso:  python tools/test_pv_locations_offline.py

NAO substitui o teste no jogo: nao passa pela rede nem pelo ModStorage real.
"""
import pathlib
import sys

from lupa import LuaRuntime

HERE = pathlib.Path(__file__).resolve().parent
fake = {"__file__": str(HERE / "test_pv_admin_owner_offline.py"), "__name__": "fake_game"}
exec((HERE / "test_pv_admin_owner_offline.py").read_text(encoding="utf-8").split("lua = LuaRuntime")[0], fake)
LUA_DIR = fake["LUA_DIR"]

FILES = """
__files, __diskFull = {}, false
function getWorld() return { getWorld = function() return "Meu Mundo" end } end
function getModStorage()
    return {
        writer = function(self, name)
            local buf = {}
            return {
                write = function(self, s) buf[#buf + 1] = s end,
                close = function() if not __diskFull then __files[name] = table.concat(buf) end end,
            }
        end,
        reader = function(self, name)
            if not __files[name] then return nil end
            local nextLine = __files[name]:gmatch("([^\\n]*)\\n")
            return { readLine = function() return nextLine() end, close = function() end }
        end,
    }
end
function __boot() PV.vehicleLocations = {}; PV.InitDB() end
function __oldDB()
    __store.PVByVehicleSQLID = { [7] = { OwnerPlayerID = "Ana", LastLocationX = -10, LastLocationY = 20,
        LastLocationZ = 0, LastLocationUpdateDateTime = 500 } }
    __store.PVByPlayerID = { Ana = { [7] = true, LastKnownLogoffTime = 1 } }
end
function __loc(id) local l = PV.getVehicleLocation(id); return l and (l.x .. "," .. l.y .. "," .. l.z .. "," .. l.t) end
-- Quem recebeu coordenada desde o ultimo __clear ("*" = todos).
function __clear() __sent = {} end
function __hasPos(v)
    if type(v) ~= "table" then return false end
    for k, x in pairs(v) do
        if k == "x" or tostring(k):find("LastLocation") or __hasPos(x) then return true end
    end
    return false
end
function __got()
    local names, seen = {}, {}
    for _, m in ipairs(__sent) do
        local to = m.to or "*"
        if __hasPos(m.args) and not seen[to] then seen[to] = true; names[#names + 1] = to end
    end
    table.sort(names)
    return table.concat(names, " ")
end
function __wiped(name)
    for _, m in ipairs(__sent) do
        if m.to == name and m.cmd == "updateCoord" and m.args.x == nil then return true end
    end
    return false
end
"""

lua = LuaRuntime(unpack_returned_tuples=True)
failures = []


def check(expr, msg):
    if not lua.eval(expr):
        failures.append(msg)
        print("FALHOU:", msg)


lua.execute(fake["BOOTSTRAP"])
lua.execute(FILES)
for name in ("shared/PV_Shared", "shared/PV_Permissions", "shared/PV_DB", "server/PV_Locations", "server/PV_Server"):
    lua.execute((LUA_DIR / (name + ".lua")).read_text(encoding="utf-8"))
    if name == "shared/PV_DB":
        lua.execute(fake["STUBS"])

# 1) migracao
lua.execute("__oldDB(); __diskFull = true; __boot()")
check("PV.dbByVehicleSQLID[7].LastLocationX == -10", "sem conseguir gravar, a posicao antiga nao pode ser apagada")
lua.execute("__diskFull = false; __boot()")
check("not __hasPos(__store.PVByVehicleSQLID)", "a posicao deveria sair do ModData")
check("__loc(7) == '-10,20,0,500'", "a posicao migrada mudou")

# 2) reinicio e arquivo cortado
lua.execute("__boot()")
check("__loc(7) == '-10,20,0,500'", "reiniciar perdeu a posicao")
lua.execute("""
PV.Locations.set(7, 30, 40, 0, 600); PV.Locations.flush()
newest = nil
for name, text in pairs(__files) do if text:find("30 40") then newest = name end end
__boot()
""")
check("__loc(7) == '30,40,0,600'", "o arquivo mais novo deveria valer")
lua.execute("__files[newest] = __files[newest]:sub(1, -8); __boot()")
check("__loc(7) == '-10,20,0,500'", "arquivo cortado deveria cair para o anterior")
lua.execute("PV.Locations.set(999, 1, 1, 0, 1); PV.Locations.flush()")
check("PV.getVehicleLocation(999) == nil", "veiculo fora do DB deveria sair do arquivo")

# 3 e 4) entrega
lua.execute("SandboxVars.ProtectVehicle.MaxVehicle = 5; __clear(); car = __claim(ana)")
check("__got() == 'Adm Ana'", "proteger: so dono e staff recebem a posicao")
check("not __hasPos(__store.PVByVehicleSQLID)", "claim novo nao pode gravar posicao no ModData")

lua.execute("""
veh = __vehicle(); veh:getModData().SQLID = car
function veh:getX() return __x end
__clear(); __x = 100; PV.updateVehicleCoordinate(veh)
""")
check("__got() == 'Adm Ana'", "andar: so dono e staff recebem a posicao")

lua.execute("__cmd(ana, 'addToAllowList', { sqlid = car, targetPlayer = 'Bia' }); __clear()")
lua.execute("__cmd(ana, 'updatePlayerFlags', { sqlid = car, targetPlayer = 'Bia', flags = { AllowDrive = true } })")
check("__got() == 'Adm Ana'", "liberado sem a permissao nao recebe a posicao")
lua.execute("__clear(); __cmd(ana, 'updatePlayerFlags', { sqlid = car, targetPlayer = 'Bia', flags = { AllowSeeLocation = true } })")
check("__got() == 'Adm Ana Bia'", "com a permissao, o liberado recebe na hora")
lua.execute("__clear(); __cmd(ana, 'removeFromAllowList', { sqlid = car, targetPlayer = 'Bia' })")
check("__got() == 'Adm Ana' and __wiped('Bia')", "quem perde o acesso tem a posicao apagada")
lua.execute("__cmd(ana, 'updateFlags', { sqlid = car, delta = { AllowSeeLocation = true } })")
check("PV.getVehicleDBEntry(car).PublicFlags.AllowSeeLocation == nil", "a posicao nao pode virar permissao publica")

lua.execute("__clear(); __cmd(bia, 'logon', {})")
check("__got() == ''", "no login, quem nao tem acesso nao recebe nada")
lua.execute("__clear(); __cmd(ana, 'logon', {})")
check("__got() == 'Ana'", "no login, o dono recebe as dele")
lua.execute("__clear(); __cmd(admin, 'transferOwner', { sqlid = car, targetPlayer = 'Bia' })")
check("__got() == 'Adm Bia' and __wiped('Ana')", "trocar o dono troca quem ve")

lua.execute("bia.level = 'admin'; __tick(); __clear(); bia.level = 'none'; __tick()")
check("""(function()
    for _, m in ipairs(__sent) do
        if m.to == 'Bia' and m.cmd == 'vehicleLocations' then
            return m.args.reset and #m.args.list == 1 and m.args.list[1].id == car
        end
    end
end)()""", "quem perde o cargo volta a ter so os proprios")

print("Falhas: %d" % len(failures) if failures else "Tudo OK")
sys.exit(1 if failures else 0)
