# frozen_string_literal: true

require_relative 'lib/rbros2_mujoco_bridge/version'

Gem::Specification.new do |spec|
  spec.name = 'rbros2_mujoco_bridge'
  spec.version = RbROS2MujocoBridge::VERSION
  spec.authors = ['Łukasz Fuszara']
  spec.summary = 'MuJoCo simulations as ROS 2 nodes, for the rb_mujoco and rbros2 gems'
  spec.description = <<~TEXT
    A MuJoCo model as a robot with joint states, transforms, sensors, controls and the simulated clock, and a server
    that runs many simulations at once for reinforcement learning. Works with ROS 2 (the rbros2 gem) or without it
    (the rbros2_emulator gem) without changes in the program.
  TEXT
  spec.homepage = 'https://github.com/InzLukaszFuszara/RbBridgesAndEmu_AI'
  spec.licenses = %w[GPL-3.0-only CC-BY-SA-4.0]
  spec.required_ruby_version = '>= 3.2'
  spec.files = Dir.chdir(__dir__) do
    Dir['lib/**/*.rb', '*.md', 'LICENSE*', 'NOTICE*'].select do |path|
      File.file?(path)
    end
  end
  spec.add_dependency 'rb_mujoco', '~> 1.0'
  spec.add_dependency 'rbros2_emulator', '~> 0.1.0'
  spec.metadata = {
    'source_code_uri' => "#{spec.homepage}/tree/main/rbros2_mujoco_bridge",
    'changelog_uri' => "#{spec.homepage}/blob/main/CHANGELOG.md",
    'bug_tracker_uri' => "#{spec.homepage}/issues",
    'rubygems_mfa_required' => 'true'
  }
end
