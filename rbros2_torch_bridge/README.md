# rbros2_torch_bridge

Łączy [`rbtorch_ai`](https://github.com/InzLukaszFuszara/RbTorch_AI) (>= 2.11) z ROS 2 (`rbros2`) lub z
[emulatorem](../rbros2_emulator/README.md). Bibliotekę wybiera zmienna `RBROS2_BACKEND=ros2` (domyślnie) lub `emulator`.

## Tensory w tematach

```ruby
require 'rbros2_torch_bridge'

RbROS2.init
node = RbROS2::Node.new('tensors')
publisher = RbROS2TorchBridge::TensorPublisher.new(node, 'features')
subscription = RbROS2TorchBridge::TensorSubscription.new(node, 'features') { |tensor| p tensor.sizes }
publisher.publish(RbTorchAI.ones([2, 3]))
RbROS2.spin_some(node)
```

Tensory podróżują jako `std_msgs/msg/*MultiArray`, więc odczyta je każdy program ROS 2. Typ `:float16` i inne bez
odpowiednika w ROS 2 trzeba najpierw zamienić. `Conversions` zamienia też `JointState` i `Image` na tensory.

## Sterowanie modelem

```ruby
policy = RbROS2TorchBridge::PolicyNode.new(model, observation: 'joint_states', action: 'ctrl') do |state|
  RbROS2TorchBridge::Conversions.joint_state_to_tensor(state, joints: %w[slider hinge])
end
RbROS2.spin(policy.node)
```

## Środowiska RL

`RbROS2TorchBridge::Environment` steruje wieloma symulacjami naraz i ma metody środowisk wektorowych Gymnasium.
Opis i umowa dla gemów z algorytmami: [README repozytorium](https://github.com/InzLukaszFuszara/RbBridgesAndEmu_AI#uczenie-ze-wzmocnieniem).

- Z `executor:` środowisko obsługuje także serwer w tym samym procesie. Bez niego serwer musi działać osobno.
- `device:` przenosi obserwacje na urządzenie. Akcje wracają przez CPU, bo ROS 2 przesyła dane z pamięci procesora.
- `timeout:` (10 s) zgłasza `TimeoutError`, gdy symulacja nie odpowiada.

Licencje: kod GPL-3.0, dokumentacja CC BY-SA 4.0.
