{
  lib,
  stdenvNoCC,
  deno,
  jq,
}:
let
  defaultDeno = deno;
in
{
  pname,
  version ? "0",
  src,
  entrypoint,
  hash ? lib.fakeHash,
  deno ? defaultDeno,
  configFile ? "deno.json",
  lockFile ? "deno.lock",
  installFlags ? [ ],
}:
stdenvNoCC.mkDerivation {
  pname = "${pname}-deno-deps";
  inherit version src;

  nativeBuildInputs = [
    deno
    jq
  ];

  buildPhase = ''
    runHook preBuild

    export DENO_DIR="$TMPDIR/deno-dir"
    deno install \
      --frozen \
      --config ${lib.escapeShellArg configFile} \
      --lock ${lib.escapeShellArg lockFile} \
      --vendor \
      --node-modules-dir=auto \
      ${lib.escapeShellArgs installFlags} \
      --entrypoint ${lib.escapeShellArg entrypoint}

    bash ${./normalize-jsr-metadata.sh} vendor

    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall

    mkdir -p "$out/vendor" "$out/node_modules"
    if [ -d vendor ]; then
      cp -a vendor/. "$out/vendor/"
    fi
    if [ -d node_modules ]; then
      cp -a node_modules/. "$out/node_modules/"
    fi

    runHook postInstall
  '';

  # This is a fixed-output dependency cache: fixups would mutate downloaded
  # files and can embed nixpkgs-dependent store paths (for example when
  # patchShebangs rewrites executable npm scripts).
  dontFixup = true;

  outputHashMode = "recursive";
  outputHash = hash;
}
