defmodule AsnSocial.AccountsTest do
  use AsnSocial.DataCase, async: true

  alias AsnSocial.Accounts
  alias AsnSocial.Events.{Envelope, Outbox}
  alias AsnSocial.Repo

  test "creates a user and user.created event in one transaction" do
    assert {:ok, user} =
             Accounts.create_user(%{
               auth0_sub: "auth0|user-1",
               username: "asn-user",
               display_name: "ASN User"
             })

    event = Repo.get_by!(Outbox, type: "user.created", aggregate_id: user.id)
    assert event.aggregate_type == "user"
    assert event.aggregate_version == 1

    assert event.payload == %{
             "user_id" => user.id,
             "username" => "asn-user",
             "display_name" => "ASN User"
           }

    envelope = Envelope.from_outbox(event)
    assert envelope["event_id"] == event.id
    assert envelope["aggregate_id"] == user.id
    assert String.ends_with?(envelope["occurred_at"], "Z")
  end

  test "duplicate identity writes neither a user nor an event" do
    assert {:ok, _user} =
             Accounts.create_user(%{auth0_sub: "auth0|duplicate", username: "first-user"})

    assert {:error, changeset} =
             Accounts.create_user(%{auth0_sub: "auth0|duplicate", username: "second-user"})

    refute changeset.valid?
    assert Repo.aggregate(Outbox, :count) == 1
  end

  test "invalid registration writes nothing" do
    assert {:error, changeset} = Accounts.create_user(%{auth0_sub: "", username: ""})
    refute changeset.valid?
    assert Repo.aggregate(Outbox, :count) == 0
  end

  test "authorization returns only status and session cutoff" do
    cutoff = DateTime.utc_now() |> DateTime.truncate(:microsecond)

    assert {:ok, user} =
             Accounts.create_user(%{
               auth0_sub: "auth0|suspended",
               username: "suspended-user",
               status: :suspended,
               sessions_valid_after: cutoff
             })

    assert {:ok, view} = Accounts.authorization(user.id)

    assert view == %{
             user_id: user.id,
             status: "suspended",
             sessions_valid_after: DateTime.to_iso8601(cutoff)
           }

    assert {:error, :not_found} = Accounts.authorization(Ecto.UUID.generate())
    assert {:error, :not_found} = Accounts.authorization("not-a-uuid")
  end

  test "provisioning creates once and replays return the existing user without a second event" do
    attrs = %{
      "auth0_sub" => "auth0|provisioned",
      "username" => "provisioned-user",
      "display_name" => "Provisioned User"
    }

    assert {:ok, created, :created} = Accounts.provision_user(attrs)
    assert {:ok, replayed, :existing} = Accounts.provision_user(attrs)

    assert replayed.id == created.id
    assert Repo.aggregate(AsnSocial.Accounts.User, :count) == 1
    assert Repo.aggregate(Outbox, :count) == 1
    assert Repo.get_by!(Outbox, aggregate_id: created.id).type == "user.created"
  end

  test "provisioning ignores privileged fields and always starts active" do
    cutoff = DateTime.utc_now() |> DateTime.truncate(:microsecond)

    assert {:ok, user, :created} =
             Accounts.provision_user(%{
               "auth0_sub" => "auth0|privileged",
               "username" => "privileged-user",
               "status" => "banned",
               "sessions_valid_after" => DateTime.to_iso8601(cutoff),
               "purge_after" => DateTime.to_iso8601(cutoff)
             })

    assert user.status == :active
    assert user.sessions_valid_after == nil
    assert user.purge_after == nil
  end

  test "provisioning with a username taken by another subject fails on username" do
    assert {:ok, _user, :created} =
             Accounts.provision_user(%{
               auth0_sub: "auth0|first",
               username: "shared-username"
             })

    assert {:error, changeset} =
             Accounts.provision_user(%{
               auth0_sub: "auth0|second",
               username: "shared-username"
             })

    assert Keyword.has_key?(changeset.errors, :username)
    assert Repo.aggregate(Outbox, :count) == 1
  end

  test "a malformed replay is still an error even though the subject exists" do
    assert {:ok, _user, :created} =
             Accounts.provision_user(%{
               auth0_sub: "auth0|replay-validation",
               username: "replay-user"
             })

    assert {:error, changeset} =
             Accounts.provision_user(%{auth0_sub: "auth0|replay-validation"})

    assert Keyword.has_key?(changeset.errors, :username)
    assert Repo.aggregate(Outbox, :count) == 1
  end

  test "a valid replay returns the stored profile (first write wins)" do
    assert {:ok, created, :created} =
             Accounts.provision_user(%{
               auth0_sub: "auth0|first-wins",
               username: "first-wins-user",
               display_name: "Original Name"
             })

    assert {:ok, replayed, :existing} =
             Accounts.provision_user(%{
               auth0_sub: "auth0|first-wins",
               username: "first-wins-user",
               display_name: "Changed Name"
             })

    assert replayed.id == created.id
    assert replayed.display_name == "Original Name"
    assert Repo.aggregate(Outbox, :count) == 1
  end
end
