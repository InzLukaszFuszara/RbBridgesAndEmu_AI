# frozen_string_literal: true

require_relative 'helper'
require_relative '../../examples/viewer/playback'

# The part of the viewer that needs no window. VISUAL.md describes the tests of the window.
class PlaybackTest < Minitest::Test
  include BridgeHelpers

  def setup
    super
    name = unique('humanoid')
    @server = HumanoidV2.server(name:)
    @executor.add_node(@server.node)
    @env = HumanoidV2.new(executor: @executor, server: "/#{name}", name: unique('client'))
    @playback = Playback.new(@env, @server.batch.model, seed: 2)
  end

  def teardown
    @env.close
    @executor.remove_node(@server.node)
    @server.close
  end

  def test_step
    assert_equal [1, 0, 0.0, nil], @playback.episode.to_a
    assert_nil @playback.rewards
    assert_in_delta 1.4, @playback.height, 0.011
    @playback.step
    assert_in_delta 0.015, @playback.time
    parts = @playback.rewards.values
    assert_in_delta parts.first(4).sum, parts.last, 1e-5
    assert_in_delta parts.last, @playback.episode.return
  end

  def test_the_fall_stays_until_the_next_step
    play_until_end
    ended = @playback.episode
    assert_equal 'fell', ended.outcome
    assert_operator @playback.height, :<, 1.0
    @playback.step
    assert_equal ended, @playback.previous
    assert_equal [2, 1, nil], @playback.episode.to_a.values_at(0, 1, 3)
    assert_operator @playback.height, :>, 1.3
  end

  def test_the_same_seed_gives_the_same_episode
    play_until_end
    first = @playback.episode.to_a
    again = Playback.new(@env, @server.batch.model, seed: 2)
    again.step until again.ended?
    assert_equal first, again.episode.to_a
  end

  def test_policies
    @playback.next_policy
    @playback.step
    assert_equal ['zero', 0.0], [@playback.policy, @playback.rewards[:reward_quadctrl].abs]
    @playback.next_policy
    assert_equal 'random', @playback.policy
  end

  def test_an_abandoned_episode_is_not_the_previous_one
    @playback.step
    @playback.reset
    assert_nil @playback.previous
    assert_equal [2, 0], @playback.episode.to_a.first(2)
  end

  def test_scene_has_the_whole_robot_and_the_floor
    assert_equal @server.batch.model.ngeom, @playback.scene.ngeom
  end

  private

  def play_until_end = (@playback.step until @playback.ended?)
end
