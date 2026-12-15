defmodule AsnSocial.Accounts do
  @moduledoc "Account identity, authorization state, and user lifecycle events."

  import Ecto.Query

  alias AsnSocial.Accounts.User
  alias AsnSocial.Events.{Outbox, UserEvents}
  alias AsnSocial.Repo

  @spec create_user(map(), keyword()) ::
          {:ok, User.t()} | {:error, Ecto.Changeset.t()}
  def create_user(attrs, opts \\ []) do
    Repo.transaction(fn ->
      changeset = User.create_changeset(attrs, opts)

      with {:ok, user} <- Repo.insert(changeset),
           {:ok, _event} <- Outbox.record(UserEvents.created(user, opts)) do
        user
      else
        {:error, %Ecto.Changeset{} = error} -> Repo.rollback(error)
      end
    end)
  end

  # Identity/profile fields a provisioning caller (the Auth0 Action) may
  # supply. Privileged fields (status, sessions_valid_after,
  # deletion_requested_at, purge_after) are never accepted here: a
  # provisioned account always starts active.
  @provision_fields [
    :auth0_sub,
    :username,
    :display_name,
    :bio,
    :avatar_key,
    :cover_key,
    :signup_country,
    :device_type
  ]

  @doc """
  Idempotently provisions an account from the upstream identity.

  Keyed on `auth0_sub`: the first call creates the user and its
  `user.created` outbox event in one transaction (`:created`); a replay —
  including from a concurrent caller that loses the unique-index race —
  returns the existing user (`:existing`) and writes no second event.
  Validation runs before the idempotent return, so a malformed replay is
  still an error; a valid replay's profile fields are ignored (first
  write wins).
  """
  @spec provision_user(map(), keyword()) ::
          {:ok, User.t(), :created | :existing} | {:error, Ecto.Changeset.t()}
  def provision_user(attrs, opts \\ []) do
    attrs = provision_attrs(attrs)
    auth0_sub = Map.get(attrs, :auth0_sub)
    changeset = User.create_changeset(attrs, opts)

    if changeset.valid? do
      provision_valid(attrs, auth0_sub, opts)
    else
      {:error, changeset}
    end
  end

  defp provision_valid(attrs, auth0_sub, opts) do
    case get_user_by_auth0_sub(auth0_sub) do
      %User{} = user ->
        {:ok, user, :existing}

      nil ->
        case create_user(attrs, opts) do
          {:ok, user} ->
            {:ok, user, :created}

          {:error, %Ecto.Changeset{} = changeset} ->
            case get_user_by_auth0_sub(auth0_sub) do
              %User{} = user -> {:ok, user, :existing}
              nil -> {:error, changeset}
            end
        end
    end
  end

  defp get_user_by_auth0_sub(auth0_sub) when is_binary(auth0_sub) and auth0_sub != "" do
    Repo.get_by(User, auth0_sub: auth0_sub)
  end

  defp get_user_by_auth0_sub(_auth0_sub), do: nil

  defp provision_attrs(attrs) when is_map(attrs) do
    Enum.reduce(@provision_fields, %{}, fn field, acc ->
      case fetch_attr(attrs, field) do
        {:ok, value} -> Map.put(acc, field, value)
        :error -> acc
      end
    end)
  end

  defp provision_attrs(_attrs), do: %{}

  defp fetch_attr(attrs, field) do
    case Map.fetch(attrs, field) do
      {:ok, _value} = ok -> ok
      :error -> Map.fetch(attrs, Atom.to_string(field))
    end
  end

  @spec authorization(String.t()) :: {:ok, map()} | {:error, :not_found}
  def authorization(user_id) do
    with {:ok, uuid} <- Ecto.UUID.cast(user_id) do
      case Repo.one(
             from u in User,
               where: u.id == ^uuid,
               select: {u.id, u.status, u.sessions_valid_after}
           ) do
        nil ->
          {:error, :not_found}

        {id, status, sessions_valid_after} ->
          user = %User{id: id, status: status, sessions_valid_after: sessions_valid_after}
          {:ok, User.authorization_view(user)}
      end
    else
      _ -> {:error, :not_found}
    end
  end
end
