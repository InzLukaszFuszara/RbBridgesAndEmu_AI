# frozen_string_literal: true

# Plays Humanoid-v2 with random actions and prints the mean length and return of the episodes:
#
#   RBROS2_BACKEND=emulator ruby examples/run_humanoid_v2.rb
#   RBROS2_BACKEND=ros2 ruby examples/run_humanoid_v2.rb

require_relative 'humanoid_v2'

RbROS2.init
RbTorchAI.manual_seed(1)
executor = RbROS2::Executors::SingleThreadedExecutor.new
server = HumanoidV2.server(num_envs: Integer(ENV.fetch('NUM_ENVS', 64)))
executor.add_node(server.node)
environment = HumanoidV2.new(executor:)
environment.reset(seed: 1)

steps = Integer(ENV.fetch('STEPS', 200))
returns = RbTorchAI.zeros([environment.num_envs])
lengths = RbTorchAI.zeros([environment.num_envs])
finished = []
start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
steps.times do
  _, reward, _, _, info = environment.step(environment.action_space.sample(environment.num_envs))
  returns += reward
  lengths += 1
  next unless (done = info[:done])

  finished << [done.sum.item, (lengths * done).sum.item, (returns * done).sum.item]
  returns *= done.logical_not
  lengths *= done.logical_not
end
time = Process.clock_gettime(Process::CLOCK_MONOTONIC) - start

episodes, length, sum = finished.transpose.map(&:sum)
abort 'No episode has ended: increase STEPS' unless episodes
puts format('%<episodes>d episodes, mean length %<length>.1f steps, mean return %<sum>.1f',
            episodes:, length: length / episodes, sum: sum / episodes)
puts format('%<backend>s: %<speed>d steps/s', backend: RbBridge.backend, speed: steps * environment.num_envs / time)
RbROS2.shutdown
