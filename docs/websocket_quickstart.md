# Isotope WebSocket Quickstart

## 1. Setup & Start Server

```bash
bundle install
bundle exec ruby server.rb
```

Isotope listens on `ws://localhost:6464/ws` by default (override with `PORT=8080 bundle exec ruby server.rb`).

## 2. Connect & Use via WebSocket

Every message is a JSON object with an `"action"` field (and optional `"request_id"` echoed back in the reply).

```js
const ws = new WebSocket("ws://localhost:6464/ws");

ws.onopen = () => {
  // 1. Create a scene (auto-subscribes you to its updates)
  ws.send(JSON.stringify({ action: "create_scene", scene_id: "arena" }));

  // 2. Add a rigid body to the scene
  ws.send(JSON.stringify({
    action: "create_rigidbody",
    scene_id: "arena",
    rigid_body: {
      mass: 2.0,
      position: { x: 0, y: 0 },
      collider: { type: "CircleCollider", radius: 0.5 }
    }
  }));

  // 3. Apply a force and step the simulation
  ws.send(JSON.stringify({
    action: "add_linear_force",
    scene_id: "arena",
    rigidbody_id: 1,
    force: { x: 4.0, y: -19.6 }
  }));

  ws.send(JSON.stringify({
    action: "update",
    scene_id: "arena",
    time_step: 0.016
  }));
};

ws.onmessage = (event) => {
  const msg = JSON.parse(event.data);
  console.log(msg);
  // Direct replies have msg.status === "ok" | "error"
  // Broadcasts to other subscribed clients have msg.event ("scene_updated", "rigidbody_created", "rigidbody_removed")
};
```

## 3. 3D Scenes (`Scene3D`)

Pass `"dimension": "3d"` (or `"scene": { "type": "Scene3D", ... }`) when creating a scene to use 3D vectors (`{ x, y, z }`), `SphereCollider`, and `BoxCollider`:

```js
// 1. Create a 3D scene
ws.send(JSON.stringify({ action: "create_scene", scene_id: "arena_3d", dimension: "3d" }));

// 2. Add a 3D rigid body with a SphereCollider or BoxCollider
ws.send(JSON.stringify({
  action: "create_rigidbody",
  scene_id: "arena_3d",
  rigid_body: {
    mass: 1.5,
    bounciness: 0.9,
    position: { x: 0, y: 3, z: 0 },
    collider: { type: "SphereCollider", radius: 0.5 }
  }
}));

// 3. Apply a 3D force and step the simulation
ws.send(JSON.stringify({
  action: "add_linear_force",
  scene_id: "arena_3d",
  rigidbody_id: 1,
  force: { x: 0.0, y: -14.7, z: 2.0 }
}));

ws.send(JSON.stringify({ action: "update", scene_id: "arena_3d", time_step: 0.016 }));
```

## 4. Supported Actions

| Action | Key Fields | Description |
| :--- | :--- | :--- |
| `ping` | — | Health check (`pong`) |
| `create_scene` | `scene_id` (opt.), `dimension` (`"2d"` / `"3d"`, opt.), `scene` (opt.), `cell_size` (opt.), `collision_iterations` (opt.) | Create a new 2D or 3D scene |
| `get_scene` / `list_scenes` | `scene_id` (for `get_scene`) | Fetch scene snapshot(s) |
| `delete_scene` | `scene_id` | Remove a scene |
| `create_rigidbody` | `scene_id`, `rigid_body` (`mass`, `position`, `rotation`, `orientation` (3D), `velocity`, `angular_velocity`, `drag`, `angular_drag`, `bounciness`, `static_friction`, `dynamic_friction` / `friction`, `fixed_rotation`, `inertia`, `collider`) | Add a 2D or 3D body matching the scene |
| `get_rigidbody` / `remove_rigidbody` | `scene_id`, `rigidbody_id` | Read or remove a body |
| `add_linear_force` | `scene_id`, `rigidbody_id`, `force` | Apply `{ x, y }` (2D) or `{ x, y, z }` (3D) linear force |
| `add_torque` | `scene_id`, `rigidbody_id`, `torque` | Apply scalar (2D) or `{ x, y, z }` (3D) torque |
| `apply_impulse` | `scene_id`, `rigidbody_id`, `impulse`, `contact_point` (opt.) | Apply instantaneous linear impulse (and induced angular impulse if `contact_point` is given) |
| `apply_angular_impulse` | `scene_id`, `rigidbody_id`, `impulse` (or `angular_impulse`) | Apply instantaneous scalar (2D) or `{ x, y, z }` (3D) angular impulse |
| `update` (or `step`) | `scene_id`, `time_step` (opt., default `1/60`) | Step scene & broadcast |
| `set_cell_size` | `scene_id`, `cell_size` (`null` for auto) | Configure broad-phase spatial grid cell size |
| `set_collision_iterations` | `scene_id`, `collision_iterations` (or `iterations`, `null` for default) | Configure Sequential Impulse solver iterations |
| `update_all` | `time_step` (opt.) | Step all scenes |
| `save` / `load` | `scene_id`, `file_path` | Save or load 2D/3D scene JSON |
| `subscribe` / `unsubscribe` | `scene_id` | Listen/stop listening to scene broadcasts |
