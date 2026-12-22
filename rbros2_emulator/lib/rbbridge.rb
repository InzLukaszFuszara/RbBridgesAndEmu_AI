# frozen_string_literal: true

require_relative 'rbros2_emulator'
require_relative 'rbbridge/backend'
require_relative 'rbbridge/multi_array'
require_relative 'rbbridge/exchange'

# What the bridges have in common: the choice between ROS 2 and the emulator, and the messages that
# they send to each other.
module RbBridge
end
