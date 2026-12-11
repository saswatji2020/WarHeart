# WarHeart

WarHeart is a multiplayer grand-strategy game for Roblox. Up to eight players
each lead one nation of **Varnholt**, an invented continent, through ten years
of politics, industry and war (932–942 AC). Any nation nobody picks is run by
the computer.

The whole game is Luau source, synced into Roblox Studio with
[Rojo](https://rojo.space). The map is generated from a seed: 942 hex
provinces in 188 states, with terrain, cities, resources and borders.

## Opening it in Roblox Studio

You need [Rojo](https://rojo.space/docs/v7/getting-started/installation/)
(7.x), both the command-line tool and the Studio plugin. The repository pins
its tools in `rokit.toml`, so `rokit install` fetches Rojo, Lune and selene.

**Option A: build a place file**

```sh
rojo build default.project.json -o build/WarHeart.rbxlx
```

Open `build/WarHeart.rbxlx` in Studio and press **Play**.

**Option B: live sync while you edit**

```sh
rojo serve
```

In Studio, open a new Baseplate, then in the Rojo plugin press **Connect**.
Changes to the files appear in Studio as you save them.

**Testing multiplayer in Studio:** Test tab → Clients and Servers → choose 2–3
players → Start.

**Publishing:** File → Publish to Roblox. In Game Settings, set the server
size to 8 players. The project already turns off avatar spawning
(`Players.CharacterAutoLoads = false`).

## Playing

1. **Lobby.** Pick a nation and read its description. The first player to join
   is the **host**. The host starts the campaign, controls the game speed and
   can roll a new map from a seed. Press **Tab** to reopen the lobby.
2. **Win.** An alliance (or a nation on its own) that holds **60% of all
   victory points** wins at once, as long as at least a tenth of them were
   taken in war. Otherwise the strongest bloc on 1 January 942 AC wins. A
   nation capitulates and is annexed when enemies occupy enough of its victory
   points and it runs out of will to fight.

### The nations

| Nation | Government | |
|---|---|---|
| Valdren Crown | Crown | An old western monarchy with wide farmland and a proud officer class. |
| Corvalis Republic | Republic | A wealthy southern republic of merchants and shipyards, slow to arm. |
| Ironmarch Collective | Collective | A northern workers' state built on mines and foundries. |
| Draskor Dominion | Dominion | A militarist eastern empire that dreams of uniting Varnholt by the sword. |
| Lunesse | Republic | A small southern republic, rich in trade and fearful of its neighbours. |
| Teravin Highlands | Unaligned | Hardy mountain clans guarding the passes at the heart of the continent. |
| Fennmoor Free Cities | Unaligned | A league of marsh cities that has never fielded a large army. |
| Kaltheim | Crown | A cold northern kingdom loyal to the old crowns. |

### The menus (keys 1–0)

| Key | Menu | What you do there |
|---|---|---|
| 1 | Politics | Pass laws (conscription, economy, trade), hire advisors, take decisions. Costs political capital. |
| 2 | Agenda | Your national agenda: a tree of goals that grant lasting bonuses, units, alliances or war goals. |
| 3 | Research | Fill research slots with technologies: infantry, support, artillery, armour, air, engineering and industry. |
| 4 | Diplomacy | Improve relations, guarantee, ask for military access, form or join alliances, justify war goals, declare war, intervene in others' wars. |
| 5 | Trade | Watch your steel, oil and rubber, and buy what you lack with civilian factories. |
| 6 | Construction | Spend civilian factories on new factories, refineries, infrastructure and forts. |
| 7 | Production | Assign military factories to production lines. Lines get more efficient the longer they run. |
| 8 | Recruit | Design division templates from battalions, then train divisions with manpower and equipment. |
| 9 | Army | Form armies, appoint generals and give army orders (Hold the border, Advance, Exercise). Pick a doctrine. |
| 0 | Air | Turn aircraft into wings, base them in a state, and give them missions over air zones. |

### Map controls

| Input | Action |
|---|---|
| WASD / arrow keys, middle-drag | Pan the map |
| Mouse wheel, Q / E | Zoom |
| Left click | Select a province, or a unit counter (Shift adds) |
| Left drag | Box-select your divisions |
| Right click | Move the selection there (attacks if it's enemy land) |
| Shift + right click | Add a waypoint |
| Ctrl + right click | Rail redeploy through friendly land |
| H / C / Delete ×2 | Halt / form an army / disband |
| M | Next map mode (political, terrain, diplomacy, alliances, supply, industry, resources) |
| Space, + / − | Pause, game speed (host only) |
| F | Focus the camera on the selection or capital |
| L | Event log |
| Tab / F1 / Esc | Lobby / help / close |

On touch screens, drag to pan, pinch to zoom, tap to select, and use the
**Move** button in the selection panel and then tap a destination.

### How things work

- **Political capital** accrues daily and buys laws, advisors, decisions and diplomacy.
- **Stability** and **war resolve** gate laws and affect output. War resolve rises with tension and with being attacked.
- **Manpower** comes from population times your conscription law.
- **Factories:** civilian factories build and trade; military factories produce equipment.
- **Resources:** production lines need steel, oil and rubber. A shortage slows output.
- **Supply** flows from your capital along infrastructure. Out-of-supply divisions fight badly.
- **World tension** rises with aggression. Crowns need 20% tension to justify a war and Republics 50%.
- **Combat:** each hour, divisions roll soft and hard attacks against defence or breakthrough. Organisation drops; at zero a division retreats, and if it has nowhere to go it is destroyed.
- **Combat modifiers:** terrain, forts, entrenchment, combat width, armour vs. piercing, generals, experience and air superiority all matter.
- **Armies** with *Hold* orders spread along the front and counterattack lost ground. With *Advance* they attack where the odds favour them.
- **The computer:** nations it runs build up, trade, research, form alliances, guarantee the weak and go to war when they think they can win. When an aggressor grows too strong, others may step in against it.

All balance numbers live in `src/shared/Config.luau` and the tables in
`src/shared/Data/`.

## Project layout

```
default.project.json        Rojo project
src/shared/   -> ReplicatedStorage.WarHeart
  Config.luau               tuning numbers
  Data/                     nations, technologies, equipment, battalions, laws, agendas...
  Sim/                      the simulation: map generation, economy, combat, movement,
                            supply, diplomacy, AI, commands and the network views
src/server/   -> ServerScriptService.WarHeartServer
  init.server.luau          runs the world, validates commands, streams state to clients
src/client/   -> StarterPlayerScripts.WarHeartClient
  init.client.luau          entry point
  Store, Net                client-side state and networking
  MapView, Units, Input, CameraController
  UI/                       top bar, lobby, panels, selection, notifications, overlays
tests/                      Lune scripts (run outside Roblox)
```

The server runs the simulation; clients only send commands, and every command
is checked on the server. Clients get compact updates: a one-off map, small
deltas four times a second, a summary every second and their own nation's
detail when it changes.

## Tests

The simulation is plain Luau, so it runs outside Roblox under
[Lune](https://lune-org.github.io/docs). Run these from the repository root:

```sh
lune run tests/syntax.luau              # compile every file
lune run tests/soak.luau 3650 [seed]    # ten AI-only years, prints the story
lune run tests/views.luau               # network payload sizes and safety
lune run tests/combatcal.luau           # combat calibration scenarios

rojo build default.project.json -o build/WarHeart.rbxlx
lune run tests/clientsmoke.luau build/WarHeart.rbxlx [days]
selene src                              # lint
```

`clientsmoke` loads the built place and runs the real server and client
scripts together, with Roblox services mocked. It picks a nation, opens every
menu, presses the buttons in each, tries map modes, selection, keyboard and
mouse input, then lets the campaign run and restarts it. Lune's Roblox library
checks every property name and enum it sets, so typos fail here before they
reach Studio. The `debug*.luau` scripts are diagnostics used while tuning
the balance.
