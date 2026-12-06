# node_modules for a package's production dependencies, read straight from
# bun.lock. Each package is fetched with the sha512 the lockfile already
# records, so there is no separate hash to keep in sync: whatever updates
# bun.lock (Renovate, `bun update`, by hand) updates the Nix build too.
#
# Covers npm registry packages and tarball URLs. Anything else fails at
# evaluation with the offending entry.
#
# With `dev = true` the tree also holds devDependencies, for lint and
# typecheck checks. It never ships.
#
#   pkgs.nixApps.bunNodeModules { lockFile = ./bun.lock; }
{ lib, stdenv, fetchurl, runCommand }:

{ lockFile, dev ? false }:

let
  inherit (lib) attrNames concatStringsSep elemAt filter hasPrefix head isList last length tail;

  # bun.lock is JSON with trailing commas.
  lock =
    let parts = builtins.split ",([[:space:]]*[]}])" (builtins.readFile lockFile);
    in builtins.fromJSON (concatStringsSep "" (map (p: if isList p then head p else p) parts));

  # "a/@s/b" -> [ "a" "@s/b" ]: a package's path under nested node_modules dirs.
  segments = key:
    let
      go = acc: parts:
        if parts == [ ] then acc
        else if hasPrefix "@" (head parts) then go (acc ++ [ "${head parts}/${elemAt parts 1}" ]) (tail (tail parts))
        else go (acc ++ [ (head parts) ]) (tail parts);
    in go [ ] (lib.splitString "/" key);
  keyOf = segs: concatStringsSep "/" segs;

  # Entries are [spec, registry, meta, integrity] for registry packages and
  # [spec, meta, integrity] for tarball URLs.
  entry = key:
    let
      v = lock.packages.${key};
      spec = elemAt v 0;
      at = lib.stringLength (head (builtins.match "(@?[^@]+)@.*" spec));
      name = builtins.substring 0 at spec;
      ref = builtins.substring (at + 1) (-1) spec;
      registry = length v == 4;
    in
    if registry && elemAt v 1 != "" then throw "bun.lock: ${key} uses a custom registry"
    else if !registry && !(hasPrefix "https://" ref) then throw "bun.lock: ${key} (${ref}) is not a registry package or tarball URL"
    else {
      inherit key;
      meta = elemAt v (if registry then 2 else 1);
      src = fetchurl {
        url = if registry
          then "https://registry.npmjs.org/${name}/-/${last (lib.splitString "/" name)}-${ref}.tgz"
          else ref;
        hash = elemAt v (if registry then 3 else 2);
      };
    };

  # Node's lookup: the dependency nested under the requiring package, else
  # under each ancestor in turn, else at the top.
  resolve = fromSegs: dep:
    let
      candidates = lib.genList (i: lib.take (length fromSegs - i) fromSegs ++ [ dep ]) (length fromSegs + 1);
      found = filter (segs: lock.packages ? ${keyOf segs}) candidates;
    in if found == [ ] then null else keyOf (head found);

  nodeOs = if stdenv.hostPlatform.isDarwin then "darwin" else "linux";
  nodeCpu = if stdenv.hostPlatform.isAarch64 then "arm64" else "x64";
  fits = meta: field: want: !(meta ? ${field}) || meta.${field} == want
    || (isList meta.${field} && lib.elem want meta.${field});

  # Everything reachable from the root's dependencies (and devDependencies,
  # with `dev`).
  # Optional dependencies count when bun locked them for this platform.
  depsOf = key:
    let
      e = entry key;
      m = e.meta;
      wanted = attrNames (m.dependencies or { })
        ++ attrNames (m.optionalDependencies or { })
        ++ filter (p: !(lib.elem p (m.optionalPeers or [ ]))) (attrNames (m.peerDependencies or { }));
    in filter (k: k != null && fits (entry k).meta "os" nodeOs && fits (entry k).meta "cpu" nodeCpu)
      (map (resolve (segments key)) wanted);

  closure = builtins.genericClosure {
    startSet = map (d: { key = d; }) (attrNames (lock.workspaces."".dependencies or { }
      // lib.optionalAttrs dev (lock.workspaces."".devDependencies or { })));
    operator = { key }: map (k: { key = k; }) (depsOf key);
  };

  packages = map ({ key }: entry key) closure;
in
runCommand (if dev then "node_modules-dev" else "node_modules") { } ''
  ${concatStringsSep "\n" (map (p: ''
    dir="$out/node_modules/${concatStringsSep "/node_modules/" (segments p.key)}"
    mkdir -p "$dir"
    tar -xzf ${p.src} --strip-components=1 --no-same-owner --no-same-permissions -C "$dir"
  '') packages)}
  chmod -R u+w,a+rX $out
''
