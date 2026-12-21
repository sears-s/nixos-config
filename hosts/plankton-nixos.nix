{
  lib,
  pkgs,
  specialArgs,
  ...
}:
let
  # VLAN trunks on the USB NIC, in backup zone order
  lanIfaces = [
    "management"
    "dmz"
    "trusted"
    "untrusted"
  ];

  nftSet = lib.concatMapStringsSep ", " (name: ''"${name}"'') lanIfaces;

  # Cloudflare :5053 and Google :5054, same ports and resolvers as the backup
  doh = port: bootstrap: url: {
    description = "DNS to DNS over HTTPS";
    after = [ "network.target" ];
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      Type = "exec";
      DynamicUser = true;
      ProtectHome = "tmpfs";
      Restart = "on-failure";
      ExecStart = lib.concatStringsSep " " [
        (lib.getExe pkgs.https-dns-proxy)
        "-a"
        "127.0.0.1"
        "-p"
        (toString port)
        "-l"
        "-"
        "-b"
        bootstrap
        "-r"
        url
        # IPv6 is off, and the proxy gives up when AAAA lookup fails
        "-4"
      ];
    };
  };

  sqmStart = pkgs.writeShellScript "sqm-cake-eth0" ''
    set -euo pipefail
    tc=${lib.getExe' pkgs.iproute2 "tc"}
    ip=${lib.getExe' pkgs.iproute2 "ip"}
    modprobe=${lib.getExe' pkgs.kmod "modprobe"}
    $modprobe sch_cake
    $modprobe sch_ingress
    $modprobe ifb
    $modprobe act_mirred
    $ip link add ifb4eth0 type ifb 2>/dev/null || true
    $ip link set ifb4eth0 up
    # 200000 kbit/s from the backup, piece_of_cake besteffort nat
    $tc qdisc replace dev eth0 root cake bandwidth 200mbit overhead 44 besteffort nat
    $tc qdisc del dev eth0 handle ffff: ingress 2>/dev/null || true
    $tc qdisc add dev eth0 handle ffff: ingress
    $tc filter add dev eth0 parent ffff: protocol all prio 10 u32 match u32 0 0 flowid 1:1 action mirred egress redirect dev ifb4eth0
    # Ingress squashes DSCP; that is sqm's default when wash is on
    $tc qdisc replace dev ifb4eth0 root cake bandwidth 200mbit overhead 44 besteffort nat wash
  '';

  sqmStop = pkgs.writeShellScript "sqm-cake-eth0-stop" ''
    tc=${lib.getExe' pkgs.iproute2 "tc"}
    ip=${lib.getExe' pkgs.iproute2 "ip"}
    $tc qdisc del dev eth0 root 2>/dev/null || true
    $tc qdisc del dev eth0 handle ffff: ingress 2>/dev/null || true
    $tc qdisc del dev ifb4eth0 root 2>/dev/null || true
    $ip link del ifb4eth0 2>/dev/null || true
  '';

  # OpenWrt packet_steering spreads each physical NIC across the CPUs
  packetSteering = pkgs.writeShellScript "packet-steering" ''
    n=$(${lib.getExe' pkgs.coreutils "nproc"})
    mask=$(printf '%x' $(( (1 << n) - 1 )))
    for iface in eth0 eth1; do
      [ -d "/sys/class/net/$iface/queues" ] || continue
      for q in /sys/class/net/$iface/queues/rx-*; do
        [ -e "$q/rps_cpus" ] && echo "$mask" > "$q/rps_cpus"
      done
      for q in /sys/class/net/$iface/queues/tx-*; do
        [ -e "$q/xps_cpus" ] && echo "$mask" > "$q/xps_cpus"
      done
    done
  '';
in
{
  imports = [
    specialArgs.inputs.nixos-hardware.nixosModules.raspberry-pi-4
    specialArgs.inputs.disko-plankton.nixosModules.disko
  ];

  # Toplevel eval fails until the USB SSD by-id path replaces the placeholder
  assertions = [
    {
      assertion =
        lib.hasPrefix "/dev/disk/by-id/" specialArgs.disk.device
        && !lib.hasInfix "REPLACE" specialArgs.disk.device;
      message = "Set plankton disk.device in flake.nix to the USB SSD /dev/disk/by-id path from ls -l /dev/disk/by-id/";
    }
  ];

  boot = {
    loader = {
      systemd-boot.enable = lib.mkForce false;
      efi.canTouchEfiVariables = lib.mkForce false;
      grub.enable = lib.mkForce false;
      # Pi firmware loads U-Boot, which reads extlinux on the ext4 root
      generic-extlinux-compatible.enable = lib.mkForce true;
    };

    # Root is a USB SSD, so storage has to be available before mount
    initrd.availableKernelModules = [
      "uas"
      "sd_mod"
      "xhci_pci"
      "xhci_hcd"
      "ext4"
      # Second NIC is USB; loaded if that chipset is present
      "r8152"
      "cdc_ether"
      "ax88179_178a"
    ];

    kernelModules = [
      "sch_cake"
      "sch_ingress"
      "ifb"
      "act_mirred"
    ];

    # OpenWrt synflood_protect also turns syncookies on
    kernel.sysctl."net.ipv4.tcp_syncookies" = 1;
  };

  # Activation copies firmware and U-Boot onto the FAT partition
  hardware.raspberry-pi.firmware = {
    enable = true;
    uboot.enable = true;
  };

  disko.devices.disk.main = {
    type = "disk";
    device = specialArgs.disk.device;
    content = {
      type = "gpt";
      partitions = {
        firmware = {
          name = "FIRMWARE";
          size = "512M";
          type = "EF00";
          content = {
            type = "filesystem";
            format = "vfat";
            mountpoint = "/boot/firmware";
            mountOptions = [ "umask=0077" ];
          };
        };
        root = {
          name = "NIXOS";
          size = "100%";
          content = {
            type = "filesystem";
            format = "ext4";
            mountpoint = "/";
          };
        };
      };
    };
  };

  networking = {
    useDHCP = false;
    # Kernel names follow the backup: onboard WAN, USB trunk
    usePredictableInterfaceNames = false;
    # No VLAN has IPv6 and wan6 is unset, so the ULA prefix is unused
    enableIPv6 = false;

    firewall = {
      allowPing = false;
      # OpenWrt zone input and forward default to REJECT
      rejectPackets = true;
      filterForward = true;
      # nat's LAN to WAN accept is default priority, so these rules have to be earlier
      extraForwardRules = lib.mkMerge [
        (lib.mkBefore ''
          meta nfproto ipv4 iifname { "untrusted", "dmz" } oifname "eth0" ip daddr 192.168.0.0/16 counter reject comment "Deny-ISP-Zone"
          meta nfproto ipv4 iifname { ${nftSet} } meta l4proto { tcp, udp } th dport 853 counter reject comment "force_dns-853"
          iifname "management" oifname "eth0" accept comment "management to wan"
          iifname "dmz" oifname "eth0" accept comment "dmz to wan"
          iifname "trusted" oifname "eth0" accept comment "trusted to wan"
          iifname "untrusted" oifname "eth0" accept comment "untrusted to wan"
          iifname "trusted" oifname "dmz" accept comment "trusted to dmz"
          iifname "trusted" oifname "management" accept comment "trusted to management"
          iifname "trusted" oifname "untrusted" accept comment "trusted to untrusted"
          iifname "untrusted" oifname "dmz" ip daddr 10.69.10.10 tcp dport 8096 accept comment "Allow-Jellyfin-untrusted"
          iifname "dmz" oifname "trusted" ip saddr 10.69.10.10 ip daddr 10.69.20.10 tcp dport 22 accept comment "Allow-pearl-to-karen-ssh"
          iifname "dmz" oifname "trusted" ip saddr 10.69.10.10 ip daddr 10.69.20.10 tcp dport 5900 accept comment "Allow-pearl-to-karen-vnc"
          iifname "dmz" oifname "trusted" ip saddr 10.69.10.10 ip daddr 10.69.20.215 tcp dport 4713 accept comment "Allow-pearl-to-karen-audio"
        '')
        # After nat's accept, so that accept still matches and everything else is rejected
        (lib.mkAfter ''
          counter reject comment "zone forward reject"
        '')
      ];
      # Disabled in the backup: WAN DNAT krabs HTTPS 443 and SSH 69 to 10.69.10.10
      extraInputRules = ''
        tcp flags syn meter plankton-synflood size 65535 { ip saddr timeout 1m limit rate over 25/second burst 50 packets } counter reject comment "synflood"
        iifname != "management" tcp dport 22 counter reject comment "ssh only on management"
        iifname "eth0" icmp type echo-request counter accept comment "Allow-Ping"
        iifname "eth0" udp dport 68 counter accept comment "Allow-DHCP-Renew"
        iifname "eth0" meta nfproto ipv4 ip protocol igmp counter accept comment "Allow-IGMP"
        iifname { "dmz", "untrusted" } udp dport 67 counter accept comment "Allow-DHCP-Server"
        iifname { "dmz", "untrusted" } meta nfproto ipv4 meta l4proto { tcp, udp } th dport { 53, 5353 } counter accept comment "Allow-DNS"
        iifname { "management", "trusted" } accept comment "zone input"
      '';
    };

    nat = {
      enable = true;
      externalInterface = "eth0";
      # Masquerade only these ifaces out eth0, not traffic between VLANs
      internalInterfaces = lanIfaces;
    };

    nftables = {
      enable = true;
      tables = {
        # Client DNS goes to local dnsmasq; 853 is rejected above, not redirected
        plankton-force-dns = {
          family = "ip";
          content = ''
            chain prerouting {
              type nat hook prerouting priority dstnat - 1; policy accept;
              iifname { ${nftSet} } meta l4proto { tcp, udp } th dport 53 redirect to :53 comment "force_dns"
            }
          '';
        };
        # OpenWrt WAN mtu_fix clamps forwarded TCP MSS to path MTU
        plankton-mtu = {
          family = "ip";
          content = ''
            chain forward {
              type filter hook forward priority mangle; policy accept;
              iifname "eth0" tcp flags syn tcp option maxseg size set rt mtu comment "mtu_fix"
              oifname "eth0" tcp flags syn tcp option maxseg size set rt mtu comment "mtu_fix"
            }
          '';
        };
      };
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

    interfaces = {
      eth0.ipv4.addresses = [
        {
          address = "192.168.1.2";
          prefixLength = 24;
        }
      ];
      management.ipv4.addresses = [
        {
          address = "10.69.1.1";
          prefixLength = 24;
        }
      ];
      dmz.ipv4.addresses = [
        {
          address = "10.69.10.1";
          prefixLength = 24;
        }
      ];
      trusted.ipv4.addresses = [
        {
          address = "10.69.20.1";
          prefixLength = 24;
        }
      ];
      untrusted.ipv4.addresses = [
        {
          address = "10.69.30.1";
          prefixLength = 24;
        }
      ];
    };

    defaultGateway = {
      address = "192.168.1.1";
      interface = "eth0";
    };

    # Same pool as the backup's timeserver list
    timeServers = [
      "0.openwrt.pool.ntp.org"
      "1.openwrt.pool.ntp.org"
      "2.openwrt.pool.ntp.org"
      "3.openwrt.pool.ntp.org"
    ];

    # Router name on each VLAN, plus dns '1' names, so they resolve before a lease
    # krabs and squid stay lease-only, and the WAN address is left out
    extraHosts = ''
      10.69.1.1 plankton
      10.69.10.1 plankton
      10.69.20.1 plankton
      10.69.30.1 plankton
      10.69.1.20 potty.lan potty
      10.69.1.10 puff.lan puff
      10.69.10.50 nfs.lan nfs
      10.69.10.10 pearl.lan pearl
      10.69.20.10 karen.lan karen
      10.69.30.180 printer.lan printer
    '';
  };

  services = {
    # Onboard genet is WAN eth0 and the USB NIC is the VLAN trunk eth1
    udev.extraRules = ''
      SUBSYSTEM=="net", ACTION=="add", DRIVERS=="bcmgenet", NAME="eth0"
      SUBSYSTEM=="net", ACTION=="add", SUBSYSTEMS=="usb", NAME="eth1"
    '';

    openssh = {
      # Dropbear was bound to management, not every interface
      openFirewall = false;
      listenAddresses = [
        {
          addr = "10.69.1.1";
          port = 22;
        }
      ];
    };

    dnsmasq = {
      enable = true;
      settings = {
        # bind-interfaces exits if a VLAN does not exist yet
        bind-dynamic = true;
        # NixOS resolves through 127.0.0.1, and lo stays off lanIfaces so it is not NATed or redirected
        interface = lanIfaces ++ [ "lo" ];
        domain-needed = true;
        localise-queries = true;
        stop-dns-rebind = true;
        rebind-localhost-ok = true;
        local = "/lan/";
        domain = "lan";
        expand-hosts = true;
        dhcp-authoritative = true;
        read-ethers = true;
        local-service = true;
        no-resolv = true;
        edns-packet-max = 1232;
        # Canary names from the backup so clients stay on this resolver
        server = [
          "/mask.icloud.com/"
          "/mask-h2.icloud.com/"
          "/use-application-dns.net/"
          "127.0.0.1#5053"
          "127.0.0.1#5054"
        ];
        # Bare zone tag and .51-.250; the module adds the dhcp-range key
        dhcp-range = [
          "management,10.69.1.51,10.69.1.250,255.255.255.0,12h"
          "dmz,10.69.10.51,10.69.10.250,255.255.255.0,12h"
          "trusted,10.69.20.51,10.69.20.250,255.255.255.0,12h"
          "untrusted,10.69.30.51,10.69.30.250,255.255.255.0,12h"
        ];
        # Every backup name is on the lease; dns '1' is extraHosts, not this list
        dhcp-host = [
          "88:88:88:88:87:88,10.69.1.50,krabs"
          "00:8A:76:E9:15:FD,10.69.10.20,squid"
          "C0:74:AD:C9:5A:38,10.69.1.20,potty"
          "34:98:B5:A4:06:1D,10.69.1.10,puff"
          "BC:24:11:2F:E5:FB,10.69.10.50,nfs"
          "BC:24:11:2D:75:58,10.69.10.10,pearl"
          "BC:24:11:38:94:CA,10.69.20.10,karen"
          "80:A5:89:C5:13:1A,10.69.30.180,printer"
        ];
      };
    };

    # Reflect mDNS between trusted and untrusted only
    avahi = {
      enable = true;
      openFirewall = false;
      settings = {
        server = {
          use-ipv4 = true;
          use-ipv6 = false;
          check-response-ttl = false;
          use-iff-running = false;
          allow-interfaces = [
            "untrusted"
            "trusted"
          ];
        };
        publish = {
          disable-publishing = false;
          publish-addresses = true;
          publish-hinfo = true;
          publish-workstation = false;
          publish-domain = true;
        };
        reflector = {
          enable-reflector = true;
          reflect-ipv = false;
        };
      };
    };

    irqbalance.enable = true;
  };

  systemd.services = {
    https-dns-proxy-cloudflare = doh 5053 "1.1.1.1,1.0.0.1" "https://cloudflare-dns.com/dns-query";
    https-dns-proxy-google = doh 5054 "8.8.8.8,8.8.4.4" "https://dns.google/dns-query";

    dnsmasq = {
      # After alone does not pull network-online in, so the VLANs may not exist yet
      after = [
        "network-online.target"
        "https-dns-proxy-cloudflare.service"
        "https-dns-proxy-google.service"
      ];
      wants = [
        "network-online.target"
        "https-dns-proxy-cloudflare.service"
        "https-dns-proxy-google.service"
      ];
    };

    # Backup shapes eth0, despite the queue section being named eth1
    sqm-cake-eth0 = {
      description = "CAKE shaper on WAN";
      after = [
        "network-online.target"
        "sys-subsystem-net-devices-eth0.device"
      ];
      wants = [ "network-online.target" ];
      bindsTo = [ "sys-subsystem-net-devices-eth0.device" ];
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = sqmStart;
        ExecStop = sqmStop;
      };
    };

    # rc.local waited for the USB PHY, then limited advertisement to 2.5G and below
    ethtool-eth1 = {
      description = "Advertise eth1 link modes";
      after = [ "sys-subsystem-net-devices-eth1.device" ];
      bindsTo = [ "sys-subsystem-net-devices-eth1.device" ];
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStartPre = "${lib.getExe' pkgs.coreutils "sleep"} 5";
        ExecStart = "${lib.getExe pkgs.ethtool} -s eth1 autoneg on advertise 0x80000000002f";
      };
    };

    packet-steering = {
      description = "Spread NIC queues across CPUs";
      after = [
        "network-online.target"
        "sys-subsystem-net-devices-eth0.device"
        "sys-subsystem-net-devices-eth1.device"
      ];
      wants = [ "network-online.target" ];
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = packetSteering;
      };
    };
  };

  # Locked password cannot be changed while mutableUsers is false
  security.sudo.wheelNeedsPassword = false;

  users.users.${specialArgs.username} = {
    hashedPassword = lib.mkForce "!";
    hashedPasswordFile = lib.mkForce null;
  };

  # Backup zonename was America/Chicago
  time.timeZone = "America/Los_Angeles";

  environment.systemPackages = [ pkgs.ethtool ];
}
