# frozen_string_literal: true

require 'rb_mujoco'

# Draws an mjvScene with the Filament renderer on Vulkan and returns the pixels.
class Renderer
  include MuJoCo

  BACKGROUND = [0.3, 0.55, 0.9].freeze
  SHAPES = [MJGEOM_PLANE, MJGEOM_SPHERE, MJGEOM_CAPSULE, MJGEOM_ELLIPSOID, MJGEOM_CYLINDER, MJGEOM_BOX].freeze

  # The sun gives the shadows. The other lamp shines from the opposite side, so the shadows are not black.
  LIGHTS = [
    { direction: [0.3, 0.5, -1], intensity: 80_000, cast_shadow: true },
    { direction: [-0.5, -0.6, -0.7], intensity: 35_000, cast_shadow: false }
  ].freeze
  HEADLIGHT = 25_000

  # A plane of MuJoCo has no end, whatever its size, so the floor is drawn up to the horizon.
  FLOOR = [200, 200, 1].freeze

  # Two shades of grey for the squares of the floor, which show the movement of the camera.
  CHECKER = [150, 210].freeze
  CHECKER_SIZE = 256

  attr_reader :width, :height

  # +software+ draws without a graphics card.
  def initialize(width, height, software: false)
    @width = width
    @height = height
    config = default(:MjrfContextConfig, :mjrf_default_context_config)
    config.graphics_api = MJGRAPHICS_API_VULKAN
    config.software_rendering = software
    @context = MuJoCo.mjrf_create_context(config) or raise 'Vulkan is not available'
    @pixels = FFI::MemoryPointer.new(:uint8, width * height * 3)
    @renderables = {}
    @floor = checker_texture
    build_scene
  end

  # RGB bytes, rows from top to bottom.
  def draw(scene)
    scene_geoms(scene).each_with_index { |geom, index| place(renderable(index, geom.type), geom) }
    frame = MuJoCo.mjrf_render(@context, request(scene), 1, read_request, 1)
    MuJoCo.mjrf_wait_for_frame(@context, frame)
    @pixels.read_bytes(@pixels.size)
  end

  private

  def default(type, function) = MuJoCo.const_get(type).new.tap { |struct| MuJoCo.public_send(function, struct) }

  def build_scene
    @scene = MuJoCo.mjrf_create_scene(@context, default(:MjrfSceneParams, :mjrf_default_scene_params))
    MuJoCo.mjrf_set_clear_color(@context, BACKGROUND)
    LIGHTS.each { |light| add_light(**light) }
    @target = MuJoCo.mjrf_create_render_target(@context, target_config)
  end

  def add_light(direction:, intensity:, cast_shadow:)
    params = default(:MjrfLightParams, :mjrf_default_light_params)
    params.type = MJLIGHT_DIRECTIONAL
    params.color = [1, 1, 1]
    params.intensity = intensity
    params.cast_shadow = cast_shadow
    light = MuJoCo.mjrf_create_light(@context, params)
    MuJoCo.mjrf_set_light_pose(light, [0, 0, 5], direction)
    MuJoCo.mjrf_add_scene_light(@scene, light)
  end

  def checker_texture
    config = default(:MjrfTextureConfig, :mjrf_default_texture_config)
    config.width = config.height = CHECKER_SIZE
    config.format = MJPIXEL_FORMAT_RGB8
    config.sampler_type = MJTEXTURE_2D
    @checker = FFI::MemoryPointer.from_string(checker_pixels)
    data = default(:MjrfTextureData, :mjrf_default_texture_data)
    data.bytes = @checker
    data.num_bytes = CHECKER_SIZE * CHECKER_SIZE * 3
    MuJoCo.mjrf_create_texture(@context, config).tap { |texture| MuJoCo.mjrf_upload_texture(texture, data) }
  end

  def checker_pixels
    half = CHECKER_SIZE / 2
    dark, light = CHECKER.map { |shade| [shade].pack('C') * 3 * half }
    ((dark + light) * half) + ((light + dark) * half)
  end

  def target_config
    default(:MjrfRenderTargetConfig, :mjrf_default_render_target_config).tap do |config|
      config.width = width
      config.height = height
      config.color_format = MJPIXEL_FORMAT_RGB8
      config.depth_format = MJPIXEL_FORMAT_DEPTH32F
    end
  end

  # The viewer draws the primitive shapes only.
  def scene_geoms(scene)
    first = scene[:geoms]
    geoms = Array.new(scene.ngeom) { |index| MjvGeom.new(first + (index * MjvGeom.size)) }
    geoms.select { |geom| SHAPES.include?(geom.type) }
  end

  def renderable(index, shape)
    @renderables[[index, shape]] ||= begin
      params = default(:MjrfRenderableParams, :mjrf_default_renderable_params)
      MuJoCo.mjrf_create_renderable(@context, params).tap do |item|
        MuJoCo.mjrf_set_renderable_geom_mesh(item, shape, 24, 32, 8)
        MuJoCo.mjrf_add_scene_renderable(@scene, item)
      end
    end
  end

  def place(item, geom)
    MuJoCo.mjrf_set_renderable_material(item, material(geom))
    MuJoCo.mjrf_set_renderable_pose(item, geom.pos, geom.mat)
    MuJoCo.mjrf_set_renderable_size(item, geom.type == MJGEOM_PLANE ? FLOOR : geom.size)
  end

  def material(geom)
    default(:MjrfMaterial, :mjrf_default_material).tap do |material|
      material.color = geom.rgba
      material.metallic = 0
      material.roughness = 0.7
      next unless geom.type == MJGEOM_PLANE

      material.color_texture = @floor
      material.uv_scale = FLOOR
    end
  end

  def request(scene)
    default(:MjrfRenderRequest, :mjrf_default_render_request).tap do |request|
      request.scene = @scene
      request.camera = MuJoCo.mjv_average_camera(*scene.camera)
      request.target = @target
      request.viewport.width = width
      request.viewport.height = height
      request.headlight = true
      request.headlight_intensity = HEADLIGHT
      request.headlight_color = [1, 1, 1]
    end
  end

  def read_request
    default(:MjrfReadRequest, :mjrf_default_read_request).tap do |request|
      request.target = @target
      request.output = @pixels
      request.num_bytes = @pixels.size
    end
  end
end
