# frozen_string_literal: true

require 'rake/testtask'
require 'rubocop/rake_task'

GEMS = %w[rbros2_emulator rbros2_mujoco_bridge rbros2_torch_bridge].freeze
LIBRARIES = GEMS.map { |name| "#{name}/lib" }

RuboCop::RakeTask.new

GEMS.each do |name|
  desc "Test #{name}; RBROS2_BACKEND=ros2 uses ROS 2 instead of the emulator"
  task "test:#{name}" do
    # Every file works in its own process, because ROS 2 keeps its state in the process.
    FileList["#{name}/test/test_*.rb"].each do |file|
      ruby(*LIBRARIES.map { |path| "-I#{path}" }, file)
    end
  end
end

desc 'Test all gems'
task test: GEMS.map { |name| "test:#{name}" }

desc 'Use the window of Humanoid-v2 and save a screenshot after every step, see VISUAL.md'
task(:visual) { ruby 'test/visual/scenario.rb' }

desc 'Build all gems in pkg/'
task :build do
  mkdir_p 'pkg'
  GEMS.each { |name| sh "gem -C #{name} build #{name}.gemspec -o ../pkg/#{name}.gem" }
end

task default: %i[rubocop test]
