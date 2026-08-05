{
  lib,
  stdenvNoCC,
  deno,
  makeWrapper,
  mkDenoDeps,
}:
let
  defaultDeno = deno;
in
args@{
  pname,
  version,
  src,
  entrypoint,
  denoDepsHash ? lib.fakeHash,
  denoDeps ? null,
  deno ? defaultDeno,
  configFile ? "deno.json",
  lockFile ? "deno.lock",
  installFlags ? [ ],
  mainProgram ? pname,
  runFlags ? [ ],
  runtimeInputs ? [ ],
  nativeBuildInputs ? [ ],
  postPatch ? "",
  installPhase ? null,
  passthru ? { },
  ...
}:
let
  resolvedDenoDeps =
    if denoDeps != null then
      denoDeps
    else
      mkDenoDeps {
        inherit
          pname
          version
          src
          entrypoint
          deno
          configFile
          lockFile
          installFlags
          ;
        hash = denoDepsHash;
      };

  applicationPath = "$out/share/${pname}";

  addRunFlags = lib.concatMapStringsSep " " (flag: "--add-flags ${lib.escapeShellArg flag}") runFlags;

  runtimePath = lib.optionalString (runtimeInputs != [ ]) ''
    --prefix PATH : ${lib.makeBinPath runtimeInputs} \
  '';

  defaultInstallPhase = ''
    runHook preInstall

    mkdir -p "${applicationPath}" "$out/bin"
    cp -a ./. "${applicationPath}/"

    makeWrapper ${lib.getExe deno} "$out/bin/${mainProgram}" \
      --chdir "${applicationPath}" \
      ${runtimePath}      --add-flags run \
      --add-flags --cached-only \
      --add-flags --frozen \
      --add-flags "--config=${applicationPath}/${configFile}" \
      --add-flags "--lock=${applicationPath}/${lockFile}" \
      ${addRunFlags} \
      --add-flags "${applicationPath}/${entrypoint}"

    runHook postInstall
  '';

  derivationArgs = builtins.removeAttrs args [
    "denoDepsHash"
    "denoDeps"
    "deno"
    "configFile"
    "lockFile"
    "installFlags"
    "mainProgram"
    "runFlags"
    "runtimeInputs"
    "nativeBuildInputs"
    "postPatch"
    "installPhase"
    "passthru"
  ];
in
stdenvNoCC.mkDerivation (
  derivationArgs
  // {
    inherit pname version src;

    nativeBuildInputs = nativeBuildInputs ++ [ makeWrapper ];

    postPatch = ''
      mkdir -p vendor node_modules
      cp -a ${resolvedDenoDeps}/vendor/. vendor/
      cp -a ${resolvedDenoDeps}/node_modules/. node_modules/
      chmod -R u+w vendor node_modules
    ''
    + postPatch;

    buildPhase =
      args.buildPhase or ''
        runHook preBuild
        runHook postBuild
      '';

    installPhase = if installPhase == null then defaultInstallPhase else installPhase;

    passthru = passthru // {
      denoDeps = resolvedDenoDeps;
    };
  }
)
