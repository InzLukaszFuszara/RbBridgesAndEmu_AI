# frozen_string_literal: true

module RbBridge
  # Environment variable that chooses the library behind RbROS2: +ros2+ (the default) or +emulator+.
  BACKEND_VARIABLE = 'RBROS2_BACKEND'

  # Libraries by the name of the backend.
  BACKENDS = { 'ros2' => 'rbros2', 'emulator' => 'rbros2_emulator/drop_in' }.freeze

  module_function

  # Loads RbROS2, unless the program has already done it, and returns the name of the backend in use.
  #
  # ROS 2 is never replaced silently: without it the program stops and learns about the emulator.
  def load_backend(name = ENV.fetch(BACKEND_VARIABLE, 'ros2'))
    unless defined?(::RbROS2)
      library = BACKENDS.fetch(name) do
        raise ArgumentError, "#{BACKEND_VARIABLE} has to be #{BACKENDS.keys.join(' or ')}, not #{name}"
      end
      load_library(library)
    end
    backend
  end

  # +ros2+ or +emulator+.
  def backend = ::RbROS2.equal?(RbROS2Emulator) ? 'emulator' : 'ros2'

  def load_library(library)
    require library
  rescue LoadError => e
    raise unless e.path == library

    raise LoadError, "#{library} is not installed; set #{BACKEND_VARIABLE}=emulator to work without ROS 2"
  end
  private_class_method :load_library
end
