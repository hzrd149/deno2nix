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
          builders = buildersFor pkgs;
          fixture = fixtureFor pkgs;
          bundleFixture = bundleFixtureFor pkgs;
        in
        import ./tests/checks.nix {
          inherit
            pkgs
            builders
            overlay
            fixture
            bundleFixture
            ;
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
