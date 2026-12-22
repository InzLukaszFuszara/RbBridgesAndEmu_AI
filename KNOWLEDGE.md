# Zasady projektu

* Każdy program ma działać tak samo na `rbros2` i na emulatorze. Nowe zachowanie sprawdzaj testem uruchamianym na obu
  bibliotekach (`RBROS2_BACKEND`). Gdy się różnią, wzorem jest ROS 2.
* Emulator nie dodaje metod, których nie ma w `rbros2`. Brakujące API dopisuj do `unsupported.rb`; `test_parity.rb`
  porównuje listy z zainstalowanym `rbros2`.
* Emulator to czysty Ruby bez zależności. Kod wspólny dla mostów jest w `rbbridge`.
* Mosty nie zależą od `rbros2` w gemspec, bo jego instalacja wymaga ROS 2. Nie przechodź na emulator po cichu.
* Emulator działa w jednym procesie. Pamięci współdzielonej między procesami nie dodajemy (decyzja z 2026-12-22).
* Tablice przekazuj jako spakowane napisy (`MultiArray`, `Tensor#to_bytes`). Nie twórz obiektów Ruby dla liczb.
* Zmiana wiadomości w `RbBridge::Exchange` wymaga zwiększenia `PROTOCOL`.
* `Environment` to umowa z gemami RL opisana w README. Zmiana kolejności lub znaczenia wartości wymaga nowej wersji.
* `spin_once` w ROS 2 obsługuje jedną wiadomość i nie obiecuje kolejności tematów. Testy nie mogą od niej zależeć.
* Definicje w `interfaces/` pochodzą z ROS 2 Jazzy, bez komentarzy. Nie edytuj ich ręcznie.
* Wersje trzech gemów zmieniaj razem. Kolejność publikacji: `rbtorch_ai`, `rbros2_emulator`, mosty.
* Dokumentacja jest po polsku, a RDoc i komentarze w kodzie po angielsku. Testy: Minitest, każdy plik w osobnym procesie.
* Okno Humanoid-v2 (`examples/viewer`) powstaje w GTK 4, a obraz rysuje Filament (`mjrf_*`) przez Vulkan, tak jak w
  RbMuJoCo_AI. `Playback` nie zna GTK i ma testy jednostkowe.
* [VISUAL.md](VISUAL.md) opisuje test wizualny tego okna: jak robić zrzut ekranu po każdym kroku myszki i klawiatury, jak
  AI opisuje sekwencję zrzutów w kategoriach INFO, WARNING i ERROR oraz jak powinny wyglądać robot, liczby i kamera.
  Przeczytaj go przed zmianą w GUI, a po niej wykonaj `rake visual` i zaktualizuj `test/visual/REPORT.md`. ERROR
  blokuje scalenie.
