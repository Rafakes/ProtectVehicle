# Protect Vehicle

Mod para **Project Zomboid Build 42**, de **Rafa** (GitHub: [Rafakes](https://github.com/Rafakes)).

Sistema de protecao de veiculos para servidores multiplayer: o jogador protege
("claim") um veiculo, passa a ser dono dele e decide quem pode dirigir, abrir,
saquear e desmontar. Inclui painel do dono, painel de admin, logs por veiculo,
rate limit de comandos e um sistema opcional de Documento/Titulo de veiculo.

- Versao: 1.0 (pasta `42.20`, `versionMin=42.20`)
- Autor: Rafa / Refugio Z
- Licenca: ver [LICENSE](LICENSE)

## Instalacao

Copie a pasta para `%USERPROFILE%\Zomboid\mods` ou assine o item na Steam Workshop.

Em servidor dedicado, o mod tem de estar na lista de mods do servidor; as opcoes
ficam nas paginas **Protect Vehicle** e **Protect Vehicle - Documents** do Sandbox.

A interface tem uma dependencia **opcional**: o kit de UI do servidor Refugio Z
(`RZ_UIKit`). Com ele ativo, as janelas usam a moldura, as cores e os widgets do
servidor; sem ele, o mod funciona igual e desenha o visual proprio. Nao e preciso
assinar nada a mais - ver **Interface** abaixo.

## Como abrir os paineis

- **Meus Veiculos Protegidos**: clique com o botao direito no chao ou pela tecla
  definida em *Opcoes > Teclas > [Protect Vehicle]*. O atalho vem **sem tecla**
  de fabrica, para nao conflitar com o jogo nem com outro mod; a mesma tecla
  fecha a janela. Precisa ser definida uma vez por jogador.
- **Painel de admin**: botao direito no chao, apenas para admin e moderator.
- **Permissoes de um veiculo**: botao direito no veiculo, ou pelo painel do dono.
- **Avisos dos meus veiculos**: botao **Avisos** no pe da lista de veiculos,
  no painel do dono. O rotulo mostra quantos avisos ainda nao foram lidos.
- **Compartilhados**: aba ao lado de "Meus", no painel do dono. Lista os carros
  de outros jogadores liberados para voce (por nome, faccao ou safehouse) e o que
  voce pode fazer em cada um. Permissao publica nao conta como compartilhamento.
- **Todos no mapa**: abre o mapa com todos os seus carros, e os compartilhados
  cuja posicao o dono liberou. Carros juntos dividem o mesmo marcador.
- **Ver no mapa**: no painel do dono e no de admin, abre o mapa do jogo na
  ultima posicao conhecida do veiculo, com um marcador, o nome e ha quanto tempo
  a posicao foi registrada. O marcador some ao fechar o mapa. Respeita as opcoes
  do servidor de mapa permitido e de mapa que precisa de luz.
- **Slots de protecao**: botao **Slots**, ao lado de Avisos. Mostra os limites
  e, se o servidor permitir, o aluguel de slots extras.

## Interface

As janelas seguem o padrao visual do servidor Refugio Z (kit `RZ_UIKit`): base
escura neutra, cantos arredondados, grade de 4 px, quatro tamanhos de fonte e
**vermelho so em detalhe** (a linha sob o titulo da janela, o indicador da aba
ativa, a barra da linha selecionada, o contorno do botao principal e o aviso de
"tem coisa nova" no botao de avisos). Verde e amarelo aparecem apenas como
estado e sempre junto do texto: "Ligado"/"Desligado" nas permissoes, "Online" e
"Expirado" na coluna de validade, a carencia dos slots.

A dependencia e **soft**, feita como no RankingZ: o mod confere se o kit esta
ativo, carrega o que precisa dele dentro de `pcall` e segue sem ele quando nao
esta. Nada de `require=` no `mod.info`, porque o Project Zomboid remove o mod
inteiro quando uma dependencia declarada nao resolve - e este mod e publico, nao
exclusivo do servidor.

Toda cor, fonte e espacamento sai de `UI/PV_UIStyle.lua`:

- com o kit, os valores vem de `RZUI.T` e o desenho de `RZUI.Draw` (cantos
  arredondados de verdade, botoes, abas, icones e toasts do kit);
- sem o kit, as mesmas chamadas desenham reto, com a paleta de emergencia do
  proprio arquivo - os arquivos de janela nao tem dois caminhos de codigo.

Para mudar o tema, mexa em `PV_UIStyle.lua` (ou nos tokens do kit); nenhum
arquivo de janela tem numero de cor ou fonte literal.

## Slots de protecao

A janela **Slots** mostra, sempre, os dois patamares de limite lado a lado -
quanto um jogador comum pode proteger e quanto um apoiador pode - com o seu em
destaque. Assim da para ver o que se ganha virando apoiador sem precisar
perguntar a ninguem.

### Aluguel de slots

Opcional, e so funciona com o mod **Server Shop** no servidor. O jogador aluga
slots extras pagando com os pontos da loja; os slots alugados **somam** em cima
do limite da role, nao substituem.

- Dois pacotes, com preco e duracao configuraveis: 1 slot e 2 slots, por padrao
  200 e 300 pontos por 7 dias reais.
- Teto por jogador (`MaxRentedSlots`), somando todos os alugueis dele.
- **Renovar** cobra de novo e soma o tempo ao que ainda faltava, entao quem
  renova cedo nao perde dias.
- **Auto-renovar** por aluguel: no vencimento, se o saldo cobrir o preco, cobra
  e renova sozinho, inclusive com o jogador offline (o saldo da loja e por
  conta, nao por personagem). Se o saldo nao cobrir, o aluguel vence e ele
  recebe um aviso dizendo que faltou saldo. Nunca deixa o saldo negativo.

### O que acontece quando o aluguel vence

Esta e a parte que pode custar um veiculo, entao vale ler com atencao.

Se o aluguel vence e o jogador fica com mais veiculos protegidos do que o
limite, **nada e solto na hora**. Comeca uma carencia de `SlotGraceHours`
(24h de fabrica) em que:

1. Ele continua com todos os veiculos.
2. Recebe um aviso na caixa dizendo qual veiculo esta em risco e quanto tempo
   falta.
3. O botao **Slots** no painel fica vermelho, e a janela mostra o prazo.

Se ate o fim da carencia ele nao alugar de novo nem desproteger nada por conta
propria, o veiculo **protegido mais recentemente** perde a protecao, e ele
recebe outro aviso dizendo qual foi.

A carencia existe porque o vencimento quase sempre acontece com o jogador
offline: sem ela, ele perderia o carro sem nenhuma chance de reagir. Pondo
`SlotGraceHours` em 0 o comportamento vira "solta na hora".

Alugar, renovar ou desproteger um veiculo durante a carencia encerra a carencia
na hora, se isso trouxer o jogador de volta para dentro do limite.

### Sem o Server Shop

O mod **nao** declara dependencia do Server Shop. Se ele nao estiver no
servidor, ou se `EnableSlotRental` estiver desligado, o aluguel inteiro fica
desligado: a janela de slots continua funcionando e mostrando os limites, mas
sem os botoes de alugar. Nada mais no mod muda.

O saldo nunca e lido ou escrito direto no ModData da loja: usamos o modulo
`ServerShopBalanceCore` dela, para o arredondamento, o cache por personagem e a
estatistica de "total ganho" continuarem sendo responsabilidade de quem e dono
deles.

## Caixa de avisos

Todo aviso do mod era `setHaloNote`: texto que aparece na tela e morre. Se o
dono nao estivesse conectado no segundo exato do evento, o aviso nao existia em
lugar nenhum que ele pudesse ler depois - ou seja, ele nunca descobria o que
tinha acontecido com o carro enquanto estava fora. E dois eventos nao chegavam
a ele nem estando online, so ficavam no log do servidor.

A caixa de avisos guarda esses eventos por jogador e entrega no logon. O que
entra nela:

| Aviso | Existia antes? |
| --- | --- |
| Alguem tentou dirigir, abrir ou saquear um veiculo seu e foi bloqueado | So como halo, perdido se offline |
| Alguem estava sentado num veiculo seu sem permissao | So como halo, perdido se offline |
| Um veiculo seu foi destruido e a protecao foi liberada | So como halo, perdido se offline |
| Alguem transferiu um veiculo para voce, ou voce transferiu o seu | So como halo, perdido se offline |
| Um veiculo deixou de ser seu por tempo sem entrar (`ClaimTimeoutHours`) | Nao chegava ao dono, nunca |
| Staff liberou a protecao de um veiculo seu | Nao chegava ao dono, nunca |
| Aluguel de slot renovado, vencido ou sem saldo para renovar | Recurso novo |
| Um veiculo seu esta em risco pela carencia, ou perdeu a protecao | Recurso novo |

Detalhes do comportamento:

- **Repeticao vira contagem.** Eventos iguais do mesmo jogador no mesmo veiculo
  dentro de `NoticeGroupMinutes` formam **uma** entrada com contagem, em vez de
  dezenas de linhas iguais. A contagem e o que separa alguem que passou de
  alguem que ficou uma hora a trabalhar no carro. Antes, o cooldown do alerta
  descartava as repeticoes.
- **Guarda a chave de traducao, nao a frase.** O texto e montado na hora de
  desenhar, entao o aviso sai no idioma de quem le, nao no de quem estava
  logado quando o evento aconteceu.
- **Tempo relativo** ("ha 5 min", "ha 2 d"), igual a linha de localizacao do
  painel: sem duvida de fuso horario.
- **Marcados como lidos ao fechar** a janela, nao ao abrir, para o destaque dos
  novos continuar visivel durante a leitura.
- **Teto e validade**: `NoticeMaxPerPlayer` e `NoticeRetentionDays`. A lista
  vive em ModData global, que e carregado e gravado inteiro, por isso uma lista
  sem limite custaria tamanho de save e rede.

Cada jogador recebe **apenas a propria lista**, por comando direcionado; o
cliente nunca pede a chave `PVNotices`. Ver a ressalva em "O que o mod protege".

## Apelido do veiculo

Botao **Renomear**, no card de informacoes do painel do dono. Com varios
carros do mesmo modelo na lista, "Chevalier Dart" tres vezes nao diz nada;
com apelido a lista fica legivel, e o nome aparece tambem no painel de admin,
nos avisos e nos logs.

- Ate 24 caracteres. Dono ou staff, mesma regra de desproteger e transferir.
- Caixa de texto ja vem com o apelido atual para editar. Apagar tudo e
  confirmar remove o apelido e devolve o nome do modelo.
- No card de informacoes o modelo continua aparecendo entre parenteses, para o
  dono nao perder a referencia de que carro e aquele.
- O texto e saneado **no servidor**, nao no cliente: fora caractere de
  controle e o sinal de porcentagem. O "%" sai porque nome de veiculo chega a
  um `setTooltip` no sistema de documento, e na B42 o texto de tooltip passa
  por `String.format` - um "%" cru lanca excecao a cada frame de render.
- A troca de nome vai para o log do veiculo, com o nome velho e o novo: serve
  para o admin reconstruir quem era quem quando alguem renomeia o carro para
  confundir numa denuncia.

## Transferir um veiculo

No painel do dono, botao **Transferir**: pede o nome do jogador e confirma com o
nome do carro e do destinatario na tela. Regras, todas conferidas no servidor:

- so o dono atual ou staff pode transferir;
- o destinatario tem de estar **online** (o limite de apoiador depende da role
  dele, e um jogador inativo veria o claim expirar logo depois);
- o destinatario nao pode estar no limite de veiculos protegidos;
- as permissoes **nao** seguem o carro: flags publicas, AllowList, faccao e
  safehouse voltam a zero, e quem recebe decide de novo quem entra;
- o apelido tambem nao segue: e o rotulo do dono antigo, e quem recebe ve o
  modelo de verdade ate escolher o proprio nome.

A troca vai para o log do veiculo e aparece no console.

### Alterar o dono (staff)

Staff troca o dono de qualquer veiculo protegido pelo botao **Alterar dono** do
painel de admin, ou pelo botao direito no veiculo. Diferencas para a
transferencia comum:

- o nome e escolhido numa lista que filtra enquanto se digita, com quem ja
  entrou no servidor (online primeiro);
- o novo dono pode estar **offline**, desde que ja tenha entrado no servidor;
- o limite de veiculos do novo dono nao e conferido. Se ele aluga slots, o
  excesso entra na carencia normal de slots;
- o dono antigo recebe um aviso de que foi a staff que transferiu.

### Veiculos de staff

Staff (os mesmos cargos da secao abaixo) protege sem limite de veiculos, e a
protecao dos veiculos dela **nao expira** por inatividade nem pela carencia de
slots. Veiculo destruido continua sendo liberado.

O cargo so pode ser lido com o jogador online, entao o servidor grava no logon
(e a cada minuto de jogo) quem e staff. Consequencias:

- depois de atualizar o mod, cada staff precisa **entrar uma vez** para os
  veiculos dele ficarem isentos;
- quem perde o cargo offline continua isento ate entrar de novo.

## Como a permissao e resolvida

A ordem abaixo e a que `PV.checkPermission` e `PV.canPerformAction` seguem
(`media/lua/shared/PV_Shared.lua` e `PV_Permissions.lua`):

1. **Veiculo sem SQLID** (nunca protegido) -> liberado para todos.
2. **DB ainda nao sincronizado** no cliente -> nega por seguranca (falha fechada).
3. **SQLID orfao** (sem entrada no DB) -> tratado como abandonado, liberado.
4. **Staff** (admin, moderator, gm, observer, overseer) -> acesso total.
5. **Dono** -> acesso total.
6. **Faccao** do dono, se `AllowFaction` e a flag do veiculo estiverem ligadas.
   O lider entra pelo `getOwner()` do grupo, nao so pelos membros.
7. **Safehouse** do dono, mesma regra, com `AllowSafehouse`.
8. **AllowList**: nao da acesso total, apenas as flags marcadas por jogador.
9. Senao, vale a **flag publica** do veiculo.

As flags conhecidas estao em `PV.DEFAULT_FLAGS` (todas comecam `false`):
`AllowDrive`, `AllowPassenger`, `AllowContainersAccess`, `AllowSiphonFuel`,
`AllowUninstallParts`, `AllowTakeEngineParts`, `AllowOpeningDoors`,
`AllowOpeningTrunk`, `AllowInflateTires`, `AllowDeflateTires`, `AllowTow`,
`AllowScrapVehicle`, `AllowEnterRV`, `AllowViewMechanics`.

## O que o mod protege

Os bloqueios sao overrides das timed actions e dos menus do jogo, em
`media/lua/client/PV_Overrides.lua`: entrar no veiculo, trocar de assento, abrir
porta e porta-malas, mover item de container, sifonar combustivel, inflar e
desinflar pneus, desinstalar peca, tirar peca do motor, rebocar, desmanchar
(vanilla e VRO), abrir o painel de mecanica e entrar no interior de RV.

Tambem ha hooks para o reboque do PZK VanillaPlusCarPack e para o salvage do
Vehicle Repair Overhaul, quando esses mods estao presentes.

### Camadas de servidor

Como os bloqueios acontecem no cliente, um cliente modificado (ou um mod que
substitua as mesmas timed actions) pode passar por eles. Do lado do servidor:

- `attachTrailer` / `detachTrailer` e `enterRV` sao reconferidos no
  `OnClientCommand` e bloqueados ali.
- O sweep de cada minuto olha quem esta sentado nos veiculos protegidos e
  registra o ocupante sem permissao (`TheftAlertEnabled`).
- Tentativa bloqueada no cliente e reportada ao servidor, que **reconfere a
  permissao** antes de avisar o dono (`DeniedAttemptAlert`), por isso o aviso
  nao pode ser forjado.
- Veiculo protegido destruido tem a protecao liberada automaticamente, para nao
  prender um slot do dono (`AutoUnclaimDestroyed`).

Sobre a caixa de avisos, vale saber o que e confiavel e o que nao e:

- **Tentativa bloqueada** nasce do cliente do infrator (comando
  `reportDenied`), entao um cliente modificado simplesmente nao reporta e o
  aviso nao aparece. O servidor reconfere a permissao antes de aceitar, por
  isso o aviso tambem nao pode ser **forjado** - mas pode ser **omitido**.
- **Intruso, expiracao, veiculo destruido e acao de staff** sao decididos no
  servidor e nao tem como ser escondidos.

Ou seja: "nenhum aviso" nao significa "ninguem mexeu".

Os avisos ficam no ModData global `PVNotices`. Um cliente modificado consegue
pedir qualquer ModData global, inclusive esse e o `PVByVehicleSQLID`, que expoe
dono e permissoes (nao a posicao, ver abaixo). O cliente normal recebe somente a propria lista.

### Posicao dos veiculos

O `PVByVehicleSQLID` leva dono e permissoes, que o cliente precisa para bloquear
as acoes, mas **nao** leva posicao. Ela fica em dois arquivos do servidor, usados
em revezamento (`PVLocations_<mundo>_1.txt` e `_2.txt`, na mesma pasta base dos
logs), e so e enviada a:

- dono do veiculo;
- staff;
- jogador da lista de permitidos com **Permitir Ver no Mapa** ligado. A permissao
  vem desligada, e por jogador e nao pode ser publica. Acesso por faccao ou
  safehouse nao inclui a posicao.

Na primeira vez que o servidor sobe com esta versao, as posicoes saem do ModData
para o arquivo; elas so sao apagadas do ModData depois de o arquivo ser relido
com sucesso. Quem perde o acesso deixa de receber, mas pode lembrar do que ja viu.
Backup do servidor: inclua esses arquivos. Sem eles, a posicao volta a ser
conhecida quando a area do carro for carregada.

## Logs

Escritos em `Zomboid/mod_storage/protectvehicle/ProtectVehicle/<AAAA-MM-DD>/` (antes da B42.23: `Zomboid/Lua/ProtectVehicle/...`) no servidor:

- `global.log` - claims, unclaims, timeouts, acoes de admin, erros.
- `VEH_<sqlid>.log` - eventos de um veiculo (ligado por `EnablePerVehicleLogs`).

Eventos criticos (claim, unclaim, admin, intrusao) sempre aparecem no console.
Os demais so com `EnableVerboseConsoleLogs`. Atualizacao de coordenada tem a
chave propria `EnableCoordSyncLogs` e nunca vai para o console.

## Opcoes de Sandbox

### Pagina "Protect Vehicle"

| Opcao | Tipo | Padrao | Para que serve |
| --- | --- | --- | --- |
| `MaxVehicle` | int 1..999 | 3 | Maximo de veiculos protegidos por jogador. |
| `SupporterRoleNames` | string | `Apoiador` | Roles do servidor que usam o limite de apoiador (separados por virgula). |
| `MaxVehicleSupporter` | int 1..999 | 6 | Limite para quem tem uma dessas roles. |
| `ClaimTimeoutHours` | int 0..99999 | 240 | Horas desde o ultimo logout antes do claim expirar. 0 desliga. Nao vale para staff. |
| `AllowFaction` | bool | true | Permite liberar o veiculo para a faccao do dono. |
| `AllowSafehouse` | bool | true | Permite liberar o veiculo para o safehouse do dono. |
| `TrunkParts` | string | `TrunkDoor;DoorRear;...` | Nomes de peca tratados como porta-malas/container. |
| `CommandCooldownMs` | int 100..10000 | 500 | Tempo minimo entre comandos do mesmo jogador. |
| `MaxRequestsPer10s` | int 1..100 | 10 | Limite de rajada por 10 segundos. |
| `AdminTeleportEnabled` | bool | true | Libera o teleporte de/para veiculo no painel de admin. |
| `EnablePerVehicleLogs` | bool | true | Gera `VEH_<sqlid>.log` por veiculo. |
| `RequireVehicleDocumentForClaim` | bool | false | Exige o item de documento para proteger. Staff fica isenta. |
| `VehicleDocumentItemType` | string | `Base.VehicleDocument` | Tipo do item exigido. |
| `ConsumeVehicleDocumentOnClaim` | bool | false | Consome o documento ao proteger. |
| `ReturnDocumentOnUnclaim` | bool | true | Devolve o documento consumido no unclaim manual do dono. |
| `EnableCoordSyncLogs` | bool | false | Loga atualizacao de coordenada em arquivo. |
| `EnableVerboseConsoleLogs` | bool | false | Echo de eventos nao-criticos no console. |
| `WarnUnprotectedVehicle` | bool | true | Avisa ao entrar no assento do motorista de um veiculo sem protecao. |
| `TheftAlertEnabled` | bool | true | Detecta ocupante sem permissao no sweep do servidor e avisa. |
| `DeniedAttemptAlert` | bool | true | Avisa o dono quando uma tentativa e bloqueada. |
| `TheftAlertCooldownMinutes` | int 1..1440 | 10 | Intervalo minimo entre avisos do mesmo jogador no mesmo veiculo (vale para os dois alertas). |
| `AutoUnclaimDestroyed` | bool | true | Libera a protecao de veiculo queimado/destruido. |
| `AutoUnclaimConditionPercent` | int 0..100 | 0 | Libera tambem abaixo dessa condicao geral. 0 = desligado (recomendado). |
| `NoticesEnabled` | bool | true | Liga a caixa de avisos do dono. |
| `NoticeRetentionDays` | int 1..365 | 30 | Quanto tempo um aviso fica guardado. |
| `NoticeMaxPerPlayer` | int 5..200 | 50 | Teto de avisos por jogador; o mais antigo sai primeiro. |
| `NoticeGroupMinutes` | int 1..120 | 10 | Janela em que repeticao do mesmo evento vira uma entrada com contagem. |
| `EnableSlotRental` | bool | false | Liga o aluguel de slots. Precisa do mod Server Shop. |
| `SlotRentDays` | int 1..30 | 7 | Duracao do aluguel, em dias reais. |
| `SlotRentPrice1` | int 0..1000000 | 200 | Pontos por um aluguel de 1 slot, e por renovacao dele. |
| `SlotRentPrice2` | int 0..1000000 | 300 | Pontos por um aluguel de 2 slots, e por renovacao dele. |
| `MaxRentedSlots` | int 1..20 | 4 | Teto de slots alugados por jogador. |
| `SlotGraceHours` | int 0..168 | 24 | Carencia apos o vencimento antes de soltar o claim. 0 = solta na hora. |

### Pagina "Protect Vehicle - Documents"

| Opcao | Tipo | Padrao | Para que serve |
| --- | --- | --- | --- |
| `RequireConversionDocument` | bool | false | Exige Titulo em branco no inventario para converter o veiculo. |
| `RequireKeyForConversion` | bool | false | Exige chave valida no veiculo para converter. Trailers (sem motor/ignicao) ficam isentos. |
| `AllowHotwiredForConversion` | bool | true | Com a regra de chave ativa, aceita veiculo com hotwire. |
| `MaxVehicleDocuments` | int 0..99 | 0 | Maximo de Titulos por jogador. 0 = ilimitado. |
| `DocumentValidityHours` | int 0..99999 | 0 | Validade do Titulo apos a conversao. 0 = nunca expira. |
| `MinVehicleConditionForConversion` | int 0..100 | 0 | Condicao geral minima para converter. 0 desliga. |
| `ConsumeDocumentOnSpawn` | bool | false | Consome o Titulo ao spawnar o veiculo. |
| `SpawnMaxDistance` | int 2..80 | 12 | Distancia maxima, em tiles, para spawnar a partir do Titulo. |
| `AllowShopTransfer` | bool | true | Permite listar e vender Titulos no Survivor Shop. |

## Estrutura do codigo

```
Contents/mods/ProtectVehicle/42.20/media/
  sandbox-options.txt          opcoes de sandbox
  scripts/                     itens (documento/titulo) e receitas
  textures/                    icones dos itens e marca d'agua
  lua/shared/
    PV_Shared.lua              permissao, helpers de veiculo, coordenada
    PV_Permissions.lua         flags conhecidas e resolucao por flag
    PV_DB.lua                  estrutura e reparo do ModData
    PV_TrunkParts.lua          mapeamento de porta-malas de mods
    Translate/EN|PT|PTBR/      textos
  lua/client/
    PV_Client.lua              comandos do servidor, menu de contexto, sync
    PV_Overrides.lua           todos os bloqueios de acao do jogo
    PV_ClaimAction.lua         timed action de proteger
    PV_UnclaimAction.lua       timed action de desproteger
    PV_ISInventoryTransferAction.lua  container de veiculo
    PV_DocumentSystem.lua      documento/titulo no cliente
    UI/PV_UIStyle.lua          estilo: tokens, cartao, botao, abas, moldura
    UI/PV_UIShared.lua         distancia, direcao, idade da coordenada, corte
    UI/PV_VehicleMap.lua       marcador do veiculo no mapa do jogo
    UI/PV_UserManagerMain.lua  painel do dono
    UI/PV_AdminManagerMain.lua painel de admin
    UI/PV_PermissionPanel.lua  permissoes de um veiculo
    UI/PV_NoticesWindow.lua    caixa de avisos
    UI/PV_PlayerPicker.lua     seletor de jogador com filtro
    UI/PV_SlotsWindow.lua      slots de protecao
  lua/server/
    PV_Server.lua              claim, unclaim, timeout, sweep, alertas
    PV_Locations.lua           posicao dos veiculos: arquivo e quem pode ver
    PV_Notices.lua             caixa de avisos do dono
    PV_ClaimSlots.lua          aluguel de slots, vencimento e carencia
    PV_DocumentSystem.lua      documento/titulo no servidor
    PV_VehicleLogs.lua         escrita dos logs
    PV_AdminTools.lua          comandos de admin
    PV_RateLimit.lua           anti-spam de comandos
```

O DB vive em dois ModData globais: `PVByVehicleSQLID` (dados de cada veiculo) e
`PVByPlayerID` (veiculos e horarios de logon/logoff de cada jogador). A caixa
de avisos tem a chave propria `PVNotices`, e o aluguel de slots a sua,
`PVClaimSlots`; o cliente nunca pede nenhuma das duas. As duas tem chave
separada de proposito: `PV.getClaimCount` conta toda chave de
`PVByPlayerID[jogador]` que nao seja um dos dois campos de horario, entao
guardar aviso ou aluguel ali faria cada um contar como um veiculo protegido.

Os Titulos ficam em `PVDocuments` (dados leves, baixados pelo cliente no login)
e os snapshots completos dos veiculos em `PVDocSnapshots`, que o cliente nunca
pede. Um pacote de ModData global acima de cerca de 1 MB chega cortado e o
cliente descarta a tabela inteira. O servidor move os snapshots antigos para a
chave nova ao iniciar. Teste: `python tools/test_pv_doc_snapshots_offline.py`.

## Autoria

Todos os commits deste repositorio sao assinados (selo **Verified** no GitHub)
com a chave da conta Rafakes.
