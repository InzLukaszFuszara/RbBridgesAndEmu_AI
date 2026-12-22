# frozen_string_literal: true

module RbROS2Emulator
  # Definitions of messages and services in the ROS 2 +.msg+ and +.srv+ format.
  #
  # The gem carries the common packages. Other interfaces come from Interfaces.define, from the
  # directories in the RBROS2_EMULATOR_INTERFACES variable (<tt>package/msg/Name.msg</tt> inside) and
  # from a sourced ROS 2 installation.
  module Interfaces
    # A field as written in the definition.
    Definition = Struct.new(:name, :type, :array, :limit, :bounded, :default)

    BUNDLED = File.expand_path('../../interfaces', __dir__)
    TYPE_NAME = %r{\A(?<package>\w+)/(?<kind>msg|srv)/(?<name>\w+?)(?<part>_Request|_Response)?\z}
    FIELD = %r{\A(?<type>[\w/]+)(?:<=\d+)?(?<array>\[(?<bounded><=)?(?<limit>\d*)\])?\s+(?<name>\w+)
            (?:\s+(?<default>.+))?\z}x
    CONSTANT = /\A\w+(?:<=\d+)?\s+\w+\s*=/
    # Generated for messages without fields, because C++ needs at least one.
    PLACEHOLDER = 'uint8 structure_needs_at_least_one_member'

    @texts = {}

    module_function

    # Adds an interface: <tt>define('my_msgs/msg/Reward', 'float64 value')</tt>. The two parts of
    # a service are separated with <tt>---</tt>, as in a +.srv+ file.
    def define(type_name, text)
      raise Error, "invalid interface name: #{type_name}" unless TYPE_NAME.match(type_name)

      @texts[type_name] = text
    end

    # Fields of a message, a request or a response.
    def fields(type_name)
      match = TYPE_NAME.match(type_name) or
        raise Error, 'Message type is not of the form package/type and cannot be processed'
      text = source(match[:package], match[:kind], match[:name])
      text = text.split(/^---\s*$/, 2)[match[:part] == '_Request' ? 0 : 1].to_s if match[:part]
      parse(text, match[:package])
    end

    def parse(text, package)
      lines = text.each_line.map { |line| strip_comment(line) }.reject { |line| line.empty? || CONSTANT.match?(line) }
      lines = [PLACEHOLDER] if lines.empty?
      lines.map { |line| parse_field(line, package) }
    end

    def parse_field(line, package)
      match = FIELD.match(line) or raise Error, "cannot parse the interface line: #{line}"
      Definition.new(match[:name].to_sym, full_type(match[:type], package), !match[:array].nil?, match[:limit].to_i,
                     !match[:bounded].nil?, default(match[:default]))
    end

    def full_type(type, package)
      return type if Codecs::PRIMITIVES.key?(type)
      return 'std_msgs/msg/Header' if type == 'Header'

      type.include?('/') ? type.sub(%r{\A(\w+)/(\w+)\z}, '\1/msg/\2') : "#{package}/msg/#{type}"
    end

    # Defaults are numbers, booleans, quoted texts or lists of them.
    def default(text)
      return if text.nil?
      return text[1..-2].split(',').map { |item| default(item.strip) } if text.start_with?('[')
      return text.downcase == 'true' if text.match?(/\A(true|false)\z/i)

      Integer(text, exception: false) || Float(text, exception: false) || text.gsub(/\A(['"])(.*)\1\z/, '\2')
    end

    def strip_comment(line)
      line.include?('"') || line.include?("'") ? line.strip : line.sub(/#.*/, '').strip
    end

    def source(package, kind, name)
      @texts["#{package}/#{kind}/#{name}"] || File.read(find(package, kind, name))
    end

    def find(package, kind, name)
      packages = directories.map { |directory| File.join(directory, package) }.select { |path| File.directory?(path) }
      raise Error, "package '#{package}' not found, searching: [#{directories.join(', ')}]" if packages.empty?

      packages.map { |path| File.join(path, kind, "#{name}.#{kind}") }.find { |path| File.file?(path) } or
        raise Error, "interface #{package}/#{kind}/#{name} not found in #{packages.join(', ')}"
    end

    def directories
      own = ENV.fetch('RBROS2_EMULATOR_INTERFACES', '').split(File::PATH_SEPARATOR)
      ros = ENV.fetch('AMENT_PREFIX_PATH', '').split(File::PATH_SEPARATOR).map { |prefix| File.join(prefix, 'share') }
      [*own, BUNDLED, *ros]
    end
  end
end
