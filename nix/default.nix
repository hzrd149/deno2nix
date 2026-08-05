{ pkgs }:
let
  mkDenoDeps = pkgs.callPackage ./mk-deno-deps.nix { };
  buildDenoBundle = pkgs.callPackage ./build-deno-bundle.nix { };
  buildDenoApplication = pkgs.callPackage ./build-deno-application.nix { inherit mkDenoDeps; };
in
{
  inherit buildDenoApplication buildDenoBundle mkDenoDeps;
}
