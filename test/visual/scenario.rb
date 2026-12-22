# frozen_string_literal: true

require 'fileutils'

# Uses the window of examples/view_humanoid_v2.rb like a person would and takes a screenshot after every step.
#
# The rules are in VISUAL.md. Screenshots go to test/visual/screens, their descriptions to test/visual/REPORT.md.
class Scenario
  DISPLAY = ':97'
  ROOT = File.expand_path('../..', __dir__)
  SCREENS = File.join(__dir__, 'screens')
  LOG = File.join(ROOT, 'tmp/viewer.log')
  LIBRARIES = %w[rbros2_emulator rbros2_mujoco_bridge rbros2_torch_bridge].map { |name| "-I#{ROOT}/#{name}/lib" }

  # Middle of the picture and of the buttons, relative to the window without decorations.
  PICTURE = [360, 270].freeze
  RUN = [805, 29].freeze
  STEP = [960, 29].freeze
  EPISODE = [805, 69].freeze
  CAMERA = [960, 69].freeze
  ACTIONS = [805, 109].freeze
  SPEED = [960, 109].freeze

  # Steps of the first episode started with the button.
  FALL = 18

  def run
    FileUtils.rm_rf(SCREENS)
    FileUtils.mkdir_p([SCREENS, File.dirname(LOG)])
    with_viewer { steps }
  end

  private

  def steps
    step('start') { sleep 1 }
    step('click_pause') { click(RUN) }
    step('click_new_episode') { click(EPISODE) }
    camera_steps
    episode_steps
    step('key_escape_closes', closed: true) { key('Escape') }
  end

  # The simulation is paused, so every difference comes from the camera.
  def camera_steps
    step('left_drag_rotates') { drag(1, [200, 0]) }
    step('right_drag_moves') { drag(3, [120, 0]) }
    step('wheel_up_zooms_in') { 5.times { tool('click', '4') } }
    step('wheel_down_zooms_out') { 10.times { tool('click', '5') } }
    step('click_camera_restores_view') { click(CAMERA) }
    step('left_drag_shows_front') { drag(1, [-200, 0]) }
    step('key_c_restores_view') { key('c') }
  end

  def episode_steps
    step('key_right_one_step') { key('Right') }
    step('click_step') { click(STEP) }
    step('key_right_until_fall') { (FALL - 2).times { key('Right') } }
    step('key_right_starts_next_episode') { key('Right') }
    step('click_actions_zero') { click(ACTIONS) }
    step('key_r_new_episode') { key('r') }
    step('key_right_30_steps_without_force') { 30.times { key('Right') } }
    step('click_speed_half') { click(SPEED) }
    step('key_s_speed_quarter') { key('s') }
    step('key_a_actions_random') { key('a') }
    step('key_space_runs') { key('space') }
    step('click_step_is_ignored_while_running') { click(STEP) }
    step('key_space_pauses') { key('space') }
    step('key_x_is_ignored') { key('x') }
  end

  # Performs one mouse or keyboard action and saves what the window shows afterwards. The whole screen is saved
  # when the window should be +closed+.
  def step(name, closed: false)
    yield
    sleep 0.8
    @count = @count.to_i + 1
    file = File.join(SCREENS, format('%<count>02d_%<name>s.png', count: @count, name:))
    system('import', '-window', closed ? 'root' : @window, file, exception: true)
    # Few colours without dithering make the files small.
    system('mogrify', '-strip', '+dither', '-colors', '64', file, exception: true)
    puts file
  end

  def with_viewer
    processes = [spawn('Xvfb', DISPLAY, '-screen', '0', '1100x700x24', err: File::NULL)]
    ENV.update('DISPLAY' => DISPLAY, 'GDK_BACKEND' => 'x11', 'GSK_RENDERER' => 'cairo', 'GTK_A11Y' => 'none')
    sleep 1
    processes << spawn('openbox', err: File::NULL)
    processes << spawn_viewer
    @window = `xdotool search --sync --onlyvisible --name '^Humanoid-v2$'`.lines.first.chomp
    tool('windowactivate', '--sync', @window)
    yield
  ensure
    processes.reverse_each { |pid| stop(pid) }
  end

  def spawn_viewer
    environment = { 'MUJOCO_SOFTWARE_RENDERING' => '1', 'SEED' => '1',
                    'RBROS2_BACKEND' => ENV.fetch('RBROS2_BACKEND', 'emulator') }
    spawn(environment, RbConfig.ruby, *LIBRARIES, "#{ROOT}/examples/view_humanoid_v2.rb",
          err: LOG)
  end

  def stop(pid)
    Process.kill('TERM', pid)
    Process.wait(pid)
  rescue Errno::ESRCH
    nil
  end

  def tool(*) = system('xdotool', *, exception: true)
  def key(name) = tool('key', name)
  def move(position) = tool('mousemove', '--window', @window, *position.map(&:to_s))

  def click(position)
    move(position)
    tool('click', '1')
  end

  def drag(button, offset)
    move(PICTURE)
    tool('mousedown', button.to_s)
    10.times { |index| move(PICTURE.zip(offset).map { |start, length| start + (length * (index + 1) / 10) }) }
    tool('mouseup', button.to_s)
    move(PICTURE)
  end
end

Scenario.new.run if $PROGRAM_NAME == __FILE__
