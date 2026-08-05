{
  lib,
  stdenvNoCC,
  deno,
}:
let
  defaultDeno = deno;
in
{
  pname,
  version ? "0",
  src,
  entrypoint,
  bundleName ? "bundle.js",
  hash ? lib.fakeHash,
  deno ? defaultDeno,
  configFile ? "deno.json",
  lockFile ? "deno.lock",
  bundleFlags ? [ ],
}:
assert lib.assertMsg (
  bundleName != ""
  && !lib.hasPrefix "/" bundleName
  && bundleName != ".."
  && !lib.hasPrefix "../" bundleName
  && !lib.hasInfix "/../" bundleName
) "buildDenoBundle: bundleName must be a relative path inside the output";
stdenvNoCC.mkDerivation {
  pname = "${pname}-deno-bundle";
  inherit version src;

  nativeBuildInputs = [ deno ];

  buildPhase = ''
    runHook preBuild

    export DENO_DIR="$TMPDIR/deno-dir"
    bundle="$out/${bundleName}"
    mkdir -p "$(dirname "$bundle")"

    deno bundle \
      --frozen \
      --config ${lib.escapeShellArg configFile} \
      --lock ${lib.escapeShellArg lockFile} \
      ${lib.escapeShellArgs bundleFlags} \
      --output "$bundle" \
      ${lib.escapeShellArg entrypoint}

    runHook postBuild
  '';

  dontInstall = true;

  outputHashMode = "recursive";
  outputHash = hash;
}
