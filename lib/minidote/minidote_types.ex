defmodule Minidote.Types do
  alias Crdts.CRDT
  alias Utility.VectorClock
  # alias CRDTs.Set_AW_OP

@moduledoc """
The `Minidote.Types` module defines shared type aliases used throughout the Minidote system.

It provides a central place for defining commonly used types related to:
- Keys and key spaces (eventual vs. strong consistency)
- CRDT operations and effects
- Vector clocks and causal metadata
- Client and node identifiers
- Requests and responses structures

These type definitions help improve readability and static checking across all layers,
from the API to the CRDT server to the broadcast system.

### Key Concepts:
- **Key**: A 3-tuple `{key_bin, crdt_type, bucket}` that uniquely identifies a CRDT object.
- **Key Spaces**:
  - `:ec` — Eventual consistency (CRDT-based)
  - `:sc` — Strong consistency (Raft-based)
- **Effects and Updates**:
  - `external_update` — High-level request sent to CRDT server
  - `external_effect` — Resulting downstream effect to apply on all replicas
- **Clock**:
  - Either a `VectorClock.t()` or special values like `:ignore` or `:nilclock`
- **Identifiers**:
  - `md_node_id` — Unique runtime identifier for a node (tuple of node name + UUID)
  - `md_client` — PID of the client process to reply to

### Common Use:
This module is imported or aliased by nearly every other module in the system.
It allows code across layers to use uniform and concise type signatures.

See also: `Utility.VectorClock`, `Crdts.CRDT`
"""



  @type clock :: %VectorClock{} | :ignore | :nilclock

  @type key_space :: :ec | :sc

  @type key_bin :: binary()
  @type bucket_bin :: binary()

  @type api_key :: {key_bin(), CRDT.crdt_atom_type(), bucket_bin()}
  @type key :: {key_bin(), CRDT.crdt_type(), bucket_bin()}

  # @type key_space :: :sc | :ec
  @type api_update :: {api_key(), CRDT.operation(), CRDT.args()}
  @type external_update :: {key(), CRDT.operation(), CRDT.args()}
  @type external_effect :: {key(), CRDT.internal_effect()}

  @type crdt_map :: %{key() => CRDT.crdt()}
  @type effects_queue :: :queue.queue(external_effect())

  @type md_node :: atom()
  @type md_node_id :: {node(), binary()}
  @type unique_id() :: {md_node_id(), integer()}
  @type md_client :: pid()

  @type task :: {:read_objects, list(key())} | {:update_objects, list(external_update())}

  @type pending_task :: {md_node(), clock(), list(task())}

  @type delayed_response :: {md_node(), term()}

  @type reason :: term()


end
