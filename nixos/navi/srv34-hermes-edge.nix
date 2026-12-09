{ pkgs, ... }:
let
  rules = pkgs.writeText "srv34-hermes-edge.nft" ''
    add table inet srv28_edge
    delete table inet srv28_edge
    table inet srv28_edge {
      chain host_input {
        type filter hook input priority -20; policy accept;
        iifname "hermes-dev" ip saddr 172.30.28.2 ip daddr { 172.30.28.1, 172.30.28.3 } tcp dport 443 ct status != dnat counter accept
        ip daddr { 172.30.28.1, 172.30.28.3 } tcp dport 443 counter drop
        iifname "hermes-dev" ip saddr 172.30.28.2 ip daddr 172.30.28.1 tcp sport 19120 ct direction reply ct state established counter accept
        iifname "hermes-dev" counter drop
      }
      chain forwards {
        type filter hook forward priority -20; policy accept;
        iifname "hermes-dev" counter drop
        oifname "hermes-dev" counter drop
      }
    }
  '';
  relay = pkgs.writeText "srv34-production-relay.cfg" (builtins.readFile ./production-relay.cfg);
in
{
  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ 19121 ];
  systemd.services.srv34-hermes-relay = {
    description = "Private Hermes reverse proxy transport for srv-vm";
    wantedBy = [ "multi-user.target" ];
    requires = [ "srv34-hermes-edge.service" ];
    after = [ "srv34-hermes-edge.service" "tailscaled.service" "network-online.target" ];
    wants = [ "network-online.target" ];
    unitConfig.StartLimitIntervalSec = 0;
    serviceConfig = {
      ExecStart = "${pkgs.haproxy}/sbin/haproxy -db -f ${relay}";
      DynamicUser = true;
      NoNewPrivileges = true;
      Restart = "on-failure";
      RestartSec = "12s";
    };
  };
  systemd.services.srv34-hermes-edge = {
    description = "Private Hermes VM bridge and filtering";
    wantedBy = [ "multi-user.target" ];
    before = [ "libvirtd.service" ];
    path = [ pkgs.iproute2 pkgs.nftables ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    # Load the complete filter atomically before bringing the bridge up.
    script = ''
      nft -f ${rules}
      if ip link show dev hermes-dev >/dev/null 2>&1; then
        test -d /sys/class/net/hermes-dev/bridge
      else
        ip link add name hermes-dev type bridge
      fi
      ip address replace 172.30.28.1/29 dev hermes-dev
      ip address replace 172.30.28.3/32 dev hermes-dev
      ip link set dev hermes-dev up
    '';
  };
}
