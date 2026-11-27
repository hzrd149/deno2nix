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
{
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
  buildPhase ? null,
  installPhase ? null,
  passthru ? { },
  meta ? { },
  # Everything else is forwarded to mkDerivation verbatim.
  ...
}@args:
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

  # Use the output placeholder rather than "$out" so the path survives
  # lib.escapeShellArgs below, which would otherwise stop the shell expanding it.
  applicationPath = "${builtins.placeholder "out"}/share/${pname}";

  denoFlags = [
    "run"
    "--cached-only"
    "--frozen"
    "--vendor"
    "--node-modules-dir=manual"
    "--config=${applicationPath}/${configFile}"
    "--lock=${applicationPath}/${lockFile}"
  ]
  ++ runFlags
  ++ [ "${applicationPath}/${entrypoint}" ];

  wrapperArgs =
    lib.optionals (runtimeInputs != [ ]) [
      "--prefix"
      "PATH"
      ":"
      (lib.makeBinPath runtimeInputs)
    ]
    ++ lib.concatMap (flag: [
      "--add-flags"
      flag
    ]) denoFlags;

  defaultInstallPhase = ''
    runHook preInstall

    mkdir -p "${applicationPath}" "$out/bin"
    cp -a ./. "${applicationPath}/"

    makeWrapper ${lib.getExe deno} "$out/bin/${mainProgram}" \
      ${lib.escapeShellArgs wrapperArgs}

    runHook postInstall
  '';

  # Arguments this builder handles itself; anything else falls through to
  # mkDerivation untouched. Must list every formal above except pname, version,
  # and src, which are re-applied via "inherit" below. Adding a formal without
  # adding it here leaks it into the build environment.
  consumedArgs = [
    "entrypoint"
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
    "buildPhase"
    "installPhase"
    "passthru"
    "meta"
  ];
in
stdenvNoCC.mkDerivation (
  builtins.removeAttrs args consumedArgs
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
      if buildPhase != null then
        buildPhase
      else
        ''
          runHook preBuild
          runHook postBuild
        '';

    installPhase = if installPhase == null then defaultInstallPhase else installPhase;

    passthru = passthru // {
      denoDeps = resolvedDenoDeps;
    };

    meta = {
      inherit mainProgram;
    }
    // meta;
  }
)
