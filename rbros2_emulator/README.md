# rbros2_emulator

Zastępuje gem [`rbros2`](https://github.com/InzLukaszFuszara/RbROS2_AI) w jednym procesie, bez instalacji ROS 2.
Moduł `RbROS2Emulator` ma te same klasy i metody co `RbROS2`, a wiadomości te same bajty CDR.

```ruby
require 'rbros2_emulator/drop_in' # RbROS2 to teraz emulator

RbROS2.init
node = RbROS2::Node.new('demo')
node.create_subscription('std_msgs/msg/String', 'chatter', 10) { |message| puts message.data }
publisher = node.create_publisher('std_msgs/msg/String', 'chatter', 10)
publisher.publish(publisher.message_type.new(data: 'hej'))
RbROS2.spin_some(node)
RbROS2.shutdown
```

Zamiast `require` w programie możesz użyć `ruby -r rbros2_emulator/drop_in program.rb`.

## Co działa

- węzły, przestrzenie nazw, tematy (także generyczne), usługi, zegary i timery, parametry z callbackami,
- QoS: głębokość historii, `reliable`/`best_effort` i `transient_local`,
- `use_sim_time` i temat `/clock`,
- executory jedno- i wielowątkowe oraz `EventsExecutor`; callbacki zawsze wykonują się po kolei,
- 162 typy wiadomości i 22 usługi z pakietów `std_msgs`, `geometry_msgs`, `sensor_msgs`, `nav_msgs`, `tf2_msgs` i innych.

Własne typy wczytasz ze źródłowego katalogu w `RBROS2_EMULATOR_INTERFACES` (`pakiet/msg/Nazwa.msg`), z aktywnego
środowiska ROS 2 albo przez `RbROS2Emulator::Interfaces.define`.

## Czego nie ma

- Akcji, węzłów lifecycle, komponentów, wait setów, zdalnego API parametrów i nazw interfejsów węzła. Ich użycie zgłasza
  `RbROS2Emulator::UnsupportedError`. Pełna lista: [unsupported.rb](lib/rbros2_emulator/unsupported.rb).
- Łączności z innymi procesami i narzędziami `ros2`.
- Opóźnień i gubienia wiadomości przez sieć. ROS 2 nie obiecuje też kolejności, w jakiej executor wybiera gotowe
  tematy, więc program, który od niej zależy, może działać tylko na emulatorze.

Gem zawiera też moduł `RbBridge`, wspólny dla mostów: wybór biblioteki i pakowanie tablic bez tworzenia liczb Ruby.

Licencje: kod GPL-3.0, dokumentacja CC BY-SA 4.0, definicje wiadomości Apache 2.0 i BSD (`interfaces/NOTICE`).
