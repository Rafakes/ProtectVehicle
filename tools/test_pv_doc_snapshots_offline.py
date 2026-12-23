#!/usr/bin/env python3
"""Teste offline da separacao dos snapshots de Titulo (PVDocuments x PVDocSnapshots).

Carrega o PV_DB.lua REAL sobre um ModData simulado e confere:
  1) registrar um documento tira o snapshot da entrada e o guarda em PVDocSnapshots;
  2) remover o documento apaga o snapshot junto;
  3) a migracao move os snapshots antigos, preserva os dados e pode rodar de novo;
  4) a migracao nao troca um snapshot ja guardado pelo da entrada antiga;
  5) com 600 documentos, PVDocuments passa de 1 MB antes e fica bem abaixo depois;
  6) o servidor migra no boot, le o snapshot da chave nova e o cliente nunca a pede.

Requisitos: pip install lupa
Uso:  python tools/test_pv_doc_snapshots_offline.py

NAO substitui o teste no jogo: nao passa pelo pacote de rede real.
"""
import pathlib
import sys

from lupa import LuaRuntime

LUA_DIR = pathlib.Path(__file__).resolve().parents[1] / "Contents/mods/ProtectVehicle/42.20/media/lua"
PACKET_LIMIT = 1_000_000

BOOTSTRAP = """
__store = {}
ModData = {
    exists = function(key) return __store[key] ~= nil end,
    get = function(key) return __store[key] end,
    create = function(key) __store[key] = {}; return __store[key] end,
    getOrCreate = function(key) __store[key] = __store[key] or {}; return __store[key] end,
    add = function(key, value) __store[key] = value end,
}
function isServer() return true end
function isClient() return false end
function getTimestamp() return 1000 end

-- Mesmo formato do KahluaTableImpl.save: tipo + texto com 2 bytes de tamanho.
function __wireSize(value)
    local kind = type(value)
    if kind == "table" then
        local total = 4
        for k, v in pairs(value) do
            total = total + __wireSize(k) + __wireSize(v)
        end
        return total
    elseif kind == "string" then
        return 3 + #value
    elseif kind == "number" then
        return 9
    end
    return 2
end

function __snapshot(seed)
    local parts = {}
    for i = 1, 40 do
        parts["VehiclePart_" .. i] = {
            condition = i, itemType = "Base.VehiclePartItem" .. seed, delta = 0.5,
            installed = true, container = "TrunkContainer" .. i,
        }
    end
    return { parts = parts, access = { keyId = seed }, engine = { quality = 80 }, colorHue = 0.4 }
end

function __doc(id)
    return {
        docId = "pvdoc-" .. id, ownerName = "player" .. (id % 20), status = "held",
        scriptName = "Base.CarNormal", vehicleName = "Carro " .. id, convertedAt = 100,
        expiresAt = 0, snapshot = __snapshot(id),
    }
end
"""

failures = []


def check(name, condition, detail=""):
    print(("ok   " if condition else "FALHOU ") + name + (f" ({detail})" if detail else ""))
    if not condition:
        failures.append(name)


def runtime():
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.execute(BOOTSTRAP)
    lua.execute((LUA_DIR / "shared/PV_DB.lua").read_text(encoding="utf-8"))
    return lua


def test_register_and_remove():
    lua = runtime()
    stripped, kept, sameParts = lua.eval("""(function()
        local doc = __doc(1)
        local parts = doc.snapshot.parts
        PV.registerDocument(doc)
        return PV.getDocumentEntry("pvdoc-1").snapshot == nil,
               PV.getDocumentSnapshot("pvdoc-1") ~= nil,
               PV.getDocumentSnapshot("pvdoc-1").parts == parts
    end)()""")
    check("registrar tira o snapshot da entrada", stripped)
    check("registrar guarda o snapshot na chave nova", kept and sameParts)

    gone, entryGone = lua.eval("""(function()
        PV.unregisterDocument("pvdoc-1")
        return PV.getDocumentSnapshot("pvdoc-1") == nil, PV.getDocumentEntry("pvdoc-1") == nil
    end)()""")
    check("remover o documento apaga o snapshot", gone and entryGone)


def test_migration():
    lua = runtime()
    moved, again, intact, clean, status = lua.eval("""(function()
        local docs = ModData.getOrCreate("PVDocuments")
        for i = 1, 5 do docs["pvdoc-" .. i] = __doc(i) end
        local moved = PV.migrateDocumentSnapshots()
        local again = PV.migrateDocumentSnapshots()
        local intact, clean = true, true
        for i = 1, 5 do
            local snap = PV.getDocumentSnapshot("pvdoc-" .. i)
            intact = intact and snap ~= nil and snap.access.keyId == i
                and snap.parts.VehiclePart_7.condition == 7
            clean = clean and docs["pvdoc-" .. i].snapshot == nil
        end
        return moved, again, intact, clean, docs["pvdoc-3"].status
    end)()""")
    check("migracao move todos os snapshots", moved == 5, f"movidos={moved}")
    check("migracao pode rodar de novo", again == 0, f"movidos={again}")
    check("migracao preserva os dados", intact)
    check("migracao limpa as entradas", clean)
    check("migracao mantem o resto da entrada", status == "held")

    preserved = lua.eval("""(function()
        PV.setDocumentSnapshot("pvdoc-9", { marker = "novo" })
        local doc = __doc(9); doc.snapshot.marker = "velho"
        ModData.get("PVDocuments")["pvdoc-9"] = doc
        PV.migrateDocumentSnapshots()
        return PV.getDocumentSnapshot("pvdoc-9").marker
    end)()""")
    check("migracao nao sobrescreve snapshot existente", preserved == "novo", str(preserved))


def test_packet_size():
    lua = runtime()
    before, after = lua.eval("""(function()
        local docs = ModData.getOrCreate("PVDocuments")
        for i = 1, 600 do docs["pvdoc-" .. i] = __doc(i) end
        local before = __wireSize(docs)
        PV.migrateDocumentSnapshots()
        return before, __wireSize(docs)
    end)()""")
    check("cenario reproduz o estouro antes da correcao", before > PACKET_LIMIT, f"{before} bytes")
    check("PVDocuments cabe no pacote depois", after < PACKET_LIMIT / 5, f"{after} bytes")


def test_wiring():
    server = (LUA_DIR / "server/PV_Server.lua").read_text(encoding="utf-8")
    docs = (LUA_DIR / "server/PV_DocumentSystem.lua").read_text(encoding="utf-8")
    check("servidor migra no boot", "pcall(PV.migrateDocumentSnapshots)" in server)
    check("resgate le a chave nova", "PV.getDocumentSnapshot(docId) or docEntry.snapshot or md.PV_Snapshot" in docs)
    client_files = list((LUA_DIR / "client").rglob("*.lua"))
    check("cliente nunca pede PVDocSnapshots",
          bool(client_files) and not any("PVDocSnapshots" in f.read_text(encoding="utf-8", errors="replace")
                                         for f in client_files))

    lua = LuaRuntime()
    compile_lua = lua.eval("function(src, name) local fn, err = (loadstring or load)(src, name); return err end")
    for rel in ("shared/PV_DB.lua", "server/PV_Server.lua", "server/PV_DocumentSystem.lua"):
        err = compile_lua((LUA_DIR / rel).read_text(encoding="utf-8"), rel)
        check(f"sintaxe de {rel}", err is None, str(err or ""))


if __name__ == "__main__":
    test_register_and_remove()
    test_migration()
    test_packet_size()
    test_wiring()
    print(f"\n{len(failures)} falha(s)" if failures else "\nTudo certo")
    sys.exit(1 if failures else 0)
