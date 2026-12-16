{
  config,
  lib,
  pkgs,
  specialArgs,
  modulesPath,
  ...
}:
let
  inherit (specialArgs) inputs;

  dhcpRanges = [
    "dhcp-range=set:management,10.69.1.51,10.69.1.250,255.255.255.0,12h"
    "dhcp-range=set:dmz,10.69.10.51,10.69.10.250,255.255.255.0,12h"
    "dhcp-range=set:trusted,10.69.20.51,10.69.20.250,255.255.255.0,12h"
    "dhcp-range=set:untrusted,10.69.30.51,10.69.30.250,255.255.255.0,12h"
  ];

  staticDhcpHosts = ''
    dhcp-host=88:88:88:88:87:88,10.69.1.50,krabs
    dhcp-host=00:8A:76:E9:15:FD,10.69.10.20,squid
    dhcp-host=C0:74:AD:C9:5A:38,10.69.1.20,potty
    dhcp-host=34:98:B5:A4:06:1D,10.69.1.10,puff
    dhcp-host=BC:24:11:2F:E5:FB,10.69.10.50,nfs
    dhcp-host=BC:24:11:2D:75:58,10.69.10.10,pearl
    dhcp-host=BC:24:11:38:94:CA,10.69.20.10,karen
    dhcp-host=80:A5:89:C5:13:1A,10.69.30.180,printer
  '';

in
{
  imports = [
    inputs.nixos-hardware.nixosModules.raspberry-pi-4
  ];

  hardware.raspberry-pi.firmware = {
    enable = true;
    uboot.enable = true;
  };

  boot.loader.grub.enable = lib.mkForce false;
  boot.loader.systemd-boot.enable = lib.mkForce false;
  boot.loader.generic-extlinux-compatible.enable = lib.mkForce true;

  boot = {
    kernel.sysctl = {
      "net.ipv4.ip_forward" = 1;
      "net.ipv6.conf.all.forwarding" = 1;
    };
    kernelModules = [
      "sch_cake"
      "ifb"
    ];
  };

  time.timeZone = "America/Chicago";

  networking = {
    hostName = specialArgs.hostName;

    useNetworkd = true;
    useDHCP = false;
    useHostResolvConf = lib.mkForce false;

    interfaces = {
      eth0 = {
        useDHCP = false;
        ipv4.addresses = [
          {
            address = "192.168.1.2";
            prefixLength = 24;
          }
        ];
      };
      eth1 = {
        mtu = 1500;
      };
      management = {
        ipv4.addresses = [
          {
            address = "10.69.1.1";
            prefixLength = 24;
          }
        ];
      };
      dmz = {
        ipv4.addresses = [
          {
            address = "10.69.10.1";
            prefixLength = 24;
          }
        ];
      };
      trusted = {
        ipv4.addresses = [
          {
            address = "10.69.20.1";
            prefixLength = 24;
          }
        ];
      };
      untrusted = {
        ipv4.addresses = [
          {
            address = "10.69.30.1";
            prefixLength = 24;
          }
        ];
      };
    };

    defaultGateway = {
      address = "192.168.1.1";
      interface = "eth0";
    };

    vlans = {
      management = {
        id = 1;
        interface = "eth1";
      };
      dmz = {
        id = 10;
        interface = "eth1";
      };
      trusted = {
        id = 20;
        interface = "eth1";
      };
      untrusted = {
        id = 30;
        interface = "eth1";
      };
    };

    local.ipv6 = {
      enable = true;
      ulaPrefix = "fd78:f08f:ec0a::/48";
    };

    nat = {
      enable = true;
      externalInterface = "eth0";
    };

    firewall = {
      enable = true;
      checkReversePath = "loose";
      logReversePathDrops = true;
      trustedInterfaces = [
        "management"
        "trusted"
      ];
      allowPing = false;

      interfaces.eth0 = {
        allowedUDPPorts = [
          68
        ];
        allowPing = true;
      };

      extraInputRules = ''
        meta nfproto ipv4 udp dport 67 iifname { "dmz", "management", "trusted", "untrusted" } counter accept comment "Allow-DHCP-Server"
        meta nfproto ipv4 tcp udp dport { 53, 5353 } iifname { "dmz", "management", "trusted", "untrusted" } counter accept comment "Allow-DNS"
      '';

      extraForwardRules = ''
        meta nfproto ipv4 iifname "untrusted" oifname "eth0" counter accept
        meta nfproto ipv4 iifname "trusted" oifname "eth0" counter accept
        meta nfproto ipv4 iifname "dmz" oifname "eth0" counter accept
        meta nfproto ipv4 iifname "management" oifname "eth0" counter accept
        meta nfproto ipv4 iifname "trusted" oifname { "dmz", "management", "untrusted" } counter accept
        meta nfproto ipv4 iifname "untrusted" oifname "dmz" ip daddr 10.69.10.10 tcp dport 8096 counter accept comment "Allow-Jellyfin-untrusted"
        meta nfproto ipv4 iifname "dmz" ip saddr 10.69.10.10 ip daddr 10.69.20.10 tcp dport 22 counter accept comment "Allow-pearl-to-karen-ssh"
        meta nfproto ipv4 iifname "dmz" ip saddr 10.69.10.10 ip daddr 10.69.20.10 tcp dport 5900 counter accept comment "Allow-pearl-to-karen-vnc"
        meta nfproto ipv4 iifname "dmz" ip saddr 10.69.10.10 ip daddr 10.69.20.215 tcp dport 4713 counter accept comment "Allow-pearl-to-karen-audio"
        meta nfproto ipv4 iifname { "untrusted", "dmz" } oifname "eth0" ip daddr 192.168.0.0/16 counter reject comment "Deny-ISP-Zone"
      '';
    };
  };

  services = {
    resolved.enable = false;

    timesyncd.enable = true;
    # OpenWrt used pool.ntp.org variants; systemd-timesyncd uses NixOS defaults unless overridden
    # timesyncd.servers matches backup intent via factory defaults on router builds

    irqbalance.enable = true;

    https-dns-proxy = {
      enable = true;
      address = "127.0.0.1";
      port = 5053;
      provider.kind = "cloudflare";
      extraArgs = [ ];
    };

    dnsmasq = {
      enable = true;
      resolveLocalQueries = true;
      enableIPv6 = false;
      domains = [ "lan" ];
      settings = {
        domain-needed = true;
        localise-queries = true;
        rebind-protection = true;
        rebind-localhost = true;
        local = "/lan/";
        domain = "lan";
        expand-hosts = true;
        authoritative = true;
        read-ethers = true;
        edns-packet-max = 1232;
        no-resolv = true;
        server = [
          "/mask.icloud.com/"
          "/mask-h2.icloud.com/"
          "/use-application-dns.net/"
          "127.0.0.1#5053"
          "127.0.0.1#5054"
        ];
      };
      extraConfig =
        ''
          bind-interfaces
          interface=management
          interface=dmz
          interface=trusted
          interface=untrusted
        ''
        + (lib.concatStringsSep "\n" dhcpRanges)
        + "\n"
        + staticDhcpHosts;
    };

    avahi = {
      enable = true;
      allowInterfaces = [
        "trusted"
        "untrusted"
      ];
      publish = {
        addresses = true;
        hinfo = true;
        domain = true;
        workstation = false;
      };
      reflector = true;
      ipv4 = true;
      ipv6 = false;
    };

    openssh = {
      enable = true;
      openFirewall = false;
      listenAddresses = [
        {
          addr = "10.69.1.1";
          port = 22;
        }
      ];
      settings = {
        AllowUsers = [ specialArgs.username ];
        PasswordAuthentication = false;
        PermitRootLogin = "no";
      };
    };

    collectd = {
      enable = true;
      dataDir = "/var/lib/collectd";
      extraConfig = ''
        FQDNLookup false
        Interval 30
        LoadPlugin cpu
        LoadPlugin interface
        LoadPlugin load
        LoadPlugin memory
        <Plugin interface>
          Interface "eth0"
          Interface "management"
          Interface "dmz"
          Interface "trusted"
          Interface "untrusted"
          IgnoreSelected false
        </Plugin>
      '';
    };
  };

  systemd.services = {
    https-dns-proxy-google = {
      description = "DNS over HTTPS proxy (Google), OpenWrt backup port 5054";
      after = [ "network.target" ];
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "exec";
        DynamicUser = true;
        ProtectHome = "tmpfs";
        ExecStart = [
          ""
          "${lib.getExe pkgs.https-dns-proxy} -a 127.0.0.1 -p 5054 -l - -4 -b 8.8.8.8,8.8.4.4 -r https://dns.google/dns-query"
        ];
        Restart = "on-failure";
      };
    };

    sqm-cake-eth0 = {
      description = "CAKE SQM on WAN (eth0), matching OpenWrt piece_of_cake 200/200";
      after = [ "network.target" ];
      wantedBy = [ "multi-user.target" ];
      path = with pkgs; [
        iproute2
        kmod
      ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = pkgs.writeShellScript "sqm-cake-start" ''
          modprobe sch_cake
          modprobe ifb
          # piece_of_cake on WAN: 200/200 kbit/s, ethernet overhead 44
          tc qdisc replace dev eth0 root cake bandwidth 200mbit besteffort overhead 44 mpu 64
          ip link add name ifb-eth0 type ifb 2>/dev/null || true
          ip link set ifb-eth0 up
          tc qdisc replace dev eth0 handle ffff: ingress
          tc filter replace dev eth0 parent ffff: protocol all u32 match u32 0 0 action mirred egress redirect dev ifb-eth0
          tc qdisc replace dev ifb-eth0 root cake bandwidth 200mbit besteffort wash ingress overhead 44 mpu 64
        '';
        ExecStop = pkgs.writeShellScript "sqm-cake-stop" ''
          tc qdisc del dev eth0 root 2>/dev/null || true
          tc qdisc del dev eth0 ingress 2>/dev/null || true
          ip link del ifb-eth0 2>/dev/null || true
        '';
      };
    };

    plankton-eth1-ethtool = {
      description = "Restore eth1 autoneg/advertise from OpenWrt rc.local";
      after = [ "network.target" ];
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = pkgs.writeShellScript "plankton-eth1-ethtool" ''
          sleep 5
          ${lib.getExe pkgs.ethtool} -s eth1 autoneg on advertise 0x80000000002f
        '';
      };
    };
  };

  # OpenWrt wireless config defined radio0 only (no wifi-iface); Wi-Fi is on AP potty
  networking.wireless.enable = false;

  services.fwupd.enable = lib.mkForce false;

  programs.fish.enable = true;

  documentation.nixos.enable = false;
}