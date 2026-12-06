# A Bun app: its sources, production node_modules, and launchers that run them
# with nixpkgs' Bun (the same one the dev shell uses). Launchers run from any
# directory, so the app must resolve its own files from `import.meta.dir`.
#
# Other attributes (postPatch, ...) go to mkDerivation.
{ lib, stdenvNoCC, bun, makeBinaryWrapper, bash, bashNonInteractive }:

{ pname
, version
  # The files that ship, e.g. from lib.fileset.toSource.
, src
  # From pkgs.nixApps.bunNodeModules.
, nodeModules
  # { <launcher name> = "<entry point, relative to the source root>"; }
, bins
  # Passed to bun before the entry point, e.g. JSX settings that tsconfig.json
  # would supply if bun ran from the source root.
, bunFlags ? ""
  # Sources plus tests. Given, passthru.tests runs `bun test` in it against the
  # production node_modules, with no network.
, testSrc ? null
, ...
}@args:

let
  rest = removeAttrs args [ "nodeModules" "bins" "bunFlags" "testSrc" "passthru" "meta" "nativeBuildInputs" "disallowedRequisites" ];
  appDir = "$out/lib/${pname}";
in
stdenvNoCC.mkDerivation (rest // {
  nativeBuildInputs = [ makeBinaryWrapper ] ++ args.nativeBuildInputs or [ ];

  # The images have no shell, and nothing should need one. Fixup patches the
  # shebang of any script in the source to bash, so a stray one fails here.
  disallowedRequisites = [ bash bashNonInteractive ] ++ args.disallowedRequisites or [ ];

  installPhase = ''
    runHook preInstall
    mkdir -p ${appDir}
    cp -r . ${appDir}
    ln -s ${nodeModules}/node_modules ${appDir}/node_modules
    ${lib.concatStrings (lib.mapAttrsToList (bin: entry: ''
      makeWrapper ${lib.getExe bun} $out/bin/${bin} \
        --set-default NODE_ENV production \
        --add-flags "${bunFlags} ${appDir}/${entry}"
    '') bins)}
    runHook postInstall
  '';

  passthru = { inherit nodeModules; }
    // lib.optionalAttrs (testSrc != null) {
      tests = stdenvNoCC.mkDerivation {
        name = "${pname}-tests";
        src = testSrc;
        nativeBuildInputs = [ bun ];
        buildPhase = ''
          export HOME=$TMPDIR
          ln -s ${nodeModules}/node_modules node_modules
          bun test
        '';
        installPhase = "touch $out";
      };
    }
    // args.passthru or { };

  meta = {
    mainProgram = pname;
    platforms = bun.meta.platforms;
  } // args.meta or { };
})
