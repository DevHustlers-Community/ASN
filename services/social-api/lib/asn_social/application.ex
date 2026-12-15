defmodule AsnSocial.Application do
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children =
      [
        AsnSocialWeb.Telemetry,
        AsnSocial.Repo,
        {DNSCluster, query: Application.get_env(:asn_social, :dns_cluster_query) || :ignore}
      ] ++ maybe_relay() ++ [AsnSocialWeb.Endpoint]

    opts = [strategy: :one_for_one, name: AsnSocial.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # The broker relay runs against the real world; disabled under the test
  # sandbox (relay logic is exercised by direct invocation with an injected
  # HTTP client).
  defp maybe_relay do
    relay = Application.get_env(:asn_social, :events_relay, [])

    if Keyword.get(relay, :enabled, true) do
      [AsnSocial.Events.Relay]
    else
      []
    end
  end

  @impl true
  def config_change(changed, _new, removed) do
    AsnSocialWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
