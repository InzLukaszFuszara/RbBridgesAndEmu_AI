# frozen_string_literal: true

module RbROS2MujocoBridge
  # MuJoCo data as ROS 2 messages and back.
  #
  # MuJoCo writes quaternions as w, x, y, z, and ROS 2 as x, y, z, w. The methods change the order.
  module Conversions
    # Frame of the coordinates of the world.
    WORLD = 'world'

    module_function

    def message(type, **values) = ::RbROS2::Message.load(type).new(**values)

    # Simulated time as a <tt>builtin_interfaces/msg/Time</tt>.
    def stamp(data)
      nanoseconds = (data.time * 1_000_000_000).round
      message('builtin_interfaces/msg/Time', sec: nanoseconds / 1_000_000_000, nanosec: nanoseconds % 1_000_000_000)
    end

    # <tt>rosgraph_msgs/msg/Clock</tt> with the time of the simulation.
    def clock(data) = message('rosgraph_msgs/msg/Clock', clock: stamp(data))

    def header(data, frame = WORLD) = message('std_msgs/msg/Header', stamp: stamp(data), frame_id: frame)

    # <tt>sensor_msgs/msg/JointState</tt> of the hinge and slide joints.
    def joint_state(model, data, joints = Model.joints(model))
      positions = data.qpos.to_a
      velocities = data.qvel.to_a
      forces = data.qfrc_actuator.to_a
      message('sensor_msgs/msg/JointState', header: header(data), name: joints.map(&:name),
                                            position: joints.map { |joint| positions[joint.position] },
                                            velocity: joints.map { |joint| velocities[joint.velocity] },
                                            effort: joints.map { |joint| forces[joint.velocity] })
    end

    # Writes the joints of a JointState into the simulation; joints missing from it keep their state.
    def apply_joint_state(model, data, state, joints = Model.joints(model))
      joints = joints.to_h { |joint| [joint.name, joint] }
      state.name.each_with_index do |name, index|
        joint = joints.fetch(name) { raise ArgumentError, "the model has no hinge or slide joint #{name}" }
        data.qpos[joint.position] = state.position[index] if state.position[index]
        data.qvel[joint.velocity] = state.velocity[index] if state.velocity[index]
      end
      MuJoCo.mj_forward(model, data)
    end

    # <tt>geometry_msgs/msg/Pose</tt> from a position and a quaternion of MuJoCo.
    def pose(position, quaternion)
      message('geometry_msgs/msg/Pose', position: point(position), orientation: self.quaternion(quaternion))
    end

    # <tt>geometry_msgs/msg/PoseStamped</tt> of a body.
    def body_pose(model, data, body)
      index = body_index(model, body)
      message('geometry_msgs/msg/PoseStamped', header: header(data),
                                               pose: pose(data.xpos.row(index), data.xquat.row(index)))
    end

    # <tt>tf2_msgs/msg/TFMessage</tt> with the poses of all bodies except the world.
    def transforms(model, data)
      header = self.header(data)
      transforms = (1...model.nbody).map do |index|
        transform = { translation: point(data.xpos.row(index)), rotation: quaternion(data.xquat.row(index)) }
        { header:, child_frame_id: Model.name(model, MuJoCo::MJOBJ_BODY, index, 'body'), transform: }
      end
      message('tf2_msgs/msg/TFMessage', transforms:)
    end

    # Packed Float64MultiArray with an array of MuJoCo, for a generic publisher.
    def array(view, label)
      codec.encode([view.size], packed(view), labels: [label])
    end

    # Bytes of the numbers of an ArrayView.
    def packed(view) = view.size.positive? ? view.to_ptr.read_bytes(view.size * 8) : ''

    def body_index(model, body)
      return body if body.is_a?(Integer)

      index = MuJoCo.mj_name2id(model, MuJoCo::MJOBJ_BODY, body.to_s)
      index.negative? ? raise(ArgumentError, "the model has no body #{body}") : index
    end

    def point(values) = %i[x y z].zip(values.to_a).to_h
    def quaternion(values) = %i[w x y z].zip(values.to_a).to_h
    def codec = @codec ||= RbBridge::MultiArray.new(:float64)
    private_class_method :point, :quaternion, :codec
  end
end
