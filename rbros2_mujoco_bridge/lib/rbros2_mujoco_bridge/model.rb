# frozen_string_literal: true

module RbROS2MujocoBridge
  # Loading of models and reading of their names.
  module Model
    # Size of the text for the error messages of MuJoCo.
    ERROR_SIZE = 1000

    # Joints with one coordinate, the only ones that a JointState can describe.
    SCALAR_JOINTS = [MuJoCo::MJJNT_HINGE, MuJoCo::MJJNT_SLIDE].freeze

    # A joint with its places in +qpos+ and +qvel+.
    Joint = Struct.new(:name, :position, :velocity)

    module_function

    # Reads an XML file (or a compiled +.mjb+ file) with a model.
    def load(path)
      return MuJoCo.mj_load_model(path, nil) || raise(Error, "cannot load #{path}") if path.end_with?('.mjb')

      call_with_error { |error| MuJoCo.mj_load_xml(path, nil, error, ERROR_SIZE) }
    end

    # Calls a function that returns +nil+ and writes a message when it fails.
    def call_with_error
      error = +''
      yield(error) || raise(Error, error)
    end

    # Name of an object, or its type and number when the model gives it none.
    def name(model, type, index, prefix) = MuJoCo.mj_id2name(model, type, index) || "#{prefix}#{index}"

    def joints(model)
      types = model.jnt_type.to_a
      indices = types.each_index.select { |index| SCALAR_JOINTS.include?(types[index]) }
      indices.map do |index|
        Joint.new(name(model, MuJoCo::MJOBJ_JOINT, index, 'joint'), model.jnt_qposadr[index], model.jnt_dofadr[index])
      end
    end

    def actuators(model) = Array.new(model.nu) { |index| name(model, MuJoCo::MJOBJ_ACTUATOR, index, 'actuator') }

    # Lowest and highest value of every control; +nil+ stands for no limit.
    def control_limits(model)
      limited = model.actuator_ctrllimited.to_a
      ranges = model.actuator_ctrlrange.to_a.each_slice(2).to_a
      ranges.zip(limited).map { |range, limit| limit && limit != 0 ? range : [nil, nil] }.transpose
    end
  end
end
