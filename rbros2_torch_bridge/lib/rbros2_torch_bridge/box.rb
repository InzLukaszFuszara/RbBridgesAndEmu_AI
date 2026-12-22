# frozen_string_literal: true

module RbROS2TorchBridge
  # Set of the tensors that an environment gives or accepts, like +Box+ in Gymnasium.
  class Box
    # Shape of one element of the batch.
    attr_reader :shape

    # Tensors with the lowest and the highest values; infinite where there is no limit.
    attr_reader :low, :high

    def initialize(low, high)
      @low = low
      @high = high
      @shape = low.sizes
      @bounded = low.isfinite.all.item && high.isfinite.all.item
      @range = high - low
    end

    # A space without limits.
    def self.unbounded(shape)
      new(RbTorchAI.full(shape, -Float::INFINITY), RbTorchAI.full(shape, Float::INFINITY))
    end

    # From Arrays of numbers, where +nil+ stands for no limit.
    def self.from_limits(low, high)
      low = low.map { |value| value || -Float::INFINITY }
      high = high.map { |value| value || Float::INFINITY }
      new(*[low, high].map { |values| RbTorchAI.from_bytes(values.pack('e*'), [values.size], :float32) })
    end

    # Whether every coordinate has both limits.
    def bounded? = @bounded

    # +count+ random rows: uniform between the limits, normal in a space without limits.
    def sample(count)
      return RbTorchAI.randn([count, *shape]) unless bounded?

      (RbTorchAI.rand([count, *shape]) * @range) + low
    end

    # +tensor+ moved into the limits.
    def clip(tensor) = tensor.maximum(low.to(tensor.scalar_type)).minimum(high.to(tensor.scalar_type))
  end
end
