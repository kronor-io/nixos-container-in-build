{
  description = "running a nixos container inside a nix build sandbox";
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/release-25.05";
  };
  outputs =
    { self
    , nixpkgs
    }:
    let
      supportedSystems = [ "x86_64-linux" ] ;
      mergeAttrs = x: y: x // y;

      foldr = op: nul: list:
        let
          len = builtins.length list;
          fold' = n:
            if n == len
            then nul
            else op (builtins.elemAt list n) (fold' (n + 1));
        in
        fold' 0;

      foldAttrs =
        op:
        nul:
        list_of_attrs:
        foldr
          (n: a:
          foldr
            (name: o:
            o // { ${name} = op n.${name} (a.${name} or nul); }
            )
            a
            (builtins.attrNames n)
          )
          { }
          list_of_attrs;
      eachSystem = f: foldAttrs mergeAttrs { }
        (map (s: builtins.mapAttrs (_: v: { ${s} = v; }) (f s)) supportedSystems);
    in
    eachSystem
      (system:
        let
          pkgs = import nixpkgs (
            {
              inherit system;
              overlays = [ ];
            }
          );
          machine =
            { config, pkgs, ... }:
            {
              system.stateVersion = "25.05";
              boot.isContainer = true;
              systemd.services.console-getty.enable = false;
              networking.dhcpcd.enable = false;

              services.httpd = {
                enable = true;
                adminAddr = "nixos@example.org";
              };

             networking.extraHosts =
               ''
                 127.0.0.1 uc.local
                 127.0.0.1 bankid.local
                 127.0.0.1 swish.local
                 127.0.0.1 mss.swish.local
                 127.0.0.1 uc.local
                 127.0.0.1 mock.local
                 127.0.0.1 finsharkauth.local
                 127.0.0.1 finsharkapi.local
                 127.0.0.1 boozt.finance.local
                 127.0.0.1 failure.fail
                 127.0.0.1 reepay.local
                 127.0.0.1 reepay.checkout.local
                 127.0.0.1 braintree.local
                 127.0.0.1 slack.local
                 127.0.0.1 paypal.local
                 127.0.0.1 valitor.local
                 127.0.0.1 clearhaus.local
                 127.0.0.1 enablebanking.local
                 127.0.0.1 przelewy24.local
                 127.0.0.1 api.nordeaopenbanking.local
                 127.0.0.1 mobilepay.local
               '';

              systemd.services.test = {
                wantedBy = [ "multi-user.target" ];
                after = [ "httpd.service" ];
                script = ''
                  source /.env
                  echo "Hello World" > $out/msg
                  ls -lR /dev > $out/dev
                  ${pkgs.curl}/bin/curl -sS --fail http://mobilepay.local > $out/page.html
                '';
                unitConfig = {
                  FailureAction = "exit-force";
                  FailureActionExitStatus = 42;
                  SuccessAction = "exit-force";
                };
              };
            };

          cfg = (
            import (nixpkgs + "/nixos/lib/eval-config.nix") {
              modules = [ machine ];
              system = "x86_64-linux";
            }
          );

          config = cfg.config;

          nixosInSandboxTest = pkgs.runCommand "test"
            {
              buildInputs = [ config.system.path ];
              requiredSystemFeatures = [ "uid-range" ];
              toplevel = config.system.build.toplevel;
            }
            ''
              root=$(pwd)/root
              mkdir -p $root $root/etc

              export > $root/.env

              # # Make /run a tmpfs to shut up a systemd warning.
              mount -t tmpfs none /run

              mount -t cgroup2 none /sys/fs/cgroup

              mkdir -p $out

              chmod +w /etc
              touch /etc/os-release
              echo a5ea3f98dedc0278b6f3cc8c37eeaeac > /etc/machine-id

              SYSTEMD_NSPAWN_UNIFIED_HIERARCHY=1 \
                ${config.systemd.package}/bin/systemd-nspawn \
                --keep-unit \
                -M ${config.networking.hostName} -D "$root" \
                --register=no \
                --resolv-conf=off \
                --bind-ro=/nix/store \
                --bind=$out \
                --bind=/proc:/run/host/proc \
                --bind=/sys:/run/host/sys \
                --private-network \
                $toplevel/init
            '';
        in
          {
            packages = {
              default = nixosInSandboxTest;
            };
          }
      );
}
