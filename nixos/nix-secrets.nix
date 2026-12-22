{
  config,
  lib,
  pkgs,
  specialArgs,
  ...
}:
let
  # Impermanent hosts keep identities and the deploy key under persistDir
  secretsDir =
    if (config.environment.persistence or { }) ? ${specialArgs.persistDir} then
      "${specialArgs.persistDir}/nix-secrets"
    else
      "/var/lib/nix-secrets";
in
{
  imports = [ specialArgs.inputs.nix-secrets.nixosModules.default ];

  security.nix-secrets = {
    enable = lib.mkDefault (config.security.nix-secrets.secrets != { });
    storage = specialArgs.inputs.secrets;
    storagePath = "/home/${specialArgs.username}/proj/nix-secrets";
    identityPaths = [ "${secretsDir}/identities.txt" ];
    defaultRecipients = [
      "age1pq1cggxq5p3c2ay25ez59nuy2wxr2neu7vyzydeqt2ykjpzczc09juk789gfk54wetq9w5tdpzxp8upru325ttun3k7wym97wwp8e6ju4gk9z02swplq7mp9rpgx7qntu9ydwrdxn90r97p7xtqxdnchgvk2e8s4sf4q5j4swale9c4gj7qhs04kcw5wqwa6at4g4w8t3accts5s0aljcttvlqskuf2ffrhwsgf029ymz5k9fp6c0yxj9c2nd3lsvkkk9w2v4vretqm6wnjppkh4z5spgau4zdydhzpkwct3ez9kjja23xu0ygnx89hfn9tdrq3kp9ajj3a5cqk36enj3dpx8gwkm7rkdv6rvuwcdv8kxcqycdz9vnkh09uee70dyd4t59rr9mdhxcaxy03n9zyqygsvfa2jg7useeq5zuu2z4f93u4ehpe26wavjnjgc558wd2jewxmzzzrr45k236cjyadv43sm9ruv64ellc0p3mga8np6gwrf45uru80dl6cux7w5d7z6uex6z4usq5fh8u82tsh3x2zge52428rj4v89290x8x6ac877yjfj9g0przt77l00anmplrc4jdlus8yhxrxvpydgsvqywfugvswkv690a98xzywtvesyfcjsq0a23guqpgqhsh0syg7y3w4pr8jw635c6ceq54zj0lg2stg5q8fyfs2076ekvyzrhh3q0f2pq0nhukj0r38jvtvqt28jgm0weecr52ndje9z9fc9jxkul89hzuvr5tjpvk9f4hgngqdqx50sz8ypnpyryg9e3cxexh9vnnl7vc5ag8d7reef8dcghmmnzx3fqh45uywyeeknxjpdnp7nqns2rse529a0h4k3zdwyd5q94n9gegdt9veqtus58zvemqlxw7sdwz4cqg33tkcmc3sr85kuxqfj203rjm0ymnchmkyqnrajas5698y7wzrpvxykkk2exh5ppl93rj7uyh9uvhc629jk2hu5uzm57q00eqxwwxzf8fyxkr0g2f6adt9mgrzdug2c722ahnevau7wju8hrurl09ey8yzjfa7srkcq3z0d7g05tn37fd55zqsafkvuv86ayjade9jjksn9hp2p7adwckegfjhcafh3c4dwysw8pp5usdplgffxrqftzawdr0sx8glqa6lmzkzhavkkhe307jgx8hkcm5fgxq3hh3v2wrgd7wvz5jr5fpz862p2dhr9xnjdk65aayhjz6sxfs2vfqkkwwj46gzsaw6zme33p6pq68jhrxfv5xhz2v29quwj5q0a5yn5yg26vwxxg6tgstwnzg0vx6vekmxstlvc0s9xz324urcpgm4g4xgde2ycs0yp20ft9gw326scm4w58drvwqsety4uzq0n425uvzfdppufzmdfppqev8wmu8fdhsc6lp9vlrdxa3xyrp4unys3vt0gaqjya82fns42q87d0vkxzwzee2rv9ztgdz7dpncl7zr4rtg6jmmj4p3amxyjgc6thxffhwcqldnw4ahyeqpyct6m9uphsuz9vrx790pu64ypygxkl68kumqxq0qxmfl2z0jnrk42v5ytn9xjudzw29jqaestgjw9r94csjw2qgk99rgskp4j5ejwzx35k45l908gja37j8uex8ukkfvu2yc2dv7nylpcfrqpnjvgfc54gygvzezze2paj73v2qlr75wrskwd8y3dde79v4njc484a3eqktgdz85vwxqsrj5h9hjqxzw4flk02hstpu84shk8my0tqewp04dn365xcyqymq567guaa9crqw3z655g6laqpzvtsx7x3p9p8m9s4c55j3hfj2dkkjexhkue4qs4670mgqazkjkp2qf4kf5az87w8m0cd7qu2zv76wfp5jc7h96k2l0067dlwufae8r0qq3w8c58wdq6c4589r0cxwhtp8"
    ];
    secrets.google-geolocation-key = lib.mkIf config.services.geoclue2.enable { };
    templates."90-google" = lib.mkIf config.services.geoclue2.enable {
      # Full Google URL, so the main file can stay on the BeaconDB default
      content = ''
        [wifi]
        url=https://www.googleapis.com/geolocation/v1/geolocate?key=${config.security.nix-secrets.secrets.google-geolocation-key}
      '';
      path = "/etc/geoclue/conf.d/90-google.conf";
      # Group-readable by geoclue, not world-readable
      mode = "0440";
      group = "geoclue";
      isSymlink = true;
      restartUnits = [ "geoclue.service" ];
    };
  };

  # nix-secrets looks up this name when applying the template group
  users.groups.geoclue = lib.mkIf config.services.geoclue2.enable { };

  programs.ssh = lib.mkIf config.system.autoUpgrade.enable {
    # Root fetches the private secrets flake input during auto-upgrade
    extraConfig = ''
      Match localuser root host github.com
        IdentityFile ${secretsDir}/deploy_key
        IdentitiesOnly yes
    '';
    knownHosts."github.com".publicKey =
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl";
  };
}
