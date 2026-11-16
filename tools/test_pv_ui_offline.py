#!/usr/bin/env python3
"""Teste offline da interface do Protect Vehicle (padrao refugioz-ui / RZ_UIKit).

Carrega os arquivos de UI REAIS do mod sobre o motor de UI simulado do kit
(test_kit_offline.py, da skill refugioz-ui) e confere:
  1) os 7 arquivos de UI carregam e a API publica (OpenUserManager, OpenAdminManager,
     OpenPermissionPanel, OpenNotices, OpenSlots) existe;
  2) janela do dono: cartoes, lista de veiculos, selecao preenche os dados, abas dos
     liberados, acessos de grupo, botoes de acao (habilitam com a selecao);
  3) painel de admin: lista do DB, filtro por dono, acoes (so com selecao), Rebuild;
  4) permissoes: 14 linhas, clique na linha inverte a permissao, Salvar manda o delta;
  5) avisos: ordem mais novo primeiro, resumo de nao lidos, Limpar, marcar lido no fechar;
  6) slots: limite, pacotes de aluguel (desabilitado sem saldo), auto-renovar, atualizar;
  7) nada e desenhado fora da moldura da janela (filho de ISUIElement nao e recortado);
  8) sem o kit (RZ_UIKit desativado) as mesmas janelas montam e desenham sem erro;
  9) previas PNG das cinco janelas.

Requisitos: pip install lupa pillow
Uso:  python tools/test_pv_ui_offline.py [--out DIR] [--kit-scripts DIR] [--no-kit]
      (sem --no-kit ele roda os dois modos: com e sem o kit)

NAO substitui o teste no jogo: fonte real, stencil real, joypad, escala de fonte.
"""
import argparse
import os
import pathlib
import subprocess
import sys
import tempfile

HERE = pathlib.Path(__file__).resolve().parent
MOD = HERE.parent / "Contents" / "mods" / "ProtectVehicle" / "42.20"
PV_CLIENT = MOD / "media" / "lua" / "client"

DEFAULT_KIT_SCRIPTS = pathlib.Path(
    os.environ.get("RZUI_SCRIPTS")
    or r"C:\Users\rafa_\Zomboid\Workshop\RefugioZServerB42\.claude\skills\refugioz-ui\scripts"
)


def load_harness(kit_scripts):
    if not (kit_scripts / "test_kit_offline.py").exists():
        sys.exit(
            "nao encontrei test_kit_offline.py em %s\n"
            "passe --kit-scripts <pasta scripts da skill refugioz-ui> ou defina RZUI_SCRIPTS"
            % kit_scripts
        )
    sys.path.insert(0, str(kit_scripts))
    import test_kit_offline as K  # noqa: E402  (precisa do sys.path acima)
    return K


# ================================================================
# Ambiente do jogo que o mod usa e o motor do kit nao tem
# ================================================================
PRELUDE = """
function isClient() return true end
function isServer() return false end
function getTimestamp() return __ts end
function getTextOrNull(k) return nil end
function getSoundManager() return { playUISound = function() end } end
function getActivatedMods()
  return { size = function() return #__mods end,
           get = function(self, i) return __mods[i + 1] end }
end
function getPlayerByUsername(name) return __online[name] end

SandboxVars = { ProtectVehicle = {
  ClaimTimeoutHours = 48, AllowSafehouse = true, AllowFaction = true,
} }

__sent = {}
__modData = {}
__halo = {}
function sendClientCommand(player, module, command, args)
  table.insert(__sent, { module = module, command = command, args = args })
end
function getPlayer()
  return {
    getUsername = function() return "Rafa" end,
    getModData = function() return __modData end,
    getPlayerNum = function() return 0 end,
    getAccessLevel = function() return "admin" end,
    getX = function() return 100 end,
    getY = function() return 200 end,
    setHaloNote = function(self, t) table.insert(__halo, t) end,
    getInventory = function() return nil end,
  }
end

-- Widgets do jogo (minimos) --------------------------------------------------------------
function ISButton:setTitle(t) self.title = t end
function ISUIElement:setWantKeyEvents(b) self.wantKeys = b end
function ISUIElement:setResizable(b) self.resizable = b end
function ISUIElement:setDrawFrame(b) self.drawFrame = b end
function ISUIElement:isVisible() return self.visible end
function ISUIElement:removeChild(c)
  for i = #self.children, 1, -1 do
    if self.children[i] == c then table.remove(self.children, i) end
  end
  c.parent = nil
end
function ISCollapsableWindow:close() self:setVisible(false) end

package.loaded["ISUI/ISScrollingListBox"] = true
ISScrollingListBox = ISPanel:derive("ISScrollingListBox")
function ISScrollingListBox:new(x, y, w, h)
  local o = ISPanel.new(self, x, y, w, h)
  o.items = {}
  o.selected = 0
  o.mouseoverselected = -1
  o.itemheight = 20
  o.font = UIFont.Small
  o.drawBorder = true
  o.yScroll = 0
  return o
end
function ISScrollingListBox:setFont(f, pad) self.font = f; self.fontPad = pad end
function ISScrollingListBox:clear() self.items = {}; self.selected = 0 end
function ISScrollingListBox:addItem(text, item)
  local i = { text = text, item = item, index = #self.items + 1 }
  table.insert(self.items, i)
  return i
end
function ISScrollingListBox:getYScroll() return self.yScroll end
function ISScrollingListBox:rowAt(x, y)
  local row = math.floor((y - self.yScroll) / self.itemheight) + 1
  return row
end
function ISScrollingListBox:render()
  local y = self.yScroll
  for i = 1, #self.items do
    if self.doDrawItem then
      y = self:doDrawItem(y, self.items[i], i % 2 == 0)
    else
      y = y + self.itemheight
    end
  end
  self.__drawnTo = y
end

package.loaded["ISUI/ISLabel"] = true
ISLabel = ISUIElement:derive("ISLabel")
function ISLabel:new(x, y, h, name, r, g, b, a, font, center)
  local o = ISUIElement.new(self, x, y, 10, h)
  o.name = name or ""
  o.r, o.g, o.b, o.a, o.font = r, g, b, a, font
  return o
end
function ISLabel:setName(n) self.name = n end
function ISLabel:render() self:drawText(self.name, 0, 0, self.r, self.g, self.b, self.a, self.font) end

package.loaded["ISUI/ISRichTextPanel"] = true
ISRichTextPanel = ISPanel:derive("ISRichTextPanel")
function ISRichTextPanel:new(x, y, w, h) return ISPanel.new(self, x, y, w, h) end
function ISRichTextPanel:setText(t) self.text = t end
function ISRichTextPanel:paginate() self.paginated = true end
function ISRichTextPanel:setMargins(a, b, c, d) self.margins = { a, b, c, d } end

package.loaded["ISUI/ISTextEntryBox"] = true
ISTextEntryBox = ISPanel:derive("ISTextEntryBox")
function ISTextEntryBox:new(text, x, y, w, h)
  local o = ISPanel.new(self, x, y, w, h)
  o.text = text or ""
  return o
end
function ISTextEntryBox:getText() return self.text end
function ISTextEntryBox:getInternalText() return self.text end
function ISTextEntryBox:setText(t) self.text = t end
function ISTextEntryBox:setClearButton(b) self.clearButton = b end
function ISTextEntryBox:setMaxTextLength(n) self.maxLen = n end
function ISTextEntryBox:type(t)
  self.text = t
  if self.onTextChange then self.onTextChange(self) end
end

package.loaded["ISUI/ISModalDialog"] = true
__dialogs = {}
ISModalDialog = ISPanel:derive("ISModalDialog")
function ISModalDialog:new(x, y, w, h, text, yesno, target, onclick, num, param)
  local o = ISPanel.new(self, x, y, w, h)
  o.text = text; o.target = target; o.onclick = onclick
  table.insert(__dialogs, o)
  return o
end
function ISModalDialog:close() self:setVisible(false) end

package.loaded["ISUI/ISTextBox"] = true
__textboxes = {}
ISTextBox = ISPanel:derive("ISTextBox")
function ISTextBox:new(x, y, w, h, text, default, target, onclick, num)
  local o = ISPanel.new(self, x, y, w, h)
  o.text = text; o.target = target; o.onclick = onclick
  o.entry = { text = default or "", getText = function(self) return self.text end }
  table.insert(__textboxes, o)
  return o
end

ISUI3DScene = ISPanel:derive("ISUI3DScene")
function ISUI3DScene:new(x, y, w, h)
  local o = ISPanel.new(self, x, y, w, h)
  o.view = "Right"
  o.javaObject = {
    fromLua1 = function() end,
    fromLua2 = function(self, fn, a, b) if fn == "setVehicleScript" then __previewScript = b end end,
  }
  return o
end
function ISUI3DScene:getView() return self.view end
function ISUI3DScene:setView(v) self.view = v end
"""

# Dados de teste: dois veiculos protegidos, avisos e slots.
PV_STUB = """
PV = PV or {}
PV.NICKNAME_MAX_CHARS = 24
function PV.getUIFontScale() return 1 end

PV.dbByVehicleSQLID = {
  ["101"] = { CarModel = "Base.CarNormal", OwnerPlayerID = "Rafa", Nickname = "Batmovel",
              ClaimDateTime = __ts - 7200, LastLocationX = 10500, LastLocationY = 9100,
              LastLocationUpdateDateTime = __ts - 300,
              AllowSafehouse = true, AllowFaction = false,
              AllowList = { Joao = { AllowDrive = true }, Maria = {} } },
  ["102"] = { CarModel = "Base.PickUpVan", OwnerPlayerID = "Rafa",
              ClaimDateTime = __ts - 86400, AllowList = {} },
  ["103"] = { CarModel = "Base.SportsCar", OwnerPlayerID = "Outro",
              ClaimDateTime = __ts - 300, AllowList = {} },
}
PV.dbByPlayerID = {
  Rafa  = { ["101"] = true, ["102"] = true, LastKnownLogoffTime = __ts - 3600 },
  Outro = { ["103"] = true, LastKnownLogoffTime = __ts - 86400 * 3 },
}
PV.dbDocuments = {}
PV.dbDocumentsByPlayer = {}

function PV.getVehicleDBEntry(sqlid) return PV.dbByVehicleSQLID[tostring(sqlid)] end
function PV.getEntryDisplayName(e) return (e and (e.Nickname or e.CarModel)) or "?" end
function PV.getVehicleDisplayNameFromModel(m) return m end
function PV.getEffectiveFlags(sqlid) return { AllowDrive = true, AllowPassenger = true } end
function PV.computeFlagsDelta(sqlid, flags) return flags end
function PV.getClaimCount() return 2 end
function PV.getClaimLimit() return 3 end
function PV.getPlayerRoleName() return "User" end
function PV.isStaffPlayer() return false end
function PV.isSupporterPlayer() return false end

PV.notices = {
  { key = "UI_PV_Notice_Towed", p1 = "Batmovel", t = __ts - 7200, read = true },
  { key = "UI_PV_Notice_Looted", p1 = "Batmovel", p2 = "Joao", t = __ts - 600, read = false, n = 3 },
  { key = "UI_PV_Notice_Moved", p1 = "PickUpVan", t = __ts - 60, read = false },
}
PV.noticesUnread = 2

PV.mySlots = {
  enabled = true, base = 3, rented = 1, grace = 1, used = 2, maxRented = 4,
  tierBase = 3, tierSupporter = 6, supporter = false,
  balance = 120, currency = "zPoints", days = 7, graceUntil = __ts + 7200,
  packs = { { slots = 1, price = 50 }, { slots = 2, price = 400 } },
  rentals = { { id = "r1", slots = 1, price = 50, expires = __ts + 86400 * 3, auto = false } },
}
"""


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", type=pathlib.Path, default=None)
    ap.add_argument("--kit-scripts", type=pathlib.Path, default=DEFAULT_KIT_SCRIPTS)
    ap.add_argument("--no-kit", action="store_true", help="roda o caminho sem o RZ_UIKit")
    args = ap.parse_args()

    K = load_harness(args.kit_scripts)
    lua, ops, check = K.lua, K.ops, K.check
    with_kit = not args.no_kit

    outdir = args.out or pathlib.Path(tempfile.gettempdir()) / "pv_ui_preview"
    outdir.mkdir(parents=True, exist_ok=True)

    lua.globals().__ts = 1_700_000_000
    lua.execute('__mods = %s' % ('{ "ProtectVehicle", "RZ_UIKit" }' if with_kit else '{ "ProtectVehicle" }'))
    lua.execute('__online = {}')
    lua.execute(PRELUDE)
    lua.execute(PV_STUB)
    if not with_kit:
        # O motor do kit ja carregou o RZUI; some com ele para exercitar o
        # caminho de emergencia do PV_UIStyle (mod publico sem o kit).
        lua.execute("RZUI = nil")

    lua.execute('package.path = "%s/?.lua;" .. package.path' % PV_CLIENT.as_posix())

    # ---------- 1) carga ----------
    for mod in ("UI/PV_UIStyle", "UI/PV_UIShared", "UI/PV_PermissionPanel",
                "UI/PV_NoticesWindow", "UI/PV_SlotsWindow",
                "UI/PV_AdminManagerMain", "UI/PV_UserManagerMain"):
        lua.execute('require "%s"' % mod)

    check(lua.eval("PV.UI.S ~= nil and PV.UI.WindowBase ~= nil"), "camada de estilo nao carregou")
    check(bool(lua.eval("PV.UI.S.kit")) == with_kit,
          "PV.UI.S.kit deveria ser %s" % with_kit)
    for fn in ("OpenUserManager", "OpenAdminManager", "OpenPermissionPanel", "OpenNotices", "OpenSlots"):
        check(lua.eval("type(PV.UI.%s) == 'function'" % fn), "falta PV.UI.%s" % fn)
    print("1) 7 arquivos de UI carregam (kit=%s) e a API publica esta de pe" % with_kit)

    # ---------- helpers ----------
    def sent(command=None):
        n = lua.eval("#__sent")
        out = [lua.eval("__sent[%d].command" % i) for i in range(1, n + 1)]
        return [c for c in out if command is None or c == command]

    def sent_args(i):
        return lua.eval("__sent[%d].args" % i)

    def clear_sent():
        lua.execute("__sent = {}")

    def frame(expr):
        ops.clear()
        lua.execute("__frame(%s)" % expr)
        return list(ops)

    def inside(op_list, expr, slack=2):
        """Nada desenhado fora da moldura da janela."""
        wx = lua.eval("%s.x" % expr)
        wy = lua.eval("%s.y" % expr)
        ww = lua.eval("%s.width" % expr)
        wh = lua.eval("%s.height" % expr)
        bad = []
        for op in op_list:
            if op[0] in ("rect", "border"):
                _, x, y, w, h = op[:5]
            elif op[0] == "tex":
                _, _p, x, y, w, h = op[:6]
            elif op[0] == "text":
                _, _s, x, y = op[:4]
                w = h = 0
            else:
                continue
            if x < wx - slack or y < wy - slack or x + w > wx + ww + slack or y + h > wy + wh + slack:
                bad.append(op[:6])
        return bad

    # ---------- 2) janela do dono ----------
    clear_sent()
    lua.execute("PV.UI.OpenUserManager()")
    win = "PV.UI.UserInstance"
    check(lua.eval("%s ~= nil" % win), "janela do dono nao abriu")
    for card in ("cardVehicles", "cardPreview", "cardStats", "cardAllow", "cardActions"):
        check(lua.eval("%s.%s ~= nil" % (win, card)), "cartao %s nao foi montado" % card)
    check(lua.eval("#%s.listVehicles.items" % win) == 2,
          "a lista deveria ter os 2 veiculos do jogador: %s" % lua.eval("#%s.listVehicles.items" % win))
    check(lua.eval("%s.btnUnclaim.enable" % win) is False, "sem selecao, Desproteger tem de estar desabilitado")

    # A ordem da lista vem de pairs() no ModData, que varia por processo: achamos
    # a linha do veiculo 101 (o que tem apelido, coordenada e liberados) pela chave.
    lua.execute("""
    for i, it in ipairs(%s.listVehicles.items) do
      if it.item == "101" then %s.listVehicles.selected = i end
    end
    %s:onSelectionChange()
    """ % (win, win, win))
    check(lua.eval("%s.listVehicles.selected" % win) > 0, "nao achei o veiculo 101 na lista")
    check(lua.eval("%s.btnUnclaim.enable" % win) is True, "com selecao, Desproteger tem de habilitar")
    check(lua.eval("%s.info.car" % win) != "-", "os dados do veiculo nao foram preenchidos")
    check("," in str(lua.eval("%s.info.location" % win)), "a coordenada do veiculo nao apareceu")
    check(lua.eval("#%s.listAllowList.items" % win) == 2, "os 2 liberados do veiculo nao apareceram")
    check(sent() == [], "selecionar um veiculo nao deveria mandar comando: %s" % sent())

    # abas dos liberados
    check(lua.eval("%s.allowPanelPlayers.visible" % win) is True, "a aba Por nome deveria comecar visivel")
    lua.execute("%s:setAllowTab('safehouse')" % win)
    check(lua.eval("%s.allowPanelSafehouse.visible" % win) is True
          and lua.eval("%s.allowPanelPlayers.visible" % win) is False,
          "trocar de aba nao trocou o painel")
    check(lua.eval("%s.btnToggleSafehouse.title" % win) == "UI_PV_Toggle_On",
          "o acesso do safehouse esta ligado no DB de teste; o botao deveria mostrar Ligado")
    lua.execute("%s:onToggleSafehouseClick()" % win)
    check(sent("setGroupAccess") == ["setGroupAccess"], "o botao de safehouse nao pediu setGroupAccess")
    check(lua.eval("__sent[1].args.allowSafehouse") is False, "deveria pedir para DESligar (estava ligado)")
    clear_sent()
    lua.execute("%s:setAllowTab('players')" % win)

    # avisos e slots sinalizam no proprio botao
    check(lua.eval("string.find(%s.btnNotices.title, 'Count') ~= nil" % win),
          "com nao lidos, o botao de avisos deveria mostrar a contagem")
    check(lua.eval("%s.btnSlots.title" % win) == "UI_PV_Slots_ButtonRisk",
          "com carencia correndo, o botao de slots deveria avisar")

    # Sem o kit, o ISButton e o ISPanel do motor simulado nao desenham nada (so
    # o kit tem desenho proprio), por isso a conta de ops e bem menor; o que
    # vale nos dois modos e que o texto da tela saia.
    user_ops = frame(win)
    texts = [op for op in user_ops if op[0] == "text"]
    check(len(user_ops) > (50 if with_kit else 20),
          "a janela do dono quase nao desenhou nada (%d ops)" % len(user_ops))
    check(len(texts) >= 8, "a janela do dono desenhou pouco texto (%d)" % len(texts))
    bad = inside(user_ops, win)
    check(not bad, "janela do dono desenha fora da moldura: %s" % bad[:3])
    print("2) janela do dono: cartoes, selecao, abas, acessos de grupo e botoes OK")

    # ---------- 3) painel de admin ----------
    clear_sent()
    lua.execute("PV.UI.OpenAdminManager()")
    adm = "PV.UI.AdminInstance"
    check(lua.eval("#%s.listData.items" % adm) == 3, "o painel de admin deveria listar os 3 veiculos do DB")
    check(lua.eval("%s.btnUnclaim.enable" % adm) is False, "sem selecao, Desproteger a forca fica desabilitado")

    lua.execute("%s.textFilterOwner:type('outro')" % adm)
    check(lua.eval("#%s.listData.items" % adm) == 1, "o filtro por dono nao filtrou")
    lua.execute("%s.textFilterOwner:type('')" % adm)
    check(lua.eval("#%s.listData.items" % adm) == 3, "limpar o filtro nao devolveu a lista")

    lua.execute("%s.listData.selected = 1; %s:onSelectionChange()" % (adm, adm))
    check(lua.eval("%s.btnPermissions.enable" % adm) is True, "com selecao, Permissoes deveria habilitar")
    lua.execute("%s:btnOnClick({ internal = 'btnRebuild' })" % adm)
    check(sent("adminRebuildDB") == ["adminRebuildDB"], "Rebuild DB nao mandou o comando")
    clear_sent()
    lua.execute("%s:onConfirmUnclaim({ internal = 'YES' })" % adm)
    check(sent("unclaim") == ["unclaim"], "confirmar o unclaim de admin nao mandou o comando")
    check(lua.eval("%s.listData.selected" % adm) == 0, "a selecao deveria sair depois do unclaim")

    adm_ops = frame(adm)
    check(any(op[0] == "text" for op in adm_ops), "o painel de admin nao desenhou texto")
    bad = inside(adm_ops, adm)
    check(not bad, "painel de admin desenha fora da moldura: %s" % bad[:3])
    print("3) painel de admin: lista, filtro, acoes e Rebuild OK")

    # ---------- 4) permissoes ----------
    clear_sent()
    lua.execute("__perm = PV.UI.OpenPermissionPanel('101', nil)")
    check(lua.eval("#__perm.listFlags.items") == 14, "deveriam ser as 14 permissoes")
    check(lua.eval("__perm.flagsWorking.AllowDrive") is True, "AllowDrive vem ligada do getEffectiveFlags")
    lua.execute("__perm.listFlags:onMouseDown(10, 0)")   # linha 1 = AllowDrive
    check(lua.eval("__perm.flagsWorking.AllowDrive") is False, "o clique na linha nao inverteu a permissao")
    check(lua.eval("type(__perm.descPanel.text) == 'string'"), "a descricao da permissao nao foi montada")
    lua.execute("__perm:onSave()")
    check(sent("updateFlags") == ["updateFlags"], "Salvar nao mandou updateFlags")
    check(lua.eval("__sent[1].args.delta.AllowDrive") is False, "o delta deveria levar AllowDrive = false")
    clear_sent()

    lua.execute("__perm2 = PV.UI.OpenPermissionPanel('101', 'Joao')")
    perm_ops = frame("__perm2")
    check(len(perm_ops) > 30, "o painel de permissoes quase nao desenhou nada")
    bad = inside(perm_ops, "__perm2")
    check(not bad, "painel de permissoes desenha fora da moldura: %s" % bad[:3])
    print("4) permissoes: 14 linhas, clique inverte, Salvar manda o delta")

    # ---------- 5) avisos ----------
    clear_sent()
    lua.execute("PV.UI.OpenNotices()")
    nt = "PV.UI.NoticesInstance"
    check(sent("noticesRequest") == ["noticesRequest"], "abrir os avisos deveria pedir a caixa")
    check(lua.eval("#%s.listNotices.items" % nt) == 3, "deveriam ser os 3 avisos")
    check(lua.eval("%s.listNotices.items[1].item.t > %s.listNotices.items[3].item.t" % (nt, nt)),
          "a lista deveria vir do mais novo para o mais antigo")
    check(lua.eval("string.find(%s.lblEmpty.name, 'Summary') ~= nil" % nt),
          "o resumo de avisos nao apareceu")
    check(lua.eval("%s.btnClear.enable" % nt) is True, "com avisos, Limpar deveria habilitar")
    nt_ops = frame(nt)
    bad = inside(nt_ops, nt)
    check(not bad, "janela de avisos desenha fora da moldura: %s" % bad[:3])
    clear_sent()
    lua.execute("%s:close()" % nt)
    check(sent("noticesMarkRead") == ["noticesMarkRead"], "fechar deveria marcar os avisos como lidos")
    print("5) avisos: ordem, resumo, Limpar e marcar lido no fechar OK")

    # ---------- 6) slots ----------
    clear_sent()
    lua.execute("PV.UI.OpenSlots()")
    sl = "PV.UI.SlotsInstance"
    check(sent("slotsRequest") == ["slotsRequest"], "abrir os slots deveria pedir o estado")
    check(lua.eval("%s.buyButtons[1].enable" % sl) is True, "o pacote de 1 slot cabe e o saldo da: habilitado")
    check(lua.eval("%s.buyButtons[2].enable" % sl) is False, "o pacote de 2 slots custa 400 e o saldo e 120")
    check(lua.eval("#%s.rentalRows" % sl) == 2, "o aluguel de teste deveria render 2 botoes (renovar e auto)")
    clear_sent()
    lua.execute("%s.rentalRows[2].onclick(%s, %s.rentalRows[2])" % (sl, sl, sl))
    check(sent("slotsAuto") == ["slotsAuto"], "o botao de auto-renovar nao mandou slotsAuto")
    check(lua.eval("__sent[1].args.enabled") is True, "auto estava desligado: deveria pedir para ligar")
    clear_sent()
    lua.execute("%s:onRefreshClick()" % sl)
    check(sent("slotsRequest") == ["slotsRequest"], "Atualizar nao pediu o estado")
    sl_ops = frame(sl)
    check(any(op[0] == "text" and "Headline" in str(op[1]) for op in sl_ops),
          "a manchete do limite de slots nao foi desenhada")
    bad = inside(sl_ops, sl)
    check(not bad, "janela de slots desenha fora da moldura: %s" % bad[:3])
    print("6) slots: limite, pacotes, auto-renovar e atualizar OK")

    # ---------- 7) previas ----------
    suffix = "" if with_kit else "_sem_kit"
    lua.execute("PV.UI.OpenNotices()")   # o teste 5 fechou a janela de avisos
    for name, expr in (("pv_user", "PV.UI.UserInstance"),
                       ("pv_admin", "PV.UI.AdminInstance"),
                       ("pv_perms", "__perm2"),
                       ("pv_notices", "PV.UI.NoticesInstance"),
                       ("pv_slots", "PV.UI.SlotsInstance")):
        lua.execute("%s:setVisible(true)" % expr)
        shot = frame(expr)
        x = lua.eval("%s.x" % expr)
        y = lua.eval("%s.y" % expr)
        w = lua.eval("%s.width" % expr)
        h = lua.eval("%s.height" % expr)
        K.rasterize(shot, name + suffix + ".png", outdir, crop=(x - 4, y - 4, x + w + 4, y + h + 4))

    print("7) previas em %s" % outdir)

    if K.failures:
        print("\n%d FALHA(S) (kit=%s):" % (len(K.failures), with_kit))
        for f in K.failures:
            print(" -", f)
        return 1

    print("\nTudo OK (kit=%s)." % with_kit)

    if with_kit:
        print("\n--- agora sem o RZ_UIKit ---")
        return subprocess.call([sys.executable, str(pathlib.Path(__file__).resolve()),
                                "--no-kit", "--out", str(outdir),
                                "--kit-scripts", str(args.kit_scripts)])
    return 0


if __name__ == "__main__":
    sys.exit(main())
