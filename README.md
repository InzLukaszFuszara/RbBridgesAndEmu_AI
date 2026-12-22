# RbBridgesAndEmu_AI

Trzy gemy, które łączą [RbTorch_AI](https://github.com/InzLukaszFuszara/RbTorch_AI),
[RbMuJoCo_AI](https://github.com/InzLukaszFuszara/RbMuJoCo_AI) i [RbROS2_AI](https://github.com/InzLukaszFuszara/RbROS2_AI).

| Gem | Rola |
|---|---|
| [`rbros2_emulator`](rbros2_emulator/README.md) | Emulator ROS 2 w jednym procesie, z API gema `rbros2`. Czysty Ruby, bez instalacji ROS 2. |
| [`rbros2_mujoco_bridge`](rbros2_mujoco_bridge/README.md) | Most `rbros2` ↔ `rb_mujoco`: symulacja jako robot lub serwer wielu symulacji. |
| [`rbros2_torch_bridge`](rbros2_torch_bridge/README.md) | Most `rbros2` ↔ `rbtorch_ai`: tensory w tematach, sterowanie modelem, środowiska RL. |

```
rbtorch_ai ── rbros2_torch_bridge ──┬── rbros2_emulator (szybko, jeden proces)
                                    └── rbros2 (pełny ROS 2, także wiele komputerów)
rb_mujoco ─── rbros2_mujoco_bridge ─┘
```

## Zamiana emulatora na ROS 2

Program się nie zmienia. O bibliotece decyduje zmienna środowiskowa:

```sh
RBROS2_BACKEND=emulator ruby examples/train_cartpole.rb
RBROS2_BACKEND=ros2 ruby examples/train_cartpole.rb
```

Domyślny jest `ros2`. Gdy nie ma gema `rbros2`, program kończy się błędem z podpowiedzią i nigdy sam nie przechodzi na
emulator. Program napisany wprost dla `rbros2` uruchomisz na emulatorze bez zmian:

```sh
ruby -r rbros2_emulator/drop_in program.rb
```

Na obu bibliotekach działają te same testy. Osobne testy porównują bajty wszystkich 184 typów i wyniki symulacji:
trening z tym samym ziarnem daje na emulatorze i na ROS 2 identyczne liczby.

## Instalacja

Potrzebujesz Ruby >= 3.2 oraz [LibTorch](https://github.com/InzLukaszFuszara/RbTorch_AI/blob/main/BUILDING_LINUX.md)
i [MuJoCo](https://github.com/InzLukaszFuszara/RbMuJoCo_AI/blob/main/BUILDING_LINUX.md) według instrukcji ich gemów.

```sh
gem install rbros2_mujoco_bridge rbros2_torch_bridge   # instaluje też emulator
gem install rbros2                                     # tylko dla prawdziwego ROS 2, po wczytaniu setup.bash
```

`rbros2` nie jest zależnością mostów, bo jego instalacja wymaga ROS 2. Most `rbros2_torch_bridge` wymaga
`rbtorch_ai` >= 2.11.

## Uczenie ze wzmocnieniem

```ruby
require 'rbros2_mujoco_bridge'
require 'rbros2_torch_bridge'

class CartPole < RbROS2TorchBridge::Environment
  def reward(state, _action) = state['qpos'].select(1, 1).abs * -1.0
  def terminated(state) = state['qpos'].select(1, 1).abs > 0.2
end

RbROS2.init
executor = RbROS2::Executors::SingleThreadedExecutor.new
server = RbROS2MujocoBridge::EnvironmentServer.new('examples/cartpole.xml', num_envs: 64, noise: 0.05)
executor.add_node(server.node)

env = CartPole.new(executor:, max_episode_steps: 500)
observation, = env.reset(seed: 1)
observation, reward, terminated, truncated, info = env.step(env.action_space.sample(env.num_envs))
```

### Umowa dla kolejnych gemów RL

Gem z algorytmem nie musi znać ROS 2, MuJoCo ani tych mostów. Wystarczy, że przyjmie obiekt z tymi metodami:

| Metoda | Znaczenie |
|---|---|
| `num_envs` | liczba równoległych symulacji, pierwszy wymiar każdego tensora |
| `observation_space`, `action_space` | `Box` z polami `low`, `high`, `shape` oraz metodami `sample(liczba)` i `clip(tensor)` |
| `reset(seed: nil)` | `[observation, info]` |
| `step(action)` | `[observation, reward, terminated, truncated, info]` |
| `close` | odłączenie środowiska |

- Kolejność i znaczenie wartości są takie jak w środowiskach wektorowych Gymnasium.
- Zakończony epizod zaczyna się od nowa w tym samym kroku. `observation` należy już do nowego epizodu, a ostatnią
  obserwację starego zawiera `info[:final_observation]`, potrzebna do szacowania wartości przy `truncated`.
- `reward` jest tensorem `[num_envs]`, a `terminated` i `truncated` tensorami `[num_envs]` typu `bool`.
- `observation_space` można czytać po pierwszym `reset`.

Nowe zadanie to podklasa `Environment` z metodami `reward`, `terminated` i `observation`. Inny symulator lub robot
podłączysz, pisząc węzeł zgodny z [`RbBridge::Exchange`](rbros2_emulator/lib/rbbridge/exchange.rb).

## Przykłady

Uruchom je w katalogu repozytorium, po `bundle install` przez `bundle exec`:

| Plik | Opis |
|---|---|
| [train_cartpole.rb](examples/train_cartpole.rb) | trening REINFORCE w 64 symulacjach, około 20 s na CPU |
| [environment_server.rb](examples/environment_server.rb) | symulacje w osobnym procesie dla `train_cartpole.rb /mujoco_env` (tylko ROS 2) |
| [run_policy.rb](examples/run_policy.rb) | wytrenowana sieć steruje symulacją przez tematy `joint_states` i `ctrl` |
| [run_humanoid_v2.rb](examples/run_humanoid_v2.rb) | środowisko Humanoid-v2 z losowymi akcjami, średnia długość i suma nagród epizodów |
| [view_humanoid_v2.rb](examples/view_humanoid_v2.rb) | okno z robotem Humanoid-v2, nagrodami i sterowaniem symulacją |

### Humanoid-v2

[humanoid_v2.rb](examples/humanoid_v2.rb) odtwarza `Humanoid-v2` z Gymnasium 0.29.1: ten sam model, 376 obserwacji,
17 akcji, nagroda, koniec epizodu i limit 1000 kroków. `info` zawiera części nagrody pod nazwami z Gymnasium.

```ruby
require_relative 'examples/humanoid_v2'

server = HumanoidV2.server(num_envs: 64)
executor.add_node(server.node)
env = HumanoidV2.new(executor:)
```

![Okno Humanoid-v2](test/visual/screens/12_click_step.png)

Okno wymaga GTK 4, gema `gtk4` i biblioteki Filament z pakietu `mujoco-studio`, rozpakowanej do tego samego katalogu co
`mujoco-core`. Szczegóły są w [instrukcji RbMuJoCo_AI](https://github.com/InzLukaszFuszara/RbMuJoCo_AI/blob/main/BUILDING_LINUX.md).

```sh
sudo apt-get install -y libgtk-4-dev libgirepository1.0-dev mesa-vulkan-drivers
gem install gtk4                                  # w repozytorium: VIEWER=1 bundle install
export MUJOCO_FILAMENT_LIB="$(dirname "$MUJOCO_LIB")/libmujoco_filament.so"
RBROS2_BACKEND=emulator ruby examples/view_humanoid_v2.rb
```

Lewy przycisk myszki obraca kamerę, prawy ją przesuwa, a kółko przybliża. Klawisze są wypisane w oknie. Losowy robot upada
po około 0,4 s, więc wygodniej oglądać go wolniej (klawisz S). Bez karty graficznej ustaw `MUJOCO_SOFTWARE_RENDERING=1`.
Wytrenowaną sieć dodasz jako wpis w `Playback::POLICIES`.

Różnice względem oryginału, który używał starego MuJoCo przez `mujoco-py`:

- `cinert`, `cvel`, `cfrc_ext` i środek masy odpowiadają stanowi po kroku. W Gymnasium są opóźnione o ostatni etap
  całkowania, więc nagroda różni się zwykle o mniej niż 0,001, a przy uderzeniu o ziemię nawet o około 0,1.
- `cfrc_ext` jest liczone zawsze. W oryginale z MuJoCo 2.0 i nowszym były to same zera. Wymaga tego dodany do modelu
  czujnik, który nie zmienia ruchu.
- Początkowy obrót tułowia jest losowany jako obrót do 0,01 rad wokół każdej osi, a nie jako zmiana liczb kwaternionu.
  Generator liczb losowych jest inny, więc to samo ziarno daje inny początek niż w Pythonie.
- Obserwacje mają typ `float32`; `HumanoidV2.new(executor:, dtype: :float64)` daje `float64` jak w Gymnasium.

## Szybkość

Czas jednej wymiany (akcja do symulatora i stan z powrotem, 5 liczb na symulację, bez fizyki i sieci), Ruby 3.3 bez YJIT,
współdzielona maszyna w chmurze. Pomiary wahają się o kilkadziesiąt procent:

| Symulacje | Emulator | ROS 2, jeden proces | ROS 2, dwa procesy |
|---:|---:|---:|---:|
| 1 | 33 µs | 40 µs | 256 µs |
| 64 | około 130 µs | około 200 µs | 494 µs |
| 1024 | 0,8–1,1 ms | 1,0–1,2 ms | 1,4 ms |

Emulator zyskuje najwięcej przy małych wiadomościach i wobec ROS 2 w osobnych procesach. W całym treningu przewaga jest
mniejsza, bo większość czasu zajmują fizyka i sieć neuronowa: przykład `train_cartpole.rb` trwał 21 s na emulatorze i 24 s na
ROS 2 w jednym procesie. Najwięcej daje zwiększenie `num_envs`.

## Budowanie i testy

```sh
export ONLY_EMULATOR=1; bundle install && bundle exec rake test:rbros2_emulator   # sam emulator
bundle install && bundle exec rake test                                          # wszystko na emulatorze
RBROS2_BACKEND=ros2 bundle install && RBROS2_BACKEND=ros2 bundle exec rake test  # wszystko na ROS 2
VIEWER=1 bundle install && VIEWER=1 bundle exec rake visual                       # okno, zrzuty ekranu
bundle exec rake build                                                           # gemy w pkg/
```

Zasady projektu: [KNOWLEDGE.md](KNOWLEDGE.md), testy wizualne: [VISUAL.md](VISUAL.md). Historia zmian: [CHANGELOG.md](CHANGELOG.md).

## Licencja

Kod: [GNU GPL 3.0](LICENSE). Dokumentacja: [CC BY-SA 4.0](LICENSE-CC-BY-SA-4.0). Definicje wiadomości ROS 2 w
`rbros2_emulator/interfaces` mają licencje Apache 2.0 i BSD ([NOTICE](rbros2_emulator/interfaces/NOTICE)). Model
`examples/humanoid_v2.xml` pochodzi z Gymnasium i ma licencję [MIT](examples/LICENSE-MIT-gymnasium).
