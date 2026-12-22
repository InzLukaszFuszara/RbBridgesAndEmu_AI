# frozen_string_literal: true

module RbROS2Emulator
  # Connection of a node: its names, parameters and the entities that an executor serves.
  class NodeLink # :nodoc:
    KINDS = %i[timers subscriptions services clients].freeze

    attr_reader :context, :name, :namespace, :entities, :clock, :parameters
    attr_accessor :executor

    def initialize(name, namespace, options)
      @context = options.context
      @name = name
      @namespace = namespace
      @clock = Clock.new(options.clock_type)
      @parameters = ParameterStore.new(options.parameter_overrides, options.allow_undeclared_parameters?)
      @entities = KINDS.to_h { |kind| [kind, []] }
      @busy = []
    end

    def full_name = "#{namespace.chomp('/')}/#{name}"

    # Serves +entity+ until its public object is gone.
    def add(kind, entity, owner)
      Graph.synchronize { entities.fetch(kind) << entity }
      kind == :timers ? watch_timer(entity, owner) : Graph.add(kind, entity, owner)
    end

    def forget(entity)
      [*entities.values, @busy].each { |list| list.delete_if { |other| other.equal?(entity) } }
    end

    # Called by an entity that receives something, so an executor does not have to ask all of them.
    def busy(entity)
      @busy << entity unless @busy.include?(entity)
    end

    # Adds the entities with work to +found+.
    def find_work(found)
      timers = entities[:timers]
      timers.each { |timer| found << timer if timer.ready? } unless timers.empty?
      return if @busy.empty?

      @busy.select!(&:ready?)
      found.concat(@busy)
    end

    private

    def watch_timer(timer, owner)
      timers = entities[:timers]
      ObjectSpace.define_finalizer(owner, proc { timers.delete(timer) })
      Graph.synchronize { Graph.wake }
    end
  end

  # Options of a node (<tt>rclcpp::NodeOptions</tt>). Settings of the ROS 2 network are accepted and ignored.
  class NodeOptions
    # Settings that keep their value without any effect, with the default values of ROS 2.
    IGNORED = { use_global_arguments: true, enable_rosout: true, use_intra_process_comms: false,
                enable_topic_statistics: false, start_parameter_services: true, start_parameter_event_publisher: true,
                use_clock_thread: true, enable_logger_service: false }.freeze

    attr_accessor :context, :arguments, :clock_type
    attr_reader :parameter_overrides
    attr_writer :allow_undeclared_parameters, :automatically_declare_parameters_from_overrides

    def initialize
      @context = Context.global_default
      @arguments = []
      @clock_type = :ros_time
      @parameter_overrides = []
      @settings = IGNORED.dup
    end

    IGNORED.each_key do |name|
      define_method(:"#{name}?") { @settings.fetch(name) }
      define_method(:"#{name}=") { |value| @settings[name] = value }
    end

    def allow_undeclared_parameters? = @allow_undeclared_parameters || false
    def automatically_declare_parameters_from_overrides? = @automatically_declare_parameters_from_overrides || false

    # Values that replace the defaults: an Array of Parameter or a Hash.
    def parameter_overrides=(parameters)
      parameters = parameters.map { |name, value| Parameter.new(name, value) } if parameters.is_a?(Hash)
      @parameter_overrides = parameters.dup
    end

    def append_parameter_override(name, value)
      @parameter_overrides << Parameter.new(name, value)
      self
    end
  end

  # Rules for the names of nodes, topics and services.
  module Names # :nodoc:
    PART = /\A[A-Za-z_]\w*\z/

    module_function

    def check_node(name)
      return if PART.match?(String.new(name))

      raise Exceptions::InvalidNodeNameError, 'Invalid node name: node name must not contain characters other than ' \
                                              "alphanumerics or '_' and must not start with a number: #{name}"
    end

    def full_namespace(namespace)
      full = String.new(namespace)
      full = "/#{full}" unless full.start_with?('/')
      return full if full == '/' || full.delete_prefix('/').split('/', -1).all?(PART)

      raise Exceptions::InvalidNamespaceError, "Invalid namespace: #{namespace}"
    end

    # Full name of a topic or a service used by the node +node_name+ in +namespace+.
    def expand(name, node_name, namespace, error)
      base = namespace.chomp('/')
      full = name.gsub('{node}', node_name).gsub(/\{(ns|namespace)\}/, base)
      full = "#{base}/#{node_name}#{full[1..]}" if full.start_with?('~')
      full = "#{base}/#{full}" unless full.start_with?('/')
      return full if full.delete_prefix('/').split('/', -1).all?(PART)

      raise error,
            "Invalid name: it must not contain characters other than alphanumerics, '_', '~', '{', or '}': #{name}"
    end
  end

  # Methods that create the ends of topics and services.
  module NodeConnections
    # Creates a publisher of +message_type+ (Message class or type name) on +topic_name+.
    # +qos+ - QoS or Integer history depth.
    def create_publisher(message_type, topic_name, qos, options: nil) # rubocop:disable Lint/UnusedMethodArgument
      type = Message.resolve(message_type)
      add_publisher(Publisher, type.type_name, topic_name, qos, type)
    end

    # Creates a subscription calling the block with each received message, or
    # with <tt>(message, message_info)</tt> when the block takes two arguments.
    def create_subscription(message_type, topic_name, qos, options: nil, &)
      type = Message.resolve(message_type)
      convert = ->(envelope) { envelope.message(type) }
      add_subscription(Subscription, type.type_name, topic_name, qos, options, convert, type, &)
    end

    # Creates a publisher of CDR bytes of +topic_type+ (type name).
    def create_generic_publisher(topic_name, topic_type, qos, options: nil) # rubocop:disable Lint/UnusedMethodArgument
      Message.load(topic_type)
      add_publisher(GenericPublisher, topic_type, topic_name, qos)
    end

    # Creates a subscription calling the block with each SerializedMessage.
    def create_generic_subscription(topic_name, topic_type, qos, options: nil, &)
      Message.load(topic_type)
      add_subscription(GenericSubscription, topic_type, topic_name, qos, options, :serialized.to_proc, &)
    end

    # Creates a service server. The block receives <tt>(request, response)</tt> or
    # <tt>(request_id, request, response)</tt> and fills +response+.
    #
    # With <tt>defer_response: true</tt> it receives <tt>(request_id, request)</tt> or
    # <tt>(service, request_id, request)</tt>, and Service#send_response answers later.
    def create_service(service_type, service_name, qos: ServicesQoS.new, group: nil, defer_response: false, # rubocop:disable Lint/UnusedMethodArgument
                       &callback)
      raise ArgumentError, 'block required' unless callback

      type = ServiceDefinition.resolve(service_type)
      service = nil
      answer = defer_response ? deferred_answer(callback) { service } : direct_answer(type, callback) { service }
      server = ServiceLink.new(link, expand(service_name, Exceptions::InvalidServiceNameError), type, qos, &answer)
      service = Service.new(server)
      link.add(:services, server, service)
      service
    end

    # Creates a service client.
    def create_client(service_type, service_name, qos: ServicesQoS.new, group: nil) # rubocop:disable Lint/UnusedMethodArgument
      type = ServiceDefinition.resolve(service_type)
      client = ClientLink.new(link, expand(service_name, Exceptions::InvalidServiceNameError), type)
      Client.new(client).tap { |owner| link.add(:clients, client, owner) }
    end

    private

    def add_publisher(kind, type_name, topic_name, qos, *type)
      topic = expand(topic_name, Exceptions::InvalidTopicNameError)
      Graph.check_type(topic, type_name)
      publisher = PublisherLink.new(link, topic, type_name, QoS.coerce(qos).dup)
      kind.new(publisher, *type).tap { |owner| Graph.add(:publishers, publisher, owner) }
    end

    def add_subscription(kind, type_name, topic_name, qos, options, convert, *type, &callback) # rubocop:disable Metrics/ParameterLists
      raise ArgumentError, 'block required' unless callback

      topic = expand(topic_name, Exceptions::InvalidTopicNameError)
      Graph.check_type(topic, type_name)
      ignore_local = options&.ignore_local_publications? || false
      subscription = SubscriptionLink.new(link, topic, type_name, QoS.coerce(qos).dup, ignore_local:, convert:,
                                          &callback)
      kind.new(subscription, *type).tap { |owner| link.add(:subscriptions, subscription, owner) }
    end

    def direct_answer(type, callback)
      lambda do |request, id|
        response = type::Response.new
        callback.arity == 3 ? callback.call(id, request, response) : callback.call(request, response)
        yield.send_response(id, response)
      end
    end

    def deferred_answer(callback)
      lambda do |request, id|
        callback.arity == 3 ? callback.call(yield, id, request) : callback.call(id, request)
      end
    end
  end

  # Questions about the other nodes, topics and services.
  module NodeGraph
    def node_names = Graph[:nodes].map(&:full_name)
    def count_publishers(topic_name) = Graph.on_topic(:publishers, expand(topic_name)).size
    def count_subscribers(topic_name) = Graph.on_topic(:subscriptions, expand(topic_name)).size
    def count_services(service_name) = Graph[:services].count { |one| one.name == expand(service_name) }
    def count_clients(service_name) = Graph[:clients].count { |one| one.name == expand(service_name) }

    # Hash of topic names and Arrays of their types.
    def topic_names_and_types(no_demangle: false) # rubocop:disable Lint/UnusedMethodArgument
      topics = Graph[:publishers] + Graph[:subscriptions]
      topics.to_h { |one| [one.topic, [one.type_name]] }.sort.to_h
    end

    # Hash of service names and Arrays of their types.
    def service_names_and_types
      Graph[:services].to_h { |one| [one.name, [one.type.type_name]] }.sort.to_h
    end
  end

  # Node with the methods of RbROS2::Node.
  class Node
    include NodeConnections
    include NodeParameters
    include NodeGraph

    attr_reader :node_options, :sub_namespace, :link # :nodoc:

    # Creates a node named +name+ in +namespace+. Requires RbROS2Emulator.init first.
    def initialize(name, namespace = '', options: nil)
      @node_options = options || NodeOptions.new
      unless @node_options.context.valid?
        raise Exceptions::RCLInvalidArgument, 'failed to create the node: call init before creating nodes'
      end

      Names.check_node(name)
      @sub_namespace = ''
      @link = NodeLink.new(name, Names.full_namespace(namespace), @node_options)
      Graph.add(:nodes, @link, self)
      declare_initial_parameters
    end

    def initialize_copy(other) # :nodoc:
      super
      @parent = other
    end

    def name = link.name
    def namespace = link.namespace
    def fully_qualified_name = link.full_name
    def clock = link.clock
    def now = clock.now
    def logger = Logger.new(fully_qualified_name.delete_prefix('/').tr('/', '.'))
    def effective_namespace = sub_namespace.empty? ? namespace : "#{namespace.chomp('/')}/#{sub_namespace}"

    # Node in +sub_namespace+ sharing everything with this one.
    def create_sub_node(sub_namespace)
      full = [@sub_namespace, sub_namespace].reject(&:empty?).join('/')
      dup.tap { |node| node.instance_variable_set(:@sub_namespace, full) }
    end

    # Creates a steady-clock timer calling the block every +period+ (Duration).
    def create_wall_timer(period, autostart: true, group: nil, &) # rubocop:disable Lint/UnusedMethodArgument
      add_timer(Clock.new(:steady_time), period, autostart, &)
    end

    # Creates a timer on the clock of the node, which may show simulated time.
    def create_timer(period, group: nil, &) # rubocop:disable Lint/UnusedMethodArgument
      add_timer(clock, period, true, &)
    end

    # Creates a CallbackGroup (+:mutually_exclusive+ or +:reentrant+).
    def create_callback_group(type, automatically_add_to_executor_with_node: true) # rubocop:disable Lint/UnusedMethodArgument
      CallbackGroup.new(type)
    end

    private

    def expand(name, error = Exceptions::InvalidTopicNameError)
      Names.expand(sub_namespaced(name), self.name, namespace, error)
    end

    def sub_namespaced(name)
      # Like rbros2: a TypeError for a Symbol.
      name = String.new(name)
      sub_namespace.empty? || name.start_with?('/', '~') ? name : "#{sub_namespace}/#{name}"
    end

    def add_timer(clock, period, autostart, &callback)
      raise ArgumentError, 'block required' unless callback

      timer = TimerLink.new(link, clock, period, autostart, &callback)
      Timer.new(timer).tap { |owner| link.add(:timers, timer, owner) }
    end

    def declare_initial_parameters
      declare_parameter('use_sim_time', false)
      follow_simulated_time
      return unless node_options.automatically_declare_parameters_from_overrides?

      node_options.parameter_overrides.each do |parameter|
        declare_parameter(parameter.name, parameter.value) unless parameter?(parameter.name)
      end
    end

    # Connects the clock of the node with the topic +/clock+ or with the system clock.
    def follow_simulated_time
      return stop_simulated_time unless get_parameter('use_sim_time').value
      return if @clock_subscription

      type = Message.load('rosgraph_msgs/msg/Clock')
      clock = self.clock
      clock.simulated = 0
      subscription = SubscriptionLink.new(link, '/clock', type.type_name, ClockQoS.new, immediate: true,
                                                                                        convert: lambda { |envelope|
                                                                                          envelope.message(type)
                                                                                        }) do |message|
        clock.simulated = Time.from_msg(message.clock).nanoseconds
      end
      @clock_subscription = Subscription.new(subscription, type)
      Graph.add(:subscriptions, subscription, @clock_subscription)
    end

    def stop_simulated_time
      @clock_subscription = nil
      clock.simulated = nil
    end
  end

  class << self
    # Creates a timer of +node+ on any +clock+.
    def create_timer(node, clock, period, autostart: true, group: nil, &) # rubocop:disable Lint/UnusedMethodArgument
      node.send(:add_timer, clock, period, autostart, &)
    end

    # Full name of a topic or a service used by a node.
    def expand_topic_or_service_name(name, node_name, namespace, service: false)
      error = service ? Exceptions::InvalidServiceNameError : Exceptions::InvalidTopicNameError
      Names.expand(name, node_name, namespace, error)
    end
  end
end
