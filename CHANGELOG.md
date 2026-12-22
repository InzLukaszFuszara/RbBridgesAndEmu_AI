# Zmiany

Wszystkie trzy gemy mają wspólny numer wersji.

## Niewydane

- Przykład `examples/humanoid_v2.rb`: środowisko Humanoid-v2 z Gymnasium. Gemy się nie zmieniły.
- `examples/view_humanoid_v2.rb`: okno z robotem, nagrodami i sterowaniem symulacją oraz jego test wizualny.

## 0.1.0

Pierwsza wersja.

- `rbros2_emulator`: API `rbros2` 1.3 w jednym procesie (węzły, tematy, usługi, parametry, timery, executory), CDR zgodny
  z ROS 2 Jazzy, 162 wiadomości i 22 usługi.
- `rbros2_mujoco_bridge`: `SimulationNode`, `EnvironmentServer` z `mjBatch` i konwersje danych MuJoCo.
- `rbros2_torch_bridge`: tensory w tematach, `PolicyNode` i środowiska RL `Environment`.
- Wybór ROS 2 lub emulatora zmienną `RBROS2_BACKEND`, bez zmian w programie.

Ograniczenia: sprawdzone na Linuksie x86_64 z Ruby 3.3 i CPU. Emulator działa w jednym procesie i nie obsługuje akcji,
lifecycle ani komponentów.
