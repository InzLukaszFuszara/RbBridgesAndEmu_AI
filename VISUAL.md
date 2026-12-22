# VISUAL

Zasady testowania wizualnego okna Humanoid-v2 (`examples/view_humanoid_v2.rb`).

## Przebieg

1. `rake visual` otwiera okno na osobnym ekranie Xvfb i wykonuje scenariusz z `test/visual/scenario.rb`.
2. Jeden krok to jedna czynność myszki lub klawiatury: kliknięcie, przeciągnięcie, obrót kółka albo klawisz, także
   naciśnięty kilka razy.
3. Po każdym kroku powstaje zrzut `test/visual/screens/NN_nazwa_kroku.png`. Numer podaje kolejność.
4. AI ogląda zrzuty po kolei i porównuje każdy z poprzednim: robota, kamerę, przyciski i liczby w panelu.
5. AI zapisuje opis w `test/visual/REPORT.md`: krok, czynność, kategoria, co widać. Gdy widać coś innego niż
   powinno, opis podaje też oczekiwany wynik.

Potrzebne programy: `Xvfb`, `openbox`, `xdotool`, ImageMagick, GTK 4, gem `gtk4` i sterownik Vulkan (wystarczy
programowy lavapipe). Zmienne `MUJOCO_LIB` i `MUJOCO_FILAMENT_LIB` wskazują biblioteki MuJoCo. Komunikaty okna są
w `tmp/viewer.log`.

## Kategorie

| Kategoria | Kiedy | Przykłady dla Humanoid | Co dalej |
|---|---|---|---|
| INFO | Obraz i liczby zgadzają się z oczekiwanym skutkiem kroku | Strzałka w prawo: `Step` rośnie o 1, a `Time` o 0,015 s | Nic |
| WARNING | Krok działa, ale obraz ma wadę | Czarne cienie, widoczny koniec podłogi, `-0.000`, skacząca szerokość panelu | Opisać i poprawić lub zaplanować poprawkę |
| ERROR | Brak skutku, zły skutek, pusty obraz, awaria | Robot bez kończyny, `running` przy tułowiu poniżej 1 m, kamera gubi robota | Poprawić przed scaleniem i powtórzyć scenariusz |

## Na co patrzeć

### Robot

- Widać całe ciało: głowa, tułów z trzech walców, biodra, dwa ramiona z przedramionami i dłońmi, dwie nogi ze stopami.
- Części ciała są połączone tak jak w modelu. Szpary między walcami tułowia widoczne z przodu są w modelu Gymnasium.
- Stopy stoją na podłodze i nie są w niej zanurzone, a cień styka się ze stopami.
- Na początku epizodu robot stoi prosto z ugiętymi rękami, a `Torso height` ma 1,39–1,41 m.
- Przy zerowych akcjach ręce opadają, a kolana się uginają. Przy losowych robot upada zwykle po 15–45 krokach.

### Liczby

- `Time` = `Step` × 0,015 s.
- `Reward` = `Velocity reward` + `Control cost` + `Alive bonus` + `Impact cost`, z dokładnością do zaokrągleń.
- `Alive bonus` ma zawsze 5, a koszty nigdy nie są dodatnie. Przy zerowych akcjach `Control cost` ma 0.
- Stan `fell` pojawia się dokładnie wtedy, gdy `Torso height` jest poza zakresem 1,0–2,0 m.
- Po upadku zostaje ostatnia poza. Następny krok zaczyna nowy epizod, a wynik starego trafia do `Previous episode`.
- Przerwany przyciskiem epizod nie trafia do `Previous episode`.

### Kamera i okno

- Kamera jedzie za tułowiem, więc bez przesuwania widoku robot jest na środku obrazu.
- Podłoga sięga horyzontu, a jej pola pokazują ruch kamery. Pole ma 1 m.
- `Camera` i klawisz C przywracają widok z boku: robot patrzy w prawo, czyli w kierunku nagradzanego biegu.
- Przycisk `Pause` lub `Run`, akcje i szybkość pasują do stanu, a `Step` jest szary, gdy symulacja działa.
- Tekst jest czytelny, mieści się w panelu, a okno ma stały rozmiar.

## Zasady

- Nowa czynność w oknie dostaje nowy krok w scenariuszu.
- Scenariusz sprawdza też czynności, które nie powinny mieć skutku: nieznany klawisz i `Step` w czasie symulacji.
- Kroki dotyczące kamery wykonuje się w czasie pauzy, bo wtedy każda różnica pochodzi od kamery.
- Upadek sprawdza się w czasie pauzy, krok po kroku. `SEED=1` i przycisk `New episode` dają zawsze ten sam epizod.
  Po zmianie modelu lub nagrody trzeba sprawdzić stałą `FALL` w scenariuszu.
- Kroki, w których symulacja działa, zależą od szybkości komputera. Ocenia się w nich zmianę, a nie konkretne liczby.
- Po każdej zmianie wyglądu lub obsługi okna powtarza się cały scenariusz. Zrzuty i raport zapisuje się
  w repozytorium razem z tą zmianą.
- Obliczenia, które nie potrzebują okna, sprawdza `rbros2_torch_bridge/test/test_playback.rb`.
