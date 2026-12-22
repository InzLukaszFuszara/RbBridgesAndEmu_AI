# frozen_string_literal: true

require 'gtk4'
require_relative '../humanoid_v2'

# Table with the state of the episode and the parts of the last reward.
class NumbersTable < Gtk::Grid
  ROWS = { episode: 'Episode', steps: 'Step', time: 'Time', height: 'Torso height', state: 'State',
           reward_linvel: 'Velocity reward', reward_quadctrl: 'Control cost', reward_alive: 'Alive bonus',
           reward_impact: 'Impact cost', reward: 'Reward', return: 'Return', previous: 'Previous episode' }.freeze
  REWARDS = %i[reward_linvel reward_quadctrl reward_alive reward_impact reward].freeze

  # Shown before the first step.
  NOTHING = '–'

  def initialize(playback)
    super()
    @playback = playback
    self.row_spacing = 4
    @values = ROWS.transform_values { Gtk::Label.new.tap { |label| label.xalign = 1 } }
    ROWS.each_with_index do |(name, title), row|
      label = Gtk::Label.new(title)
      label.xalign = 0
      label.hexpand = true
      attach(label, 0, row, 1, 1)
      attach(@values[name], 1, row, 1, 1)
    end
  end

  def update(paused:)
    { **episode, **rewards, state: @playback.episode.outcome || (paused ? 'paused' : 'running'),
                            height: format('%.3f m', @playback.height), previous: }.each do |name, value|
      @values[name].label = value
    end
  end

  private

  def episode
    episode = @playback.episode
    { episode: episode.number.to_s, steps: "#{episode.steps} / #{HumanoidV2::MAX_EPISODE_STEPS}",
      time: format('%.3f s', @playback.time), return: format('%.2f', episode.return) }
  end

  # Adding zero changes -0.0 to 0.0.
  def rewards
    REWARDS.to_h do |name|
      [name, @playback.rewards ? format('%.3f', @playback.rewards[name].round(3) + 0.0) : NOTHING]
    end
  end

  def previous
    episode = @playback.previous
    episode ? format('%<steps>d steps, %<return>.1f', steps: episode.steps, return: episode.return) : NOTHING
  end
end
