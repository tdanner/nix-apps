# What an app's flake gets as `pkgs.nixApps`.
{ callPackage }:

{
  # node_modules from bun.lock, with the hashes bun already recorded.
  bunNodeModules = callPackage ./bun-node-modules.nix { };

  # A Bun app: sources, node_modules, launchers, and `passthru.tests`.
  mkBunApp = callPackage ./mk-bun-app.nix { };

  # A distro-less OCI image around an app.
  mkAppImage = callPackage ./mk-app-image.nix { };

  # The commit a flake was built from, for labels and build info.
  revision = flake: flake.rev or flake.dirtyRev or "unknown";
}
