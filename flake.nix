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

      pkgsFor = system: import nixpkgs { inherit system; };

      buildersFor = pkgs: import ./nix { inherit pkgs; };

      overlay = final: _previous: buildersFor final;

      fixtureFor =
        pkgs:
        (buildersFor pkgs).buildDenoApplication {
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
        };

      bundleFixtureFor =
        pkgs:
        (buildersFor pkgs).buildDenoBundle {
          pname = "deno2nix-fixture";
          version = "0.1.0";
          src = ./tests/fixture;
          entrypoint = "main.ts";
          bundleName = "fixture.bundle.js";
          hash = "sha256-bxr3+ydL1/a/A/gS9kp5WYuUnByDGJbNd0MTmnuQuPE=";
        };

      runtimeFixtureFor =
        pkgs:
        let
          fixture = fixtureFor pkgs;
        in
        (buildersFor pkgs).buildDenoApplication {
          pname = "deno2nix-runtime-fixture";
          version = "0.1.0";
          src = ./tests/fixture;
          entrypoint = "runtime.ts";
          denoDeps = fixture.denoDeps;
          runFlags = [ "--allow-read=runtime-input.txt" ];
        };

      shebangDepsFor =
        pkgs:
        (buildersFor pkgs).mkDenoDeps {
          pname = "deno2nix-shebang-fixture";
          src = ./tests/shebang-fixture;
          entrypoint = "main.ts";
          hash = "sha256-3vhtpgYA2Ke5WqP1uC+8KWgVu/3QECVklGx+uwzfNEs=";
        };
    in
    {
      lib = {
        forPkgs = buildersFor;
        mkDenoDeps = pkgs: (buildersFor pkgs).mkDenoDeps;
        buildDenoApplication = pkgs: (buildersFor pkgs).buildDenoApplication;
        buildDenoBundle = pkgs: (buildersFor pkgs).buildDenoBundle;
      };

      overlays.default = overlay;

      packages = forAllSystems (
        system:
        let
          pkgs = pkgsFor system;
          fixture = fixtureFor pkgs;
        in
        {
          fixture = fixture;
          bundleFixture = bundleFixtureFor pkgs;
          default = fixture;
        }
      );

      checks = forAllSystems (
        system:
        let
          pkgs = pkgsFor system;
          fixture = fixtureFor pkgs;
          bundleFixture = bundleFixtureFor pkgs;
          shebangDeps = shebangDepsFor pkgs;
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
                # Everything is vendored, so the wrapper must not depend on a
                # writable HOME.
                unset HOME
                test "$(deno2nix-fixture)" = "64656e6f326e6978"

                wrapper=${pkgs.lib.getExe fixture}
                grep -F -- '--cached-only' "$wrapper"
                grep -F -- '--frozen' "$wrapper"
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

          workingDirectory =
            let
              runtimeFixture = runtimeFixtureFor pkgs;
            in
            pkgs.runCommand "deno2nix-working-directory-check" { nativeBuildInputs = [ runtimeFixture ]; } ''
              workdir="$TMPDIR/runtime"
              mkdir -p "$workdir"
              echo -n "caller-data" > "$workdir/runtime-input.txt"
              cd "$workdir"

              result="$(${pkgs.lib.getExe runtimeFixture})"
              test "$result" = "$workdir:caller-data:64656e6f326e6978"

              wrapper=${pkgs.lib.getExe runtimeFixture}
              if grep -F -- '--chdir' "$wrapper"; then
                echo "The wrapper changes the caller's working directory" >&2
                exit 1
              fi

              touch "$out"
            '';

          # Regression test for JSR metadata normalization: only resolution
          # fields survive, unvendored versions are pruned, and output is stable.
          jsrMetadata = pkgs.runCommand "deno2nix-jsr-metadata-check" { nativeBuildInputs = [ pkgs.jq ]; } ''
            package=vendor-a/jsr.io/@scope/pkg
            mkdir -p "$package"
            for version in 0.9.0 1.0.0 1.0.0-rc.1; do
              echo '{}' > "$package/$version"_meta.json
            done
            jq -n '{
              scope: "scope",
              name: "pkg",
              latest: "2.0.0",
              githubRepository: {
                owner: "example",
                name: "renamed-repository"
              },
              updatedAt: "changing-value",
              futureRegistryField: {
                arbitrary: true
              },
              versions: {
                "0.9.0": {},
                "1.0.0": {},
                "1.0.0-rc.1": {},
                "2.0.0": {}
              }
            }' > "$package/meta.json"

            bash ${./nix/normalize-jsr-metadata.sh} vendor-a

            test "$(jq -r .scope "$package/meta.json")" = "scope"
            test "$(jq -r .name "$package/meta.json")" = "pkg"
            test "$(jq -r .latest "$package/meta.json")" = "1.0.0"
            test "$(jq -c '.versions | keys' "$package/meta.json")" \
              = '["0.9.0","1.0.0","1.0.0-rc.1"]'
            test "$(jq -c 'keys' "$package/meta.json")" \
              = '["latest","name","scope","versions"]'
            test "$(jq 'has("githubRepository")' "$package/meta.json")" = false
            test "$(jq 'has("updatedAt")' "$package/meta.json")" = false
            test "$(jq 'has("futureRegistryField")' "$package/meta.json")" = false

            cp "$package/meta.json" normalized-once.json
            bash ${./nix/normalize-jsr-metadata.sh} vendor-a
            cmp normalized-once.json "$package/meta.json"

            other=vendor-b/jsr.io/@scope/pkg
            mkdir -p "$other"
            cp "$package"/*_meta.json "$other/"
            jq -n '{
              scope: "scope",
              name: "pkg",
              latest: "2.0.0",
              githubRepository: {
                owner: "different-owner",
                name: "different-repository"
              },
              updatedAt: "different-value",
              futureRegistryField: ["different", "shape"],
              versions: {
                "0.9.0": {},
                "1.0.0": {},
                "1.0.0-rc.1": {},
                "2.0.0": {}
              }
            }' > "$other/meta.json"
            bash ${./nix/normalize-jsr-metadata.sh} vendor-b
            cmp "$package/meta.json" "$other/meta.json"

            prerelease=vendor-prerelease/jsr.io/@scope/prerelease
            mkdir -p "$prerelease"
            for version in 1.0.0-beta.1 1.0.0-rc.1; do
              echo '{}' > "$prerelease/$version"_meta.json
            done
            jq -n '{
              scope: "scope",
              name: "prerelease",
              latest: "2.0.0",
              versions: {
                "1.0.0-beta.1": {},
                "1.0.0-rc.1": {},
                "2.0.0": {}
              }
            }' > "$prerelease/meta.json"
            bash ${./nix/normalize-jsr-metadata.sh} vendor-prerelease
            test "$(jq -r .latest "$prerelease/meta.json")" = "1.0.0-rc.1"

            missing=vendor-missing/jsr.io/@scope/missing
            mkdir -p "$missing"
            jq -n '{
              scope: "scope",
              name: "missing",
              latest: "1.0.0",
              versions: { "1.0.0": {} }
            }' > "$missing/meta.json"
            if bash ${./nix/normalize-jsr-metadata.sh} vendor-missing; then
              echo "Normalization accepted a package without immutable metadata" >&2
              exit 1
            fi

            touch "$out"
          '';

          # A dependency FOD must preserve executable npm scripts verbatim.
          # In particular, fixupPhase must not rewrite their shebangs to store
          # paths, which makes the FOD depend on the current nixpkgs revision.
          dependencyShebangs = pkgs.runCommand "deno2nix-dependency-shebang-check" { } ''
            script=${shebangDeps}/node_modules/.deno/playwright-core@1.52.0/node_modules/playwright-core/bin/reinstall_chrome_stable_linux.sh
            test "$(head -n 1 "$script")" = '#!/usr/bin/env bash'

            if grep -R -a -l '/nix/store/' ${shebangDeps}; then
              echo "The dependency FOD contains a Nix store reference" >&2
              exit 1
            fi

            touch "$out"
          '';

          bundle = pkgs.runCommand "deno2nix-bundle-check" { nativeBuildInputs = [ pkgs.deno ]; } ''
            unset HOME
            test "$(deno run \
              --cached-only \
              --allow-env=FORCE_COLOR,NODE_DISABLE_COLORS,NO_COLOR,TERM \
              ${bundleFixture}/fixture.bundle.js)" = "64656e6f326e6978"
            touch "$out"
          '';

          overlay =
            let
              overlayPkgs = import nixpkgs {
                inherit system;
                overlays = [ overlay ];
              };
            in
            overlayPkgs.runCommand "deno2nix-overlay-check" { } ''
              test -n '${builtins.typeOf overlayPkgs.mkDenoDeps}'
              test -n '${builtins.typeOf overlayPkgs.buildDenoApplication}'
              test -n '${builtins.typeOf overlayPkgs.buildDenoBundle}'
              touch "$out"
            '';
        }
      );

      # nixfmt itself cannot take the directory argument "nix fmt" passes it;
      # nixfmt-tree wraps it in treefmt to walk the tree.
      formatter = forAllSystems (system: (pkgsFor system).nixfmt-tree);

      devShells = forAllSystems (
        system:
        let
          pkgs = pkgsFor system;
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
