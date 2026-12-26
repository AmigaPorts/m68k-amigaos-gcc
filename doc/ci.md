Part of the [Amiga GCC Development Manual](devel.md).

# Continuous integration

The toolchain is built and tested by GitHub Actions in this repository:
`.github/workflows/toolchain.yml` does the work, `ci-command.yml` handles
`/ci` comments and `release.yml` builds releases. Nothing builds on a plain
push. A build starts in one of three ways:

| trigger | what it builds |
|---|---|
| a `/ci` comment on a pull request | the pull request, on the platforms and make targets the comment names |
| "Run workflow" (a dispatch) | any branch, with the inputs given |
| pushing a `v*` tag | a release |

Pull requests are built as GitHub merges them into their base branch
(`refs/pull/N/merge`), so they are tested against the current base rather
than the base they were branched from. GitHub refreshes that merge within
seconds of a push. A pull request with conflicts has no merge to build:
rebase it first.

The Jenkins check on pull requests is separate: it builds the Docker images
on jenkins.amigadev.com, including the AmigaOS-native one, from the
`Dockerfile*` files.

## Compiler targets

Full Linux and macOS builds of GCC 16.2 run four jobs in parallel.
Each runs `make all-dist` and `make package` and uploads its own tarball
with the installed NDK or SDK. Every job unpacks its tarball and
links C, C++17 and Objective-C programs with the packaged compiler.
The `m68k-amigaos` job also runs the m68k testsuites.
A failure in any target fails the workflow.
The AmigaOS and Windows hosted builds still target m68k.

An explicit make request runs once and requires `TARGET`, just like a [local build](build.md#powerpc-cross-compilers).

## /ci comments

```
/ci <platform> [<module>=<branch>...] [make TARGET=<target> <goal>... [VAR=value]...]
```

A comment that starts with `/ci` builds the pull request. Each `/ci` line
is a separate job, and they all run in parallel. For example:

```
/ci linux
/ci macos
/ci linux-arm make TARGET=m68k-amigaos check-gcc-c board=volamos/-mcrt=newlib
/ci linux-arm make TARGET=m68k-amigaos all all-sdk libpng check-gcc-c++
/ci linux binutils=my-fix make TARGET=m68k-amigaos check-gcc-c
/ci linux make all package TARGET=ppc-morphos
```

A `<module>=<branch>` word builds that module, named as in `default-repos`,
from another branch of its repository.

The words after `make` go to make as they are. Without `make`, Linux and
macOS run the full builds above. The m68k job runs

```
make TARGET=m68k-amigaos all-dist package check-gdb-libpython check-fast check-gcc-fast
```

`/ci` alone lists the platforms.

| platform | runner | without `make` |
|---|---|---|
| `linux`, `linux-arm` | arm64 Ubuntu | the make targets above |
| `linux-x86` | x86-64 Ubuntu | same |
| `macos` | macOS 15 | same |
| `amigaos` | x86-64 Ubuntu | the Linux build, then the AmigaOS-hosted toolchain bootstrapped with it |
| `mingw` | MinGW cross container | the Windows-hosted toolchain and its installer |

`make` works on Linux and macOS.

A job runs its targets one after the other, each with `make -j`, and stops
at the first that fails. A check target builds
what it tests when it is missing. Any `VAR=value` word, such as `board=`, is
passed to every target.

- **Results.** The comment gets a rocket and a reply with the run's link.
  The run shows in the pull request's checks as a commit status named after
  the comment's `/ci` lines: pending, then success when every job passed.
  Posting the same comment again rebuilds and updates that line.
- **Who.** Only owners, members and collaborators can start a build.
- **Which workflows.** `/ci` always runs the workflows on `master`, as
  GitHub does for every comment-triggered workflow. A pull request that
  changes the workflows themselves is not tested by `/ci`: dispatch a run
  on its branch, which uses the branch's workflows.
- **The parser** is `.github/scripts/ci-command.py`. To see what a comment
  would do: `echo '/ci linux-arm make TARGET=m68k-amigaos check-gcc-c' | .github/scripts/ci-command.py --dry-run`.

## Claude review

The `claude-review` label has Claude review the pull request, with inline
comments; remove and re-add it for another review after a push.

## Dispatch

"Run workflow" in the Actions tab, on the "Bootstrap toolchain" workflow,
builds any branch of this repository with its own workflows. From the
command line:

```
gh workflow run toolchain.yml --ref my-branch \
  -f make_args='TARGET=m68k-amigaos check-gcc-c board=volamos/-mcrt=nix20/-m68020-60/-m68881' \
  -f runner=ubuntu-24.04-arm \
  -f build_hosted=false
```

The inputs include `gcc_version` (the gcc branch `amiga<version>`),
`make_args`, `runner`, `repos` (module overrides, below), `tag`,
`build_hosted` and `simulator` (`volamos`, or `vamos` for comparison).

GitHub shows a dispatched run on no pull request, so the run reports
itself, as a check named after its make arguments, `toolchain (make
check-newlib)` for example: pending while it runs, then passed or failed,
linked to the run. It goes on:

- each module pull request that `repos` builds
  (`module=https://github.com/AmigaPorts/<module>.git#refs/pull/N/merge`);
- this repository's pull request for the branch the run is on, on the
  commit the run built.

A run with neither shows only in the Actions tab, filtered by branch.
Reporting needs the `PR_STATUS_TOKEN` secret, a token allowed to write
commit statuses in this repository and in the module repositories; without
it the run only says so.

## Module repositories

A module repository (AmigaPorts/gcc and AmigaPorts/libnix today) has a
small `ci-command.yml` that calls this repository's. `/ci` comments on its
pull requests build this repository's `master` with the module's pull
request, as merged into its base, swapped in for the module. That swap is
the `repos` input, `module=URL#ref`. For example,
`gcc=https://github.com/AmigaPorts/gcc.git#refs/pull/131/merge`.
A gcc pull request builds the toolchain for its own branch: one against
`amiga16.2` builds 16.2.

## Results

`/ci ... make` and dispatched runs use the same make targets and boards as
a local test, so a failure reproduces with the same command, for example
`make TARGET=m68k-amigaos check-gcc-c board=volamos/-mcrt=nix20/-m68020-60/-m68881`: see [testing.md](testing.md).

A run's summary page shows the module revisions it built, the commit, and
each testsuite's summary. The `testsuite-results-*` artifact has the `.sum`
and `.log` files and the `*.summary.txt` of every check target that ran. A
failed build uploads `build-logs-*`, with the configure logs. A full build
also uploads the toolchain tarball, even when a test after `package` failed.

## Releases

Pushing a `v*` tag runs `release.yml`. It builds every module at the
`m68k-amigaos-gcc-<tag>` tag that `make release-tag` made in it, and fails
if a module lacks that tag. A separate arm64 Linux job runs `make check`
for m68k. GitHub releases include Linux and macOS packages for all four
targets and AmigaOS and Windows packages for m68k. The tag message
supplies the release notes. [releng.md](releng.md) describes how to make
a release.
