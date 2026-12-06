# nix-apps

Shared build, CI and update config for a set of small container apps. Each
app keeps its own flake, which pulls this in, so a fix made here once reaches
all of them.

| Piece | What it gives an app |
|---|---|
| `inputs.nixpkgs` | The one nixpkgs every app builds with, so they run the same Bun, Python, glibc and OpenSSL, and their images share layers on the server |
| `lib.eachSystem` | Per-system outputs, with `pkgs.nixApps` added |
| `pkgs.nixApps.mkAppImage` | A distro-less OCI image: the app's closure, CA certs, tzdata, `/tmp`, volumes, and the commit as a label |
| `pkgs.nixApps.mkBunApp` | A Bun app with launchers and `passthru.tests` |
| `pkgs.nixApps.bunNodeModules` | `node_modules` straight from `bun.lock`'s hashes |
| `.github/workflows/app.yml` | Check, build and smoke-test on amd64 and arm64; on main, publish `:main`, deploy, scan |
| `default.json` | The Renovate preset: automerge non-major updates and lockfile maintenance |

## Using it from an app

`flake.nix`:

```nix
{
  inputs = {
    nix-apps.url = "github:tdanner/nix-apps";
    nixpkgs.follows = "nix-apps/nixpkgs";
  };

  outputs = { self, nixpkgs, nix-apps }:
    let eachSystem = nix-apps.lib.eachSystem; in
    {
      packages = eachSystem (pkgs:
        let app = pkgs.callPackage ./nix/myapp.nix { }; in
        { default = app; } // nixpkgs.lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
          image = pkgs.nixApps.mkAppImage {
            name = "myapp";                  # = the GitHub repo name
            inherit app;
            port = 8080;
            revision = pkgs.nixApps.revision self;
          };
        });
      checks = eachSystem (pkgs: { ... });
      devShells = eachSystem (pkgs: { ... });
    };
}
```

`.github/workflows/image.yml`:

```yaml
name: Image
on:
  push:
  workflow_dispatch:
jobs:
  image:
    uses: tdanner/nix-apps/.github/workflows/app.yml@main
    permissions: { contents: read, packages: write, id-token: write }
    with:
      deploy-url: https://deploy.example.com/hook
      deploy-audience: example-deploy
```

`scripts/smoke-image.sh` starts `$IMAGE` as `$CONTAINER` and checks that it
serves and reaches the network over TLS. The workflow checks the revision label
and prints the container's logs on failure.

`renovate.json`:

```json
{ "extends": ["github>tdanner/nix-apps"] }
```

## How updates flow

1. Sunday: Renovate refreshes nix-apps' `flake.lock` (nixpkgs) and merges it
   once `nix flake check` passes.
2. Monday: each app's lockfile maintenance picks up the new nix-apps (and with
   it nixpkgs) plus its own `bun.lock` or `uv.lock`. CI builds, tests and
   smoke-tests both platforms, Renovate merges, and the push to main deploys.

Changes to `app.yml` take effect on each app's next run, since apps call it at
`@main`. Changes to the Nix library reach an app when its `flake.lock` moves,
through a PR that runs the app's CI first.
