# frozen_string_literal: true

module RbROS2Emulator
  # Connection of a timer.
  class TimerLink # :nodoc:
    attr_reader :node, :clock

    def initialize(node, clock, period, autostart, &callback)
      raise ArgumentError, 'timer period cannot be negative' if period.nanoseconds.negative?

      @node = node
      @clock = clock
      @period = period.nanoseconds
      @callback = callback
      @canceled = !autostart
      @following = clock.nanoseconds + @period
    end

    attr_accessor :canceled
    alias canceled? canceled

    def priority = 0

    # Nanoseconds until the next call.
    def remaining = @following - clock.nanoseconds
    def ready? = !canceled? && !remaining.positive?

    def restart
      @following = clock.nanoseconds + @period
      @canceled = false
    end

    # Calls missed in the meantime are skipped, and the timer keeps its rhythm.
    def execute
      late = -remaining
      @following += @period
      @following += (late / @period) * @period if @period.positive? && late >= @period
      @callback.call
    end
  end

  # Timer created by Node#create_wall_timer or Node#create_timer.
  class Timer
    def initialize(link) # :nodoc:
      @link = link
    end

    def clock = @link.clock
    def steady? = clock.clock_type == :steady_time
    def ready? = @link.ready?
    def canceled? = @link.canceled?

    # Time to the next call, the maximum for a canceled timer.
    def time_until_trigger = canceled? ? Duration.max : Duration.from_nanoseconds(@link.remaining)

    def cancel
      @link.canceled = true
      nil
    end

    # Starts the period again, also after #cancel.
    def reset
      Graph.synchronize do
        @link.restart
        Graph.wake
      end
      nil
    end
  end
end
