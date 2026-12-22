# frozen_string_literal: true

require_relative 'helper'

class ParametersTest < Minitest::Test
  include BackendHelpers

  P = RbROS2::Parameter

  def node_with(values)
    new_node.tap { |node| values.each { |name, value| node.declare_parameter(name, value) } }
  end

  def test_types_and_texts
    types = { 1 => :integer, 1.5 => :double, 'a' => :string, true => :bool, nil => :not_set, [1, 2] => :integer_array,
              [1.5] => :double_array, %w[a b] => :string_array, [true, false] => :bool_array }
    types.each { |value, type| assert_equal [type, value], [P.new('p', value).type, P.new('p', value).value] }
    texts = types.keys.map { |value| P.new('p', value).value_to_string }
    assert_equal ['1', '1.500000', 'a', 'true', 'not set', '[1, 2]', '[1.5]', '[a, b]', '[true, false]'], texts
  end

  def test_reading_as_a_type
    assert_equal [1, [1.5]], [P.new('p', 1).as_int, P.new('p', [1.5]).as_double_array]
    assert_raises(RbROS2::ParameterTypeException) { P.new('p', 1).as_string }
    assert_raises(TypeError) { P.new('p', [1, 'a']) }
  end

  def test_equality
    assert_equal P.new('p', 1), P.new('p', 1)
    refute_equal P.new('p', 1), P.new('p', 1.0)
    refute_equal P.new('p', 1), P.new('q', 1)
  end

  def test_overrides
    options = RbROS2::NodeOptions.new
    options.parameter_overrides = [P.new('rate', 20)]
    options.append_parameter_override('name', 'arm')
    node = new_node(options:)
    assert_equal [20, 5], [node.declare_parameter('rate', 5), node.declare_parameter('other', 5)]
    refute node.parameter?('name')
    options.automatically_declare_parameters_from_overrides = true
    assert_equal 'arm', new_node(options:).get_parameter('name').value
  end

  def test_overrides_from_a_hash
    options = RbROS2::NodeOptions.new
    options.parameter_overrides = { 'rate' => 20 }
    assert_equal 20, new_node(options:).declare_parameter('rate', 5)
  end

  def test_undeclared_parameters
    options = RbROS2::NodeOptions.new
    options.allow_undeclared_parameters = true
    node = new_node(options:)
    assert_equal :not_set, node.get_parameter('free').type
    assert node.set_parameter(P.new('free', 1)).successful
    assert_equal 1, node.get_parameter('free').value
    assert_raises(RbROS2::Exceptions::ParameterNotDeclaredException) { new_node.set_parameter(P.new('free', 1)) }
  end

  def test_undeclaring
    node = node_with('dynamic' => 1)
    assert_raises(RbROS2::Exceptions::InvalidParameterTypeException) { node.undeclare_parameter('dynamic') }
    node.declare_parameter('loose', 1, descriptor: { dynamic_typing: true })
    node.undeclare_parameter('loose')
    refute node.parameter?('loose')
    node.declare_parameter('fixed', 1, descriptor: { read_only: true })
    assert_raises(RbROS2::Exceptions::ParameterImmutableException) { node.undeclare_parameter('fixed') }
  end

  def test_groups
    node = new_node
    assert_equal [1, 2.5], node.declare_parameters('arm', { 'joint' => 1, 'speed' => 2.5 })
    node.declare_parameter('arm.tool.size', 3)
    assert_equal [1, 2.5], node.get_parameters(%w[arm.joint arm.speed]).map(&:value)
    assert_equal({ 'joint' => 1, 'speed' => 2.5, 'tool.size' => 3 }, node.get_parameters('arm'))
    assert_equal %i[integer double], node.get_parameter_types(%w[arm.joint arm.speed])
  end

  def test_listing
    node = node_with('arm.joint' => 1, 'arm.tool.size' => 2, 'leg.joint' => 3)
    list = node.list_parameters(['arm'], 0)
    assert_equal [%w[arm.joint arm.tool.size], %w[arm arm.tool]], [list.names.sort, list.prefixes.sort]
    assert_equal ['arm.joint'], node.list_parameters(['arm'], 1).names
    assert_equal 3, (node.list_parameters([], 0).names & %w[arm.joint arm.tool.size leg.joint]).size
  end

  def test_description
    node = new_node
    node.declare_parameter('speed', 1.5, descriptor: { description: 'metres per second' })
    description = node.describe_parameter('speed')
    assert_equal ['speed', 3, 'metres per second'], [description.name, description.type, description.description]
    assert_equal ['speed'], node.describe_parameters(['speed']).map(&:name)
    assert_raises(RbROS2::Exceptions::ParameterNotDeclaredException) { node.describe_parameter('unknown') }
  end

  def test_step_of_a_range
    node = new_node
    range = { from_value: 0, to_value: 10, step: 5 }
    node.declare_parameter('level', 5, descriptor: { integer_range: [range] })
    assert_equal([true, false, false], [10, 7, 11].map { |value| node.set_parameter(P.new('level', value)).successful })
    assert_raises(RbROS2::Exceptions::InvalidParameterValueException) do
      node.declare_parameter('other', 3, descriptor: { integer_range: [range] })
    end
  end
end
