# frozen_string_literal: true

require_relative 'helper'

class ConversionsTest < Minitest::Test
  include BridgeHelpers

  FREE_BODY = <<~XML
    <mujoco>
      <worldbody>
        <body name="box" pos="1 2 3" quat="0.5 0.5 -0.5 0.5"><freejoint/><geom size="0.1"/></body>
        <body><joint type="hinge"/><geom size="0.1"/></body>
      </worldbody>
    </mujoco>
  XML

  def simulation(xml)
    Tempfile.create(['model', '.xml']) do |file|
      file.write(xml)
      file.flush
      model = RbROS2MujocoBridge::Model.load(file.path)
      data = MuJoCo.mj_make_data(model)
      MuJoCo.mj_forward(model, data)
      yield model, data, RbROS2MujocoBridge::Conversions
    end
  end

  def test_joint_state_in_both_directions
    simulation(File.read(CARTPOLE)) do |model, data, conversions|
      state = RbROS2::Message.load('sensor_msgs/msg/JointState').new(name: ['hinge'], position: [0.5], velocity: [2.0])
      conversions.apply_joint_state(model, data, state)
      data.time = 1.25
      result = conversions.joint_state(model, data)
      assert_equal [%w[slider hinge], [0.0, 0.5], [0.0, 2.0]], [result.name, result.position, result.velocity]
      assert_equal({ sec: 1, nanosec: 250_000_000 }, result.header.stamp.to_h)
      state.name = ['unknown']
      assert_raises(ArgumentError) { conversions.apply_joint_state(model, data, state) }
    end
  end

  def test_order_of_quaternions
    simulation(FREE_BODY) do |model, data, conversions|
      pose = conversions.body_pose(model, data, 'box').pose
      assert_equal({ x: 1.0, y: 2.0, z: 3.0 }, pose.position.to_h)
      assert_equal({ x: 0.5, y: -0.5, z: 0.5, w: 0.5 }, pose.orientation.to_h)
      assert_raises(ArgumentError) { conversions.body_pose(model, data, 'unknown') }
    end
  end

  def test_joints_without_a_name_and_free_joints
    simulation(FREE_BODY) do |model, data, conversions|
      assert_equal ['joint1'], conversions.joint_state(model, data).name
      transforms = conversions.transforms(model, data).transforms
      assert_equal %w[box body2], transforms.map(&:child_frame_id)
      assert_equal %w[world], transforms.map { |transform| transform.header.frame_id }.uniq
    end
  end

  def test_error_in_a_model
    assert_raises(RbROS2MujocoBridge::Error) { simulation('<mujoco><wrong/></mujoco>') }
  end
end
