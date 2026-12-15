defmodule AsnSocial.Events.RelayTest do
  use AsnSocial.DataCase, async: true

  alias AsnSocial.Events.{Outbox, Relay}
  alias AsnSocial.UUIDv7

  # Fixed aggregate IDs: publication order is ORDER BY aggregate_id, so
  # generated UUIDv7s (millisecond + random tail) would sort randomly
  # within the same millisecond and make order assertions flaky.
  @user_a "01912345-6789-7000-8000-0000000000aa"
  @user_b "01912345-6789-7000-8000-0000000000bb"

  defp record!(aggregate_id, version) do
    {:ok, row} =
      Outbox.record(%{
        "event_id" => UUIDv7.generate(),
        "type" => "user.created",
        "schema_version" => 1,
        "occurred_at" => "2026-12-15T10:00:00Z",
        "aggregate_type" => "user",
        "aggregate_id" => aggregate_id,
        "aggregate_version" => version,
        "payload" => %{"user_id" => aggregate_id}
      })

    row
  end

  defp new_calls, do: :ets.new(:calls, [:ordered_set, :public])

  defp calls(ets) do
    ets
    |> :ets.tab2list()
    |> Enum.sort_by(fn {sequence, _envelope} -> sequence end)
    |> Enum.map(fn {_sequence, envelope} -> envelope end)
  end

  defp client(ets, fun) do
    fn envelope ->
      :ets.insert(ets, {:ets.info(ets, :size) + 1, envelope})
      fun.(envelope)
    end
  end

  defp unpublished_ids, do: Enum.map(Outbox.unpublished(), & &1.id)

  test "publishes unpublished rows in per-aggregate version order and marks them published" do
    a1 = record!(@user_a, 1)
    b1 = record!(@user_b, 1)
    a2 = record!(@user_a, 2)
    calls_ets = new_calls()

    assert {:ok, published} =
             Relay.publish_batch(http_client: client(calls_ets, fn _ -> {:ok, 201} end))

    assert published == [a1.id, a2.id, b1.id]
    assert Enum.map(calls(calls_ets), & &1["event_id"]) == [a1.id, a2.id, b1.id]
    assert unpublished_ids() == []
  end

  test "a rejection halts later versions of the same aggregate but not other aggregates" do
    a1 = record!(@user_a, 1)
    a2 = record!(@user_a, 2)
    b1 = record!(@user_b, 1)
    calls_ets = new_calls()

    rejecting_a =
      client(calls_ets, fn envelope ->
        if envelope["event_id"] == a1.id, do: {:ok, 409}, else: {:ok, 201}
      end)

    assert {:ok, [published_id]} = Relay.publish_batch(http_client: rejecting_a)
    assert published_id == b1.id
    assert Enum.map(calls(calls_ets), & &1["event_id"]) == [a1.id, b1.id]
    assert unpublished_ids() == [a1.id, a2.id]
  end

  test "retries the same event id with identical rebuilt content on the next batch" do
    row = record!(UUIDv7.generate(), 1)
    first_calls = new_calls()

    assert {:ok, []} =
             Relay.publish_batch(http_client: client(first_calls, fn _ -> {:error, :timeout} end))

    second_calls = new_calls()

    assert {:ok, [id]} =
             Relay.publish_batch(http_client: client(second_calls, fn _ -> {:ok, 201} end))

    assert id == row.id
    assert [first_attempt] = calls(first_calls)
    assert [second_attempt] = calls(second_calls)
    assert first_attempt == second_attempt
  end

  test "does not republish rows that are already published" do
    first = record!(UUIDv7.generate(), 1)
    second = record!(first.aggregate_id, 2)
    assert :ok = Outbox.mark_published(first.id)
    calls_ets = new_calls()

    assert {:ok, [id]} =
             Relay.publish_batch(http_client: client(calls_ets, fn _ -> {:ok, 200} end))

    assert id == second.id
    assert Enum.map(calls(calls_ets), & &1["event_id"]) == [second.id]
  end

  test "retries on transient statuses without marking published" do
    for status <- [408, 425, 429, 500, 503] do
      row = record!(@user_a, 1)
      calls_ets = new_calls()

      assert {:ok, []} =
               Relay.publish_batch(http_client: client(calls_ets, fn _ -> {:ok, status} end)),
             "expected HTTP #{status} to be retryable"

      assert length(calls(calls_ets)) == 1
      assert unpublished_ids() == [row.id]

      Repo.delete_all(Outbox)
    end
  end

  test "halts on non-retryable statuses without marking published" do
    for status <- [400, 401, 403, 422] do
      row = record!(@user_a, 1)
      calls_ets = new_calls()

      assert {:ok, []} =
               Relay.publish_batch(http_client: client(calls_ets, fn _ -> {:ok, status} end)),
             "expected HTTP #{status} to halt the aggregate"

      assert length(calls(calls_ets)) == 1
      assert unpublished_ids() == [row.id]

      Repo.delete_all(Outbox)
    end
  end

  test "a retryable failure on one aggregate does not block another aggregate" do
    a1 = record!(@user_a, 1)
    b1 = record!(@user_b, 1)

    timing_out_a = fn envelope ->
      if envelope["event_id"] == a1.id, do: {:error, :timeout}, else: {:ok, 201}
    end

    assert {:ok, [published_id]} = Relay.publish_batch(http_client: timing_out_a)
    assert published_id == b1.id
    assert unpublished_ids() == [a1.id]
  end

  test "does nothing when the outbox is empty" do
    assert {:ok, []} = Relay.publish_batch(http_client: fn _ -> flunk("must not publish") end)
  end
end
