# frozen_string_literal: true

module RbROS2TorchBridge
  # Counts the steps of many episodes and says which ones have reached the limit. The flags are bytes,
  # 0 or 1, because operations on small tensors take longer than all of this.
  class EpisodeCounter # :nodoc:
    # +limit+ is the largest number of steps, +nil+ for episodes without an end.
    def initialize(size, limit)
      @limit = limit
      @none = ("\0" * size).b.freeze
      @step = 0
      @starts = Array.new(size, 0)
      @oldest = 0
    end

    # Counts one step of every episode; returns the flags of those that have to end.
    def step
      @step += 1
      return @none if @limit.nil? || @step - @oldest < @limit

      @starts.map { |start| @step - start >= @limit ? 1 : 0 }.pack('C*')
    end

    # Starts to count the episodes with the flag 1 from zero.
    def restart(flags)
      flags.each_byte.with_index { |flag, index| @starts[index] = @step if flag == 1 }
      @oldest = @starts.min
    end
  end
end
