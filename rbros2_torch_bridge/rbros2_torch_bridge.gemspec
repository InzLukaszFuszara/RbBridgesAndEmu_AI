# frozen_string_literal: true

require_relative 'lib/rbros2_torch_bridge/version'

Gem::Specification.new do |spec|
  spec.name = 'rbros2_torch_bridge'
  spec.version = RbROS2TorchBridge::VERSION
  spec.authors = ['Łukasz Fuszara']
  spec.summary = 'LibTorch tensors, policies and RL environments on ROS 2, for the rbtorch_ai and rbros2 gems'
  spec.description = <<~TEXT
    ROS 2 messages as tensors of rbtorch_ai, topics with tensors, a node that controls a robot with a neural network and
    vector environments for reinforcement learning in the style of Gymnasium. Works with ROS 2 (the rbros2 gem) or
    without it (the rbros2_emulator gem) without changes in the program.
  TEXT
  spec.homepage = 'https://github.com/InzLukaszFuszara/RbBridgesAndEmu_AI'
  spec.licenses = %w[GPL-3.0-only CC-BY-SA-4.0]
  spec.required_ruby_version = '>= 3.2'
  spec.files = Dir.chdir(__dir__) do
    Dir['lib/**/*.rb', '*.md', 'LICENSE*', 'NOTICE*'].select do |path|
      File.file?(path)
    end
  end
  spec.add_dependency 'rbros2_emulator', '~> 0.1.0'
  spec.add_dependency 'rbtorch_ai', '~> 2.11'
  spec.metadata = {
    'source_code_uri' => "#{spec.homepage}/tree/main/rbros2_torch_bridge",
    'changelog_uri' => "#{spec.homepage}/blob/main/CHANGELOG.md",
    'bug_tracker_uri' => "#{spec.homepage}/issues",
    'rubygems_mfa_required' => 'true'
  }
end
