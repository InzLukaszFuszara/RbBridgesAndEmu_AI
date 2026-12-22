# frozen_string_literal: true

module RbROS2Emulator
  # Base class of the errors, like RbROS2::Error.
  class Error < StandardError; end

  # Raised for the parts of +rbros2+ that exist only with ROS 2.
  class UnsupportedError < Error
    def initialize(feature)
      super("#{feature} is not emulated: run the program with ROS 2 (RBROS2_BACKEND=ros2)")
    end
  end

  # Raised by the methods of Parameter for a value of another type.
  class ParameterTypeException < Error; end

  # The error classes that programs using +rbros2+ rescue.
  module Exceptions
    class NameValidationError < Error; end
    class InvalidNodeNameError < NameValidationError; end
    class InvalidNamespaceError < NameValidationError; end
    class InvalidTopicNameError < NameValidationError; end
    class InvalidServiceNameError < NameValidationError; end
    class RCLError < Error; end
    class RCLInvalidArgument < Error; end
    class InvalidParametersException < Error; end
    class InvalidParameterValueException < Error; end
    class InvalidParameterTypeException < Error; end
    class ParameterAlreadyDeclaredException < Error; end
    class ParameterNotDeclaredException < Error; end
    class ParameterImmutableException < Error; end
  end
end
