# Copilot Instructions for Minidote (Pedram)

## Project Architecture
- **Elixir umbrella-style project**: Main logic in `lib/`, with submodules for link layer, CRDT server, broadcasts, and utility functions.
- **Major components**:
  - `lib/link_layer/ll_gateway.ex`: Link layer gateway, manages cluster membership and message propagation.
  - `lib/crdt_server/crdt_server.ex`: CRDT server, handles object state and updates.
  - `lib/broadcasts/`: Reliable broadcast implementations (BEB, RB, RCOB).
  - `lib/utility/`: Vector clocks, subscription handlers, helpers.
- **Data flow**: Cluster nodes communicate via GenServer calls/casts, using named processes from `Application.get_env(:minidote, ...)`.
- **Distributed setup**: Uses Erlang's `:pg` for process groups and node membership. State propagation and twin node sync are handled in link layer and CRDT modules.

## Developer Workflows
- **Start/Stop servers**: Use `start_link/0`, `start/0`, and `stop/1` functions in each major module. Always check process registration before starting/stopping.
- **Testing**: Tests are in `test/` mirroring `lib/` structure. Use `mix test` to run all tests. For targeted tests, run `mix test test/<subdir>/<file>_test.exs`.
- **Debugging**: Use `Logger` for debug/info/warning logs. Many log statements are commented out; uncomment for deeper inspection.
- **Process names**: Always use names from `Application.get_env(:minidote, ...)` for GenServer registration and lookup.

## Project-Specific Patterns
- **Graceful shutdown**: `stop(gracefull)` pattern in servers; if not graceful, forcibly kill with `Process.exit(pid, :kill)`.
- **State propagation**: State is propagated between nodes using custom messages and GenServer calls/casts (see `:propagate_state`, `:be_my_twin`).
- **Subscriptions**: Subscriptions managed via `SubHandler` and topics; see `do_initial_sub/1` and related functions.
- **Cluster membership**: Managed via `:pg` and monitored in link layer gateway.

## Integration Points & Dependencies
- **External dependencies**: See `mix.exs` for dependencies (Erlang/Elixir libraries, CRDTs, broadcast protocols).
- **Inter-module communication**: Use GenServer calls/casts, process names, and custom message formats.
- **Node communication**: Uses Erlang distribution (`Node.list`, `:rpc.call`) for cross-node operations.

## Conventions
- **File structure**: Keep related tests and code in parallel `lib/` and `test/` directories.
- **Naming**: Use descriptive process names and module aliases.
- **Error handling**: Catch exits in stop functions, log warnings for unmatched messages.

## Examples
- To start the link layer gateway: `LinkLayer.LLGateway.start_link()`
- To read objects from CRDT server: `CrdtServer.read_objects(keys, clock)`
- To broadcast a message: `LinkLayer.LLGateway.broadcast(msg)`

## Key Files
- `lib/link_layer/ll_gateway.ex`
- `lib/crdt_server/crdt_server.ex`
- `lib/broadcasts/`
- `lib/utility/`
- `test/`

---
If any section is unclear or missing important project-specific details, please provide feedback or point to additional files for deeper analysis.
