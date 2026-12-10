# frozen_string_literal: true

require 'oj'
require 'rubidium'

module Isotope
  # Translates between JSON/Hash payloads and Rubidium 2D/3D physics objects.
  module Serializer
    SCENE_TYPE_BY_DIMENSION = {
      2 => 'Scene2D',
      3 => 'Scene3D'
    }.freeze

    BODY_TYPE_BY_DIMENSION = {
      2 => 'RigidBody2d',
      3 => 'RigidBody3d'
    }.freeze

    COLLIDERS_2D = %w[CircleCollider RectangleCollider].freeze
    COLLIDERS_3D = %w[SphereCollider BoxCollider].freeze

    module_function

    # Returns true if +scene+ is a 3D Rubidium scene.
    def scene_3d?(scene)
      scene.is_a?(Rubidium::Scene3D)
    end

    # Normalizes a dimension/type hint into 2, 3, or nil.
    def normalize_dimension(value)
      return nil if value.nil?

      case value
      when 2, '2', '2d', '2D', :d2, :'2d', :'2D', 'Scene2D', 'Scene2d', 'RigidBody2d', 'RigidBody2D'
        2
      when 3, '3', '3d', '3D', :d3, :'3d', :'3D', 'Scene3D', 'Scene3d', 'RigidBody3d', 'RigidBody3D'
        3
      else
        raise ArgumentError, "Unsupported dimension or scene type: #{value.inspect}"
      end
    end

    # Serializes a Rubidium::Scene2D or Rubidium::Scene3D into a JSON-compatible Ruby Hash.
    def serialize_scene(scene)
      data = Oj.load(Rubidium::SceneSaver.to_json(scene), mode: :strict)
      data['cell_size'] = serialize_number_input(scene.cell_size)
      data['effective_cell_size'] = serialize_number_input(effective_cell_size(scene))
      data['collision_iterations'] = scene.collision_iterations if scene.respond_to?(:collision_iterations)
      data
    end

    # Serializes a single Rubidium::RigidBody2d or Rubidium::RigidBody3d into a JSON-compatible Hash.
    def serialize_rigidbody(body, id: nil)
      temp_scene = if body.is_a?(Rubidium::RigidBody3d)
                     Rubidium::Scene3D.new({ 1 => body })
                   else
                     Rubidium::Scene2D.new({ 1 => body })
                   end
      data = serialize_scene(temp_scene)['rigid_bodies']['1']
      data['id'] = id unless id.nil?
      data
    end

    # Builds a Rubidium::Scene2D or Rubidium::Scene3D from nil, a Scene instance, a JSON string, or a Hash.
    def build_scene(data = nil, dimension: nil, **attrs)
      data = attrs if data.nil? && !attrs.empty?
      explicit_dim = normalize_dimension(dimension)

      if data.nil?
        return explicit_dim == 3 ? Rubidium::Scene3D.new : Rubidium::Scene2D.new
      end

      if data.is_a?(Rubidium::Scene2D) || data.is_a?(Rubidium::Scene3D)
        actual_dim = scene_3d?(data) ? 3 : 2
        if explicit_dim && explicit_dim != actual_dim
          raise ArgumentError, "Expected #{SCENE_TYPE_BY_DIMENSION[explicit_dim]}, got #{data.class}"
        end

        return data
      end

      parsed = data.is_a?(String) ? Oj.load(data, mode: :strict) : data
      raise ArgumentError, 'Expected scene data to be a Hash or JSON object' unless parsed.is_a?(Hash)

      if parsed.empty?
        return explicit_dim == 3 ? Rubidium::Scene3D.new : Rubidium::Scene2D.new
      end

      hash = stringify_keys(parsed)
      dim = resolve_scene_dimension(hash, explicit_dimension: explicit_dim)
      cell_size = hash.key?('cell_size') ? parse_cell_size(hash['cell_size']) : nil
      collision_iterations = if hash.key?('collision_iterations')
                               parse_collision_iterations(hash['collision_iterations'])
                             end

      normalized = normalize_scene_hash(hash, dimension: dim)
      json = Oj.dump(normalized, mode: :strict)
      scene = Rubidium::SceneLoader.from_json(json)
      scene.cell_size = cell_size
      scene.collision_iterations = collision_iterations unless collision_iterations.nil?
      scene
    end

    # Validates and normalizes a broad-phase grid cell_size (nil for auto, or a positive finite Float).
    def parse_cell_size(value)
      return nil if value.nil?

      raise ArgumentError, "cell_size must be nil or a positive number, got #{value.inspect}" unless value.is_a?(Numeric)

      size = value.to_f
      raise ArgumentError, "cell_size must be finite and positive, got #{value.inspect}" unless size.finite? && size.positive?

      size
    end

    # Validates and normalizes collision_iterations (nil for default, or a positive Integer).
    def parse_collision_iterations(value)
      return nil if value.nil?

      unless value.is_a?(Integer) && value.positive?
        raise ArgumentError, "collision_iterations must be nil or a positive integer, got #{value.inspect}"
      end

      value
    end

    # Returns the effective broad-phase spatial hashmap cell size for +scene+.
    def effective_cell_size(scene)
      return scene.cell_size if scene.cell_size

      extents = []
      scene.rigid_bodies.each_value do |body|
        col = body.collider
        next unless col

        if col.respond_to?(:radius)
          r = col.radius.to_f
          extents << 2.0 * r if r > 0.0
        elsif col.respond_to?(:width) && col.respond_to?(:height) && col.respond_to?(:depth)
          ext = if col.respond_to?(:aabb_half_extents)
                  half = col.aabb_half_extents(body.respond_to?(:rotation_matrix) ? body.rotation_matrix : nil)
                  [2.0 * half.x, 2.0 * half.y, 2.0 * half.z].max
                else
                  [col.width.to_f, col.height.to_f, col.depth.to_f].max
                end
          extents << ext if ext > 0.0
        elsif col.respond_to?(:width) && col.respond_to?(:height)
          ext = if col.respond_to?(:aabb_half_extents)
                  rot = body.respond_to?(:rotation) ? body.rotation.to_f : 0.0
                  half = col.aabb_half_extents(rot)
                  [2.0 * half.x, 2.0 * half.y].max
                else
                  [col.width.to_f, col.height.to_f].max
                end
          extents << ext if ext > 0.0
        end
      end

      return 1.0 if extents.empty?

      avg_extent = extents.sum / extents.size
      max_extent = extents.max
      [avg_extent, max_extent / 16.0].max
    end

    # Builds a Rubidium::RigidBody2d or Rubidium::RigidBody3d from a RigidBody instance, JSON string, or Hash.
    def build_rigidbody(data = nil, dimension: nil, **attrs)
      data = attrs if data.nil? && !attrs.empty?
      explicit_dim = normalize_dimension(dimension)

      if data.is_a?(Rubidium::RigidBody2d) || data.is_a?(Rubidium::RigidBody3d)
        actual_dim = data.is_a?(Rubidium::RigidBody3d) ? 3 : 2
        if explicit_dim && explicit_dim != actual_dim
          raise ArgumentError, "Expected #{BODY_TYPE_BY_DIMENSION[explicit_dim]}, got #{data.class}"
        end

        return data
      end

      parsed = data.is_a?(String) ? Oj.load(data, mode: :strict) : data
      raise ArgumentError, 'Expected rigid body data to be a Hash or JSON object' unless parsed.is_a?(Hash)

      hash = stringify_keys(parsed)
      dim = resolve_body_dimension(hash, explicit_dimension: explicit_dim)
      normalized = normalize_rigidbody_hash(hash, dimension: dim)
      payload = {
        'type' => SCENE_TYPE_BY_DIMENSION[dim],
        'rigid_bodies' => { '1' => normalized }
      }
      scene = Rubidium::SceneLoader.from_json(Oj.dump(payload, mode: :strict))
      scene.get_rigidbody(1)
    end

    # Builds a Rubidium::Vector2 from a Vector2, [x, y] Array, or {x, y} Hash.
    def build_vector2(data)
      return Rubidium::Vector2.new(data.x, data.y) if data.is_a?(Rubidium::Vector2)

      if data.is_a?(Array)
        raise ArgumentError, 'Vector2 array must have 2 elements' unless data.size == 2

        return Rubidium::Vector2.new(Float(data[0]), Float(data[1]))
      end

      if data.is_a?(Hash)
        hash = stringify_keys(data)
        raise ArgumentError, "Vector2 hash must contain 'x' and 'y'" unless hash.key?('x') && hash.key?('y')

        return Rubidium::Vector2.new(Float(hash['x']), Float(hash['y']))
      end

      raise ArgumentError, "Unsupported Vector2 format: #{data.inspect}"
    end

    # Builds a Rubidium::Vector3 from a Vector3, [x, y, z] Array, or {x, y, z} Hash.
    def build_vector3(data)
      return Rubidium::Vector3.new(data.x, data.y, data.z) if data.is_a?(Rubidium::Vector3)

      if data.is_a?(Array)
        raise ArgumentError, 'Vector3 array must have 3 elements' unless data.size == 3

        return Rubidium::Vector3.new(Float(data[0]), Float(data[1]), Float(data[2]))
      end

      if data.is_a?(Hash)
        hash = stringify_keys(data)
        unless hash.key?('x') && hash.key?('y') && hash.key?('z')
          raise ArgumentError, "Vector3 hash must contain 'x', 'y', and 'z'"
        end

        return Rubidium::Vector3.new(Float(hash['x']), Float(hash['y']), Float(hash['z']))
      end

      raise ArgumentError, "Unsupported Vector3 format: #{data.inspect}"
    end

    # Builds a Vector2 (dimension: 2) or Vector3 (dimension: 3).
    def build_vector(data = nil, dimension: 2, **attrs)
      data = attrs if data.nil? && !attrs.empty?
      dim = normalize_dimension(dimension) || 2
      dim == 3 ? build_vector3(data) : build_vector2(data)
    end

    # Builds a Rubidium::Quaternion from a Quaternion, [w, x, y, z] Array, or {w, x, y, z} Hash.
    def build_quaternion(data)
      return Rubidium::Quaternion.new(data.w, data.x, data.y, data.z) if data.is_a?(Rubidium::Quaternion)

      if data.is_a?(Array)
        raise ArgumentError, 'Quaternion array must have 4 elements' unless data.size == 4

        return Rubidium::Quaternion.new(Float(data[0]), Float(data[1]), Float(data[2]), Float(data[3]))
      end

      if data.is_a?(Hash)
        hash = stringify_keys(data)
        unless hash.key?('w') && hash.key?('x') && hash.key?('y') && hash.key?('z')
          raise ArgumentError, "Quaternion hash must contain 'w', 'x', 'y', and 'z'"
        end

        return Rubidium::Quaternion.new(Float(hash['w']), Float(hash['x']), Float(hash['y']), Float(hash['z']))
      end

      raise ArgumentError, "Unsupported Quaternion format: #{data.inspect}"
    end

    # Parses a finite numeric scalar (used for 2D torque and angular impulse).
    def build_scalar(data, name: 'value')
      raise ArgumentError, "#{name} must be a finite number, got #{data.inspect}" unless data.is_a?(Numeric)

      val = data.to_f
      raise ArgumentError, "#{name} must be a finite number, got #{data.inspect}" unless val.finite?

      val
    end

    def resolve_scene_dimension(hash, explicit_dimension: nil)
      type_dim = hash.key?('type') && !hash['type'].nil? ? normalize_dimension(hash['type']) : nil
      hint_raw = hash.key?('dimension') ? hash['dimension'] : hash['dimensions']
      hint_dim = hint_raw.nil? ? nil : normalize_dimension(hint_raw)

      chosen = explicit_dimension
      [type_dim, hint_dim].compact.each do |d|
        if chosen && chosen != d
          raise ArgumentError, "Conflicting scene dimensions specified (#{chosen}D vs #{d}D)"
        end

        chosen = d
      end

      return chosen unless chosen.nil?

      inferred = infer_dimension_from_bodies(hash['rigid_bodies'])
      inferred || 2
    end
    private_class_method :resolve_scene_dimension

    def resolve_body_dimension(hash, explicit_dimension: nil)
      type_dim = hash.key?('type') && !hash['type'].nil? ? normalize_dimension(hash['type']) : nil
      if explicit_dimension && type_dim && explicit_dimension != type_dim
        raise ArgumentError, "Conflicting rigid body dimensions specified (#{explicit_dimension}D vs #{type_dim}D)"
      end

      return explicit_dimension unless explicit_dimension.nil?
      return type_dim unless type_dim.nil?

      infer_body_dimension(hash) || 2
    end
    private_class_method :resolve_body_dimension

    def infer_dimension_from_bodies(raw_bodies)
      entries = case raw_bodies
                when Hash then raw_bodies.values
                when Array then raw_bodies
                else return nil
                end

      entries.each do |entry|
        dim = infer_body_dimension(entry)
        return dim unless dim.nil?
      end
      nil
    end
    private_class_method :infer_dimension_from_bodies

    def infer_body_dimension(entry)
      return 3 if entry.is_a?(Rubidium::RigidBody3d)
      return 2 if entry.is_a?(Rubidium::RigidBody2d)
      return nil unless entry.is_a?(Hash)

      hash = stringify_keys(entry)
      if hash['type']
        return normalize_dimension(hash['type'])
      end

      return 3 if hash.key?('orientation') && !hash['orientation'].nil?

      col = hash['collider']
      if col.is_a?(Rubidium::Collision::SphereCollider) || col.is_a?(Rubidium::Collision::BoxCollider)
        return 3
      elsif col.is_a?(Rubidium::Collision::CircleCollider) || col.is_a?(Rubidium::Collision::RectangleCollider)
        return 2
      elsif col.is_a?(Hash)
        col_type = stringify_keys(col)['type']
        return 3 if COLLIDERS_3D.include?(col_type)
        return 2 if COLLIDERS_2D.include?(col_type)
      end

      %w[position velocity acceleration rotation angular_velocity angular_acceleration inertia].each do |field|
        val = hash[field]
        next if val.nil?
        return 3 if val.is_a?(Rubidium::Vector3) || val.is_a?(Rubidium::Quaternion)
        return 3 if val.is_a?(Array) && (val.size == 3 || (field == 'rotation' && val.size == 4))
        return 3 if val.is_a?(Hash) && (stringify_keys(val).key?('z') || stringify_keys(val).key?('w'))
      end

      nil
    end
    private_class_method :infer_body_dimension

    def normalize_scene_hash(raw, dimension: 2)
      hash = stringify_keys(raw)
      scene_type = SCENE_TYPE_BY_DIMENSION[dimension]
      raw_bodies = hash['rigid_bodies']

      normalized_bodies = case raw_bodies
                          when nil
                            {}
                          when Hash
                            raw_bodies.each_with_object({}) do |(id, entry), acc|
                              acc[id.to_s] = normalize_rigidbody_hash(entry, dimension: dimension)
                            end
                          when Array
                            raw_bodies.map { |entry| normalize_rigidbody_hash(entry, dimension: dimension) }
                          else
                            raise ArgumentError, "Expected 'rigid_bodies' to be a Hash or Array"
                          end

      {
        'type' => scene_type,
        'rigid_bodies' => normalized_bodies
      }
    end
    private_class_method :normalize_scene_hash

    def normalize_rigidbody_hash(raw, dimension: 2)
      if raw.is_a?(Rubidium::RigidBody2d) || raw.is_a?(Rubidium::RigidBody3d)
        actual_dim = raw.is_a?(Rubidium::RigidBody3d) ? 3 : 2
        if actual_dim != dimension
          raise ArgumentError, "Expected #{BODY_TYPE_BY_DIMENSION[dimension]}, got #{raw.class}"
        end

        return serialize_rigidbody(raw)
      end

      raise ArgumentError, 'Expected rigid body entry to be a Hash' unless raw.is_a?(Hash)

      hash = stringify_keys(raw)
      if hash['type']
        type_dim = normalize_dimension(hash['type'])
        if type_dim != dimension
          raise ArgumentError, "Expected #{BODY_TYPE_BY_DIMENSION[dimension]}, got #{hash['type']}"
        end
      end

      if dimension == 3
        normalize_rigidbody_3d_hash(hash)
      else
        normalize_rigidbody_2d_hash(hash)
      end
    end
    private_class_method :normalize_rigidbody_hash

    def normalize_rigidbody_2d_hash(hash)
      friction_default = hash.key?('friction') && !hash['friction'].nil? ? hash['friction'] : 0.0
      static_friction = if hash.key?('static_friction') && !hash['static_friction'].nil?
                          hash['static_friction']
                        else
                          friction_default
                        end
      dynamic_friction = if hash.key?('dynamic_friction') && !hash['dynamic_friction'].nil?
                           hash['dynamic_friction']
                         else
                           friction_default
                         end

      result = {
        'type' => 'RigidBody2d',
        'mass' => serialize_number_input(hash.key?('mass') ? hash['mass'] : 1.0),
        'position' => normalize_vector2_hash(hash['position'] || { 'x' => 0.0, 'y' => 0.0 }),
        'rotation' => serialize_number_input(hash.key?('rotation') && !hash['rotation'].nil? ? hash['rotation'] : 0.0),
        'drag' => serialize_number_input(hash.key?('drag') && !hash['drag'].nil? ? hash['drag'] : 0.0),
        'angular_drag' => serialize_number_input(hash.key?('angular_drag') && !hash['angular_drag'].nil? ? hash['angular_drag'] : 0.0),
        'static' => hash['static'] ? true : false,
        'fixed_rotation' => hash['fixed_rotation'] ? true : false,
        'bounciness' => serialize_number_input(hash.key?('bounciness') && !hash['bounciness'].nil? ? hash['bounciness'] : 0.0),
        'static_friction' => serialize_number_input(static_friction),
        'dynamic_friction' => serialize_number_input(dynamic_friction)
      }

      result['inertia'] = serialize_number_input(hash['inertia']) if hash.key?('inertia') && !hash['inertia'].nil?
      result['velocity'] = normalize_vector2_hash(hash['velocity']) if hash.key?('velocity') && !hash['velocity'].nil?
      result['acceleration'] = normalize_vector2_hash(hash['acceleration']) if hash.key?('acceleration') && !hash['acceleration'].nil?
      result['angular_velocity'] = serialize_number_input(hash['angular_velocity']) if hash.key?('angular_velocity') && !hash['angular_velocity'].nil?
      result['angular_acceleration'] = serialize_number_input(hash['angular_acceleration']) if hash.key?('angular_acceleration') && !hash['angular_acceleration'].nil?
      result['collider'] = normalize_collider_hash(hash['collider'], dimension: 2) if hash.key?('collider')
      result
    end
    private_class_method :normalize_rigidbody_2d_hash

    def normalize_rigidbody_3d_hash(hash)
      orientation = nil
      if hash.key?('orientation') && !hash['orientation'].nil?
        orientation = normalize_quaternion_hash(hash['orientation'])
      end

      rotation = if !hash.key?('rotation') || hash['rotation'].nil?
                   { 'x' => 0.0, 'y' => 0.0, 'z' => 0.0 }
                 elsif quaternion_input?(hash['rotation'])
                   orientation ||= normalize_quaternion_hash(hash['rotation'])
                   { 'x' => 0.0, 'y' => 0.0, 'z' => 0.0 }
                 elsif hash['rotation'].is_a?(Numeric)
                   serialize_number_input(hash['rotation'])
                 else
                   normalize_vector3_hash(hash['rotation'])
                 end

      friction_default = hash.key?('friction') && !hash['friction'].nil? ? hash['friction'] : 0.0
      static_friction = if hash.key?('static_friction') && !hash['static_friction'].nil?
                          hash['static_friction']
                        else
                          friction_default
                        end
      dynamic_friction = if hash.key?('dynamic_friction') && !hash['dynamic_friction'].nil?
                           hash['dynamic_friction']
                         else
                           friction_default
                         end

      result = {
        'type' => 'RigidBody3d',
        'mass' => serialize_number_input(hash.key?('mass') ? hash['mass'] : 1.0),
        'position' => normalize_vector3_hash(hash['position'] || { 'x' => 0.0, 'y' => 0.0, 'z' => 0.0 }),
        'rotation' => rotation,
        'drag' => serialize_number_input(hash.key?('drag') && !hash['drag'].nil? ? hash['drag'] : 0.0),
        'angular_drag' => serialize_number_input(hash.key?('angular_drag') && !hash['angular_drag'].nil? ? hash['angular_drag'] : 0.0),
        'static' => hash['static'] ? true : false,
        'fixed_rotation' => hash['fixed_rotation'] ? true : false,
        'bounciness' => serialize_number_input(hash.key?('bounciness') && !hash['bounciness'].nil? ? hash['bounciness'] : 0.0),
        'static_friction' => serialize_number_input(static_friction),
        'dynamic_friction' => serialize_number_input(dynamic_friction)
      }

      result['orientation'] = orientation unless orientation.nil?
      if hash.key?('inertia') && !hash['inertia'].nil?
        raw_inertia = hash['inertia']
        result['inertia'] = if raw_inertia.is_a?(Numeric) || raw_inertia.is_a?(String)
                              serialize_number_input(raw_inertia)
                            else
                              normalize_vector3_hash(raw_inertia)
                            end
      end
      result['velocity'] = normalize_vector3_hash(hash['velocity']) if hash.key?('velocity') && !hash['velocity'].nil?
      result['acceleration'] = normalize_vector3_hash(hash['acceleration']) if hash.key?('acceleration') && !hash['acceleration'].nil?
      result['angular_velocity'] = normalize_vector3_hash(hash['angular_velocity']) if hash.key?('angular_velocity') && !hash['angular_velocity'].nil?
      result['angular_acceleration'] = normalize_vector3_hash(hash['angular_acceleration']) if hash.key?('angular_acceleration') && !hash['angular_acceleration'].nil?
      result['collider'] = normalize_collider_hash(hash['collider'], dimension: 3) if hash.key?('collider')
      result
    end
    private_class_method :normalize_rigidbody_3d_hash

    def quaternion_input?(raw)
      return true if raw.is_a?(Rubidium::Quaternion)
      return true if raw.is_a?(Array) && raw.size == 4
      return true if raw.is_a?(Hash) && stringify_keys(raw).key?('w')

      false
    end
    private_class_method :quaternion_input?

    def normalize_quaternion_hash(raw)
      case raw
      when Rubidium::Quaternion
        {
          'w' => serialize_number_input(raw.w),
          'x' => serialize_number_input(raw.x),
          'y' => serialize_number_input(raw.y),
          'z' => serialize_number_input(raw.z)
        }
      when Array
        raise ArgumentError, 'Quaternion array must have 4 elements' unless raw.size == 4

        {
          'w' => serialize_number_input(raw[0]),
          'x' => serialize_number_input(raw[1]),
          'y' => serialize_number_input(raw[2]),
          'z' => serialize_number_input(raw[3])
        }
      when Hash
        hash = stringify_keys(raw)
        unless hash.key?('w') && hash.key?('x') && hash.key?('y') && hash.key?('z')
          raise ArgumentError, "Quaternion hash must contain 'w', 'x', 'y', and 'z'"
        end

        {
          'w' => serialize_number_input(hash['w']),
          'x' => serialize_number_input(hash['x']),
          'y' => serialize_number_input(hash['y']),
          'z' => serialize_number_input(hash['z'])
        }
      else
        raise ArgumentError, "Unsupported Quaternion format: #{raw.inspect}"
      end
    end
    private_class_method :normalize_quaternion_hash

    def normalize_vector2_hash(raw)
      case raw
      when Rubidium::Vector2
        { 'x' => serialize_number_input(raw.x), 'y' => serialize_number_input(raw.y) }
      when Array
        raise ArgumentError, 'Vector2 array must have 2 elements' unless raw.size == 2

        { 'x' => serialize_number_input(raw[0]), 'y' => serialize_number_input(raw[1]) }
      when Hash
        hash = stringify_keys(raw)
        raise ArgumentError, "Vector2 hash must contain 'x' and 'y'" unless hash.key?('x') && hash.key?('y')

        { 'x' => serialize_number_input(hash['x']), 'y' => serialize_number_input(hash['y']) }
      else
        raise ArgumentError, "Unsupported Vector2 format: #{raw.inspect}"
      end
    end
    private_class_method :normalize_vector2_hash

    def normalize_vector3_hash(raw)
      case raw
      when Rubidium::Vector3
        {
          'x' => serialize_number_input(raw.x),
          'y' => serialize_number_input(raw.y),
          'z' => serialize_number_input(raw.z)
        }
      when Array
        raise ArgumentError, 'Vector3 array must have 3 elements' unless raw.size == 3

        {
          'x' => serialize_number_input(raw[0]),
          'y' => serialize_number_input(raw[1]),
          'z' => serialize_number_input(raw[2])
        }
      when Hash
        hash = stringify_keys(raw)
        unless hash.key?('x') && hash.key?('y') && hash.key?('z')
          raise ArgumentError, "Vector3 hash must contain 'x', 'y', and 'z'"
        end

        {
          'x' => serialize_number_input(hash['x']),
          'y' => serialize_number_input(hash['y']),
          'z' => serialize_number_input(hash['z'])
        }
      else
        raise ArgumentError, "Unsupported Vector3 format: #{raw.inspect}"
      end
    end
    private_class_method :normalize_vector3_hash

    def normalize_collider_hash(raw, dimension: nil)
      return nil if raw.nil?

      normalized = case raw
                   when Rubidium::Collision::CircleCollider
                     { 'type' => 'CircleCollider', 'radius' => serialize_number_input(raw.radius) }
                   when Rubidium::Collision::RectangleCollider
                     {
                       'type' => 'RectangleCollider',
                       'width' => serialize_number_input(raw.width),
                       'height' => serialize_number_input(raw.height)
                     }
                   when Rubidium::Collision::SphereCollider
                     { 'type' => 'SphereCollider', 'radius' => serialize_number_input(raw.radius) }
                   when Rubidium::Collision::BoxCollider
                     {
                       'type' => 'BoxCollider',
                       'width' => serialize_number_input(raw.width),
                       'height' => serialize_number_input(raw.height),
                       'depth' => serialize_number_input(raw.depth)
                     }
                   when Hash
                     hash = stringify_keys(raw)
                     case hash['type']
                     when 'CircleCollider'
                       { 'type' => 'CircleCollider', 'radius' => serialize_number_input(hash['radius']) }
                     when 'RectangleCollider'
                       {
                         'type' => 'RectangleCollider',
                         'width' => serialize_number_input(hash['width']),
                         'height' => serialize_number_input(hash['height'])
                       }
                     when 'SphereCollider'
                       { 'type' => 'SphereCollider', 'radius' => serialize_number_input(hash['radius']) }
                     when 'BoxCollider'
                       {
                         'type' => 'BoxCollider',
                         'width' => serialize_number_input(hash['width']),
                         'height' => serialize_number_input(hash['height']),
                         'depth' => serialize_number_input(hash['depth'])
                       }
                     else
                       hash
                     end
                   else
                     raise ArgumentError, "Unsupported collider format: #{raw.inspect}"
                   end

      validate_collider_dimension!(normalized['type'], dimension)
      normalized
    end
    private_class_method :normalize_collider_hash

    def validate_collider_dimension!(collider_type, dimension)
      return if dimension.nil?

      if dimension == 2 && COLLIDERS_3D.include?(collider_type)
        raise ArgumentError, "Collider type #{collider_type} is not compatible with 2D rigid bodies"
      elsif dimension == 3 && COLLIDERS_2D.include?(collider_type)
        raise ArgumentError, "Collider type #{collider_type} is not compatible with 3D rigid bodies"
      end
    end
    private_class_method :validate_collider_dimension!

    def serialize_number_input(value)
      return value unless value.is_a?(Float)
      return 'Infinity' if value == Float::INFINITY
      return '-Infinity' if value == -Float::INFINITY
      return 'NaN' if value.nan?

      value
    end
    private_class_method :serialize_number_input

    def stringify_keys(hash)
      hash.each_with_object({}) do |(k, v), acc|
        acc[k.to_s] = v
      end
    end
    private_class_method :stringify_keys
  end
end
