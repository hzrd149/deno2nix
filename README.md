# deno2nix

`deno2nix` provides small Nix builders for installing locked Deno dependencies
and packaging Deno applications that run without network dependency resolution.

The library provides three complementary builders:

- `mkDenoDeps` runs Deno in a recursive fixed-output derivation and produces
  `vendor/` and `node_modules/`.
- `buildDenoApplication` installs those dependencies alongside the application
  and wraps `deno run` with `--cached-only`, `--frozen`, `--vendor`, and
  `--node-modules-dir=auto`.
- `buildDenoBundle` runs the network-enabled experimental Deno bundler in its
  own fixed-output derivation and emits only the generated bundle.

Vendored JSR registry indexes are reduced to package identity and the versions
actually present in the dependency output. This prevents unrelated releases or
ancillary registry metadata from changing an otherwise locked fixed-output hash.

## Usage

Add the overlay to a downstream flake and build an application:

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    deno2nix = {
      url = "github:hzrd149/deno2nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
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
- `mainProgram` (default: `pname`), also used as the default `meta.mainProgram`
  so `lib.getExe` and `nix run` resolve the binary without extra configuration;
  an explicit `meta` overrides it
- `runFlags`, passed verbatim after `deno run`; no permissions are granted by
  default
- `runtimeInputs`, added to the wrapped application's `PATH`
- normal `mkDerivation` attributes and phase hooks

The generated executable preserves the caller's working directory. The
entrypoint, Deno config, and lockfile are referenced by absolute Nix store
paths, while relative application paths, CLI arguments, and `Deno.cwd()` keep
normal executable semantics.

The wrapper explicitly enables `vendor/` and uses `--node-modules-dir=auto`,
matching the dependency installation performed by `mkDenoDeps`. npm imports
resolve from the installed `node_modules/`.
Applications do not need `vendor` or `nodeModulesDir` settings in `deno.json`.
Together with `--cached-only` and `--frozen`, this allows dependency resolution
with an empty `DENO_DIR`, no `HOME`, and no network access.

The generated dependency derivation is available as
`package.passthru.denoDeps`, so `nix build .#package.denoDeps`-style consumers
can inspect or update it directly when exposed as a flake package.

### `buildDenoBundle`

Use this for browser or standalone JavaScript bundles produced by
`deno bundle`. The builder intentionally has its own fixed-output hash because
Deno downloads its platform-specific esbuild binary while bundling.

```nix
clientBundle = pkgs.buildDenoBundle {
  pname = "my-deno-client";
  inherit version;
  src = ./client;
  entrypoint = "index.tsx";
  bundleName = "client.js";
  bundleFlags = [
    "--minify"
    "--platform=browser"
  ];
  hash = pkgs.lib.fakeHash;
};
```

Build once, replace `hash` with the `got:` hash reported by Nix, and consume the
result as `${clientBundle}/client.js`. The hash changes when the client source,
dependency graph, Deno/esbuild version, flags, or target platform changes.

Optional arguments are `version`, `bundleName`, `deno`, `configFile`,
`lockFile`, and `bundleFlags`. `bundleName` must be a relative output path.

## Multiple dependency graphs

Call the appropriate builder once for each graph. For example, a server with a
separately configured browser client can use `mkDenoDeps` for the server graph
and `buildDenoBundle` for the client graph, pass the server dependencies to
`buildDenoApplication`, and copy the generated client bundle into place from a
build hook. The library intentionally does not infer workspaces or combine
independent lockfiles.

## Development

```sh
nix fmt
nix flake check
```

The flake exposes checks for `x86_64-linux` and `aarch64-linux`. The library and
overlay do not restrict downstream platforms; consumers may instantiate them
with any compatible Nixpkgs package set.
