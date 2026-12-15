defmodule AsnSocialWeb.ProvisioningApiTest do
  use AsnSocialWeb.ConnCase, async: true

  alias AsnSocial.AuthFixtures
  alias AsnSocial.Events.Outbox
  alias AsnSocial.Repo

  @write_scope "social:users:write"

  test "returns RFC 9457 unauthorized without a token" do
    conn =
      build_conn()
      |> put_req_header("content-type", "application/json")
      |> post("/internal/v1/users", Jason.encode!(valid_body()))

    assert conn.status == 401
    assert Jason.decode!(conn.resp_body)["code"] == "unauthorized"
    assert Repo.aggregate(AsnSocial.Accounts.User, :count) == 0
  end

  test "requires the users write scope, not the authorization read scope" do
    conn = provision_request(AuthFixtures.token(), valid_body())

    assert conn.status == 403
    assert Jason.decode!(conn.resp_body)["code"] == "forbidden"
    assert Repo.aggregate(AsnSocial.Accounts.User, :count) == 0
  end

  test "provisions a new account with 201 and one user.created event" do
    conn = provision_request(AuthFixtures.token(scope: @write_scope), valid_body())

    assert conn.status == 201

    body = Jason.decode!(conn.resp_body)
    assert Map.keys(body) |> Enum.sort() == ~w(created_at display_name status user_id username)
    assert body["username"] == "provisioned-api-user"
    assert body["display_name"] == "Provisioned API User"
    assert body["status"] == "active"
    assert body["created_at"]

    event = Repo.get_by!(Outbox, type: "user.created", aggregate_id: body["user_id"])
    assert event.payload["username"] == "provisioned-api-user"
  end

  test "a replay returns 200 with the same account and writes no second event" do
    token = AuthFixtures.token(scope: @write_scope)

    first = provision_request(token, valid_body())
    assert first.status == 201

    second = provision_request(token, valid_body())
    assert second.status == 200
    assert Jason.decode!(second.resp_body)["user_id"] == Jason.decode!(first.resp_body)["user_id"]

    assert Repo.aggregate(AsnSocial.Accounts.User, :count) == 1
    assert Repo.aggregate(Outbox, :count) == 1
  end

  test "a malformed replay is a 422 even though the subject exists" do
    token = AuthFixtures.token(scope: @write_scope)
    assert provision_request(token, valid_body()).status == 201

    conn = provision_request(token, %{"auth0_sub" => "auth0|provisioned-api"})

    assert conn.status == 422
    assert Jason.decode!(conn.resp_body)["code"] == "validation_failed"
    assert Repo.aggregate(AsnSocial.Accounts.User, :count) == 1
    assert Repo.aggregate(Outbox, :count) == 1
  end

  test "a username taken by a different subject is a 409" do
    token = AuthFixtures.token(scope: @write_scope)
    assert provision_request(token, valid_body()).status == 201

    conn =
      provision_request(token, %{
        "auth0_sub" => "auth0|someone-else",
        "username" => "provisioned-api-user"
      })

    assert conn.status == 409
    assert Jason.decode!(conn.resp_body)["code"] == "username_taken"
    assert Repo.aggregate(AsnSocial.Accounts.User, :count) == 1
  end

  test "missing required fields are a 422 with field errors and write nothing" do
    conn =
      provision_request(AuthFixtures.token(scope: @write_scope), %{
        "auth0_sub" => "auth0|incomplete"
      })

    assert conn.status == 422

    body = Jason.decode!(conn.resp_body)
    assert body["code"] == "validation_failed"
    assert Enum.any?(body["errors"], &(&1["path"] == "username"))

    assert Repo.aggregate(AsnSocial.Accounts.User, :count) == 0
    assert Repo.aggregate(Outbox, :count) == 0
  end

  test "unknown or privileged fields are rejected with 400" do
    conn =
      provision_request(
        AuthFixtures.token(scope: @write_scope),
        Map.put(valid_body(), "status", "banned")
      )

    assert conn.status == 400
    assert Jason.decode!(conn.resp_body)["code"] == "invalid_request"
    assert Repo.aggregate(AsnSocial.Accounts.User, :count) == 0
  end

  defp valid_body do
    %{
      "auth0_sub" => "auth0|provisioned-api",
      "username" => "provisioned-api-user",
      "display_name" => "Provisioned API User"
    }
  end

  defp provision_request(token, body) do
    build_conn()
    |> put_req_header("authorization", "Bearer " <> token)
    |> put_req_header("content-type", "application/json")
    |> post("/internal/v1/users", Jason.encode!(body))
  end
end
