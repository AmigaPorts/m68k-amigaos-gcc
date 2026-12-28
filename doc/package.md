Part of the [Amiga GCC Development Manual](devel.md).

# Packaging the toolchain

These targets archive the toolchain installed in `PREFIX`. Packaging leaves
the original installation and its SDK intact.

```
make package      # builds a .tar.xz archive
make package-lha  # builds a .lha archive
```
Native builds use the build machine's OS and architecture in the filename.
Cross builds use `HOST`, so their filenames identify the system on which the
tools run rather than the build machine.

For MorphOS and AmigaOS 4 the default package omits the publisher's base
SDK and includes [install-sdk.sh](../README.md#amigaos-4-and-morphos-downloads)
in its root. Package from the same build directory used to install the SDK.
For a private build or an offline CI worker, include the installed SDK with

```sh
make package TARGET=ppc-morphos WITH_SDK=1
make package TARGET=ppc-amigaos WITH_SDK=1
```

These commands use the same output names as ordinary packages. Keep full
packages local. The m68k and WarpOS packages still include their development
kits. See [PowerPC SDK redistribution](../COPYING-THIRD-PARTY.md#powerpc-sdk-redistribution).

## Nix package

The flake builds the toolchain of `make all` as a package, from the modules
of `default-repos` pinned in `flake.lock` and the archives of
`default-archives`:

```
nix build github:AmigaPorts/m68k-amigaos-gcc   # or nix build . in a checkout
./result/bin/m68k-amigaos-gcc --version
nix profile install github:AmigaPorts/m68k-amigaos-gcc
```

Other flakes can use `packages.<system>.default` or add
`m68k-amigaos-gcc` to their nixpkgs with `overlays.default`, for example
in a project's development shell:

```nix
{
  inputs.amiga-gcc.url = "github:AmigaPorts/m68k-amigaos-gcc";
  outputs = { nixpkgs, amiga-gcc, ... }: {
    devShells.x86_64-linux.default = nixpkgs.legacyPackages.x86_64-linux.mkShell {
      packages = [ amiga-gcc.packages.x86_64-linux.default ];
    };
  };
}
```

`nix flake update` moves every module to the head of its branch, and
`nix flake update gcc` just one. The inputs in `flake.nix` mirror
`default-repos`; to build another branch, change the input's URL, for
example `github:AmigaPorts/gcc/amiga13.4`.
