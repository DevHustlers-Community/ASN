defmodule AsnSocialWeb.Controllers.UsersController do
  @moduledoc """
  Internal account provisioning, called by the Auth0 Action after signup.

  Idempotent on `auth0_sub` (see `AsnSocial.Accounts.provision_user/2`):
  first call 201, replay 200 with the same account. Unknown fields are
  rejected so privileged account fields can never be smuggled through this
  endpoint.
  """

  use AsnSocialWeb, :controller

  alias AsnSocial.Accounts
  alias AsnSocial.Accounts.User
  alias AsnSocialWeb.Problem

  @allowed_keys ~w(auth0_sub username display_name bio avatar_key cover_key signup_country device_type)

  @spec create(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def create(conn, params) when is_map(params) do
    if valid_keys?(params) do
      provision(conn, params)
    else
      Problem.render(conn, 400, "invalid_request", "Invalid request",
        detail: "Malformed request body"
      )
    end
  end

  defp provision(conn, params) do
    case Accounts.provision_user(params) do
      {:ok, user, :created} ->
        conn
        |> put_status(201)
        |> json(User.provisioning_view(user))

      {:ok, user, :existing} ->
        conn
        |> put_status(200)
        |> json(User.provisioning_view(user))

      {:error, %Ecto.Changeset{} = changeset} ->
        render_changeset_error(conn, changeset)
    end
  end

  defp render_changeset_error(conn, changeset) do
    if username_taken?(changeset) do
      Problem.render(conn, 409, "username_taken", "Conflict",
        detail: "Username is already taken by a different account"
      )
    else
      Problem.render(conn, 422, "validation_failed", "Unprocessable Entity",
        errors: field_errors(changeset)
      )
    end
  end

  defp valid_keys?(params), do: Map.keys(params) -- @allowed_keys == []

  defp username_taken?(%Ecto.Changeset{errors: errors}) do
    Enum.any?(errors, fn
      {:username, {message, opts}} ->
        Keyword.get(opts, :constraint_name) == :users_username_index or
          String.contains?(message, "already been taken")

      _other ->
        false
    end)
  end

  defp field_errors(%Ecto.Changeset{} = changeset) do
    changeset
    |> Ecto.Changeset.traverse_errors(fn {message, opts} ->
      Regex.replace(~r/%{(\w+)}/, message, fn _match, key ->
        opts
        |> Keyword.get(String.to_existing_atom(key), key)
        |> to_string()
      end)
    end)
    |> Enum.flat_map(fn {field, messages} ->
      Enum.map(messages, fn message ->
        %{path: Atom.to_string(field), code: "invalid", detail: message}
      end)
    end)
  end
end
