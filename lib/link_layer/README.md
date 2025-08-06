1. Initially the existing twin (let's call it n2) is running in the cluster.
And new node (let's call it n1) loads and starts the layers from top to bottom to reach the `ll`:

![alt text](../../docs/1.jpg)

n1 chooses n2 to execute the twin protocol
It `call`s n2's `ll`. This blocks new net messages from remote nodes from entering both nodes until the protocol is finished. 


![alt text](../../docs/2.jpg)

Then on n2's `ll`, the protocl calls the upper layer one by one. By calling, it:
- Flushes whatever network messages that are between the layers upwards. This will apply the ultimate changes before
- Keeps lower layers blocked to avoid state changes until the end of protocl 
- Compiles the overall state, gathered by each layer

![alt text](../../docs/3.png)

Note `CrdtServer` state is not changed directly when it receives a client request. It will change upon rcob-delivering its own generated effects by that request. 

So, in terms of chaning the state, these requests behave equivalently to remote effects (comming from `RCOB` to `CrdtServer`) and will not cause inconsistency to our protocol. 

![alt text](../../docs/4.png)

So, as you see, the chain of calls flushes network messages (remote effects) upward, up to the `CrdtServer`
![alt text](../../docs/5.png)
![alt text](../../docs/6.png)

In this stage, the snapshot is built recursively from top to bottom and returns. "how" is shown by type specifications in each of these layer's code module.

![alt text](../../docs/7.png)

Each layer prepend its own "transferable state" to the result and returns back to the lower layer

![alt text](../../docs/8.png)
![alt text](../../docs/9.png)
![alt text](../../docs/10.png)

Eventually, n1 will receive such snapshot:

```elixir
{
    :ll_state,
    ll_transferable_state,
    {
        :beb_state,
        beb_transferable_state,
        {
            :rb_state,
            rb_transferable_state,
            {
                :rcob_state,
                rcob_transferable_state,
                {
                    :crdt_state,
                    crdt_transferable_state
                }
            }
        }
    }
}

```

![alt text](../../docs/11.png)

When protocol flow leaves n2's `ll`, it will ensure that n2 knows about n1 (even if pg group mechanism hasn't notified n2 about it) so reliable broadcast give us the guarantee that all the next messages will be forwarded to n1 at least by n2.


![alt text](../../docs/12.png)

When protocol flow returns to n1's `ll`, it will go upward and set the state. At this stage, n1's start up process is finished and is integrated to the whole cluster and can now receive client requests and handle with consistency with respect to the rest of the cluster

![alt text](../../docs/13.png)

