# Contributing

[Português](#como-contribuir)

Issues and pull requests are welcome, in English or Portuguese.

## Issues

Open an [issue](https://github.com/agenticdan/sonic-boot-camp/issues) to report a problem or suggest an idea.

For a problem, please include:

- What you did, what the mod showed and what you expected.
- The mod version, the REFramework version and whether you use Classic or Modern controls.
- The files `guile_coach_diag.json`, `guile_coach_trace.json` and `guile_coach_log.json` from `reframework\data`. They hold the mod's status and your recent inputs.

If an explanation was wrong, copy its text and say which combo you were doing.

## Pull requests

1. Fork the repository and create a branch from `main`.
2. Make your change. Keep each pull request to one subject.
3. Test it in the game, in Training with Guile.
4. Open the pull request. Say what changed, why, and how you tested it.

For a big change, open an issue first so we can agree on the idea.

dan_mineiro reviews every pull request and decides what is merged.

## Rules for the code

- **Only read the fight.** The mod must not press buttons, change moves or alter the match.
- **Stay off online.** Do not add online modes to the `ALLOWED` list.
- **Both languages.** Every text the player sees goes through `tr("English", "Português")`. If you only know one language, write that one and say so in the pull request.
- **No `sdk.hook`.** The mod works by reading fields, which keeps the game stable.
- **Be careful with fonts.** Never call `imgui.load_font` without a glyph range, or during a fight. On older REFramework builds this closes the game.
- **No game files.** Do not add sounds, images or other files from the game.

## AI and license

You can use AI tools, but say so in the pull request, because Nexus Mods asks for this information. Read and test the code before you send it.

By contributing, you agree that your work is released under the [GPL-3.0](LICENSE), the same license as the mod.

---

# Como contribuir

Issues e pull requests são bem-vindos, em português ou em inglês.

## Issues

Abra uma [issue](https://github.com/agenticdan/sonic-boot-camp/issues) para relatar um problema ou sugerir uma ideia.

Para um problema, inclua:

- O que você fez, o que o mod mostrou e o que você esperava.
- A versão do mod, a versão do REFramework e se você usa o controle Clássico ou o Moderno.
- Os arquivos `guile_coach_diag.json`, `guile_coach_trace.json` e `guile_coach_log.json`, que ficam em `reframework\data`. Eles guardam o estado do mod e seus comandos recentes.

Se uma explicação estava errada, copie o texto dela e diga qual combo você estava fazendo.

## Pull requests

1. Faça um fork do repositório e crie uma branch a partir da `main`.
2. Faça sua mudança. Trate de um assunto só em cada pull request.
3. Teste no jogo, no treino com o Guile.
4. Abra o pull request. Diga o que mudou, por que e como você testou.

Para uma mudança grande, abra uma issue antes, para combinarmos a ideia.

dan_mineiro revisa todos os pull requests e decide o que entra.

## Regras do código

- **Só ler a luta.** O mod não pode apertar botões, mudar golpes nem alterar a partida.
- **Desligado no online.** Não coloque modos online na lista `ALLOWED`.
- **Os dois idiomas.** Todo texto que o jogador vê passa por `tr("English", "Português")`. Se você só sabe um idioma, escreva nele e avise no pull request.
- **Nada de `sdk.hook`.** O mod funciona lendo campos, e isso mantém o jogo estável.
- **Cuidado com fontes.** Nunca chame `imgui.load_font` sem uma faixa de letras, nem durante a luta. Em versões antigas do REFramework isso fecha o jogo.
- **Nada de arquivos do jogo.** Não inclua sons, imagens ou outros arquivos do jogo.

## IA e licença

Você pode usar ferramentas de IA, mas avise no pull request, porque o Nexus Mods pede essa informação. Leia e teste o código antes de enviar.

Ao contribuir, você concorda que seu trabalho seja distribuído sob a [GPL-3.0](LICENSE), a mesma licença do mod.
