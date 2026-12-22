# Raport testu wizualnego

Okno `examples/view_humanoid_v2.rb`, emulator, MuJoCo 4.2.0, Filament na Vulkan (programowy sterownik lavapipe),
GTK 4.14. Zrzuty ocenił Claude 22 grudnia 2026 według zasad z [VISUAL.md](../../VISUAL.md).

Wynik ostatniego przebiegu: 25 × INFO, 0 × WARNING, 0 × ERROR.

| Krok | Czynność | Kategoria | Opis |
|---|---|---|---|
| [01](screens/01_start.png) | Start | INFO | Symulacja działa od razu. Epizod 2 skończył się w kroku 18: robot klęczy, tułów na 0,989 m, stan `fell`. `Step` jest szary. |
| [02](screens/02_click_pause.png) | Kliknięcie `Pause` | INFO | Przycisk zmienił się na `Run`, `Step` jest aktywny, stan `paused`. Przed pauzą zaczął się epizod 3. |
| [03](screens/03_click_new_episode.png) | Kliknięcie `New episode` | INFO | Epizod 4, krok 0, robot stoi prosto na 1,401 m, nagrody puste. Przerwany epizod 3 nie trafił do `Previous episode`. |
| [04](screens/04_left_drag_rotates.png) | Przeciągnięcie lewym przyciskiem w prawo | INFO | Kamera obróciła się wokół robota, który został na środku. Liczby bez zmian. |
| [05](screens/05_right_drag_moves.png) | Przeciągnięcie prawym przyciskiem w prawo | INFO | Robot przesunął się w prawo, kierunek patrzenia bez zmian. |
| [06](screens/06_wheel_up_zooms_in.png) | Kółko w górę, 5 razy | INFO | Robot jest większy. Wychodzi częściowo poza obraz, bo krok 05 przesunął widok. |
| [07](screens/07_wheel_down_zooms_out.png) | Kółko w dół, 10 razy | INFO | Robot jest mniejszy niż przed przybliżeniem. |
| [08](screens/08_click_camera_restores_view.png) | Kliknięcie `Camera` | INFO | Widok z boku jak w kroku 03, robot patrzy w prawo. |
| [09](screens/09_left_drag_shows_front.png) | Przeciągnięcie lewym przyciskiem w lewo | INFO | Kamera obróciła się w drugą stronę niż w kroku 04, cień leży po przeciwnej stronie. |
| [10](screens/10_key_c_restores_view.png) | Klawisz C | INFO | Obraz taki sam jak w kroku 08. |
| [11](screens/11_key_right_one_step.png) | Strzałka w prawo | INFO | Krok 1, czas 0,015 s. Nagroda 4,947 = −0,005 − 0,048 + 5 + 0. |
| [12](screens/12_click_step.png) | Kliknięcie `Step` | INFO | Krok 2, czas 0,030 s, suma nagród wzrosła do 9,85. |
| [13](screens/13_key_right_until_fall.png) | Strzałka w prawo, 16 razy | INFO | Krok 18, robot klęczy, tułów na 0,971 m, stan `fell`. |
| [14](screens/14_key_right_starts_next_episode.png) | Strzałka w prawo | INFO | Epizod 5, krok 1, robot znowu stoi. `Previous episode`: 18 kroków, 88,2. |
| [15](screens/15_click_actions_zero.png) | Kliknięcie `Actions` | INFO | `Actions: zero`, reszta bez zmian. |
| [16](screens/16_key_r_new_episode.png) | Klawisz R | INFO | Epizod 6, krok 0, robot stoi, wybór akcji pozostał. |
| [17](screens/17_key_right_30_steps_without_force.png) | Strzałka w prawo, 30 razy | INFO | Krok 30, czas 0,450 s. Ręce opadły, kolana się ugięły, tułów na 1,206 m, `Control cost` 0. |
| [18](screens/18_click_speed_half.png) | Kliknięcie `Speed` | INFO | `Speed: 0.5×`, reszta bez zmian. |
| [19](screens/19_key_s_speed_quarter.png) | Klawisz S | INFO | `Speed: 0.25×`, reszta bez zmian. |
| [20](screens/20_key_a_actions_random.png) | Klawisz A | INFO | `Actions: random`, reszta bez zmian. |
| [21](screens/21_key_space_runs.png) | Spacja | INFO | Symulacja ruszyła i robot upadł w kroku 42. Przycisk `Pause`, `Step` szary. |
| [22](screens/22_click_step_is_ignored_while_running.png) | Kliknięcie szarego `Step` | INFO | Symulacja działa dalej, zaczął się epizod 7. Przycisk nie zareagował. |
| [23](screens/23_key_space_pauses.png) | Spacja | INFO | Przycisk `Run`, `Step` aktywny. Epizod skończył się przed pauzą, dlatego stan to `fell`. |
| [24](screens/24_key_x_is_ignored.png) | Klawisz X, bez przypisanej funkcji | INFO | Obraz i liczby takie same jak w kroku 23, więc symulacja stoi. |
| [25](screens/25_key_escape_closes.png) | Escape | INFO | Zrzut całego ekranu: okno się zamknęło. |

## Znalezione i poprawione we wcześniejszych przebiegach

| Kategoria | Co było widać | Poprawka |
|---|---|---|
| ERROR | Puste okno bez robota i liczb, żaden krok nie miał skutku. Rysowanie trwało dłużej niż klatka i GTK nie zdążyło pokazać obrazu. | Rysowanie ma niższy priorytet niż odświeżanie okna, a symulacja liczy rzeczywisty czas. |
| WARNING | Szerokość okna zmieniała się razem z napisem na przycisku. | Szerszy panel, okno ma stałe 1044 × 540 punktów. |
| WARNING | Koszty równe zero jako `-0.000`. | Zero bez znaku. |
| WARNING | Podłoga kończyła się przed horyzontem, a niebo było szare. | Podłoga sięga horyzontu, niebo jest niebieskie. |
| WARNING | Krok „do upadku” kończył się w następnym epizodzie, a jego przebieg był za każdym razem inny. | Ziarno epizodu wybiera też losowe akcje, scenariusz zna długość epizodu. |
