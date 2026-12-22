# frozen_string_literal: true

require 'monitor'

# Fast replacement of ROS 2 within one process, with the API of the +rbros2+ gem.
#
# Messages go straight from the publisher to the subscriptions, without a network and without a ROS 2
# installation. Programs written for +rbros2+ work after <tt>require 'rbros2_emulator/drop_in'</tt>.
#
#   RbROS2Emulator.init
#   node = RbROS2Emulator::Node.new('talker')
#   node.logger.info('Hello')
#   RbROS2Emulator.shutdown
module RbROS2Emulator
end

require_relative 'rbros2_emulator/version'
require_relative 'rbros2_emulator/exceptions'
require_relative 'rbros2_emulator/graph'
require_relative 'rbros2_emulator/time'
require_relative 'rbros2_emulator/qos'
require_relative 'rbros2_emulator/logger'
require_relative 'rbros2_emulator/context'
require_relative 'rbros2_emulator/cdr'
require_relative 'rbros2_emulator/codecs'
require_relative 'rbros2_emulator/interfaces'
require_relative 'rbros2_emulator/message'
require_relative 'rbros2_emulator/topics'
require_relative 'rbros2_emulator/services'
require_relative 'rbros2_emulator/timer'
require_relative 'rbros2_emulator/parameters'
require_relative 'rbros2_emulator/executor'
require_relative 'rbros2_emulator/node'
require_relative 'rbros2_emulator/unsupported'
