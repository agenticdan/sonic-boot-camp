# Sonic Boot Camp: Guile Charge Coach

[English](README.md)

Uma ferramenta de treino para quem joga de Guile no **Street Fighter 6**, feita como script do [REFramework](https://github.com/praydog/REFramework).

Mostra seu charge na tela, toca um som quando ele fica pronto e explica **por que** um Sonic Boom, Flash Kick, Super ou combo falhou.

![Prévia das barras de charge e das explicações, desenhada fora do jogo](docs/hud-pt-br.png)

*Prévia desenhada fora do jogo com o próprio código de desenho do mod.*

## O que ele faz

- **Barras de charge** do Sonic Boom e do Flash Kick, lidas direto do jogo (45 frames). Depois que você solta, a barra mostra quantos frames ainda restam para apertar o botão.
- **Som quando o charge fica pronto**, usando os efeitos do próprio jogo. Dá para escolher o som, usar um diferente para cada golpe ou ouvir alguns frames antes.
- **Explica especiais e Supers que não saíram:** charge curto e quantos frames faltaram, charge perdido no meio, botão antes da direção, baixo ainda segurado, comando lento, falta de barra, Sonic Boom já na tela ou golpe que não podia ser cancelado.
- **Explica combos que caíram:** quantos frames você atrasou, se apertou cedo demais ou se estava longe.
- **Mostra os Sonic Booms e Flash Kicks perfeitos.**
- As explicações ficam na tela até você reiniciar a posição do treino.
- **Português e inglês**, com troca na janela de opções.

## Requisitos

- Street Fighter 6 no PC (Steam)
- [REFramework](https://github.com/praydog/REFramework-nightly/releases) para Street Fighter 6

Desenvolvido no REFramework commit `aa076e2` (6 de junho de 2025).

## Instalação

1. Instale o REFramework (o `dinput8.dll` vai na pasta do jogo).
2. Abra o zip do mod.
3. Copie a pasta `reframework` para a pasta do jogo, normalmente `C:\Program Files (x86)\Steam\steamapps\common\Street Fighter 6`.
4. Abra o jogo e entre no treino com o Guile.

O caminho final deve ser `Street Fighter 6\reframework\autorun\guile_charge_coach.lua`.

Os downloads em inglês e em português são o mesmo mod com idioma inicial diferente. Instale só um.

**Para atualizar:** troque o arquivo. Suas opções são mantidas.

**Para remover:** apague `reframework\autorun\guile_charge_coach.lua`, a pasta `reframework\guile_charge_coach` e os arquivos `reframework\data\guile_coach_*.json`.

## Como usar

Aperte **F8** para abrir ou fechar a janela de opções. Você pode mudar:

| Seção | Opções |
| --- | --- |
| Topo | Idioma, ligar e desligar o mod, lado do jogador |
| Som | Ligar e desligar, uma chave por golpe, só durante combo, avisar antes, escolher o som, ouvir todos os sons |
| Tela | Barras de charge, barra dos supers, explicações, acertos, posição, tamanho |
| Histórico | As últimas explicações |

Números seguidos de **f** são frames. O Street Fighter 6 roda a 60 frames por segundo.

## Onde funciona

Funciona no treino, no guia de personagem, nos trials de combo, no treino do World Tour e nos replays. Fica desligado em todos os modos online.

O mod só lê a luta e toca um som. Ele não aperta botões, não muda golpes e não altera a partida.

## Limites

- Só funciona com o Guile.
- Feito para o controle Clássico. O Moderno não foi testado.
- Ele avalia tempo e comandos. Não sabe qual combo você queria fazer, então uma explicação pode falar de algo que não era sua intenção.
- Uma atualização do jogo pode quebrar o mod até ele ser atualizado.

## Problemas

- **Não aparece nada:** aperte F8 e veja se o mod está ligado. A janela diz se ele está lendo o Guile.
- **Sem som:** aperte "Testar Boom" dentro do treino e leia a situação abaixo dos botões.
- **Letras aparecem como `?`:** ligue "Sem acentos".
- **O jogo fechou:** abra de novo. Se o mod estava iniciando ou tocando o primeiro som, ele desliga essa parte sozinho e avisa na janela.

Ao relatar um problema, anexe `guile_coach_diag.json`, `guile_coach_trace.json` e `guile_coach_log.json`, que ficam em `reframework\data`. Eles guardam o estado do mod e seus comandos recentes. O mod não envia nada pela internet.

## Gerar os zips

Com o Python 3 instalado:

```
python tools/build.py
```

Os arquivos saem em `dist/`.

## Como contribuir

Issues e pull requests são bem-vindos, em português ou em inglês. Veja [CONTRIBUTING.md](CONTRIBUTING.md#como-contribuir).

## Créditos

- [praydog](https://github.com/praydog/REFramework) pelo REFramework
- [alphazolam](https://github.com/alphazolam/MMDK) pelo MMDK, que mostrou como tocar os sons do próprio jogo
- [WistfulHopes](https://github.com/WistfulHopes/SF6Mods), [LL5271](https://github.com/LL5271/SF6Mods) e [Wael3rd](https://github.com/Wael3rd/SF6_Tools) pelos scripts públicos que ajudaram a entender os dados do jogo

## Uso de IA

O código, os textos e as imagens de prévia foram feitos com um assistente de IA (Claude, da Anthropic). dan_mineiro teve a ideia, dirigiu o trabalho e testou no jogo.

## Licença

Copyright (C) 2026 dan_mineiro. Distribuído sob a [GNU General Public License v3.0](LICENSE). Você pode usar, mudar e compartilhar, desde que sua versão mantenha a mesma licença e o código-fonte disponível. Veja também [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

Este é um projeto de fã, sem vínculo com a Capcom nem endosso dela. Street Fighter é marca da Capcom.
