# frozen_string_literal: true

require_relative '../../rbros2_mujoco_bridge/test/helper'
require 'rbros2_torch_bridge'

# Helpers for the comparison of tensors.
module TensorHelpers
  def values(tensor) = tensor.to_bytes(dtype: :float64).unpack('d*')
  def tensor(values, type = :float32) = RbTorchAI.tensor(values, dtype: type)
end
