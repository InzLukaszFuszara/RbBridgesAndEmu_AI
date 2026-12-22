# frozen_string_literal: true

module RbROS2MujocoBridge
  # Many simulations of one model, calculated in the threads of MuJoCo (+mjBatch+).
  #
  # The state of all simulations is a table: a row for each simulation and columns of the chosen fields.
  # It is packed in a String, without Ruby numbers.
  class Batch
    # Fields that belong to the state of a simulation. MuJoCo calculates all other fields of MjData.
    STATE_FIELDS = {
      'time' => MuJoCo::MJSTATE_TIME, 'qpos' => MuJoCo::MJSTATE_QPOS, 'qvel' => MuJoCo::MJSTATE_QVEL,
      'act' => MuJoCo::MJSTATE_ACT, 'ctrl' => MuJoCo::MJSTATE_CTRL
    }.freeze

    # Bytes in a number.
    NUMBER = 8

    # Part of every row: its place in the memory of the first simulation, its length and the distance to
    # the next simulation, in bytes.
    Part = Struct.new(:pointer, :bytes, :stride)
    private_constant :Part

    # Number of simulations and of the threads that calculate them.
    attr_reader :size, :threads

    # Hash of the field names and the numbers of their columns.
    attr_reader :columns

    attr_reader :model

    # +fields+ are names of MjData arrays with floating-point numbers, for example +qpos+ or +sensordata+.
    # +threads+ is limited by the number of processors when +nil+.
    def initialize(model, size, fields: %w[qpos qvel], threads: nil)
      raise ArgumentError, 'the number of simulations has to be positive' unless size.positive?

      @model = model
      @size = size
      @batch = Model.call_with_error { |error| create(threads, error) }
      @threads = MuJoCo.mjb_nthread(@batch)
      @stride = MuJoCo.mjb_nstate(@batch) * NUMBER
      @stage = fields.all? { |field| STATE_FIELDS.key?(field) } ? MuJoCo::MJSTAGE_NONE : MuJoCo::MJSTAGE_ACC
      @columns = {}
      @parts = join_parts(fields.map { |field| part(field) })
      @control = state_part('ctrl')
      reset
    end

    # Length of a row of #state.
    def width = columns.values.sum

    # Rows of all simulations, one after another.
    def state
      rows = Array.new(size) do |index|
        next read(@parts.first, index) if @parts.size == 1

        @parts.map { |part| read(part, index) }.join
      end
      rows.join
    end

    # Sets the controls of all simulations from packed numbers and makes +count+ steps.
    def step(controls, count = 1)
      length = @control.bytes
      unless controls.bytesize == length * size
        raise ArgumentError, "the controls need #{size} x #{length / NUMBER} numbers, got #{controls.bytesize / NUMBER}"
      end

      size.times { |index| write(@control, index, controls.byteslice(index * length, length)) } if length.positive?
      check MuJoCo.mjb_step(@batch, nil, 0, count, @stage)
    end

    # Starts the simulations with the numbers +indices+ (all by default) again: from the initial state or
    # from +keyframe+, moved randomly by at most +noise+ in every direction of motion and velocity.
    def reset(indices = nil, keyframe: nil, noise: 0.0, random: Random)
      indices ||= Array.new(size, &:itself)
      return if indices.empty?

      keys = keyframe && Array.new(indices.size, keyframe)
      check MuJoCo.mjb_reset(@batch, indices, indices.size, keys, @stage)
      return unless noise.positive?

      indices.each { |index| disturb(index, noise, random) }
      check MuJoCo.mjb_forward(@batch, indices, indices.size, @stage)
    end

    # Frees the memory of MuJoCo.
    def close
      MuJoCo.mjb_delete_batch(@batch) if @batch
      @batch = nil
    end

    private

    def create(threads, error)
      config = MuJoCo::MjBatchConfig.new
      MuJoCo.mjb_default_config(config)
      config.nthread = threads if threads
      MuJoCo.mjb_make_batch(model, size, config, error, Model::ERROR_SIZE)
    end

    def part(field)
      part = STATE_FIELDS.key?(field) ? state_part(field) : output_part(field)
      columns[field] = part.bytes / NUMBER
      part
    end

    def state_part(field)
      count = [0]
      pointer = MuJoCo.mjb_state_component(@batch, STATE_FIELDS.fetch(field), count)
      Part.new(pointer, count.first * NUMBER, @stride)
    end

    def output_part(field)
      unless MuJoCo::MjData.fields[field.to_sym]&.type&.base == 'double'
        raise ArgumentError, "#{field} is not an array of floating-point numbers in MjData"
      end

      count = [0]
      pointer = MuJoCo.mjb_output(@batch, field, count, nil) or
        raise ArgumentError, "MuJoCo cannot read #{field} from many simulations"
      Part.new(pointer, count.first * NUMBER, count.first * NUMBER)
    end

    # Neighbours in memory, such as +qpos+ and +qvel+, are read together.
    def join_parts(parts)
      parts.reject { |part| part.bytes.zero? }.each_with_object([]) do |part, joined|
        last = joined.last
        if last && last.stride == part.stride && (last.pointer + last.bytes).address == part.pointer.address
          last.bytes += part.bytes
        else
          joined << part
        end
      end
    end

    def read(part, index) = part.pointer.get_bytes(index * part.stride, part.bytes)
    def write(part, index, bytes) = part.pointer.put_bytes(index * part.stride, bytes)

    # mj_integratePos moves quaternions correctly, unlike an addition.
    def disturb(index, noise, random)
      move = Array.new(model.nv) { random.rand(-noise..noise) }
      positions = state_part('qpos')
      velocities = state_part('qvel')
      coordinates = read(positions, index).unpack('d*')
      MuJoCo.mj_integrate_pos(model, coordinates, move, 1.0)
      write(positions, index, coordinates.pack('d*'))
      speeds = read(velocities, index).unpack('d*').map { |speed| speed + random.rand(-noise..noise) }
      write(velocities, index, speeds.pack('d*'))
    end

    def check(failed)
      return if failed.zero?

      index = MuJoCo.mjb_status(@batch).read_array_of_int(size).index { |status| status != 0 }
      raise Error, "simulation #{index}: #{MuJoCo.mjb_error(@batch, index)}"
    end
  end
end
