# frozen_string_literal: true

require_relative 'lib/rbros2_emulator/version'

Gem::Specification.new do |spec|
  spec.name = 'rbros2_emulator'
  spec.version = RbROS2Emulator::VERSION
  spec.authors = ['Łukasz Fuszara']
  spec.summary = 'Fast in-process replacement of ROS 2 with the API of the rbros2 gem'
  spec.description = <<~TEXT
    Runs programs written for the rbros2 gem without ROS 2: nodes, topics, services, parameters, timers, executors and
    162 message and 22 service types in one process, in pure Ruby. Messages have the same CDR bytes as in ROS 2, so
    simulation and learning on the emulator move to ROS 2 without changes in the program: only the RBROS2_BACKEND
    environment variable chooses the library. Actions, lifecycle nodes and components are not emulated.
  TEXT
  spec.homepage = 'https://github.com/InzLukaszFuszara/RbBridgesAndEmu_AI'
  spec.licenses = %w[GPL-3.0-only CC-BY-SA-4.0 Apache-2.0 BSD-3-Clause]
  spec.required_ruby_version = '>= 3.2'
  spec.files = Dir.chdir(__dir__) do
    Dir['lib/**/*.rb', 'interfaces/**/*', 'drop_in/**/*.rb', '*.md', 'LICENSE*',
        'NOTICE*'].select do |path|
      File.file?(path)
    end
  end
  spec.require_paths = ['lib']
  spec.metadata = {
    'source_code_uri' => "#{spec.homepage}/tree/main/rbros2_emulator",
    'changelog_uri' => "#{spec.homepage}/blob/main/CHANGELOG.md",
    'bug_tracker_uri' => "#{spec.homepage}/issues",
    'rubygems_mfa_required' => 'true'
  }
end
