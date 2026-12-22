# frozen_string_literal: true

module RbROS2Emulator
  # The rest of the API of +rbros2+. Using it raises UnsupportedError, which names the way out.
  # The test +test_api+ compares these lists with the installed +rbros2+.
  module Unsupported
    # Classes and modules.
    CONSTANTS = %i[
      Action ActionDefinition ActionType AsyncParametersClient ClientMethods Components ContentFilterOptions Event
      ExecutorOptions GenericClient GraphListener GuardCondition InitOptions JumpHandler JumpThreshold Lifecycle
      LoanedMessage LoanedMessageHandle MemoryStrategies MemoryStrategy MessageType NetworkFlowEndpoint
      NodeBaseInterface NodeClockInterface NodeGraphInterface NodeLoggingInterface NodeMethods NodeParametersInterface
      NodeServicesInterface NodeTimeSourceInterface NodeTimersInterface NodeTopicsInterface
      NodeTypeDescriptionsInterface NodeWaitablesInterface OnShutdownCallbackHandle ParameterCallbackHandle
      ParameterEventCallbackHandle ParameterEventHandler ParameterEventsFilter ParameterService ParameterValue
      PreShutdownCallbackHandle QoSCheckCompatibleResult QosOverridingOptions RclInterfaces Serialization ServiceType
      ShutdownCallbackHandle SyncParametersClient ThreadSafeWaitSet TimeJump TimeSource TimerCallData
      TopicEndpointInfo TopicStatisticsOptions UnsupportedEventTypeException WaitResult WaitSet WaitSetMethods Waitable
    ].freeze

    TOPIC_OPTIONS = %i[
      event_callbacks event_callbacks= qos_overriding_options qos_overriding_options=
      require_unique_network_flow_endpoints require_unique_network_flow_endpoints= use_default_callbacks?
      use_default_callbacks= use_intra_process_comm use_intra_process_comm=
    ].freeze

    # Methods of the emulated classes.
    METHODS = {
      CallbackGroup => %i[automatically_add_to_executor_with_node? can_be_taken_from? size],
      Client => %i[
        clear_on_new_response_callback configure_introspection on_new_response prune_requests_older_than
        request_publisher_actual_qos response_subscription_actual_qos
      ],
      Clock => %i[cancel_sleep_or_wait create_jump_callback wait_until_started],
      Context => %i[
        add_pre_shutdown_callback domain_id init_options interrupt_all_sleep_for on_shutdown_callbacks
        pre_shutdown_callbacks remove_on_shutdown_callback remove_pre_shutdown_callback sleep_for
      ],
      Executor => %i[
        add_callback_group all_callback_groups automatically_added_callback_groups_from_nodes
        manually_added_callback_groups remove_callback_group
      ],
      Future => %i[wait_until],
      Node => %i[
        create_generic_client for_each_callback_group get_client_names_and_types_by_node
        get_publisher_names_and_types_by_node get_publishers_info_by_topic get_service_names_and_types_by_node
        get_subscriber_names_and_types_by_node get_subscriptions_info_by_topic graph_event node_base_interface
        node_clock_interface node_graph_interface node_logging_interface node_names_and_namespaces
        node_names_with_enclaves node_parameters_interface node_services_interface node_time_source_interface
        node_timers_interface node_topics_interface node_type_descriptions_interface node_waitables_interface
        wait_for_graph_change
      ],
      NodeOptions => %i[
        clock_qos clock_qos= parameter_event_publisher_options parameter_event_publisher_options= parameter_event_qos
        parameter_event_qos= rosout_qos rosout_qos=
      ],
      Parameter => %i[parameter_value to_parameter_msg value_message],
      Publisher => %i[
        borrow_loaned_message clear_on_new_qos_event_callback network_flow_endpoints on_new_qos_event queue_size
      ],
      GenericPublisher => %i[publish_as_loaned_msg],
      PublisherOptions => TOPIC_OPTIONS,
      QoS => %i[avoid_ros_namespace_conventions],
      SerializedMessage => %i[capacity reserve],
      Service => %i[
        clear_on_new_request_callback configure_introspection on_new_request request_subscription_actual_qos
        response_publisher_actual_qos
      ],
      Subscription => %i[
        cft_enabled? clear_on_new_message_callback clear_on_new_qos_event_callback content_filter
        network_flow_endpoints on_new_message on_new_qos_event set_content_filter
      ],
      SubscriptionOptions => TOPIC_OPTIONS + %i[
        content_filter_options content_filter_options= topic_stats_options topic_stats_options=
      ],
      Timer => %i[call clear_on_reset_callback execute_callback on_reset]
    }.freeze

    # Methods of the module itself and of the classes.
    MODULE_METHODS = {
      RbROS2Emulator => %i[
        current_signal_handler_options install_signal_handlers logging_directory parameter_map_from_yaml_file
        parameters_from_map qos_check_compatible qos_policy_kind_to_cstr signal_handlers_installed?
        uninstall_signal_handlers
      ],
      Parameter => %i[from_parameter_msg]
    }.freeze

    METHODS.each do |owner, names|
      names.each do |name|
        owner.define_method(name) { |*, **| raise UnsupportedError, "#{owner.name.split('::').last}##{name}" }
      end
    end

    MODULE_METHODS.each do |owner, names|
      names.each do |name|
        owner.define_singleton_method(name) { |*, **| raise UnsupportedError, "#{owner.name.split('::').last}.#{name}" }
      end
    end
  end

  def self.const_missing(name)
    raise UnsupportedError, "RbROS2::#{name}" if Unsupported::CONSTANTS.include?(name)

    super
  end
end
