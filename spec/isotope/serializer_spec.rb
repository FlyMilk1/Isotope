# frozen_string_literal: true

RSpec.describe Isotope::Serializer do
  describe '.build_scene and .serialize_scene' do
    it 'builds an empty Scene2D when given nil or an empty hash' do
      expect(described_class.build_scene(nil)).to be_a(Rubidium::Scene2D)
      expect(described_class.build_scene(nil).rigid_bodies).to eq({})
      expect(described_class.build_scene({}).rigid_bodies).to eq({})
    end

    it 'returns an existing Rubidium::Scene2D instance as-is' do
      scene = Rubidium::Scene2D.new
      expect(described_class.build_scene(scene)).to equal(scene)
    end

    it 'builds and serializes a scene with bodies, colliders, and infinity mass' do
      scene_payload = {
        'rigid_bodies' => {
          '1' => {
            'mass' => Float::INFINITY,
            'position' => { 'x' => 0, 'y' => -10 },
            'rotation' => 0.0,
            'static' => true,
            'collider' => { 'type' => 'RectangleCollider', 'width' => 20, 'height' => 2 }
          },
          '2' => {
            mass: 2.5,
            position: [1.5, 4.0],
            velocity: { x: 3.0, y: -1.0 },
            acceleration: { x: 0.0, y: -9.8 },
            rotation: 0.25,
            drag: 0.1,
            angular_velocity: 0.5,
            angular_acceleration: 0.02,
            collider: { type: 'CircleCollider', radius: 0.75 }
          }
        }
      }

      scene = described_class.build_scene(scene_payload)
      expect(scene).to be_a(Rubidium::Scene2D)
      expect(scene.rigid_bodies.size).to eq(2)

      ground = scene.get_rigidbody(1)
      expect(ground.mass).to eq(Float::INFINITY)
      expect(ground.static).to be(true)
      expect(ground.bounciness).to eq(0.0)
      expect(ground.collider).to be_a(Rubidium::Collision::RectangleCollider)
      expect(ground.collider.width).to eq(20)
      expect(ground.collider.height).to eq(2)

      ball = scene.get_rigidbody(2)
      expect(ball.mass).to eq(2.5)
      expect(ball.position).to eq(Rubidium::Vector2.new(1.5, 4.0))
      expect(ball.velocity).to eq(Rubidium::Vector2.new(3.0, -1.0))
      expect(ball.acceleration).to eq(Rubidium::Vector2.new(0.0, -9.8))
      expect(ball.drag).to eq(0.1)
      expect(ball.collider).to be_a(Rubidium::Collision::CircleCollider)
      expect(ball.collider.radius).to eq(0.75)

      serialized = described_class.serialize_scene(scene)
      expect(serialized['type']).to eq('Scene2D')
      expect(serialized['rigid_bodies']['1']['mass']).to eq('Infinity')
      expect(serialized['rigid_bodies']['1']['collider']).to eq('type' => 'RectangleCollider', 'width' => 20, 'height' => 2)
      expect(serialized['rigid_bodies']['2']['collider']).to eq('type' => 'CircleCollider', 'radius' => 0.75)
    end

    it 'builds a scene from a JSON string' do
      json = Oj.dump(
        {
          'type' => 'Scene2D',
          'rigid_bodies' => [
            { 'mass' => 1.0, 'position' => { 'x' => 2.0, 'y' => 3.0 }, 'rotation' => 0.0 }
          ]
        },
        mode: :strict
      )

      scene = described_class.build_scene(json)
      body = scene.get_rigidbody(1)
      expect(body.position).to eq(Rubidium::Vector2.new(2.0, 3.0))
    end

    it 'preserves bounciness on build_scene and serialize_scene and clamps out-of-range values' do
      scene_payload = {
        'rigid_bodies' => {
          '1' => { 'position' => { 'x' => 0, 'y' => 0 }, 'bounciness' => 0.85 },
          '2' => { 'position' => { 'x' => 1, 'y' => 0 }, 'bounciness' => 1.5 },
          '3' => { 'position' => { 'x' => 2, 'y' => 0 }, 'bounciness' => -0.5 }
        }
      }

      scene = described_class.build_scene(scene_payload)
      expect(scene.get_rigidbody(1).bounciness).to eq(0.85)
      expect(scene.get_rigidbody(2).bounciness).to eq(1.0)
      expect(scene.get_rigidbody(3).bounciness).to eq(0.0)

      serialized = described_class.serialize_scene(scene)
      expect(serialized['rigid_bodies']['1']['bounciness']).to eq(0.85)
      expect(serialized['rigid_bodies']['2']['bounciness']).to eq(1.0)
      expect(serialized['rigid_bodies']['3']['bounciness']).to eq(0.0)
    end

    it 'preserves cell_size, computes effective_cell_size, and validates invalid cell_size' do
      auto_scene = described_class.build_scene({
        'rigid_bodies' => {
          '1' => { 'position' => { 'x' => 0, 'y' => 0 }, 'collider' => { 'type' => 'CircleCollider', 'radius' => 1.5 } }
        }
      })
      expect(auto_scene.cell_size).to be_nil
      auto_serialized = described_class.serialize_scene(auto_scene)
      expect(auto_serialized['cell_size']).to be_nil
      expect(auto_serialized['effective_cell_size']).to eq(3.0)

      manual_scene = described_class.build_scene({ 'cell_size' => 2.5, 'rigid_bodies' => {} })
      expect(manual_scene.cell_size).to eq(2.5)
      manual_serialized = described_class.serialize_scene(manual_scene)
      expect(manual_serialized['cell_size']).to eq(2.5)
      expect(manual_serialized['effective_cell_size']).to eq(2.5)

      expect { described_class.build_scene({ 'cell_size' => 0 }) }.to raise_error(ArgumentError)
      expect { described_class.build_scene({ 'cell_size' => -2 }) }.to raise_error(ArgumentError)
      expect { described_class.build_scene({ 'cell_size' => 'wide' }) }.to raise_error(ArgumentError)
    end
  end

  describe '.build_rigidbody and .serialize_rigidbody' do
    it 'builds a rigid body with defaults and serializes it with optional id' do
      body = described_class.build_rigidbody({ position: { x: 4, y: 5 }, collider: { type: 'CircleCollider', radius: 1.5 } })
      expect(body).to be_a(Rubidium::RigidBody2d)
      expect(body.mass).to eq(1.0)
      expect(body.bounciness).to eq(0.0)
      expect(body.position).to eq(Rubidium::Vector2.new(4, 5))
      expect(body.collider).to be_a(Rubidium::Collision::CircleCollider)
      expect(body.collider.radius).to eq(1.5)

      serialized = described_class.serialize_rigidbody(body, id: 7)
      expect(serialized['id']).to eq(7)
      expect(serialized['bounciness']).to eq(0.0)
      expect(serialized['position']).to eq('x' => 4, 'y' => 5)
      expect(serialized['collider']).to eq('type' => 'CircleCollider', 'radius' => 1.5)
    end

    it 'preserves bounciness on build_rigidbody and serialize_rigidbody and clamps out-of-range values' do
      bouncy = described_class.build_rigidbody(position: [0, 0], bounciness: 0.85)
      expect(bouncy.bounciness).to eq(0.85)
      expect(described_class.serialize_rigidbody(bouncy)['bounciness']).to eq(0.85)

      clamped_high = described_class.build_rigidbody(position: [0, 0], bounciness: 1.5)
      expect(clamped_high.bounciness).to eq(1.0)

      clamped_low = described_class.build_rigidbody(position: [0, 0], bounciness: -0.5)
      expect(clamped_low.bounciness).to eq(0.0)
    end
  end

  describe '.build_vector2' do
    it 'builds Vector2 from Vector2, Array, and Hash' do
      expect(described_class.build_vector2(Rubidium::Vector2.new(1, 2))).to eq(Rubidium::Vector2.new(1, 2))
      expect(described_class.build_vector2([3, 4])).to eq(Rubidium::Vector2.new(3.0, 4.0))
      expect(described_class.build_vector2(x: 5, y: 6)).to eq(Rubidium::Vector2.new(5.0, 6.0))
      expect(described_class.build_vector2('x' => -1.5, 'y' => 2.5)).to eq(Rubidium::Vector2.new(-1.5, 2.5))
    end

    it 'raises ArgumentError for invalid Vector2 inputs' do
      expect { described_class.build_vector2([1]) }.to raise_error(ArgumentError)
      expect { described_class.build_vector2({ 'x' => 1 }) }.to raise_error(ArgumentError)
      expect { described_class.build_vector2('bad') }.to raise_error(ArgumentError)
    end
  end

  describe '3D support (.build_scene, .serialize_scene, .build_rigidbody, .build_vector3)' do
    it 'builds an empty Scene3D from dimension hints or type and returns existing Scene3D as-is' do
      expect(described_class.build_scene(nil, dimension: 3)).to be_a(Rubidium::Scene3D)
      expect(described_class.build_scene({}, dimension: '3d')).to be_a(Rubidium::Scene3D)
      expect(described_class.build_scene({ 'type' => 'Scene3D' })).to be_a(Rubidium::Scene3D)
      expect(described_class.build_scene({ 'dimension' => '3d' })).to be_a(Rubidium::Scene3D)

      existing = Rubidium::Scene3D.new
      expect(described_class.build_scene(existing)).to equal(existing)
      expect { described_class.build_scene(existing, dimension: 2) }.to raise_error(ArgumentError)
    end

    it 'builds and serializes a Scene3D with BoxCollider, SphereCollider, 3D vectors, and infinity mass' do
      scene_payload = {
        'type' => 'Scene3D',
        'rigid_bodies' => {
          '1' => {
            'mass' => Float::INFINITY,
            'position' => { 'x' => 0, 'y' => -5, 'z' => 0 },
            'rotation' => 0.0,
            'static' => true,
            'collider' => { 'type' => 'BoxCollider', 'width' => 20, 'height' => 2, 'depth' => 24 }
          },
          '2' => {
            mass: 2.5,
            position: [1.5, 4.0, -2.0],
            velocity: { x: 3.0, y: -1.0, z: 0.5 },
            acceleration: { x: 0.0, y: -9.8, z: 0.0 },
            rotation: [0.1, 0.2, 0.3],
            drag: 0.1,
            bounciness: 0.8,
            angular_velocity: { x: 0.5, y: 0.25, z: -0.1 },
            angular_acceleration: [0.01, 0.02, 0.03],
            collider: { type: 'SphereCollider', radius: 0.75 }
          }
        }
      }

      scene = described_class.build_scene(scene_payload)
      expect(scene).to be_a(Rubidium::Scene3D)
      expect(scene.rigid_bodies.size).to eq(2)

      floor = scene.get_rigidbody(1)
      expect(floor).to be_a(Rubidium::RigidBody3d)
      expect(floor.mass).to eq(Float::INFINITY)
      expect(floor.static).to be(true)
      expect(floor.position).to eq(Rubidium::Vector3.new(0, -5, 0))
      expect(floor.rotation).to eq(Rubidium::Vector3.new(0.0, 0.0, 0.0))
      expect(floor.collider).to be_a(Rubidium::Collision::BoxCollider)
      expect(floor.collider.width).to eq(20)
      expect(floor.collider.height).to eq(2)
      expect(floor.collider.depth).to eq(24)

      sphere = scene.get_rigidbody(2)
      expect(sphere).to be_a(Rubidium::RigidBody3d)
      expect(sphere.mass).to eq(2.5)
      expect(sphere.bounciness).to eq(0.8)
      expect(sphere.position).to eq(Rubidium::Vector3.new(1.5, 4.0, -2.0))
      expect(sphere.velocity).to eq(Rubidium::Vector3.new(3.0, -1.0, 0.5))
      expect(sphere.acceleration).to eq(Rubidium::Vector3.new(0.0, -9.8, 0.0))
      expect(sphere.rotation).to eq(Rubidium::Vector3.new(0.1, 0.2, 0.3))
      expect(sphere.angular_velocity).to eq(Rubidium::Vector3.new(0.5, 0.25, -0.1))
      expect(sphere.angular_acceleration).to eq(Rubidium::Vector3.new(0.01, 0.02, 0.03))
      expect(sphere.collider).to be_a(Rubidium::Collision::SphereCollider)
      expect(sphere.collider.radius).to eq(0.75)

      serialized = described_class.serialize_scene(scene)
      expect(serialized['type']).to eq('Scene3D')
      expect(serialized['rigid_bodies']['1']['type']).to eq('RigidBody3d')
      expect(serialized['rigid_bodies']['1']['mass']).to eq('Infinity')
      expect(serialized['rigid_bodies']['1']['collider']).to eq('type' => 'BoxCollider', 'width' => 20, 'height' => 2, 'depth' => 24)
      expect(serialized['rigid_bodies']['2']['collider']).to eq('type' => 'SphereCollider', 'radius' => 0.75)
      expect(serialized['rigid_bodies']['2']['position']).to eq('x' => 1.5, 'y' => 4.0, 'z' => -2.0)
    end

    it 'infers 3D scenes and computes effective_cell_size using BoxCollider depth' do
      scene = described_class.build_scene({
        'rigid_bodies' => [
          {
            'position' => { 'x' => 0, 'y' => 0, 'z' => 0 },
            'collider' => { 'type' => 'BoxCollider', 'width' => 2, 'height' => 2, 'depth' => 6 }
          }
        ]
      })

      expect(scene).to be_a(Rubidium::Scene3D)
      serialized = described_class.serialize_scene(scene)
      expect(serialized['effective_cell_size']).to eq(6.0)
    end

    it 'builds and serializes a 3D rigid body and rejects incompatible colliders or conflicting dimensions' do
      body = described_class.build_rigidbody(
        position: [1, 2, 3],
        bounciness: 0.6,
        collider: { type: 'SphereCollider', radius: 1.25 },
        dimension: 3
      )
      expect(body).to be_a(Rubidium::RigidBody3d)
      expect(body.position).to eq(Rubidium::Vector3.new(1, 2, 3))
      expect(body.collider).to be_a(Rubidium::Collision::SphereCollider)

      serialized = described_class.serialize_rigidbody(body, id: 4)
      expect(serialized['id']).to eq(4)
      expect(serialized['type']).to eq('RigidBody3d')
      expect(serialized['position']).to eq('x' => 1, 'y' => 2, 'z' => 3)
      expect(serialized['collider']).to eq('type' => 'SphereCollider', 'radius' => 1.25)

      expect {
        described_class.build_rigidbody({ position: [0, 0, 0], collider: { type: 'CircleCollider', radius: 1.0 } }, dimension: 3)
      }.to raise_error(ArgumentError, /not compatible with 3D/)

      expect {
        described_class.build_rigidbody({ position: [0, 0], collider: { type: 'SphereCollider', radius: 1.0 } }, dimension: 2)
      }.to raise_error(ArgumentError, /not compatible with 2D/)

      expect {
        described_class.build_scene({ 'type' => 'Scene2D' }, dimension: 3)
      }.to raise_error(ArgumentError, /Conflicting scene dimensions/)
    end

    it 'builds Vector3 from Vector3, Array, and Hash and rejects invalid inputs' do
      expect(described_class.build_vector3(Rubidium::Vector3.new(1, 2, 3))).to eq(Rubidium::Vector3.new(1, 2, 3))
      expect(described_class.build_vector3([3, 4, 5])).to eq(Rubidium::Vector3.new(3.0, 4.0, 5.0))
      expect(described_class.build_vector3(x: 5, y: 6, z: 7)).to eq(Rubidium::Vector3.new(5.0, 6.0, 7.0))
      expect(described_class.build_vector([1, 2, 3], dimension: 3)).to eq(Rubidium::Vector3.new(1.0, 2.0, 3.0))

      expect { described_class.build_vector3([1, 2]) }.to raise_error(ArgumentError)
      expect { described_class.build_vector3({ 'x' => 1, 'y' => 2 }) }.to raise_error(ArgumentError)
      expect { described_class.build_vector3('bad') }.to raise_error(ArgumentError)
    end
  end
end
