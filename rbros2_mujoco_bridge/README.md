# rbros2_mujoco_bridge

Łączy [`rb_mujoco`](https://github.com/InzLukaszFuszara/RbMuJoCo_AI) z ROS 2 (`rbros2`) lub z
[emulatorem](../rbros2_emulator/README.md). Bibliotekę wybiera zmienna `RBROS2_BACKEND=ros2` (domyślnie) lub `emulator`.

## Symulacja jako robot

```ruby
require 'rbros2_mujoco_bridge'

RbROS2.init
simulation = RbROS2MujocoBridge::SimulationNode.new('robot.xml', rate: 100, transforms: true)
RbROS2.spin(simulation.node)
```

| Nazwa | Typ | Opis |
|---|---|---|
| `/clock` | `rosgraph_msgs/msg/Clock` | czas symulacji dla węzłów z `use_sim_time` |
| `joint_states` | `sensor_msgs/msg/JointState` | przeguby obrotowe i przesuwne |
| `/tf` | `tf2_msgs/msg/TFMessage` | położenia ciał, gdy `transforms: true` |
| `sensors` | `std_msgs/msg/Float64MultiArray` | `sensordata`, gdy model ma czujniki |
| `ctrl` | `std_msgs/msg/Float64MultiArray` | odbierane sterowanie: jedna liczba na napęd |
| `~/reset`, `~/pause` | `std_srvs/srv/Trigger`, `SetBool` | usługi |

`speed: nil` oddaje sterowanie czasem programowi, który sam wywołuje `simulation.advance`.

## Wiele symulacji dla RL

```ruby
server = RbROS2MujocoBridge::EnvironmentServer.new('robot.xml', num_envs: 256, frame_skip: 5,
                                                   fields: %w[qpos qvel sensordata], noise: 0.01)
RbROS2.spin(server.node)
```

Symulacje liczą wątki MuJoCo (`mjBatch`). `fields` to nazwy tablic `MjData`, które dostaje program uczący.
Powtórzone polecenie z tym samym numerem nie wykonuje drugiego kroku, więc zgubiona wiadomość nie zmienia wyniku.

`RbROS2MujocoBridge::Conversions` zamienia dane MuJoCo na wiadomości i odwrotnie, z poprawną kolejnością kwaternionów
(MuJoCo: w, x, y, z; ROS: x, y, z, w).

Licencje: kod GPL-3.0, dokumentacja CC BY-SA 4.0.
