# OCI image holding only an app's runtime closure plus CA certs and tzdata. No
# distro, no shell, no package manager.
#
# The image is reproducible: rebuilding the same inputs gives the same digest,
# so a rebuild with nothing new is a no-op for watchtower. Each store path gets
# its own layer, so apps on the same nixpkgs share their runtime layers.
{ lib, dockerTools, cacert, tzdata }:

{
  # Image and repository name.
  name
, app
  # Defaults to the app's main program.
, cmd ? [ (lib.getExe app) ]
, port
  # Directories created empty in the image and declared as volumes.
, volumes ? [ ]
  # Extra "NAME=value" strings.
, env ? [ ]
  # Packages whose bin/ goes on PATH after the app's, for `docker exec`.
, path ? [ ]
  # `pkgs.nixApps.revision self`; CI checks the label against the commit.
, revision
, source ? "https://github.com/tdanner/${name}"
}:

dockerTools.streamLayeredImage {
  inherit name;
  tag = "latest";
  contents = [ cacert tzdata ];
  extraCommands = lib.concatStringsSep " && "
    ([ "mkdir -m 1777 tmp" ] ++ map (v: "mkdir -p .${v}") volumes);
  config = {
    Cmd = cmd;
    ExposedPorts."${toString port}/tcp" = { };
    Volumes = lib.genAttrs volumes (_: { });
    Env = [
      "PATH=${lib.makeBinPath ([ app ] ++ path)}"
      "SSL_CERT_FILE=${cacert}/etc/ssl/certs/ca-bundle.crt"
      # The app's compose service sets TZ; glibc and the runtimes find it here.
      "TZDIR=${tzdata}/share/zoneinfo"
    ] ++ env;
    # So `docker inspect` on the server says which commit is running.
    Labels = {
      "org.opencontainers.image.revision" = revision;
      "org.opencontainers.image.source" = source;
      "org.opencontainers.image.title" = name;
    };
  };
}
