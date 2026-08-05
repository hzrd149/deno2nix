# deno2nix

`deno2nix` provides small Nix builders for installing locked Deno dependencies
and packaging Deno applications that run without network dependency resolution.

The library uses two derivations:

- `mkDenoDeps` runs Deno in a recursive fixed-output derivation and produces
  `vendor/` and `node_modules/`.
- `buildDenoApplication` installs those dependencies alongside the application
  and wraps `deno run` with `--cached-only` and `--frozen`.

Vendored JSR registry indexes are reduced to the versions actually present in
the dependency output. This prevents unrelated new JSR releases from changing
an otherwise locked fixed-output hash.

## Usage

Add the overlay to a downstream flake and build an application:

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    deno2nix.url = "github:example/deno2nix";
  };

  outputs =
    { nixpkgs, deno2nix, ... }:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs {
        inherit system;
        overlays = [ deno2nix.overlays.default ];
      };
    in
    {
      packages.${system}.default = pkgs.buildDenoApplication {
        pname = "my-deno-server";
        version = "1.0.0";
        src = ./.;
        entrypoint = "main.ts";
        denoDepsHash = pkgs.lib.fakeHash;
        runFlags = [
          "--allow-env"
          "--allow-net"
          "--allow-read"
        ];
      };
    };
}
```

Build once with `pkgs.lib.fakeHash`, copy the `got:` hash from Nix's mismatch
message into `denoDepsHash`, and build again. Update the hash whenever the lock
file, dependency configuration, entrypoint graph, Deno package, or target
platform changes.

The functions are also available without the overlay:

```nix
deno2nix.lib.buildDenoApplication pkgs {
  # The same arguments as pkgs.buildDenoApplication.
}
```

## API

### `mkDenoDeps`

Required arguments:

- `pname`, `src`, and `entrypoint`
- `hash`, normally an SRI `sha256-...` value; defaults to `lib.fakeHash`

Optional arguments:

- `version` (default: `"0"`)
- `deno` (default: `pkgs.deno`)
- `configFile` (default: `"deno.json"`)
- `lockFile` (default: `"deno.lock"`)
- `installFlags` for additional `deno install` arguments, such as explicitly
  approved lifecycle scripts

Each call represents one Deno config, lockfile, and entrypoint graph.

### `buildDenoApplication`

This accepts the same graph arguments plus:

- `denoDepsHash`, used to call `mkDenoDeps` automatically
- `denoDeps`, an optional prebuilt dependency derivation override
- `mainProgram` (default: `pname`)
- `runFlags`, passed verbatim after `deno run`; no permissions are granted by
  default
- `runtimeInputs`, added to the wrapped application's `PATH`
- normal `mkDerivation` attributes and phase hooks

The generated dependency derivation is available as
`package.passthru.denoDeps`, so `nix build .#package.denoDeps`-style consumers
can inspect or update it directly when exposed as a flake package.

## Multiple dependency graphs

Call `mkDenoDeps` once for each graph. For example, a server with a separately
configured browser bundle can create `serverDeps` and `clientDeps`, pass the
server derivation to `buildDenoApplication`, and copy `clientDeps` into place in
its custom build phase. The library intentionally does not infer workspaces or
combine independent lockfiles.

## Development

```sh
nix fmt
nix flake check
```

The flake exposes checks for `x86_64-linux` and `aarch64-linux`. The library and
overlay do not restrict downstream platforms; consumers may instantiate them
with any compatible Nixpkgs package set.
