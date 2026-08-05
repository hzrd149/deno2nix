{
  description = "Nix builders for reproducible, offline Deno applications";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { nixpkgs, ... }:
    let
      supportedSystems = [
        "x86_64-linux"
        "aarch64-linux"
      ];

      forAllSystems = nixpkgs.lib.genAttrs supportedSystems;

      buildersFor = pkgs: import ./nix { inherit pkgs; };

      fixtureFor =
        pkgs:
        let
          builders = buildersFor pkgs;
        in
        builders.buildDenoApplication {
          pname = "deno2nix-fixture";
          version = "0.1.0";
          src = ./tests/fixture;
          entrypoint = "main.ts";
          denoDepsHash = "sha256-HrTh38d8QXijeHjdMHDOuKPSBqTVgmaZ7LpI07uEU70=";
          runFlags = [
            "--no-check"
            "--allow-env=FORCE_COLOR,NODE_DISABLE_COLORS,NO_COLOR,TERM"
          ];
          runtimeInputs = [ pkgs.coreutils ];
          meta.mainProgram = "deno2nix-fixture";
        };
    in
    {
      lib = {
        forPkgs = buildersFor;
        mkDenoDeps = pkgs: (buildersFor pkgs).mkDenoDeps;
        buildDenoApplication = pkgs: (buildersFor pkgs).buildDenoApplication;
      };

      overlays.default = final: _previous: buildersFor final;

      packages = forAllSystems (
        system:
        let
          pkgs = import nixpkgs { inherit system; };
        in
        {
          fixture = fixtureFor pkgs;
          default = fixtureFor pkgs;
        }
      );

      checks = forAllSystems (
        system:
        let
          pkgs = import nixpkgs { inherit system; };
          fixture = fixtureFor pkgs;
        in
        {
          application =
            pkgs.runCommand "deno2nix-application-check"
              {
                nativeBuildInputs = [
                  fixture
                  pkgs.jq
                ];
              }
              ''
                    export HOME="$TMPDIR/home"
                    mkdir -p "$HOME"
                    test "$(deno2nix-fixture)" = "64656e6f326e6978"

                        wrapper=${fixture}/bin/deno2nix-fixture
                grep -F -- '--cached-only' "$wrapper"
                grep -F -- '--no-check' "$wrapper"
                grep -F -- '--allow-env=FORCE_COLOR,NODE_DISABLE_COLORS,NO_COLOR,TERM' "$wrapper"
                grep -F -- '${pkgs.coreutils}/bin' "$wrapper"
                        if grep -E -- '(^|[[:space:]])(-A|--allow-all)([[:space:]'"'"']|$)' "$wrapper"; then
                          echo "The wrapper grants implicit permissions" >&2
                          exit 1
                        fi

                        meta=${fixture.denoDeps}/vendor/jsr.io/@std/encoding/meta.json
                        test "$(jq -r .latest "$meta")" = "1.0.10"
                        test "$(jq -c '.versions | keys' "$meta")" = '["1.0.10"]'
                        test -e ${fixture.denoDeps}/node_modules/kleur/package.json

                        touch "$out"
              '';

          overlay =
            let
              overlayPkgs = import nixpkgs {
                inherit system;
                overlays = [ (final: _previous: buildersFor final) ];
              };
            in
            overlayPkgs.runCommand "deno2nix-overlay-check" { } ''
              test "${if overlayPkgs ? mkDenoDeps then "yes" else "no"}" = yes
              test "${if overlayPkgs ? buildDenoApplication then "yes" else "no"}" = yes
              touch "$out"
            '';
        }
      );

      formatter = forAllSystems (system: (import nixpkgs { inherit system; }).nixfmt);

      devShells = forAllSystems (
        system:
        let
          pkgs = import nixpkgs { inherit system; };
        in
        {
          default = pkgs.mkShell {
            packages = [
              pkgs.deno
              pkgs.nixfmt
            ];
          };
        }
      );
    };
}
