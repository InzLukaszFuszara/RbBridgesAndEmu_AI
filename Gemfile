# frozen_string_literal: true

source 'https://rubygems.org'

gemspec path: 'rbros2_emulator'

# The bridges need LibTorch and MuJoCo: ONLY_EMULATOR=1 leaves them out. A group is not enough, because
# some versions of Bundler install the gems of an excluded group.
unless ENV['ONLY_EMULATOR']
  gemspec path: 'rbros2_mujoco_bridge'
  gemspec path: 'rbros2_torch_bridge'
end

# ROS 2 is compiled during the installation: RBROS2_BACKEND=ros2 bundle install
gem 'rbros2', '~> 1.3' if ENV['RBROS2_BACKEND'] == 'ros2'

# The window of examples/view_humanoid_v2.rb: VIEWER=1 bundle install
gem 'gtk4', '~> 4.4' if ENV['VIEWER']

gem 'minitest', '~> 5.20'
gem 'rake', '~> 13.0'
gem 'rubocop', '~> 1.80', require: false
gem 'rubocop-minitest', require: false
gem 'rubocop-rake', require: false
