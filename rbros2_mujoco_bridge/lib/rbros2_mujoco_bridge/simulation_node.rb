# frozen_string_literal: true

module RbROS2MujocoBridge
  # One simulation that other ROS 2 programs see as a robot.
  #
  # Topics:
  # - <tt>/clock</tt>: time of the simulation, for the nodes with +use_sim_time+,
  # - <tt>joint_states</tt>: sensor_msgs/msg/JointState,
  # - <tt>/tf</tt>: poses of the bodies, with <tt>transforms: true</tt>,
  # - <tt>sensors</tt>: std_msgs/msg/Float64MultiArray, when the model has sensors,
  # - <tt>ctrl</tt>: received std_msgs/msg/Float64MultiArray with a value for every actuator.
  #
  # Services: <tt>~/reset</tt> (std_srvs/srv/Trigger) and <tt>~/pause</tt> (std_srvs/srv/SetBool).
  #
  #   RbROS2.init
  #   simulation = RbROS2MujocoBridge::SimulationNode.new('robot.xml')
  #   RbROS2.spin(simulation.node)
  class SimulationNode
    # The ROS 2 node, for an executor.
    attr_reader :node

    # MuJoCo::MjModel and MuJoCo::MjData of the simulation.
    attr_reader :model, :data

    # +model+ is a path or a MuJoCo::MjModel. The state is published +rate+ times per second of the
    # simulation. +speed+ relates the simulated time to the real one; +nil+ gives the control to the
    # program, which calls #advance.
    def initialize(model, name: 'mujoco', namespace: '', rate: 50, speed: 1.0, transforms: false)
      @model = model.is_a?(String) ? Model.load(model) : model
      @data = MuJoCo.mj_make_data(@model)
      @joints = Model.joints(@model)
      @steps = [(1.0 / (rate * @model.opt.timestep)).round, 1].max
      @paused = false
      @node = ::RbROS2::Node.new(name, namespace)
      create_publishers(transforms)
      create_receivers
      start_timer(speed) if speed
      reset
    end

    def paused? = @paused

    # Simulates one period between two publications and publishes the state.
    def advance
      @steps.times { MuJoCo.mj_step(model, data) }
      # A step leaves the poses and the sensors one step behind the joints.
      MuJoCo.mj_forward(model, data)
      publish
    end

    # Returns to the initial state, or to a keyframe of the model.
    def reset(keyframe = nil)
      keyframe ? MuJoCo.mj_reset_data_keyframe(model, data, keyframe) : MuJoCo.mj_reset_data(model, data)
      MuJoCo.mj_forward(model, data)
      publish
    end

    # Publishes the current state.
    def publish
      @clock.publish(Conversions.clock(data))
      @joint_states.publish(Conversions.joint_state(model, data, @joints))
      @sensors&.publish(Conversions.array(data.sensordata, 'sensor'))
      @transforms&.publish(Conversions.transforms(model, data))
      nil
    end

    # Frees the memory of MuJoCo. Call it after the executor has stopped.
    def close
      @timer&.cancel
      MuJoCo.mj_delete_data(@data) if @data
      @data = nil
    end

    private

    def create_publishers(transforms)
      @clock = node.create_publisher('rosgraph_msgs/msg/Clock', '/clock', 10)
      @joint_states = node.create_publisher('sensor_msgs/msg/JointState', 'joint_states', 10)
      @transforms = node.create_publisher('tf2_msgs/msg/TFMessage', '/tf', 100) if transforms
      return unless model.nsensordata.positive?

      @sensors = node.create_generic_publisher('sensors', RbBridge::Exchange::ARRAY_TYPE, 10)
    end

    def create_receivers
      @control = node.create_subscription(RbBridge::Exchange::ARRAY_TYPE, 'ctrl', 10) { |message| control(message.data) }
      @reset = node.create_service('std_srvs/srv/Trigger', '~/reset') do |_request, response|
        reset
        response.success = true
      end
      @pause = node.create_service('std_srvs/srv/SetBool', '~/pause') do |request, response|
        @paused = request.data
        response.success = true
      end
    end

    def start_timer(speed)
      period = ::RbROS2::Duration.new(0, (@steps * model.opt.timestep / speed * 1_000_000_000).round)
      @timer = node.create_wall_timer(period) { advance unless paused? }
    end

    # A wrong message must not stop the robot.
    def control(values)
      return data.ctrl.replace(values) if values.size == model.nu

      node.logger.error("ctrl needs #{model.nu} values, got #{values.size}")
    end
  end
end
