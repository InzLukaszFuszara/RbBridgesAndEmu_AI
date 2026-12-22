# frozen_string_literal: true

module RbROS2Emulator
  # Named logger writing to the standard error in the format of ROS 2.
  class Logger
    # Levels and their severities.
    LEVELS = { unset: 0, debug: 10, info: 20, warn: 30, error: 40, fatal: 50 }.freeze

    @levels = {}
    @calls = {}

    class << self
      # Levels set by the name of the logger, and the state of the +_once+, +_skipfirst+ and
      # +_throttle+ methods by the place of the call.
      attr_reader :levels, :calls # :nodoc:
    end

    attr_reader :name

    def initialize(name)
      @name = name
    end

    def get_child(suffix) = Logger.new("#{name}.#{suffix}")

    def level=(level)
      raise ArgumentError, "unknown level: #{level.inspect}" unless LEVELS.key?(level)

      Logger.levels[name] = level
    end

    # The level of this logger or of the closest parent that has one.
    def effective_level
      parts = name.split('.')
      parts.size.downto(1) do |count|
        level = Logger.levels[parts.first(count).join('.')]
        return level if level && level != :unset
      end
      :info
    end

    # The methods of one level.
    (LEVELS.keys - [:unset]).each do |level|
      define_method(level) { |message| log(level, message) }
      define_method(:"#{level}_expression") { |expression, message| log(level, message) if expression }
      define_method(:"#{level}_function") { |callable, message| log(level, message) if callable.call }
      define_method(:"#{level}_once") { |message| log(level, message) if count_call == 1 }
      define_method(:"#{level}_skipfirst") { |message| log(level, message) if count_call > 1 }
      define_method(:"#{level}_throttle") do |clock, milliseconds, message|
        log(level, message) if throttle(clock, milliseconds)
      end
      define_method(:"#{level}_skipfirst_throttle") do |clock, milliseconds, message|
        log(level, message) if throttle(clock, milliseconds) && count_call > 1
      end
    end

    private

    def log(level, message)
      return if LEVELS[level] < LEVELS[effective_level]

      seconds, nanoseconds = Process.clock_gettime(Process::CLOCK_REALTIME, :nanosecond).divmod(SECOND)
      line = format('[%<level>s] [%<seconds>d.%<nanoseconds>09d] [%<name>s]: %<message>s',
                    level: level.upcase, seconds:, nanoseconds:, name:, message:)
      # Here +warn+ is a method of the logger, and Kernel.warn is silent with ruby -W0.
      $stderr.puts line # rubocop:disable Style/StderrPuts
      nil
    end

    def count_call
      key = [:count, call_site]
      Logger.calls[key] = Logger.calls.fetch(key, 0) + 1
    end

    def throttle(clock, milliseconds)
      key = [:time, call_site]
      now = clock.now.nanoseconds
      return false if Logger.calls[key]&.then { |last| now < last + (milliseconds * 1_000_000) }

      Logger.calls[key] = now
      true
    end

    # File and line of the program that calls the logger.
    def call_site
      place = caller_locations.find { |location| location.path != __FILE__ }
      "#{place.path}:#{place.lineno}"
    end
  end
end
