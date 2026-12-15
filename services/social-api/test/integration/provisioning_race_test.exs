defmodule AsnSocial.Accounts.ProvisioningRaceTest do
  @moduledoc """
  Real-database race test for idempotent provisioning.

  Intentionally bypasses the SQL sandbox (like Chat's device race tests)
  so two processes contend on the unique `auth0_sub` index on separate
  connections. Synchronous to avoid interfering with sandboxed tests.
  """

  use ExUnit.Case, async: false

  @moduletag :race

  import Ecto.Query

  @auth0_sub "auth0|race-provisioned"

  alias AsnSocial.Accounts
  alias AsnSocial.Accounts.User
  alias AsnSocial.Events.Outbox
  alias AsnSocial.Repo

  setup do
    on_exit(fn ->
      unboxed(fn ->
        user_ids =
          Repo.all(from(u in User, where: u.auth0_sub == ^@auth0_sub, select: u.id))

        Repo.delete_all(
          from(e in Outbox,
            where: e.aggregate_type == "user" and e.aggregate_id in ^user_ids
          )
        )

        Repo.delete_all(from(u in User, where: u.auth0_sub == ^@auth0_sub))
      end)
    end)

    :ok
  end

  test "concurrent provisioning with the same subject creates one user and one event" do
    attrs = %{
      "auth0_sub" => @auth0_sub,
      "username" => "race-provisioned-user",
      "display_name" => "Race Provisioned"
    }

    results = race(fn -> Accounts.provision_user(attrs) end)

    assert [{:ok, first, _}, {:ok, second, _}] = results
    assert first.id == second.id

    assert Enum.sort(Enum.map(results, fn {:ok, _user, status} -> status end)) == [
             :created,
             :existing
           ]

    unboxed(fn ->
      assert Repo.aggregate(
               from(u in User, where: u.auth0_sub == ^@auth0_sub),
               :count
             ) == 1

      assert Repo.aggregate(
               from(e in Outbox,
                 where: e.type == "user.created" and e.aggregate_id == ^first.id
               ),
               :count
             ) == 1
    end)
  end

  defp race(fun) do
    parent = self()

    tasks = [
      Task.async(fn -> run_after_barrier(parent, fun) end),
      Task.async(fn -> run_after_barrier(parent, fun) end)
    ]

    pids =
      for _ <- 1..2 do
        assert_receive {:ready, pid}, 5_000
        pid
      end

    Enum.each(pids, &send(&1, :go))
    Task.await_many(tasks, 15_000)
  end

  defp run_after_barrier(parent, fun) do
    send(parent, {:ready, self()})

    receive do
      :go -> :ok
    end

    unboxed(fn -> fun.() end)
  end

  defp unboxed(fun), do: Ecto.Adapters.SQL.Sandbox.unboxed_run(Repo, fun)
end
