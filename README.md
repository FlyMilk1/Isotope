# Isotope

A real-time 2D and 3D physics simulation server, built on [Rubidium](https://github.com/FlyMilk1/Rubidium).

Isotope loads a 2D (`Scene2D`) or 3D (`Scene3D`) scene described in JSON, steps
it forward in time using the Rubidium physics engine, and streams the resulting
state to every connected client over WebSockets. Clients send scenes and control
messages; Isotope owns the simulation and broadcasts authoritative state at a
fixed tick rate.

## What it does

- Accepts 2D (`CircleCollider`, `RectangleCollider`) and 3D (`SphereCollider`, `BoxCollider`) scene definitions as JSON over WebSockets or HTTP REST
- Steps each simulation on a fixed timestep, independent of client frame rate or network jitter
- Broadcasts compact state snapshots to all connected clients every tick
- Supports multiple concurrent, independent 2D and 3D scenes (sessions)
- Acts as the single source of truth for simulation state — clients render, Isotope decides

## What it isn't

Isotope doesn't implement physics itself. Rigid-body dynamics, vector math,
and collision resolution live in Rubidium. Isotope is the delivery layer:
session management, the simulation loop, JSON translation, and the WebSocket
protocol.

## Architecture

```
Client(s)  ⇄  JSON over WebSocket  ⇄  Isotope  ⇄  Rubidium (physics engine)
```

## Requirements

- Ruby 3.0+
- Linux (Isotope's server layer does not support Windows)

## Installation

```bash
git clone https://github.com/FlyMilk1/Isotope.git
cd Isotope
bundle install
```

## Usage

```bash
bundle exec ruby server.rb
```

By default Isotope listens on port `6464`, serves the 2D visualizer at `http://localhost:6464/visualization.html` and the 3D visualizer at `http://localhost:6464/visualization_3d.html`, and exposes the WebSocket endpoint at `/ws` (see [`docs/`](docs/) for UML diagrams and protocol details).

## Testing

```bash
bundle exec rspec
```

## License

MIT
