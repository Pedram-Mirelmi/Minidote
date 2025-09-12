# Minidote; A Highly-Available Causally Consistent Replicated CRDT Database

## Table of Contents
- [Overview](#overview)
- [Architecture](#architecture)
- [Implemented CRDTs](#implemented-crdts)
- [API Usage](#api-usage)
- [Session Guarantees](#session-guarantees)
- [Broadcast Stack](#broadcast-stack)
- [Testing](#testing)
- [Limitations / Future Work](#limitations--future-work)
- [Acknowledgements](#acknowledgements)



## Overview 
Minidote is originally a highly-available causally-consistent replicated CRDT database. It currently includes additional support for **strong consistency** using raft consensus algorithm and dynamic membership.

This project was implemented individually for the course Programming Distributed Systems at RPTU Kaiserslautern-Landau (Germany, Summer 2025).


## Architecture
![architecture](docs/Minidote-arch.drawio.png)

You can see the key components and whether they are a GenServer or not. What's worth menationing is that all the GenServers except StatusServer follow a publisher-subscriber design pattern.

So that every component subscribes to its lower component in this order:

**CrdtServer -> RCOB -> RB -> BEB -> LLGateway**

Here are the topics published:
- CrdtServer: -
- RCOB: 
    - `:rcob_deliver` when it rcob-delivers a message
- RB: :
    - `:rb_deliver` when it rb-delivers a message
- BEB :
    - `:beb_deliver` when it beb-delivers a message
- LLGateway:
    - `:ll_deliver` when it receives a message from other nodes in link layer
    - `:cluster_topology_topic` when a new pid joins or leaves the pg group used for cluster members realization

This is extremely helpful when it comes to testing each of these GenServer as the publishing mechanism both supports casting to a GenServer and calling a function.

Also note that from the broadcast layer and the link layer (LLGateway, BEB, RB, RCOB), each node is identified by its pid of its LLGateway. In the CrdtServer, however, another id composed of the node's name and a UUID4 is used. See [Dynamic Membership](#dynamic-membership) section for more details.

### Flow from client 

As you can see, the client requests land on the API. Depending on the requests it will be redirected to:
- Strong consistency path: Request will simply land on the raft state machine and will be processed by :ra library by consensus and will propagate to other nodes.

- CRDT server: In this way, it will go to the CrdtServer. Most of the heavy logic is done by the `State` and `Db` modules. If it's a 
    - Update: The corresponding CRDT effects will be generated and broadcasted to other nodes.
    - Read: The corresponding CRDT values will be read and returned to client

    The request in each of these situations can go to pending queue if the client sends a clock greater than that of the server. In this case, server will wait for effects from other nodes to get updated with the cluster.

### Node start up
There are these assumptions (or requirements) for starting Minidote:
- At the time of a node's startup, there should be a pre-known dummy (connector) node known to the freshly-starting node. This can differ from time to time and node to node. We call this node **manager**
- **StatusServer** is a very lighweight GerServer in a node that can be simply queried if the node ready and initialized. See the module doc. It is expected that no client request is forwared to a node that is not ready and initialized yet as this could lead to undefined behaviour. For instance, if the nodes are running behind a load balancer, it must not forward any client request to an uninitialized client.

See [Strong Consistency](#strong-consistency) section for more assumptions for strong consistency feature.

When a node is started, due to the `manager` node it autoconnects with others. The fresh node queries each and every node it's connected to find the first one that has status `initialized`. 
- In case the cluster has just loaded, it cannot find any, then it initializes with empty state. 

- If it finds one, it means there's an existing cluster running, then, these two nodes start a **twin-protocol** (see [Dynamic Membership](#dynamic-membership)) and the old one sends new one its state the. This state exchange protocol guarantees that the new node gets a correct intermediate version of the system and will receive messages in the same causal order that its twin receives. So in another word, the new node steps in a correct place and from that moment, it will receive exactly the messages it need, to reach eventual consistency with others.

## Implemented CRDTs
Currently, there are 6 CRDTs implemented in this project:
- **Counter_PN_SB:** simple state-based positive-negative counter. 
    - Semantics: `increment`/`decrement`/`increment_by`/`decrement_by`
- **Set_DW_SB:** state-based delete-wins set 
    - Semantics: `add`/`remove`
    - Elements cannot be re-added after deletion 
    - Simple two-phase set
- **Set_AW_OB:** operation-based add-wins set (two-phase set from HW6)
    - Semantics: `add`/`remove`
    - Elements can be re-added after deletion
    - Uses unique_ids
- **Set_TP_Exp_SB:** expanded two-phase state-based set (from HW6)
    - Semantics: `add`/`remove` 
    - Removed elements can be re-added
    - Uses unique_ids
- **Register_MV_OB:** operation-based multi-value register
    - Semantics: `set`
    - Store all the concurrently-set values
    - Uses vector_clock
- **Map_OR_OB:** observe-remove operation-based map which 
    - Semantic: `delete`/`update` (updates the CRDT values under a key according to this nested semantics)
    - Maps keys to nested CRDTs (which can be of any of these implemented CRDT types)
    - Removed keys cannot be re-added
    - Based on delete-wins set
 
## API Usage
The implemented API is completely compliant with the requested API on the PDF:

```elixir
api_key() :: {binary(), crdt_atom_type(), binary()}

api_update() :: {api_key(), operation(), args()}
```

```elixir
read_objects(list(api_key()), clock()) 
    :: {:ok, list(crdt_value()), clock()} | {:error, term()}

update_objects(list(api_updates()), clock()) 
    :: {:ok, clock} | {:error, term()}
```

Also for the simplicity and due to no extra benifit, no additional GenServer has been implemented for the API alone. One can use the API on a node simply by calling

```elixir
:rpc.call(node, MinidoteApi, :read_objects, [keys, clock])
```
for reading or

```elixir
:rpc.call(node, MinidoteApi, :update_objects, [updates, clock])
```

for updating.

What's new and important is that keys with `key_bin` part starting with `"sc_"` belong to the **strong consistency** space and should not be mixed with normal keys from **CRDT space** in one request. Check [Strong Consistency](#strong-consistency) to see why the mixture is not desired and it has not been incorporated into the project.

## Session Guarantees
Minidote guarantees to keep the session of the client. It mean that the if a client does an operation on node `n1` and receives clock `c1` and does the next operation on node `n2` and pass `c1`, then if `n2` is behind `n1` (its clock < `c1`) it will suspend the request until new messages from cluster arrive so that the request is processed within the same session in a causal order.

Session guarantee is achieved simply by using GenServer's `{:noreply, state}` capability in `handle_call/3` and keeping the pending requests in the `CrdtServer`'s state along with the `pid` of its client. Later we use GenServer's `GenServer.reply(client_pid, response)` function to reply.

## Broadcast Stack
The broadcast layer plays a crucial role in the system. It consists of 3 parts, 3 `GenServer`s plugged in and built on top of each other. Together, they provide a reliable and causal broadcast for the system.
- **BEB (Best Effort Broadcast):** Simply just sends the message.
- **RB (Reliable Broadcast):** Ensure that once a **correct process** recieves the message, other correct processes receive it too.
- **RCOB (Reliable Causal-Order Broadcast)** Ensures the causal order which make it easy and clean both to keep track of other node's version and some CRDT implementations which require causal-order delivery.

## Strong-Consistency (SC)
As one of the additional features of the project, strong consistency is also supported. For this purpose, the :ra library for the raft consensus algorithm is used. See the `lib/raft` directory for the corresponding modules used for strong consistency. It's also worth to mention that this feature work with dynamic membership. See `/lib/raft/util.ex` and [Dynamic Membership](#dynamic-membership)

- A very important assumption for Strong Consistency and Raft to work is that, again, a connector node must exist, running, to initially start the cluster. So that the actual nodes can connect to it and to join the raft cluster. Such node is given to the system though `/config/config.ex` configuration file under the name `:manager_nodes`. In this case, I have provided multiple choises so the tests don't fail as sometimes they start the current node with different names (`manager@localhost`, `manager@127.0.0.1`, or `manager@asus`)


The SC space allows for the same operations on the same CRDTs, with the difference that no CRDT effect is propagated to the cluster and is applied right away because well... we have strong consistency!

Additionally, we can only use the multi-value register CRDT to have a strongly consistent key-value store. However, other operations on other CRDTs such as incrementing a counter or adding to a set or updating a nested CRDT in map CRDT could provide more flexibility in some cases.

**A very important issue** with incorporating strong consistency into this project with eventual consistency (EC) with such requirements (High-Availability and Low-Latency) happens when client requests involves operations from both spaces, EC (CRDTs) and SC. A mixture of keys from both spaces in a single request does not make sense!

### Why mixing of keys from Strong Consistency (SC) space AND Eventual Consistency (EC) space doesn't work?
Strong‐Consistency (SC) guarantee that once an update returns, every subsequent read (anywhere) will see it, because it’s been committed via consensus.

Also, remember that Minidote guarantees atomicity for processing operations within a single requests

If a client mix these (EC and SC operations) in one single request, we will be in this situation:

-  First, the whole system must block everything and wait until that last CRDT effect in the network reaches the slowest node and the whole system reaches EC, so we can perform the mixed operation with SC => which will lead to a bottleneck in the system which again breaks the whole purpose of this project which is high availability and low latency!

- Second, during this wait, we also need to block the next client requests on normal CRDTs so the system doesn't come out of consistency so that we can perform the mixture. This also breaks the whole purpose of using CRDTs to achieve high-availability and low-latency.

If we don't do this wait and perform the mixture while system might not be in global consistency, nodes will face mixed visibilities which will essentially break the determinism of the state machine and it'll diverge!

## Dynamic Membership
As another additional feature of the project, dynamic member ship is enabled. Meaning that nodes can leave and join the Minidote cluster at any time. 

Two major challenges are:

1. **When a node leaves, another node can join with its name (say `n@host`). But the cluster has used `n@host` in vector clocks in servers and CRDTs. But the new node migh not have the old one's state to continue from there. So it should be able to identify itself in a way that's different from the previous node with the same name**

2. **How a new node adapts a state and continue and receive the next cluster messages correctly?** Assuming that while the cluster is running, there might by thousands of messages comming and going and the state of each node migh be different that the other.

### Solutions:
#### 1)
 For this problem, one naive solution is that we try to delete records (vector clock entries in servers and CRDTs) in the cluster. 
 
 But this requires the system to wait to reach global consistency and then delete. However, this is almost impossible because the system constantly receives client requests which triggers new CRDT effects to spread over the network (CRDT effect that might contain vector clocks, containing that node entry) so we would have to stop the whole system to reach EC which has so many problems explained in [Strong Consistency](#strong-consistency-sc) section

 Another simpler and practical solution is that we associate a unique id to each minidote running instance. This is achieved by pairing node name and a UUID4 that's set at node startup time:

```elixir
# at startup
Application.put_env(:minidote, :uuid_seed, UUID.uuid4())
# get the current node id unique to this run:
@spec get_node_id() :: Types.md_node_id()
  def get_node_id() do
    {node(), Application.get_env(:minidote, :uuid_seed)}
  end
```

and use this for identifying the current node in vector clocks and other situations.

#### 2)
For this problem, I came up with this "twin-protocol":

See /lib/link_layer/README.dm for a complete visual explanation.

Basically what it does, is that, **`call`** its chosen twin (which is a already-existing node with valid state) and starts from `ll` and goes up. By **``call``**ing, firstly, it blocks other incoming network messages. Secondly it flushes the node from network messages, layer by layer, upward, so these last network messages are applied on the node's state before capturing snapshot. Here's two intermediate visual pictures:

![alt text](docs/2.jpg)

![alt text](docs/6.png)

![alt text](docs/11.png)

![alt text](docs/12.png)


## Testing
For testing, you can simply test each module's test module found in the `/test` directory and see the results or play with the test parameters:

`$ mix test test/**/**_test.exs`

or you can run all the tests by running:

`$ mix test`

I used the `LocalCluster` lib to create local nodes and run the tests on.

**Pay attention** that some tests use high numbers to test the system under high load and stress or the test just needs to be running for a fairly long time to make sure some test pieces or codes happen while the cluster is under load. 

Also since a high number of tests are running one after the other there might be too much log. Especially :ra library produces a lot because it keeps making servers and nodes with the same name and overwriting the log files produces a lot of warning logs. Also between the test suites and even during some tests, clusters are loaded and brough down one after the other. For example you're going to see a lot of this kind of warning:

`[warning] 'global' at node :"n4@127.0.0.1" requested disconnect from node :"nn7@127.0.0.1" in order to prevent overlapping partitions`

or even error like this:

`[error] : "** Boot server could not send result to socket: {:error, :closed}** `

So just ignore them

![alt text](docs/test-results.png)

Also, if you faced any failed test, try running the failed test files alone and it should be fine. Sometime running all the tests by `$ mix test` might cause failure perhaps due to unfinished teardowns between tests. 


## Acknowledgements

This project was completed individually for the course Programming Distributed Systems at RPTU Kaiserslautern-Landau (Summer 2025), under the supervision of Prof. Dr. Annette Bieniusa and Philipp Lersch, M. Sc.

A number of libraries and frameworks were used including:
- :ra Raft implementation library
- LocalCluster for testing


I did use AI-tools, primarily ChatGPT to generate some unit tests and also for generating module docs.
However, all the outputs were eventually checked and supervised by me. It was not used to solve root problems.

I also received help and consultation from Philipp Lersch in specific areas of development.

All code and implementation decisions were made by me, and the final submission reflects my own work, in compliance with the course's academic honesty policy.