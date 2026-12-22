# frozen_string_literal: true

require_relative '../rbros2_emulator'

# Lets a program written for +rbros2+ use the emulator without any change:
#
#   ruby -r rbros2_emulator/drop_in program.rb
if defined?(RbROS2) && !RbROS2.equal?(RbROS2Emulator)
  raise LoadError, 'rbros2 is already loaded: require rbros2_emulator/drop_in before it'
end

# The emulator under the name of the real library.
RbROS2 = RbROS2Emulator unless defined?(RbROS2)

# From now on <tt>require 'rbros2'</tt> finds the empty file in this directory.
$LOAD_PATH.unshift(File.expand_path('../../drop_in', __dir__))
