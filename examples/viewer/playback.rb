# frozen_string_literal: true

require_relative '../humanoid_v2'

# Plays Humanoid-v2 for the viewer: chooses the actions, counts the episodes and keeps the camera and
# the abstract scene. It does not know GTK.
class Playback
  # Ways of choosing the actions. A trained policy is another entry: a name and a Proc that turns
  # an observation into an action.
  POLICIES = {
    'random' => ->(environment, _observation) { environment.action_space.sample(environment.num_envs) },
    'zero' => ->(environment, _observation) { RbTorchAI.zeros([environment.num_envs, 17]) }
  }.freeze

  # Camera of the viewer of Gymnasium: it looks at the torso from the side.
  DISTANCE = 4.0
  AZIMUTH = 90.0
  ELEVATION = -20.0

  Episode = Struct.new(:number, :steps, :return, :outcome)

  # The current and the previous episode, and the parts of the last reward.
  attr_reader :episode, :previous, :rewards, :policy

  # +model+ is the MjModel of the server.
  def initialize(environment, model, policies: POLICIES, seed: 1)
    @environment = environment
    @model = model
    @policies = policies
    @policy = policies.keys.first
    @seed = seed
    @data = MuJoCo.mj_make_data(model)
    @option = MuJoCo::MjvOption.new.tap { |option| MuJoCo.mjv_default_option(option) }
    @scene = MuJoCo::MjvScene.new.tap { |scene| MuJoCo.mjv_default_scene(scene) }
    MuJoCo.mjv_make_scene(model, @scene, 1000)
    reset
    reset_camera
  end

  # Starts the next episode. Its seed also chooses the random actions, so the same episode can be played again.
  def reset
    RbTorchAI.manual_seed(@seed)
    @observation, info = @environment.reset(seed: @seed)
    @seed += 1
    start_episode
    show(info[:state])
  end

  # Makes one step of the environment. An episode that ended stays on the screen until the next step.
  def step
    start_episode if episode.outcome
    action = @policies.fetch(policy).call(@environment, @observation)
    @observation, reward, terminated, truncated, info = @environment.step(action)
    @rewards = parts(info, reward)
    count(@rewards[:reward], terminated.any.item, truncated.any.item)
    show(info.fetch(:final_state, info[:state]))
  end

  def ended? = !episode.outcome.nil?
  def time = episode.steps * @environment.time_step
  def time_step = @environment.time_step

  # Height of the torso in metres.
  def height = @data.qpos[2]

  # Chooses the next way of acting.
  def next_policy
    names = @policies.keys
    @policy = names[(names.index(policy) + 1) % names.size]
  end

  def reset_camera
    @camera = MuJoCo::MjvCamera.new.tap { |camera| MuJoCo.mjv_default_free_camera(@model, camera) }
    @camera.distance = DISTANCE
    @camera.azimuth = AZIMUTH
    @camera.elevation = ELEVATION
    @camera.lookat = torso
  end

  def move_camera(action, horizontal, vertical)
    MuJoCo.mjv_move_camera(@model, action, horizontal, vertical, @camera)
  end

  # The abstract scene for the current state.
  def scene
    MuJoCo.mjv_update_scene(@model, @data, @option, nil, @camera, MuJoCo::MJCAT_ALL, @scene)
    @scene
  end

  private

  def start_episode
    @previous = episode if episode&.outcome
    @episode = Episode.new((episode&.number || 0) + 1, 0, 0.0, nil)
    @rewards = nil
  end

  def count(reward, terminated, truncated)
    episode.steps += 1
    episode.return += reward
    episode.outcome = 'time limit' if truncated
    episode.outcome = 'fell' if terminated
  end

  def parts(info, reward)
    names = %i[reward_linvel reward_quadctrl reward_alive reward_impact]
    names.to_h { |name| [name, info[name].item] }.merge(reward: reward.item)
  end

  # Copies the positions to the data of the viewer. The camera follows the robot on the floor.
  def show(state)
    before = torso
    @data.qpos.replace(state['qpos'].to_bytes(dtype: :float64).unpack('d*').first(@model.nq))
    MuJoCo.mj_forward(@model, @data)
    return unless @camera

    2.times { |axis| @camera.lookat[axis] += torso[axis] - before[axis] }
  end

  def torso = @data.qpos.to_a.first(3)
end
