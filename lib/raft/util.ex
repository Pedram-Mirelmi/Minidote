defmodule Raft.Util do
  require Logger
  alias Raft.State

  def initialize() do
    :ok = :ra.start()
    seed_member = seed_member()

    if node() == seed_member do
      start_cluster()
    else
      join_cluster()
    end
  end

  def send_over_cluster(command) do
    case :ra.process_command(self_server_id(), command, pipeline?: false) do
      {:ok, reply, _leader} ->
        {:reply, reply}
      {:error, reason} ->
        {:error, reason}
      {:timeout, _server_id} ->
        {:timeout, :timeout}
    end
  end

  def do_read_operation(read_fun, consistent? \\ true) do
    if consistent? do
      :ra.consistent_query(self_server_id(), read_fun)
    else
      :ra.local_query(self_server_id(), read_fun)
    end
  end

  defp start_cluster() do
    cluster_name = cluster_name()

    machine = machine()

    self_server_id = self_server_id()

    server_ids = [self_server_id]

    case :ra.start_cluster(:default, cluster_name, machine, server_ids) do
      {:ok, _started, _not_started} ->
        :ok
        # Logger.debug("Raft cluster started on node #{inspect(node())} with started nodes: #{inspect(started)} and not started #{inspect(not_started)}")
      {:error, :cluster_not_found} ->
        Logger.error("Raft cluster #{inspect(cluster_name)} not found")
        raise "Raft cluster #{inspect(cluster_name)} not found"
    end
  end


  defp join_cluster(server_started? \\ false, waiting_time \\ 2000) do
    if server_started? do
      case add_member() do
        {:ok, _, _} ->
          :ok
        {:error, reason} ->
          Logger.error("Failed to add self to Raft cluster: #{inspect(reason)}")
          Process.sleep(waiting_time)
          join_cluster(server_started?, waiting_time)
      end
    else
      case start_server() do
        :ok ->
          Logger.debug("Raft server started on node #{inspect(node())} with server ID #{inspect(self_server_id())}")
          join_cluster(true, waiting_time)
        {:error, reason} ->
          Logger.error("Failed to start Raft server on node #{inspect(node())}: #{inspect(reason)} trying again in #{waiting_time}ms")
          Process.sleep(waiting_time)
          join_cluster(server_started?, waiting_time)
      end
    end
  end

  defp start_server() do
    uid = get_ra_uid()
    :ra.start_server(
      :default,
      %{
        id: self_server_id(),
        uid: uid,
        cluster_name: cluster_name(),
        log_init_args: %{uid: uid},
        initial_members: [seed_member_id()],
        machine: machine()
      }
    )
  end

  defp add_member() do
    :ra.add_member(seed_member_id(), self_server_id())
  end


  def self_server_id() do
    node() |> server_id()
  end

  def server_id(node) do
    {cluster_name(), node}
  end

  def cluster_name() do
    Application.get_env(:minidote, :md_raft_cluster_name)
  end

  def machine() do
    {:module, :'Elixir.Raft.Machine', %State{}}
  end

  def seed_member() do
    manager_nodes = Application.get_env(:minidote, :manager_nodes)
    List.first(manager_nodes)
  end

  def seed_member_id() do
    seed_member()
    |> server_id()
  end

  def get_ra_uid() do
    :ra.new_uid(cluster_name() |> to_string())
  end
end
