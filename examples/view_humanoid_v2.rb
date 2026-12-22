# frozen_string_literal: true

# Shows Humanoid-v2 in a window:
#
#   RBROS2_BACKEND=emulator ruby examples/view_humanoid_v2.rb
#
# It needs the gem gtk4 and MUJOCO_FILAMENT_LIB with the path of libmujoco_filament.so. SEED chooses
# the episodes. Set MUJOCO_SOFTWARE_RENDERING=1 on a computer without a graphics card.

require_relative 'viewer/window'

RbROS2.init
seed = Integer(ENV.fetch('SEED', 1))
executor = RbROS2::Executors::SingleThreadedExecutor.new
server = HumanoidV2.server
executor.add_node(server.node)
playback = Playback.new(HumanoidV2.new(executor:), server.batch.model, seed:)
renderer = Renderer.new(ViewerWindow::WIDTH, ViewerWindow::HEIGHT, software: ENV.key?('MUJOCO_SOFTWARE_RENDERING'))

application = Gtk::Application.new('io.github.inzlukaszfuszara.humanoid_v2', :non_unique)
application.signal_connect(:activate) { |app| ViewerWindow.new(app, playback, renderer).present }
application.run
RbROS2.shutdown
