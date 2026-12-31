# Sonic Boot Camp: Guile Charge Coach

[English](README.md)

Uma ferramenta de treino para quem joga de Guile no **Street Fighter 6**, feita como script do [REFramework](https://github.com/praydog/REFramework).

Mostra seu charge na tela, toca um som quando ele fica pronto e explica **por que** um Sonic Boom, Flash Kick, Super ou combo falhou.

![Prévia do painel: um erro com a explicação e o modo de Boom perfeito](docs/hud-pt-br.png)

*Prévia desenhada fora do jogo com o próprio código de desenho do mod. À esquerda, um combo que caiu. À direita, o modo de Boom perfeito.*

## O que ele faz

- **Um painel pequeno**, para ler num relance. Verde é acerto, vermelho é erro.
- **Barras de charge** do Sonic Boom e do Flash Kick, lidas direto do jogo (45 frames). Depois que você solta, a barra mostra quantos frames ainda restam para apertar o botão.
- **Som quando o charge fica pronto**, usando os efeitos do próprio jogo. Dá para escolher o som, usar um diferente para cada golpe ou ouvir alguns frames antes.
- **Explica seus erros:** o que deu errado, por quantos frames e o que fazer. O comando aparece com a parte errada em vermelho.
  - Especiais e Supers: charge curto, charge perdido no meio, botão antes da direção, botão atrasado, baixo ainda segurado, comando lento, falta de barra, Sonic Boom já na tela ou golpe que não podia cancelar.
  - Combos que caíram: link atrasado, apertou cedo ou estava longe.
- **Perfeito ou não:** diz se o Sonic Boom ou o Flash Kick foi o perfeito e, se não foi, por quantos frames.
- **Últimas 10 tentativas** em pontos verdes e vermelhos. A contagem continua quando você reinicia a posição do treino.
- **Modo de treino "Só Boom perfeito em combo":** esconde o resto e só conta Sonic Boom perfeito feito em combo.
- **Português e inglês**, com troca na janela de opções.

As explicações ficam na tela até você reiniciar a posição do treino. Quando um erro puxa outro, você vê os dois, com o mais novo em cima. Você escolhe o limite, de 1 a 4.

## Requisitos

- Street Fighter 6 no PC (Steam)
- REFramework para Street Fighter 6, do [Nexus Mods](https://www.nexusmods.com/streetfighter6/mods/73) ou do [GitHub](https://github.com/praydog/REFramework-nightly/releases)

Testado no jogo com o REFramework de 6 de junho de 2025 (commit `aa076e2`). O do Nexus Mods é do mesmo dia. Versões mais novas devem funcionar, mas não foram testadas.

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
| Topo | Idioma, ligar e desligar o mod, lado do jogador, o que treinar |
| Som | Ligar e desligar, uma chave por golpe, só durante combo, avisar antes, escolher o som, ouvir todos os sons |
| Tela | Barras de charge, barra dos supers, explicações, quantos erros ao mesmo tempo, acertos, últimas 10 tentativas, posição, tamanho |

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

## Licença

Copyright (C) 2026 dan_mineiro. Distribuído sob a [GNU General Public License v3.0](LICENSE). Você pode usar, mudar e compartilhar, desde que sua versão mantenha a mesma licença e o código-fonte disponível. Veja também [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

Este é um projeto de fã, sem vínculo com a Capcom nem endosso dela. Street Fighter é marca da Capcom.
