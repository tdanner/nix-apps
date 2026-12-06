{
  description = "Shared Nix build pieces for tdanner's container apps";

  # The one nixpkgs every app builds with: apps declare
  # `inputs.nixpkgs.follows = "nix-apps/nixpkgs"`, so they share Bun, Python,
  # glibc and OpenSSL, and the image layers holding them are identical across
  # apps (pulled and stored once on the server).
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { self, nixpkgs }:
    let
      lib = nixpkgs.lib;
      systems = [ "aarch64-darwin" "aarch64-linux" "x86_64-linux" ];
      overlay = final: _prev: { nixApps = final.callPackage ./lib { }; };
    in
    {
      overlays.default = overlay;

      lib = {
        inherit systems;
        # `eachSystem (pkgs: ...)`: an attrset per system, with `pkgs.nixApps`
        # (see lib/default.nix) added to nixpkgs.
        eachSystem = f: lib.genAttrs systems (system: f (nixpkgs.legacyPackages.${system}.extend overlay));
      };

      # Evaluates and builds the helpers on something small. The apps' own CI
      # covers the rest when Renovate bumps nix-apps in their flake.lock.
      checks = self.lib.eachSystem (pkgs: lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
        image = pkgs.nixApps.mkAppImage {
          name = "hello";
          app = pkgs.hello;
          port = 8080;
          volumes = [ "/data" ];
          revision = pkgs.nixApps.revision self;
        };
      });

      formatter = self.lib.eachSystem (pkgs: pkgs.nixpkgs-fmt);
    };
}
