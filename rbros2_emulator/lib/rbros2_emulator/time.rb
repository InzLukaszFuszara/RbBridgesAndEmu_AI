# frozen_string_literal: true

module RbROS2Emulator
  # Nanoseconds in a second.
  SECOND = 1_000_000_000

  # A span of time (<tt>rclcpp::Duration</tt>).
  class Duration
    include Comparable

    # The span in nanoseconds.
    attr_reader :nanoseconds

    def initialize(seconds, nanoseconds = 0)
      @nanoseconds = (Integer(seconds) * SECOND) + Integer(nanoseconds)
    end

    def self.from_nanoseconds(nanoseconds) = new(0, nanoseconds)
    def self.from_seconds(seconds) = new(0, (seconds * SECOND).to_i)
    def self.max = new(0, (2**63) - 1)
    def self.from_msg(msg) = new(msg.sec, msg.nanosec)

    def seconds = nanoseconds / SECOND.to_f
    def +(other) = Duration.from_nanoseconds(nanoseconds + other.nanoseconds)
    def -(other) = Duration.from_nanoseconds(nanoseconds - other.nanoseconds)
    def *(other) = Duration.from_nanoseconds((nanoseconds * other).to_i)
    def <=>(other) = other.is_a?(Duration) ? nanoseconds <=> other.nanoseconds : nil

    def to_msg
      sec, nanosec = nanoseconds.divmod(SECOND)
      Message.load('builtin_interfaces/msg/Duration').new(sec:, nanosec:)
    end
  end

  # A point in time of one of the clocks (<tt>rclcpp::Time</tt>).
  class Time
    include Comparable

    # Nanoseconds since the start of the clock.
    attr_reader :nanoseconds

    # +:system_time+, +:steady_time+ or +:ros_time+.
    attr_reader :clock_type

    def initialize(seconds = 0, nanoseconds = 0, clock_type = :system_time)
      @nanoseconds = (Integer(seconds) * SECOND) + Integer(nanoseconds)
      @clock_type = clock_type
      raise Error, 'cannot store a negative time point in rclcpp::Time' if @nanoseconds.negative?
    end

    def self.max(clock_type = :system_time) = new(0, (2**63) - 1, clock_type)
    def self.from_msg(msg, clock_type = :ros_time) = new(msg.sec, msg.nanosec, clock_type)

    def seconds = nanoseconds / SECOND.to_f
    def +(other) = Time.new(0, nanoseconds + other.nanoseconds, clock_type)

    # A Duration when +other+ is a Time, a Time when it is a Duration.
    def -(other)
      difference = nanoseconds - other.nanoseconds
      return Time.new(0, difference, clock_type) unless other.is_a?(Time)

      check_source(other, "can't subtract times with different time sources")
      Duration.from_nanoseconds(difference)
    end

    def <=>(other)
      return unless other.is_a?(Time)

      check_source(other, "can't compare times with different time sources")
      nanoseconds <=> other.nanoseconds
    end

    def to_msg
      sec, nanosec = nanoseconds.divmod(SECOND)
      Message.load('builtin_interfaces/msg/Time').new(sec:, nanosec:)
    end

    private

    def check_source(other, problem)
      raise Error, problem unless clock_type == other.clock_type
    end
  end

  # Source of time (<tt>rclcpp::Clock</tt>). The clock of a node whose parameter +use_sim_time+ is
  # true shows the time published on +/clock+.
  class Clock
    attr_reader :clock_type

    def initialize(clock_type = :system_time)
      @clock_type = clock_type
      @source = clock_type == :steady_time ? Process::CLOCK_MONOTONIC : Process::CLOCK_REALTIME
      @simulated = nil
    end

    def now = Time.new(0, nanoseconds, clock_type)
    def nanoseconds = @simulated || Process.clock_gettime(@source, :nanosecond) # :nodoc:
    def ros_time_is_active? = !@simulated.nil?
    def started? = nanoseconds.positive?

    # Switches to simulated time, or back to the system clock with +nil+.
    def simulated=(nanoseconds) # :nodoc:
      Graph.synchronize do
        @simulated = nanoseconds
        Graph.wake
      end
    end

    # Waits until +time+; returns whether it came before the shutdown.
    def sleep_until(time, context = nil)
      raise Error, "time's clock type does not match this clock's type" unless time.clock_type == clock_type

      sleep_to(time.nanoseconds, context || Context.global_default)
    end

    def sleep_for(duration, context = nil)
      sleep_to(nanoseconds + duration.nanoseconds, context || Context.global_default)
    end

    private

    def sleep_to(target, context)
      Graph.synchronize do
        while context.valid?
          remaining = target - nanoseconds
          return true unless remaining.positive?

          Graph.wait(ros_time_is_active? ? nil : remaining)
        end
      end
      false
    end
  end

  # Keeps a loop at a constant frequency (<tt>rclcpp::Rate</tt>).
  class Rate
    # RbROS2Emulator::Duration between two iterations.
    attr_reader :period

    # +rate+ is a frequency in hertz or the period as a Duration.
    def initialize(rate, clock = nil)
      @clock = clock || Clock.new(:system_time)
      @period = rate.is_a?(Duration) ? rate : Duration.from_seconds(1.0 / rate)
      reset
    end

    def type = @clock.clock_type

    # Starts measuring the period now.
    def reset
      @last = @clock.now
      nil
    end

    # Waits for the end of the period; returns +false+ when it has already passed.
    def sleep
      following = @last + period
      now = @clock.now
      following = now + period if now < @last
      @last += period
      return @clock.sleep_until(following) if following > now

      @last = now if now > following + period
      false
    end
  end

  # Rate measured with the steady clock.
  class WallRate < Rate
    def initialize(rate)
      super(rate, Clock.new(:steady_time))
    end
  end
end
