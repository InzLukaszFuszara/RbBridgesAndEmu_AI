# frozen_string_literal: true

module RbROS2Emulator
  # Named value of a node (<tt>rclcpp::Parameter</tt>).
  class Parameter
    TYPES = { Integer => :integer, Float => :double, String => :string, TrueClass => :bool, FalseClass => :bool }.freeze

    attr_reader :name, :value, :type

    def initialize(name, value = nil)
      @name = String.new(name)
      @value = value.is_a?(Array) || value.is_a?(String) ? value.dup : value
      @type = type_of(value)
    end

    # The value, when the parameter has the type in the name of the method.
    { as_bool: :bool, as_int: :integer, as_double: :double, as_string: :string, as_byte_array: :byte_array,
      as_bool_array: :bool_array, as_integer_array: :integer_array, as_double_array: :double_array,
      as_string_array: :string_array }.each do |name, expected|
      define_method(name) do
        return value if type == expected

        raise ParameterTypeException, "expected [#{expected}] got [#{type_name}]"
      end
    end

    # Name of the type, as in <tt>ros2 param</tt>.
    def type_name = type == :not_set ? 'not set' : type.to_s

    def value_to_string
      case value
      when Float then format('%.6f', value)
      # rclcpp writes the elements of an array with the short format of C++ streams.
      when Array then "[#{value.map { |item| item.is_a?(Float) ? format('%g', item) : item }.join(', ')}]"
      else value.nil? ? 'not set' : value.to_s
      end
    end

    def to_s = %({"name": "#{name}", "type": "#{type_name}", "value": "#{value_to_string}"})
    def ==(other) = other.is_a?(Parameter) && [name, type, value] == [other.name, other.type, other.value]

    private

    def type_of(value)
      return :not_set if value.nil?
      return array_type(value) if value.is_a?(Array)
      return :byte_array if value.is_a?(String) && value.encoding == Encoding::BINARY && !value.ascii_only?

      TYPES.fetch(value.class) { raise TypeError, "unsupported parameter type: #{value.class}" }
    end

    def array_type(values)
      types = values.map { |value| type_of(value) }.uniq
      types = [:double] if types.sort == %i[double integer]
      raise TypeError, 'the type of the array elements is ambiguous' unless types.size == 1

      :"#{types.first}_array"
    end
  end

  # Handles of the callbacks. A callback works as long as the program keeps its handle.
  class PreSetParametersCallbackHandle < Struct.new(:callback); end # rubocop:disable Style/StructInheritance
  class OnSetParametersCallbackHandle < Struct.new(:callback); end # rubocop:disable Style/StructInheritance
  class PostSetParametersCallbackHandle < Struct.new(:callback); end # rubocop:disable Style/StructInheritance

  # Parameters of one node.
  class ParameterStore # :nodoc:
    Entry = Struct.new(:parameter, :descriptor)

    attr_reader :callbacks

    def initialize(overrides, allow_undeclared)
      @overrides = overrides.to_h { |parameter| [parameter.name, parameter] }
      @allow_undeclared = allow_undeclared
      @entries = {}
      @callbacks = { pre: [], on: [], post: [] }
    end

    def declare(name, value, descriptor, ignore_override)
      if @entries.key?(name)
        raise Exceptions::ParameterAlreadyDeclaredException, "parameter '#{name}' has already been declared"
      end

      parameter = Parameter.new(name, value)
      parameter = @overrides[name] if @overrides.key?(name) && !ignore_override
      check_declaration(parameter, descriptor)
      @entries[name] = Entry.new(parameter, descriptor)
      parameter.value
    end

    def undeclare(name)
      entry = fetch(name)
      if entry.descriptor.read_only
        raise Exceptions::ParameterImmutableException, "cannot undeclare parameter '#{name}' because it is read-only"
      end
      unless entry.descriptor.dynamic_typing
        raise Exceptions::InvalidParameterTypeException,
              "parameter '#{name}' has invalid type: cannot undeclare a statically typed parameter"
      end

      @entries.delete(name)
      nil
    end

    def key?(name) = @entries.key?(name)
    def names = @entries.keys.sort
    def descriptor(name) = fetch(name).descriptor

    def get(name)
      return Parameter.new(name) if @allow_undeclared && !key?(name)

      fetch(name).parameter
    end

    # Sets all parameters or none; returns the values of a SetParametersResult.
    def set(parameters)
      parameters = parameters.dup
      each_callback(:pre) { |callback| callback.call(parameters) }
      problem = parameters.filter_map { |parameter| problem(parameter) }.first || refusal(parameters)
      return { successful: false, reason: problem } if problem

      parameters.each { |parameter| store(parameter) }
      each_callback(:post) { |callback| callback.call(parameters) }
      { successful: true, reason: '' }
    end

    private

    def fetch(name)
      @entries[String.new(name)] or raise Exceptions::ParameterNotDeclaredException, name
    end

    def store(parameter)
      entry = @entries[parameter.name] ||= Entry.new(nil, ParameterStore.descriptor)
      entry.parameter = parameter
    end

    def each_callback(kind, &) = callbacks[kind].reverse.each(&)

    # Reason given by a callback that rejects the change.
    def refusal(parameters)
      each_callback(:on) do |callback|
        result = callback.call(parameters).to_h
        return result[:reason].to_s unless result[:successful]
      end
      nil
    end

    def check_declaration(parameter, descriptor)
      if parameter.type == :not_set && !descriptor.dynamic_typing
        raise Exceptions::InvalidParameterTypeException,
              "parameter '#{parameter.name}' has invalid type: cannot declare a statically typed parameter with an " \
              'uninitialized value'
      end
      problem = range_problem(parameter, descriptor) || refusal([parameter])
      return unless problem

      raise Exceptions::InvalidParameterValueException,
            "parameter '#{parameter.name}' could not be set: #{problem}"
    end

    def problem(parameter)
      name = parameter.name
      entry = @entries[name]
      return undeclared_problem(name) unless entry
      return "parameter '#{name}' cannot be set because it is read-only" if entry.descriptor.read_only

      type_problem(parameter, entry) || range_problem(parameter, entry.descriptor)
    end

    def undeclared_problem(name)
      return if @allow_undeclared

      raise Exceptions::ParameterNotDeclaredException, "parameter '#{name}' cannot be set because it was not declared"
    end

    def type_problem(parameter, entry)
      type = entry.parameter.type
      return if entry.descriptor.dynamic_typing || type == parameter.type

      "Wrong parameter type, parameter {#{parameter.name}} is of type {#{type}}, setting it to " \
        "{#{parameter.type_name}} is not allowed."
    end

    def range_problem(parameter, descriptor)
      kind = { integer: 'integer', double: 'floating point' }[parameter.type] or return
      ranges = parameter.type == :integer ? descriptor.integer_range : descriptor.floating_point_range
      range = ranges.first
      return if range.nil? || within?(parameter.value, range)

      "Parameter {#{parameter.name}} doesn't comply with #{kind} range."
    end

    def within?(value, range)
      return true if [range.from_value, range.to_value].include?(value)
      return false unless value.between?(range.from_value, range.to_value)
      return true if range.step.zero?

      steps = (value - range.from_value) / range.step.to_f
      (steps - steps.round).abs < 1e-9
    end

    class << self
      def descriptor(values = {}) = Message.load('rcl_interfaces/msg/ParameterDescriptor').coerce(values || {})
    end
  end

  # Methods of a node that work on its parameters.
  module NodeParameters
    # Declares a parameter and returns its value: the default or the one from the NodeOptions.
    def declare_parameter(name, default_value = nil, descriptor: nil, ignore_override: false)
      parameters.declare(name, default_value, ParameterStore.descriptor(descriptor), ignore_override)
    end

    # Declares +parameters+ (Hash of names and default values) with +namespace+ before the names.
    def declare_parameters(namespace, parameters, ignore_overrides: false)
      parameters.map do |name, value|
        value, descriptor = value if value.is_a?(Array) && value.size == 2 && descriptor?(value.last)
        full_name = namespace.empty? ? name.to_s : "#{namespace}.#{name}"
        declare_parameter(full_name, value, descriptor:, ignore_override: ignore_overrides)
      end
    end

    def undeclare_parameter(name) = parameters.undeclare(name)
    def parameter?(name) = parameters.key?(name)
    def get_parameter(name) = parameters.get(name)
    def get_parameter_or(name, alternative) = parameter?(name) ? get_parameter(name).value : alternative
    def get_parameter_types(names) = names.map { |name| get_parameter(name).type }

    # Array of Parameter for the names, or Hash of values for a prefix.
    def get_parameters(names_or_prefix)
      return names_or_prefix.map { |name| get_parameter(name) } unless names_or_prefix.is_a?(String)

      start = names_or_prefix.empty? ? '' : "#{names_or_prefix}."
      names = parameters.names.select { |name| name.start_with?(start) }
      names.to_h { |name| [name.delete_prefix(start), get_parameter(name).value] }
    end

    def set_parameter(parameter) = set_parameters_atomically([parameter])
    def set_parameters(parameters) = parameters.map { |parameter| set_parameter(parameter) }

    # Sets all +parameters+ or none of them.
    def set_parameters_atomically(parameters)
      result = self.parameters.set(parameters)
      follow_simulated_time if result[:successful] && parameters.any? { |one| one.name == 'use_sim_time' }
      Message.load('rcl_interfaces/msg/SetParametersResult').new(**result)
    end

    # Names that start with one of +prefixes+ (all without prefixes) and have at most +depth+ more
    # parts, or any number of them when +depth+ is zero.
    def list_parameters(prefixes, depth)
      names = parameters.names.select { |name| listed?(name, prefixes, depth) }
      found = names.filter_map { |name| name.rpartition('.').first }.reject(&:empty?).uniq
      Message.load('rcl_interfaces/msg/ListParametersResult').new(names:, prefixes: found)
    end

    def describe_parameter(name)
      parameters.descriptor(name).copy.tap do |descriptor|
        descriptor.name = name
        types = %i[not_set bool integer double string byte_array bool_array integer_array double_array string_array]
        descriptor.type = types.index(get_parameter(name).type)
      end
    end

    def describe_parameters(names) = names.map { |name| describe_parameter(name) }

    # The block may change the Array of parameters before they are checked.
    def add_pre_set_parameters_callback(&) = add_callback(:pre, PreSetParametersCallbackHandle, &)

    # The block accepts or rejects the parameters: it returns a SetParametersResult or a Hash.
    def add_on_set_parameters_callback(&) = add_callback(:on, OnSetParametersCallbackHandle, &)

    # The block learns about the parameters that have been set.
    def add_post_set_parameters_callback(&) = add_callback(:post, PostSetParametersCallbackHandle, &)

    def remove_pre_set_parameters_callback(handle) = remove_callback(:pre, handle)
    def remove_on_set_parameters_callback(handle) = remove_callback(:on, handle)
    def remove_post_set_parameters_callback(handle) = remove_callback(:post, handle)

    private

    def parameters = link.parameters

    def listed?(name, prefixes, depth)
      return depth.zero? || name.count('.') < depth if prefixes.empty?

      prefixes.any? do |prefix|
        next true if name == prefix

        name.start_with?("#{prefix}.") && (depth.zero? || name.delete_prefix("#{prefix}.").count('.') < depth)
      end
    end

    def add_callback(kind, handle_class, &callback)
      raise ArgumentError, 'block required' unless callback

      callbacks = parameters.callbacks[kind]
      callbacks << callback
      handle = handle_class.new(callback)
      ObjectSpace.define_finalizer(handle, proc { callbacks.delete(callback) })
      handle
    end

    def remove_callback(kind, handle)
      parameters.callbacks[kind].delete(handle.callback)
      nil
    end

    def descriptor?(value) = value.is_a?(Hash) || value.is_a?(Message)
  end
end
