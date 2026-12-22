# frozen_string_literal: true

require 'json'

module RbBridge
  # Conversation between a simulation (the server) and a learning program (the client).
  #
  # - <tt>command</tt>: a Float64MultiArray from the client. The array is +num_envs+ x actions for a step,
  #   or +num_envs+ x 1 for a reset, where nonzero rows choose the simulations. The elements before
  #   +data_offset+ are the number of the command, the operation and the seed (-1 for none).
  # - <tt>state</tt>: a Float64MultiArray from the server with +num_envs+ rows and the columns of the
  #   specification. One element before +data_offset+ repeats the number of the command.
  # - <tt>spec</tt>: a String with JSON, stored for the clients that come later.
  #
  # The client sends a command again when the answer does not come. The server recognizes its number
  # and repeats the answer without another step, so a lost message does not change the simulation.
  module Exchange
    # Version of the conversation, checked by the client.
    PROTOCOL = 1

    # Operations.
    RESET = 0
    STEP = 1

    # Types of the messages with the arrays and of the specification.
    ARRAY_TYPE = 'std_msgs/msg/Float64MultiArray'
    SPEC_TYPE = 'std_msgs/msg/String'

    # Names of the dimensions.
    COMMAND_LABELS = %w[env action].freeze
    STATE_LABELS = %w[env column].freeze
    private_constant :COMMAND_LABELS, :STATE_LABELS

    # A decoded command; +data+ holds packed numbers.
    Command = Struct.new(:sequence, :operation, :seed, :shape, :data)

    # A decoded answer.
    State = Struct.new(:sequence, :shape, :data)

    module_function

    # Names of the topics of a server with the full or relative name +server+.
    def topics(server)
      %i[command state spec].to_h { |topic| [topic, "#{server}/#{topic}"] }
    end

    # Settings that keep the last specification for new clients.
    def spec_qos = ::RbROS2::QoS.new(1).reliable.transient_local

    def dump_command(codec, command)
      prefix = [command.sequence, command.operation, command.seed || -1].pack('E3')
      codec.encode(command.shape, command.data, labels: COMMAND_LABELS, prefix:)
    end

    def load_command(codec, bytes)
      content = codec.decode(bytes)
      sequence, operation, seed = content.prefix.unpack('E3').map(&:to_i)
      Command.new(sequence, operation, seed.negative? ? nil : seed, content.shape, content.data)
    end

    def dump_state(codec, state)
      codec.encode(state.shape, state.data, labels: STATE_LABELS, prefix: [state.sequence].pack('E'))
    end

    def load_state(codec, bytes)
      content = codec.decode(bytes)
      State.new(content.prefix.unpack1('E').to_i, content.shape, content.data)
    end

    def dump_spec(spec) = JSON.generate({ protocol: PROTOCOL, **spec })

    def load_spec(text)
      spec = JSON.parse(text, symbolize_names: true)
      return spec if spec[:protocol] == PROTOCOL

      raise ArgumentError, "the server uses protocol #{spec[:protocol]}, this program #{PROTOCOL}: update the gems"
    end
  end
end
