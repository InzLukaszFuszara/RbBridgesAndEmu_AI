# frozen_string_literal: true

module RbROS2Emulator
  # History that keeps the +depth+ newest messages.
  KeepLast = Struct.new(:depth)

  class KeepAll
    # History without a limit.
  end

  # Quality of service (<tt>rclcpp::QoS</tt>). The emulator respects the history, the reliability and
  # the durability. It stores the remaining settings, which make no difference within one process.
  class QoS
    attr_reader :depth

    def initialize(history)
      @settings = { history: :keep_last, reliability: :reliable, durability: :volatile, liveliness: :system_default,
                    deadline: Duration.new(0), lifespan: Duration.new(0), liveliness_lease_duration: Duration.new(0) }
      set_history(history)
    end

    # Accepts a QoS or an Integer history depth.
    def self.coerce(qos) = qos.is_a?(QoS) ? qos : new(qos)

    def initialize_copy(other)
      super
      @settings = @settings.dup
    end

    # Without an argument every setting is read; with one it is changed and the QoS returned.
    %i[history reliability durability liveliness deadline lifespan liveliness_lease_duration].each do |name|
      define_method(name) do |*value|
        return @settings.fetch(name) if value.empty?

        set(name, *value)
      end
    end

    def keep_last(depth) = set_history(KeepLast.new(depth))
    def keep_all = set_history(KeepAll.new)
    def reliable = set(:reliability, :reliable)
    def best_effort = set(:reliability, :best_effort)
    def reliability_best_available = set(:reliability, :best_available)
    def durability_volatile = set(:durability, :volatile)
    def transient_local = set(:durability, :transient_local)
    def durability_best_available = set(:durability, :best_available)

    def ==(other) = other.is_a?(QoS) && [depth, settings] == [other.depth, other.settings]

    # Largest number of waiting messages, +nil+ for no limit.
    def limit = history == :keep_all ? nil : [depth, 1].max # :nodoc:

    # Whether a subscription with these settings receives messages of a publisher with +offered+.
    def accepts?(offered) # :nodoc:
      return false if reliability == :reliable && offered.reliability == :best_effort

      durability != :transient_local || offered.durability != :volatile
    end

    protected

    attr_reader :settings

    private

    def set(name, value)
      @settings[name] = value
      self
    end

    def set_history(history)
      case history
      when Integer then @depth = history
      when KeepLast then @depth = history.depth
      when KeepAll then @depth = 0
      else raise ArgumentError, "invalid QoS history: #{history.inspect}"
      end
      set(:history, history.is_a?(KeepAll) ? :keep_all : :keep_last)
    end
  end

  # Predefined profiles: name, depth and the settings that differ from the default ones.
  {
    SensorDataQoS: [5, { reliability: :best_effort }],
    ParametersQoS: [1000, {}],
    ServicesQoS: [10, {}],
    ParameterEventsQoS: [1000, {}],
    RosoutQoS: [1000, { durability: :transient_local }],
    SystemDefaultsQoS: [10, {}],
    ClockQoS: [1, { reliability: :best_effort }],
    BestAvailableQoS: [10, { reliability: :best_available, durability: :best_available, liveliness: :best_available }]
  }.each do |name, (depth, changes)|
    const_set(name, Class.new(QoS) do
      define_method(:initialize) do |history = depth|
        super(history)
        changes.each { |setting, value| set(setting, value) }
      end
    end)
  end
end
