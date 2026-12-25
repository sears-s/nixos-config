{
  config,
  lib,
  pkgs,
  specialArgs,
  ...
}:
let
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
      "age1pq12fjvrwsccn6kyqztjdemfupexzfye56gjmyy0zw77urjkcgh6wqvrjlsyw7wk3zkkperz6zua34pfgr9jn4tg3l4xkm8nj9p7cffrns8n4hx3rnk59w06rpuq5r2vw3ftd3cs2m96zp9w2rh4qwt8eafze65wrlfm9wx9dnpghctc59fe7w2gc2lcygmajqtkppvmh6y007gfdp3pf8k8gdwnvfht9wghncmey9zyd50mc3fzrvypn86pkkrjcjlyvp6d9jg9mtjzq64cgll9g49yd0mccf5vsfzavwsj33mqzrf774vdpgcxk9qx7gf9gk85fleryld5q3kupqvxf2tzl6z5qt9npe26jtx9n2rz8uf3sf248tmhp8pp9244y4kct45k65ssw73zp28g6t7qyazy60szgr3vzyk0pkmtfc9vl528ja3rkk4kd5fgzk35wgyxcgtt838qhczw83qjvzhyj79ehvu0c0yz94cpxkfhgf4nfd2acx2yxpejlam89xu92jrgj6nc7nks5cec4auyeak62ux7wakns29ekw5xhxdj95auq0nfe5fh8cemsyhylh6vvm6wdtvycy5e5fgmes20xpnwmzsjfc867dj5qgvhm86qdvg5xlddsyz4c3r5deg0dqejyqypx9hrxn5vk9qaccp6k4hhj0p8g4raj72cnp2fn2tjzzufc570vtdcy8ms4u7m5z9udzyj0h93nd97mrd89f20cs9fgxscng0ds9uwr9tecazz433whqsdtgzsjxjznrj33rcpvrmzmfzd00qj5mz2p599vchwl6fm0j42m7ycp0ysegy7aefvntmydftqk6xg5lkjacqgfwtxdavnnqypw2kew0vw3u7gezm5k9ruccpjd8rjsew2zpeyjy4hkeeq3rr4ws5ryuvc9nmfu4ph8y6fluktc5tcnakeppk3ysu5aspesuykhqfsaxpzqd3xgrex8dnpkl5t0fhxyydxdccaa66fqxqnrvstdpu55863v9jjmxzqta5g5fupg3xhqrt7jcecy4l0hy2g6ngvmlkg8kmzxjs364n8u2hscfsts3wjy4y7fxrfqjqv6q5kn5xt9l3kmmg6jcljzqrehw84flep8ussv5exj3lz5t3yaauk3cjhqzjd2zq2f4t0jjxcxqcvajpxuhvjv950jew2v2x7k2rs0d54msvzmna5k5j4xuzkwp2gm9nkanr5xwtupragtyy8eusvs6zxhuq5y6zc7t3hvn6uyt5gl0mwckurz80sgjq7cngfdruw8lvrhnv9dpt0se9z97rfy5mxqa4h5pmszt6vevzlpt5wvd96s7gp49hzleewdg9hze5m4rq0m0c392zgneemvdwckc4v6j4u6dufgfl9dr46svwhc3l4vezg5vn4du2yhldzx0fjqe7k6p32lmrsk2ppgxww7sx36kxrrujqc8evf0stp39tdy8x4upa2csctsc2axuxfx5w3yejajpcd3ne8mkz8pwz24557ype3petnfmsl8q3vd08q4c3vux3gdld9vsgeupd4xw3p5kw2zgaz7ydftexcr8vee32kdt6symx2j9ex4naca52mg7tz88rqvjdkgltjdj56tpvje32p8kshzjj09zwudz8x9fpkqpvl2j6s5hpxd8jvafjlh3nj22eyj666a3r6prk829vyq4zcdrytpt4v95d5rmwj2kpu0ypcqlqjh4lzh8p6wyjca8d9nkwjmgveh3yp3wy9v3wf4x30fuwhzsenvq9gvsp7qk4udju3nhdz36p2l9jxm43f46gcmzg3ccvhq3ev2vfyfujlj96geqg60tlmh9dpwan2ndr90el755ttfl382sq554f5k7uvdpqaf6r8twa9em6z9487u5fe5wzam4c3p8xk0mm4jy8k62adgg0s2p24hr"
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
