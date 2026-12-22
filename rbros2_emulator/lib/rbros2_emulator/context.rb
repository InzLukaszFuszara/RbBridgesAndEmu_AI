# frozen_string_literal: true

module RbROS2Emulator
  # Lifetime of the emulated ROS 2 (<tt>rclcpp::Context</tt>).
  class Context
    attr_reader :shutdown_reason

    # The context that RbROS2Emulator.init starts.
    def self.global_default = @global_default ||= new

    def initialize
      @valid = false
      @callbacks = []
      @shutdown_reason = ''
    end

    def init(_argv = [], _init_options = nil)
      raise Error, 'context is already initialized' if valid?

      @valid = true
      @shutdown_reason = ''
      nil
    end

    def valid? = @valid

    # Calls the block during the shutdown.
    def on_shutdown(&callback)
      raise ArgumentError, 'block required' unless callback

      @callbacks << callback
      callback
    end
    alias add_on_shutdown_callback on_shutdown

    # Ends all spinning and disconnects the nodes; returns +false+ when nothing was running.
    def shutdown(reason)
      return false unless valid?

      Graph.synchronize do
        @valid = false
        @shutdown_reason = reason
        Graph.disconnect(self)
        Graph.wake
      end
      @callbacks.each(&:call)
      true
    end
  end

  # Reason reported when RbROS2Emulator.shutdown gets none.
  DEFAULT_SHUTDOWN_REASON = 'user called rclcpp::shutdown()'

  class << self
    # Starts the emulator. The options and the ROS arguments have no effect.
    def init(argv = [], init_options: nil, signal_handler_options: :all) # rubocop:disable Lint/UnusedMethodArgument
      warn_about_arguments(argv)
      Context.global_default.init
    end

    # Like #init; returns +argv+ without the ROS arguments.
    def init_and_remove_ros_arguments(argv, init_options: nil)
      init(argv, init_options:)
      remove_ros_arguments(argv)
    end

    # Removes everything between <tt>--ros-args</tt> and <tt>--</tt>.
    def remove_ros_arguments(argv)
      kept = []
      ros = false
      argv.each do |argument|
        if ros
          ros = argument != '--'
        elsif argument == '--ros-args'
          ros = true
        else
          kept << argument
        end
      end
      kept
    end

    def shutdown(context = nil, reason = DEFAULT_SHUTDOWN_REASON)
      (context || Context.global_default).shutdown(reason)
    end

    def ok?(context = nil) = (context || Context.global_default).valid?

    # Sleeps on the steady clock; returns +false+ when a shutdown ended it.
    def sleep_for(duration, context = nil) = Clock.new(:steady_time).sleep_for(duration, context)

    def on_shutdown(context = nil, &) = (context || Context.global_default).on_shutdown(&)
    def get_logger(name) = Logger.new(name)

    private

    def warn_about_arguments(argv)
      return unless argv.include?('--ros-args')

      get_logger('rbros2_emulator').warn('ROS arguments are ignored: names, parameters and log levels do not change')
    end
  end
end
