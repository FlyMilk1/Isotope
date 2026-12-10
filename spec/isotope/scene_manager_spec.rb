# frozen_string_literal: true

require 'tempfile'

RSpec.describe Isotope::SceneManager do
  subject(:manager) { described_class.new }

  describe '#create_scene, #get_scene, #list_scenes, and #delete_scene' do
    it 'creates multiple scenes with auto-assigned and custom IDs' do
      id1, scene1 = manager.create_scene
      id2, scene2 = manager.create_scene(id: 'arena_1')
      id3, scene3 = manager.create_scene(id: 10, scene_data: {
        'rigid_bodies' => [{ 'mass' => 2.0, 'position' => { 'x' => 1, 'y' => 2 }, 'rotation' => 0.0 }]
      })

      expect(id1).to eq(1)
      expect(id2).to eq('arena_1')
      expect(id3).to eq(10)

      expect(manager.get_scene(1)).to equal(scene1)
      expect(manager.get_scene('1')).to equal(scene1)
      expect(manager.get_scene('arena_1')).to equal(scene2)
      expect(manager.get_scene(10)).to equal(scene3)

      expect(manager.scene_ids).to contain_exactly(1, 'arena_1', 10)
      listed = manager.list_scenes
      expect(listed.keys).to contain_exactly('1', 'arena_1', '10')
      expect(listed['10']['rigid_bodies']['1']['mass']).to eq(2.0)

      manager.delete_scene('arena_1')
      expect(manager.scene?('arena_1')).to be(false)
      expect { manager.get_scene('arena_1') }.to raise_error(Isotope::SceneNotFoundError)
    end

    it 'raises SceneNotFoundError for unknown scenes' do
      expect { manager.get_scene(999) }.to raise_error(Isotope::SceneNotFoundError)
      expect { manager.delete_scene('missing') }.to raise_error(Isotope::SceneNotFoundError)
    end
  end

  describe 'scene management methods per scene ID' do
    it 'supports create_rigidbody, get_rigidbody, add_linear_force, update_scene, and remove_rigidbody' do
      scene1_id, = manager.create_scene(id: 'alpha')
      scene2_id, = manager.create_scene(id: 'beta')

      body1_id, = manager.create_rigidbody(scene1_id, {
        'mass' => 2.0,
        'position' => { 'x' => 0.0, 'y' => 0.0 },
        'rotation' => 0.0
      })
      body2_id, = manager.create_rigidbody(scene2_id, {
        'mass' => 1.0,
        'position' => { 'x' => 10.0, 'y' => 20.0 },
        'rotation' => 0.0
      })

      manager.add_linear_force(scene1_id, body1_id, { 'x' => 4.0, 'y' => -19.6 })
      manager.update_scene(scene1_id, 0.5)

      _, b1 = manager.get_rigidbody(scene1_id, body1_id)
      _, b2 = manager.get_rigidbody(scene2_id, body2_id)

      # Scene 1 stepped forward: accel = (2.0, -9.8), dt = 0.5 => vel = (1.0, -4.9), pos = (0.5, -2.45)
      expect(b1.velocity.x).to be_within(1e-9).of(1.0)
      expect(b1.velocity.y).to be_within(1e-9).of(-4.9)
      expect(b1.position.x).to be_within(1e-9).of(0.5)
      expect(b1.position.y).to be_within(1e-9).of(-2.45)

      # Scene 2 remained completely isolated
      expect(b2.position).to eq(Rubidium::Vector2.new(10.0, 20.0))
      expect(b2.velocity).to eq(Rubidium::Vector2.new(0, 0))

      removed = manager.remove_rigidbody(scene1_id, body1_id)
      expect(removed).to equal(b1)
      expect { manager.get_rigidbody(scene1_id, body1_id) }.to raise_error(Isotope::RigidBodyNotFoundError)
      expect { manager.remove_rigidbody(scene1_id, body1_id) }.to raise_error(Isotope::RigidBodyNotFoundError)
    end

    it 'updates all scenes at once with #update_all' do
      s1, = manager.create_scene
      s2, = manager.create_scene
      b1, = manager.create_rigidbody(s1, { 'velocity' => { 'x' => 2.0, 'y' => 0.0 } })
      b2, = manager.create_rigidbody(s2, { 'velocity' => { 'x' => 0.0, 'y' => -4.0 } })

      manager.update_all(0.5)

      expect(manager.get_rigidbody(s1, b1).last.position.x).to be_within(1e-9).of(1.0)
      expect(manager.get_rigidbody(s2, b2).last.position.y).to be_within(1e-9).of(-2.0)
    end

    it 'saves and loads scenes via Rubidium::Scene2D save/load' do
      scene_id, = manager.create_scene(id: 'persisted')
      body_id, = manager.create_rigidbody(scene_id, {
        'mass' => 3.0,
        'position' => { 'x' => 7.0, 'y' => 8.0 },
        'collider' => { 'type' => 'CircleCollider', 'radius' => 1.2 }
      })

      Tempfile.create(['isotope_scene', '.json']) do |file|
        manager.save_scene(scene_id, file.path)

        # Load into a brand new scene ID
        loaded_id, loaded_scene = manager.load_scene('restored', file.path)
        expect(loaded_id).to eq('restored')
        restored_body = loaded_scene.get_rigidbody(body_id)
        expect(restored_body.mass).to eq(3.0)
        expect(restored_body.position).to eq(Rubidium::Vector2.new(7.0, 8.0))
        expect(restored_body.collider).to be_a(Rubidium::Collision::CircleCollider)

        # Load with nil ID allocates a new scene ID
        auto_id, auto_scene = manager.load_scene(nil, file.path)
        expect(auto_id).to be_a(Integer)
        expect(auto_scene.get_rigidbody(body_id).mass).to eq(3.0)

        # Load into an existing scene replaces its rigid bodies in-place
        manager.create_rigidbody('restored', { 'mass' => 99.0 })
        expect(manager.get_scene('restored').rigid_bodies.size).to eq(2)
        manager.load_scene('restored', file.path)
        expect(manager.get_scene('restored').rigid_bodies.size).to eq(1)
      end
    end

    it 'validates invalid time steps and file paths' do
      scene_id, = manager.create_scene
      expect { manager.update_scene(scene_id, 0) }.to raise_error(ArgumentError)
      expect { manager.update_scene(scene_id, -0.1) }.to raise_error(ArgumentError)
      expect { manager.update_scene(scene_id, 'fast') }.to raise_error(ArgumentError)
      expect { manager.save_scene(scene_id, '') }.to raise_error(ArgumentError)
      expect { manager.load_scene(scene_id, nil) }.to raise_error(ArgumentError)
    end

    it 'creates scenes with cell_size and updates it via #set_cell_size' do
      scene_id, scene = manager.create_scene(id: 'grid_world', cell_size: 4.0)
      expect(scene.cell_size).to eq(4.0)

      manager.set_cell_size(scene_id, 1.5)
      expect(manager.get_scene(scene_id).cell_size).to eq(1.5)

      manager.set_cell_size(scene_id, nil)
      expect(manager.get_scene(scene_id).cell_size).to be_nil

      expect { manager.set_cell_size(scene_id, 0) }.to raise_error(ArgumentError)
      expect { manager.set_cell_size(scene_id, -1) }.to raise_error(ArgumentError)
    end
  end

  describe '3D scene management' do
    it 'manages Scene3D bodies, 3D linear forces, mixed 2D/3D update_all, and dimension validation' do
      scene3d_id, scene3d = manager.create_scene(id: 'world_3d', dimension: '3d')
      scene2d_id, = manager.create_scene(id: 'world_2d')
      expect(scene3d).to be_a(Rubidium::Scene3D)

      body3d_id, body3d = manager.create_rigidbody(scene3d_id, {
        'mass' => 2.0,
        'position' => { 'x' => 0.0, 'y' => 0.0, 'z' => 0.0 },
        'collider' => { 'type' => 'SphereCollider', 'radius' => 0.5 }
      })
      expect(body3d).to be_a(Rubidium::RigidBody3d)

      body2d_id, = manager.create_rigidbody(scene2d_id, { 'velocity' => { 'x' => 2.0, 'y' => 0.0 } })

      manager.add_linear_force(scene3d_id, body3d_id, { 'x' => 4.0, 'y' => -19.6, 'z' => 6.0 })
      manager.update_all(0.5)

      _, stepped3d = manager.get_rigidbody(scene3d_id, body3d_id)
      expect(stepped3d.velocity.x).to be_within(1e-9).of(1.0)
      expect(stepped3d.velocity.y).to be_within(1e-9).of(-4.9)
      expect(stepped3d.velocity.z).to be_within(1e-9).of(1.5)
      expect(stepped3d.position.x).to be_within(1e-9).of(0.5)
      expect(stepped3d.position.y).to be_within(1e-9).of(-2.45)
      expect(stepped3d.position.z).to be_within(1e-9).of(0.75)

      expect(manager.get_rigidbody(scene2d_id, body2d_id).last.position.x).to be_within(1e-9).of(1.0)

      # Reject mismatched 2D force or collider on a 3D scene
      expect { manager.add_linear_force(scene3d_id, body3d_id, { 'x' => 1.0, 'y' => 2.0 }) }.to raise_error(ArgumentError)
      expect {
        manager.create_rigidbody(scene3d_id, { 'collider' => { 'type' => 'CircleCollider', 'radius' => 1.0 } })
      }.to raise_error(ArgumentError)
    end

    it 'saves and loads Scene3D scenes via Rubidium::SceneLoader' do
      scene_id, = manager.create_scene(id: 'persisted_3d', dimension: 3)
      body_id, = manager.create_rigidbody(scene_id, {
        'mass' => 3.0,
        'position' => { 'x' => 7.0, 'y' => 8.0, 'z' => -9.0 },
        'collider' => { 'type' => 'BoxCollider', 'width' => 2.0, 'height' => 3.0, 'depth' => 4.0 }
      })

      Tempfile.create(['isotope_scene_3d', '.json']) do |file|
        manager.save_scene(scene_id, file.path)

        loaded_id, loaded_scene = manager.load_scene('restored_3d', file.path)
        expect(loaded_id).to eq('restored_3d')
        expect(loaded_scene).to be_a(Rubidium::Scene3D)
        restored = loaded_scene.get_rigidbody(body_id)
        expect(restored.position).to eq(Rubidium::Vector3.new(7.0, 8.0, -9.0))
        expect(restored.collider).to be_a(Rubidium::Collision::BoxCollider)
        expect(restored.collider.depth).to eq(4.0)

        # Auto-allocated ID also loads as Scene3D
        auto_id, auto_scene = manager.load_scene(nil, file.path)
        expect(auto_id).to be_a(Integer)
        expect(auto_scene).to be_a(Rubidium::Scene3D)

        # Loading a 3D scene into an existing 2D scene ID replaces it cleanly with Scene3D
        manager.create_scene(id: 'converted')
        expect(manager.get_scene('converted')).to be_a(Rubidium::Scene2D)
        _, replaced = manager.load_scene('converted', file.path)
        expect(replaced).to be_a(Rubidium::Scene3D)
        expect(manager.get_scene('converted')).to be_a(Rubidium::Scene3D)
      end
    end
  end

  describe 'torque, impulse, angular_impulse, and collision_iterations' do
    it 'applies 2D torque, impulse (with and without contact_point), and angular_impulse' do
      scene_id, scene = manager.create_scene(id: 'rot2d', collision_iterations: 12)
      expect(scene.collision_iterations).to eq(12)

      manager.set_collision_iterations(scene_id, 24)
      expect(manager.get_scene(scene_id).collision_iterations).to eq(24)

      manager.set_collision_iterations(scene_id, nil)
      expect(manager.get_scene(scene_id).collision_iterations).to eq(Rubidium::Collision::Resolver::DEFAULT_ITERATIONS)

      body_id, body = manager.create_rigidbody(scene_id, {
        'mass' => 2.0,
        'position' => { 'x' => 0.0, 'y' => 0.0 },
        'collider' => { 'type' => 'CircleCollider', 'radius' => 1.0 } # I = 0.5 * 2 * 1 = 1.0
      })

      manager.add_torque(scene_id, body_id, 4.0)
      expect(body.angular_acceleration).to be_within(1e-9).of(4.0)

      # Off-center impulse at (1, 0) in +y direction -> linear vy += 2/2 = 1.0, angular += (1*2 - 0)/1 = 2.0
      manager.apply_impulse(scene_id, body_id, { 'x' => 0.0, 'y' => 2.0 }, contact_point: { 'x' => 1.0, 'y' => 0.0 })
      expect(body.velocity.y).to be_within(1e-9).of(1.0)
      expect(body.angular_velocity).to be_within(1e-9).of(2.0)

      manager.apply_angular_impulse(scene_id, body_id, -1.5)
      expect(body.angular_velocity).to be_within(1e-9).of(0.5)

      expect { manager.add_torque(scene_id, body_id, { 'x' => 1, 'y' => 0, 'z' => 0 }) }.to raise_error(ArgumentError)
      expect { manager.set_collision_iterations(scene_id, 0) }.to raise_error(ArgumentError)
    end

    it 'applies 3D torque, impulse (with contact_point), and angular_impulse' do
      scene_id, = manager.create_scene(id: 'rot3d', dimension: 3)
      body_id, body = manager.create_rigidbody(scene_id, {
        'mass' => 2.0,
        'position' => { 'x' => 0.0, 'y' => 0.0, 'z' => 0.0 },
        'inertia' => { 'x' => 2.0, 'y' => 2.0, 'z' => 2.0 },
        'collider' => { 'type' => 'BoxCollider', 'width' => 2.0, 'height' => 2.0, 'depth' => 2.0 }
      })

      manager.add_torque(scene_id, body_id, { 'x' => 0.0, 'y' => 6.0, 'z' => 0.0 })
      expect(body.angular_acceleration.y).to be_within(1e-9).of(3.0)

      # Off-center impulse at (1, 0, 0) along +y -> r x J = (0, 0, 4), delta_w = (0, 0, 2)
      manager.apply_impulse(scene_id, body_id, { 'x' => 0.0, 'y' => 4.0, 'z' => 0.0 }, contact_point: { 'x' => 1.0, 'y' => 0.0, 'z' => 0.0 })
      expect(body.velocity.y).to be_within(1e-9).of(2.0)
      expect(body.angular_velocity.z).to be_within(1e-9).of(2.0)

      manager.apply_angular_impulse(scene_id, body_id, { 'x' => 2.0, 'y' => 0.0, 'z' => 0.0 })
      expect(body.angular_velocity.x).to be_within(1e-9).of(1.0)

      expect { manager.add_torque(scene_id, body_id, 5.0) }.to raise_error(ArgumentError)
      expect { manager.apply_angular_impulse(scene_id, body_id, 5.0) }.to raise_error(ArgumentError)
    end
  end
end
