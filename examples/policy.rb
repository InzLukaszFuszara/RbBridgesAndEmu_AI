# frozen_string_literal: true

require 'rbtorch_ai'

# Policy with a normal distribution, whose mean comes from a small network.
class GaussianPolicy < RbTorchAI::Nn::Module
  DEVIATION = 0.3

  def initialize(observations: 4, actions: 1, width: 32)
    super()
    @layers = [[observations, width], [width, width],
               [width, actions]].each_with_index.map do |(inputs, outputs), index|
      register_module("layer#{index}", RbTorchAI::Nn::LinearImpl.new(inputs, outputs))
    end
  end

  # The mean: the best known action.
  def forward(observation)
    *hidden, last = @layers
    last.forward(hidden.reduce(observation) { |values, layer| layer.forward(values).tanh })
  end

  def sample(observation)
    mean = forward(observation)
    mean + (RbTorchAI.randn_like(mean) * DEVIATION)
  end

  # Without the constant, which has no influence on the gradient.
  def log_probability(observation, action)
    (((action - forward(observation)) / DEVIATION).square * -0.5).sum([-1])
  end
end
