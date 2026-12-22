# frozen_string_literal: true

module RbROS2Emulator
  # Base class of the message classes, created at runtime like in +rbros2+:
  #
  #   StringMsg = RbROS2Emulator::Message.load('std_msgs/msg/String')
  #   msg = StringMsg.new(data: 'hello')
  class Message
    # Description of a message field, equal to the one of RbROS2::Message.
    Field = Struct.new(:name, :type, :message_type, :array, :array_size, :upper_bound)

    @classes = {}
    @mutex = Monitor.new

    class << self
      # Full ROS type name, e.g. <tt>"std_msgs/msg/String"</tt>.
      attr_reader :type_name

      # Array of Message::Field.
      attr_reader :fields

      # Codecs by the name of the instance variable, for the copies and CDR.
      attr_reader :codecs # :nodoc:

      # Returns the message class for +type_name+ (cached).
      def load(type_name)
        Message.synchronize { |classes| classes[type_name] ||= build(type_name) }
      end

      # Accepts a message class or a type name.
      def resolve(type)
        type.is_a?(Class) && type < Message ? type : load(type.to_s)
      end

      # Builds a message from CDR bytes.
      def deserialize(bytes) = read(CDR::Reader.new(bytes))

      # Returns +value+ as an instance of this class (+value+ may be a Hash).
      def coerce(value)
        value.is_a?(self) ? value : new(**value.to_h)
      end

      def read(reader) # :nodoc:
        fill { |codec| codec.read(reader) }
      end

      # Creates a message with a value for every codec, without the defaults.
      def fill # :nodoc:
        message = allocate
        codecs.each { |variable, codec| message.instance_variable_set(variable, yield(codec, variable)) }
        message
      end

      # A new value for the field in every call.
      def default(name) # :nodoc:
        codec = codecs.fetch(:"@#{name}")
        given = @defaults[name]
        given.nil? ? codec.default : codec.copy(given)
      end

      # The ROS type name.
      def to_s = type_name || super
      alias inspect to_s

      def synchronize # :nodoc:
        @mutex.synchronize { yield @classes }
      end

      private

      def build(type_name)
        definitions = Interfaces.fields(type_name)
        Class.new(Message) do
          @type_name = type_name.dup.freeze
          @fields = definitions.map { |definition| describe(definition) }.freeze
          @codecs = definitions.to_h { |definition| [:"@#{definition.name}", codec(definition)] }.freeze
          @defaults = definitions.to_h { |definition| [definition.name, definition.default] }.freeze
          attr_accessor(*definitions.map(&:name))
        end
      end

      def describe(definition)
        type, = Codecs::PRIMITIVES[definition.type]
        Field.new(definition.name, type || :message, type ? nil : definition.type, definition.array, definition.limit,
                  definition.bounded)
      end

      def codec(definition)
        _, element = Codecs::PRIMITIVES[definition.type]
        element ||= Codecs::Nested.new(definition.type)
        return element unless definition.array

        Codecs::Sequence.new(definition.name, element, definition.limit, definition.bounded)
      end
    end

    # Creates a message; unspecified fields take their ROS default values.
    def initialize(**values)
      check_fields(values.keys)
      self.class.fields.each do |field|
        name = field.name
        value = values.key?(name) ? convert(field, values[name]) : self.class.default(name)
        instance_variable_set(:"@#{name}", value)
      end
    end

    # Field values as a Hash (nested messages as Hashes).
    def to_h
      self.class.fields.to_h { |field| [field.name, dump(public_send(field.name))] }
    end

    # CDR bytes of this message.
    def serialize = CDR::Writer.new.tap { |writer| write(writer) }.bytes

    # Independent copy with the values that a subscriber would receive. Raises the errors of
    # publishing: TypeError, RangeError or ArgumentError for values that do not fit the fields.
    def copy
      self.class.fill { |codec, variable| codec.copy(instance_variable_get(variable)) }
    end

    def write(writer) # :nodoc:
      self.class.codecs.each { |variable, codec| codec.write(instance_variable_get(variable), writer) }
    end

    # Equal when of the same type with equal field values.
    def ==(other)
      other.instance_of?(self.class) && other.to_h == to_h
    end
    alias eql? ==

    # Hash code consistent with #==.
    def hash = [self.class, to_h].hash

    # Readable representation with type name and fields.
    def inspect
      "#<#{self.class.type_name} #{to_h.map { |k, v| "#{k}=#{v.inspect}" }.join(', ')}>"
    end

    private

    def check_fields(names)
      unknown = names - self.class.fields.map(&:name)
      raise ArgumentError, "unknown fields: #{unknown.join(', ')}" unless unknown.empty?
    end

    def convert(field, value)
      return value unless field.message_type

      klass = Message.load(field.message_type)
      field.array ? value.map { |item| klass.coerce(item) } : klass.coerce(value)
    end

    def dump(value)
      case value
      when Message then value.to_h
      when Array then value.map { |item| dump(item) }
      else value
      end
    end
  end

  # CDR bytes of a message, for the generic publishers and subscriptions.
  class SerializedMessage
    def initialize(data = nil)
      @data = data.is_a?(String) ? data.b : ''.b
    end

    # Number of bytes.
    def size = @data.bytesize

    # The bytes.
    def to_s = @data.dup

    # Returns the bytes and leaves the message empty.
    def release
      @data.tap { @data = ''.b }
    end
  end

  # Metadata of a received message; the times are in nanoseconds.
  MessageInfo = Struct.new(:source_timestamp, :received_timestamp, :publication_sequence_number,
                           :reception_sequence_number, :publisher_gid) do
    def from_intra_process? = false
  end

  # Base class of the service classes, with the constants +Request+ and +Response+.
  class ServiceDefinition
    @classes = {}

    class << self
      # Full ROS type name, e.g. <tt>"std_srvs/srv/Trigger"</tt>.
      attr_reader :type_name

      # Returns the service class for +type_name+ (cached).
      def load(type_name)
        ServiceDefinition.instance_variable_get(:@classes)[type_name] ||= build(type_name)
      end

      # Accepts a service class or a type name.
      def resolve(type)
        type.is_a?(Class) && type < ServiceDefinition ? type : load(type.to_s)
      end

      def to_s = type_name || super
      alias inspect to_s

      private

      def build(type_name)
        request = Message.load("#{type_name}_Request")
        response = Message.load("#{type_name}_Response")
        Class.new(ServiceDefinition) do
          @type_name = type_name.dup.freeze
          const_set(:Request, request)
          const_set(:Response, response)
        end
      end
    end
  end
end
