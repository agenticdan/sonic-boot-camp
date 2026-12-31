# Sonic Boot Camp: Guile Charge Coach

[Português](README.pt-BR.md)

A training tool for Guile players in **Street Fighter 6**, made as a [REFramework](https://github.com/praydog/REFramework) script.

It shows your charge on screen, plays a sound when it is ready, and tells you **why** a Sonic Boom, Flash Kick, Super or combo failed.

![Preview of the charge bars and the explanations, drawn outside the game](docs/hud-en.png)

*Preview drawn outside the game with the mod's own drawing code.*

## What it does

- **Charge bars** for Sonic Boom and Flash Kick, read straight from the game (45 frames). After you let go, the bar shows how many frames you still have to press the button.
- **Sound when the charge is ready**, using the game's own effects. You can choose the sound, use a different one for each move, or hear it a few frames early.
- **Explains specials and Supers that did not come out:** charge too short and by how many frames, charge lost midway, button pressed before the direction, down still held, too slow, not enough meter, a Sonic Boom already on screen, or a move that could not be canceled.
- **Explains dropped combos:** how many frames late you were, whether you pressed too early, or whether you were too far away.
- **Shows perfect Sonic Booms and Flash Kicks.**
- Explanations stay on screen until you reset the training position.
- **English and Portuguese**, which you can switch in the options window.

## Requirements

- Street Fighter 6 on PC (Steam)
- [REFramework](https://github.com/praydog/REFramework-nightly/releases) for Street Fighter 6

Developed on REFramework commit `aa076e2` (June 6, 2025).

## Install

1. Install REFramework (`dinput8.dll` goes in the game folder).
2. Open the mod's zip file.
3. Copy the `reframework` folder into the game folder, usually `C:\Program Files (x86)\Steam\steamapps\common\Street Fighter 6`.
4. Start the game and open Training with Guile.

The final path should be `Street Fighter 6\reframework\autorun\guile_charge_coach.lua`.

The English and Portuguese downloads are the same mod with a different starting language. Install only one.

**To update:** replace the file. Your options are kept.

**To remove:** delete `reframework\autorun\guile_charge_coach.lua`, the folder `reframework\guile_charge_coach` and the files `reframework\data\guile_coach_*.json`.

## How to use

Press **F8** to open or close the options window. You can change:

| Section | Options |
| --- | --- |
| Top | Language, mod on/off, player side |
| Sound | On/off, one switch per move, only during a combo, warn earlier, choose the sound, browse all sounds |
| Screen | Charge bars, Super bar, explanations, successes, position, size |
| History | The latest explanations |

Numbers followed by **f** are frames. Street Fighter 6 runs at 60 frames per second.

## Where it works

It works in Training, Character Guide, Combo Trials, World Tour training and Replays. It stays off in every online mode.

The mod only reads the fight and plays a sound. It does not press buttons, change moves or alter the match.

## Limits

- Guile only.
- Made for Classic controls. Modern controls were not tested.
- It judges timing and inputs. It does not know which combo you meant to do, so an explanation can sometimes be about something you did not intend.
- A game update can break it until the mod is updated.

## Problems

- **Nothing shows up:** press F8 and check that the mod is on. The window says whether it is reading Guile.
- **No sound:** press "Test Sonic Boom" while in Training and read the status line below the buttons.
- **Letters show as `?`:** turn on "No accents".
- **The game closed:** open it again. If the mod was starting or playing its first sound, it turns that part off by itself and tells you in the window.

When you report a problem, attach `guile_coach_diag.json`, `guile_coach_trace.json` and `guile_coach_log.json` from `reframework\data`. They hold the mod's status and your recent inputs. The mod does not send anything over the internet.

## Build the zip files

With Python 3 installed:

```
python tools/build.py
```

The files are written to `dist/`.

## Contributing

Issues and pull requests are welcome, in English or Portuguese. See [CONTRIBUTING.md](CONTRIBUTING.md).

## Credits

- [praydog](https://github.com/praydog/REFramework) for REFramework
- [alphazolam](https://github.com/alphazolam/MMDK) for MMDK, which showed how to play the game's own sounds
- [WistfulHopes](https://github.com/WistfulHopes/SF6Mods), [LL5271](https://github.com/LL5271/SF6Mods) and [Wael3rd](https://github.com/Wael3rd/SF6_Tools) for public scripts that helped to understand the game's data

## Use of AI

The code, the texts and the preview images were made with an AI assistant (Claude, by Anthropic). dan_mineiro had the idea, directed the work and tested it in the game.

## License

Copyright (C) 2026 dan_mineiro. Released under the [GNU General Public License v3.0](LICENSE). You can use, change and share it, as long as your version keeps the same license and its source code available. See also [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

This is a fan project. It is not affiliated with or endorsed by Capcom. Street Fighter is a trademark of Capcom.
