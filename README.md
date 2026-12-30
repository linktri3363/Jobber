> [!CAUTION]
> # 🛑 DO NOT CONTACT ME IN GAME ABOUT THIRD-PARTY CONTENT OR ADD-ONS 🛑
> **This means no tells, no party chat, no linkshell chat. Do not bring it up in game at all.**

# Jobber

Windower 4 addon for FFXI multiboxers: save job profiles for your whole squad and change every character's main/sub job with one click. Works in your Mog House, Mog Garden, or near a Nomad Moogle.

- **Profiles** hold a main and sub job for each character. Make as many as you want.
- **One click** (or one command, from any character) loads a profile on everyone.
- **A status for each character** shows who changed, who didn't, and why.
- **Retry** tries again on only the characters that didn't change.
- Every change is **checked**: Jobber waits until the game shows the new job before it moves on.

By Linktri @ Asura.

## Install

1. Put the `Jobber` folder in `Windower\addons\`.
2. Type `//lua load jobber` on **every** character.
3. To load it every time, add `lua load jobber` to the end of `Windower\scripts\init.txt`.

All your characters must be on the **same PC**, using the same Windower folder.

## Where it works

Each character checks its own spot. It must be one of these:

- inside a Mog House
- inside your Mog Garden
- within 6 yalms of a Nomad Moogle in Selbina, Mhaura, Rabao, Kazham, Norg, Tavnazian Safehold or Nashmau

(The Nomad Moogle in Ru'Lude Gardens doesn't change jobs.)

A character that is too far away is skipped. The others still change.

## Make your first profile

1. Click the gold **Jobs** button, or type `//jobber`. Every character with Jobber loaded is listed.
2. Click **New**, type a name, and press Enter.
3. Click a **Main** or **Sub** box, then click a job. Or click **Use Current Jobs** to copy what everyone is right now.
4. Click **Load Profile**.

Changes are saved right away, and all your characters share the same profiles.

| To do this | Do this |
|---|---|
| Leave a job alone | Right-click its box, or pick **Keep** |
| Trade main and sub | Pick the sub's job as the main: the two trade places |
| Change profile | `<` and `>`, or scroll over the profile name |
| Rename a profile | Click its name |
| Delete a profile | Click **Delete** twice |
| See more characters | Scroll over the list |

A job in **green** is the one that character already has. A dim job in the picker isn't unlocked.

## Commands

| Command | What it does |
|---|---|
| `//jobber` | Open or close the window |
| `//jobber load <profile>` | Change everyone's jobs (`//jobber <profile>` works too) |
| `//jobber retry` | Try again on the characters that didn't change |
| `//jobber stop` | Stop changing jobs on every character |
| `//jobber save <name>` | Save everyone's jobs right now as a profile |
| `//jobber list` | List your profiles |
| `//jobber forget <character>` | Remove a character you no longer use |
| `//jobber button` | Show or hide the Jobs button (`button reset` moves it back) |
| `//jobber help` | Show the commands |

`//jb` works too.

## If a character doesn't change

| Status | What to do |
|---|---|
| not responding | Log that character in and load Jobber on it |
| too far from moogle | Move within 6 yalms, then click **Retry** |
| no moogle here | Go to a Mog House, Mog Garden or one of the towns above |
| talking to an NPC | Close the menu, then click **Retry** |
| ... not unlocked | That character doesn't have the job |
| ... didn't change | The game didn't accept it. Click **Retry** |

## Your files

Everything is in the `data` folder. It isn't in the repo, so updates never touch it.

- `profiles.txt`: your profiles
- `char_<Name>.txt`: one per character (its jobs and window settings)

## Tests

`pip install lupa`, then from this folder:

```
python tests/run.py tests/test_core.lua
python tests/run.py tests/test_squad.lua
```

`test_squad.lua` runs six pretend characters at once.

## Thanks

The moogle and job change packets were worked out from Windower's JobChange addon, by Sammeh and Akaden.

## License

MIT (see `LICENSE`).
