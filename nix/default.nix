{ pkgs }:
let
  mkDenoDeps = pkgs.callPackage ./mk-deno-deps.nix { };
  buildDenoApplication = pkgs.callPackage ./build-deno-application.nix { inherit mkDenoDeps; };
in
{
  inherit buildDenoApplication mkDenoDeps;
}
