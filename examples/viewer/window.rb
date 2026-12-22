# frozen_string_literal: true

require 'gtk4'
require_relative 'numbers_table'
require_relative 'playback'
require_relative 'renderer'

# GTK 4 window with the robot on the left and the numbers of the environment on the right.
#
# The left mouse button rotates the camera, the right one moves it and the wheel zooms.
class ViewerWindow < Gtk::ApplicationWindow
  TITLE = 'Humanoid-v2'
  WIDTH = 720
  HEIGHT = 540
  PANEL = 300
  FRAME = 1.0 / 30
  # A slower computer shows the simulation in slow motion.
  LONGEST_FRAME = 0.1
  DRAG_ACTIONS = { 1 => MuJoCo::MJMOUSE_ROTATE_V, 3 => MuJoCo::MJMOUSE_MOVE_V }.freeze
  ZOOM_STEP = 0.05

  # Random actions make the robot fall after about 0.4 s, so slower speeds are needed to see it.
  SPEEDS = [1.0, 0.5, 0.25, 0.1].freeze

  # Seconds for which the end of an episode stays on the screen.
  PAUSE_AFTER_EPISODE = 1.0

  KEYS = { Gdk::Keyval::KEY_space => :toggle, Gdk::Keyval::KEY_Right => :single_step, Gdk::Keyval::KEY_r => :restart,
           Gdk::Keyval::KEY_a => :change_policy, Gdk::Keyval::KEY_s => :change_speed,
           Gdk::Keyval::KEY_c => :reset_camera, Gdk::Keyval::KEY_Escape => :close }.freeze
  HELP = "Space: run or pause\nRight arrow: one step\nR: new episode\nA: actions\nS: speed\nC: camera\nEsc: close"

  def initialize(application, playback, renderer)
    super(application)
    @playback = playback
    @renderer = renderer
    @paused = false
    @speed = SPEEDS.first
    @due = 0.0
    self.title = TITLE
    self.resizable = false
    build_widgets
    connect_mouse
    connect_keyboard
    @last = now
    # With a higher priority a slow computer would draw the pictures and never show them.
    GLib::Timeout.add((FRAME * 1000).round, GLib::PRIORITY_DEFAULT_IDLE) { tick }
  end

  private

  def build_widgets
    @picture = Gtk::Picture.new
    @picture.set_size_request(WIDTH, HEIGHT)
    content = Gtk::Box.new(:horizontal, 12)
    [@picture, build_panel].each { |widget| content.append(widget) }
    self.child = content
  end

  def build_panel
    panel = Gtk::Box.new(:vertical, 12)
    panel.set_size_request(PANEL, -1)
    panel.margin_top = panel.margin_bottom = panel.margin_end = 12
    help = Gtk::Label.new(HELP)
    help.xalign = 0
    [build_buttons, @numbers = NumbersTable.new(@playback), help].each { |widget| panel.append(widget) }
    panel
  end

  def build_buttons
    @run = button('Pause') { toggle }
    @step = button('Step') { single_step }
    @policy = button('') { change_policy }
    @speed_button = button('') { change_speed }
    arrange(@run, @step, button('New episode') { restart }, button('Camera') { reset_camera }, @policy, @speed_button)
  end

  # Two columns of equal width.
  def arrange(*buttons)
    Gtk::Grid.new.tap do |grid|
      grid.row_spacing = grid.column_spacing = 6
      grid.column_homogeneous = true
      buttons.each_with_index { |button, index| grid.attach(button, index % 2, index / 2, 1, 1) }
    end
  end

  # Buttons leave the keyboard focus alone, so the space bar never presses them.
  def button(label, &action)
    Gtk::Button.new(label:).tap do |button|
      button.focusable = false
      button.signal_connect(:clicked, &action)
    end
  end

  def connect_mouse
    DRAG_ACTIONS.each { |button, action| @picture.add_controller(drag(button, action)) }
    scroll = Gtk::EventControllerScroll.new(:vertical)
    scroll.signal_connect(:scroll) do |_, _, steps|
      @playback.move_camera(MuJoCo::MJMOUSE_ZOOM, 0, -ZOOM_STEP * steps)
      true
    end
    @picture.add_controller(scroll)
  end

  def drag(button, action)
    last = [0, 0]
    Gtk::GestureDrag.new.tap do |gesture|
      gesture.button = button
      gesture.signal_connect(:drag_begin) { last = [0, 0] }
      gesture.signal_connect(:drag_update) do |_, x, y|
        @playback.move_camera(action, (x - last[0]) / HEIGHT, (y - last[1]) / HEIGHT)
        last = [x, y]
      end
    end
  end

  # Tells GTK whether the key had a meaning.
  def connect_keyboard
    keys = Gtk::EventControllerKey.new
    keys.signal_connect(:key_pressed) do |_, key, *|
      action = KEYS[key]
      send(action) if action
      !action.nil?
    end
    add_controller(keys)
  end

  def toggle = @paused = !@paused
  def single_step = @paused && @playback.step
  def change_policy = @playback.next_policy
  def change_speed = @speed = SPEEDS[(SPEEDS.index(@speed) + 1) % SPEEDS.size]
  def reset_camera = @playback.reset_camera

  def restart
    @due = 0.0
    @playback.reset
  end

  def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)

  def tick
    advance unless @paused
    @last = now
    bytes = GLib::Bytes.new(@renderer.draw(@playback.scene))
    @picture.paintable = Gdk::MemoryTexture.new(WIDTH, HEIGHT, :r8g8b8, bytes, WIDTH * 3)
    update_buttons
    @numbers.update(paused: @paused)
    GLib::Source::CONTINUE
  end

  # Makes the steps for the time since the last frame. The end of an episode delays the next step.
  def advance
    @due += [now - @last, LONGEST_FRAME].min * @speed
    while @due >= @playback.time_step
      @due -= @playback.time_step
      @playback.step
      @due = -PAUSE_AFTER_EPISODE * @speed if @playback.ended?
    end
  end

  def update_buttons
    @run.label = @paused ? 'Run' : 'Pause'
    @step.sensitive = @paused
    @policy.label = "Actions: #{@playback.policy}"
    @speed_button.label = "Speed: #{@speed}×"
  end
end
