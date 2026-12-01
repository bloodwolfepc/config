{ config, lib, pkgs, ... }:
let
  cfg = config.local.hermesEgress;
  bridge = "hermes-egress";
  gateway = "192.0.2.129";
  guest = "192.0.2.130";
  uid = 480;
  blocked = [
    "0.0.0.0/8" "10.0.0.0/8" "100.64.0.0/10" "127.0.0.0/8" "169.254.0.0/16"
    "172.16.0.0/12" "192.0.0.0/24" "192.0.2.0/24" "192.88.99.0/24" "192.168.0.0/16"
    "198.18.0.0/15" "198.51.100.0/24" "203.0.113.0/24" "224.0.0.0/3"
  ] ++ cfg.deniedPublicIPv4;
  nft = lib.getExe pkgs.nftables;
  policy = pkgs.writeText "hermes-egress.nft" ''
    destroy table inet hermes_egress
    table inet hermes_egress {
      set denied { type ipv4_addr; flags interval; auto-merge; elements = { ${lib.concatStringsSep ", " blocked} }; }
      counter blocked_input {}
      counter blocked_forward {}
      counter blocked_proxy {}
      chain input {
        type filter hook input priority -10; policy accept;
        iifname "${bridge}" ip saddr ${guest} ip daddr ${gateway} tcp dport 3128 accept
        iifname "${bridge}" counter name blocked_input drop
        ip daddr ${gateway} tcp dport 3128 counter name blocked_input drop
      }
      chain forward {
        type filter hook forward priority -10; policy accept;
        iifname "${bridge}" counter name blocked_forward drop
        oifname "${bridge}" counter name blocked_forward drop
      }
      chain output {
        type filter hook output priority -10; policy accept;
        meta skuid ${toString uid} oifname "${bridge}" ip saddr ${gateway} ip daddr ${guest} tcp sport 3128 ct state established accept
        meta skuid ${toString uid} oifname "lo" ip daddr 127.0.0.53 udp dport 53 accept
        meta skuid ${toString uid} oifname "lo" ip daddr 127.0.0.53 tcp dport 53 accept
        meta skuid ${toString uid} ip daddr @denied counter name blocked_proxy drop
        meta skuid ${toString uid} oifname "br0" fib daddr type unicast ip protocol tcp tcp dport 443 accept
        meta skuid ${toString uid} counter name blocked_proxy drop
      }
    }
  '';
  squidConfig = pkgs.writeText "hermes-egress-squid.conf" ''
    http_port ${gateway}:3128
    visible_hostname navi-hermes-egress
    pid_filename /run/hermes-egress-proxy/squid.pid
    coredump_dir /run/hermes-egress-proxy
    dns_nameservers 127.0.0.53
    access_log none
    cache_log /dev/null
    cache deny all
    acl guest src ${guest}/32
    acl connect method CONNECT
    acl tls port 443
    acl codex dstdomain -n auth.openai.com chatgpt.com
    acl denied_dst dst ${lib.concatStringsSep " " blocked}
    http_access deny !guest
    http_access deny !connect
    http_access deny !tls
    http_access deny !codex
    http_access deny denied_dst
    http_access allow codex
    http_access deny all
  '';
in {
  options.local.hermesEgress = {
    enable = lib.mkEnableOption "the isolated Hermes Codex egress link";
    deniedPublicIPv4 = lib.mkOption {
      type = lib.types.listOf (lib.types.strMatching "[0-9]{1,3}(\\.[0-9]{1,3}){3}(/32)?");
      default = [ ];
      description = "Operator-reviewed site-owned public IPv4 addresses to deny; reconcile before activation and on WAN address changes.";
    };
  };
  config = lib.mkIf cfg.enable {
    assertions = [{
      assertion = config.networking.hostName == "navi" && config.services.resolved.enable && cfg.deniedPublicIPv4 != [ ];
      message = "Hermes model egress requires Navi, systemd-resolved, and an explicit reviewed public IPv4 deny list.";
    }];
    networking.bridges.${bridge}.interfaces = [ ];
    networking.interfaces.${bridge} = {
      useDHCP = false;
      ipv4.addresses = [{ address = gateway; prefixLength = 30; }];
    };
    networking.firewall.interfaces.${bridge}.allowedTCPPorts = [ 3128 ];
    users.groups.hermes-egress.gid = uid;
    users.users.hermes-egress = { inherit uid; isSystemUser = true; group = "hermes-egress"; };
    systemd.services.hermes-egress-policy = {
      wantedBy = [ "multi-user.target" ];
      # Keep the drop rules installed if the service or proxy stops. Detach the guest before cleanup.
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${nft} -f ${policy}";
      };
    };
    systemd.services.hermes-egress-proxy = {
      wantedBy = [ "multi-user.target" ];
      wants = [ "network-online.target" ];
      bindsTo = [ "hermes-egress-policy.service" ];
      requires = [ "systemd-resolved.service" ];
      after = [ "network-online.target" "hermes-egress-policy.service" "systemd-resolved.service" ];
      serviceConfig = {
        User = "hermes-egress";
        RuntimeDirectory = "hermes-egress-proxy";
        NoNewPrivileges = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        PrivateTmp = true;
        ExecStart = "${lib.getExe' pkgs.squid "squid"} -N -f ${squidConfig}";
      };
    };
  };
}
