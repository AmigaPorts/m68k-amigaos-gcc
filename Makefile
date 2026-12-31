# =================================================
# Makefile based Amiga compiler setup.
# (c) Stefan "Bebbo" Franke in 2018
# (c) Marlon Beijer in 2025-2026
#
# Riding a dead horse...
# =================================================
include disable_implicite_rules.mk

# A bare `make` prints the help, though other rules come before it
.DEFAULT_GOAL := help

# $(file <...) reads the configure commands below, and is new in 4.2
ifneq (,$(filter 3.% 4.0% 4.1%,$(MAKE_VERSION)))
$(error GNU make 4.2 or newer is required, not $(MAKE_VERSION): see doc/build.md)
endif

# =================================================
# variables
# =================================================
$(eval SHELL = $(shell which bash 2>/dev/null) )

HOST ?=
TARGET ?= m68k-amigaos
# The older GCC branches supported by CI predate the PowerPC ports.
GCC_VER ?= 16.2
PPC_TARGETS := $(if $(filter 16.2,$(GCC_VER)),ppc-amigaos ppc-morphos ppc-warpos)
TARGETS := $(strip m68k-amigaos $(PPC_TARGETS))
ifneq (1,$(words $(TARGET)))
  $(error Choose one TARGET from: $(TARGETS))
else ifeq (,$(filter $(TARGETS),$(TARGET)))
  $(error Invalid TARGET '$(TARGET)'. Choose one of: $(TARGETS))
endif
export TARGET
PPC_TARGET := $(filter $(PPC_TARGETS),$(TARGET))

# Keep native builds identical to the original build.  HOST is only set when
# building tools that will run on another system (for example MinGW or AmigaOS).
ifneq (,$(HOST))
  BUILD_TRIPLET ?= $(shell cc -dumpmachine 2>/dev/null)
  HOST_CONFIGURE := --build=$(BUILD_TRIPLET) --host=$(HOST)
endif

HOST_RUNNER ?=
BUILD_CC ?= cc
BUILD_CXX ?= c++
HOST_TOOL_PREFIX ?=
TARGET_TOOL_PREFIX ?=

# Default empty; set to .exe for MinGW targets
ifneq (,$(findstring mingw,$(HOST)))
  EXEEXT := .exe
  # At -Os, MinGW gcc 16 calls the unified (C4) constructors of the
  # std::string members that libstdc++ instantiates, which its libstdc++.a
  # does not have, only C1 and C2: gdb fails to link.
  # https://gcc.gnu.org/bugzilla/show_bug.cgi?id=125359
  HOST_CXX_FLAGS := -fno-declone-ctor-dtor
else
  EXEEXT :=
  HOST_CXX_FLAGS :=
endif

ifeq ($(HOST),m68k-amigaos)
  HOST_CPU_FLAGS := -mcpu=68040 -mhard-float
  HOST_CRT_FLAGS := -mcrt=nix20
  # The AmigaOS libstdc++ supports the old string ABI reliably.  This affects
  # only GCC executables that run on HOST; target libraries retain their own
  # configuration and ABI defaults.
  HOST_CXX_ABI_FLAGS := -D_GLIBCXX_USE_CXX11_ABI=0
  HOST_LINK_FLAGS := $(HOST_CPU_FLAGS) $(HOST_CRT_FLAGS)
else
  HOST_CPU_FLAGS :=
  HOST_CRT_FLAGS :=
  HOST_CXX_ABI_FLAGS :=
  HOST_LINK_FLAGS :=
endif

UNAME_S := $(shell uname -s)
BUILD := $(CURDIR)/build-$(UNAME_S)-$(TARGET)
ifneq (,$(HOST))
  BUILD := $(BUILD)-$(HOST)
endif

# The toolchain that runs on AmigaOS (HOST=$(TARGET)) is built with a cross
# toolchain: BOOTSTRAP_PREFIX, by default the PREFIX of this checkout's cross
# build.  It compiles the AmigaOS programs, and its lha unpacks the SDKs and
# makes the .lha package.
ifeq ($(HOST),$(TARGET))
  BOOTSTRAP_PREFIX ?= $(shell cat $(CURDIR)/build-$(UNAME_S)-$(TARGET)/.prefix 2>/dev/null)
  ifneq (,$(strip $(BOOTSTRAP_PREFIX)))
    ifeq (,$(strip $(HOST_TOOL_PREFIX)))
      HOST_TOOL_PREFIX := $(BOOTSTRAP_PREFIX)/bin/$(TARGET)-
    endif
    ifneq (,$(filter default undefined,$(origin CC)))
      CC := $(BOOTSTRAP_PREFIX)/bin/$(TARGET)-gcc
    endif
    ifneq (,$(filter default undefined,$(origin CXX)))
      CXX := $(BOOTSTRAP_PREFIX)/bin/$(TARGET)-g++
    endif
    # the configure scripts take them from the environment
    export CC CXX
    LHA_FOR_BUILD ?= $(BOOTSTRAP_PREFIX)/bin/lha
    PACKAGE_LHA ?= $(BOOTSTRAP_PREFIX)/bin/lha
  endif
endif

# Goals that touch nothing under PREFIX, so they run without one
NO_PREFIX_GOALS := clean% help info print-% update% branch release-tag release-reviewers v
GOALS := $(or $(MAKECMDGOALS),$(.DEFAULT_GOAL))

# PREFIX has no default: the first build names it, the build tree records
# it (written on the first build, checked below) and a make without PREFIX
# takes it from there, so check-*, install and sdk runs need no PREFIX=...
PREFIX_STAMP := $(BUILD)/.prefix
ifeq ($(origin PREFIX),undefined)
  ifneq ($(wildcard $(PREFIX_STAMP)),)
    PREFIX := $(shell cat $(PREFIX_STAMP))
    # only for goals that use it: quiet for print-%, whose output scripts read
    ifneq ($(filter-out $(NO_PREFIX_GOALS),$(GOALS)),)
      $(info PREFIX=$(PREFIX), from $(PREFIX_STAMP))
    endif
  else
    ifneq ($(filter-out $(NO_PREFIX_GOALS),$(GOALS)),)
      $(error PREFIX is not set: pass PREFIX=<install directory> once, the build tree remembers it)
    endif
  endif
endif
# the module makefiles (libnix's Makefile.m68k-amigaos, ...) have defaults of their
# own: they see ours the way a PREFIX=... on the command line reached them
export PREFIX
# for m68k-amigaos-native, whose build must not find this prefix's as and ld
START_PATH := $(PATH)
ifeq (,$(HOST))
  export PATH := $(PREFIX)/bin:$(PATH)
endif
BUILD_TOOLS := $(BUILD)/build-tools
# Helpers which must run on the build machine are private build artifacts.
# Keep them out of PREFIX so they cannot leak into target packages.
BUILD_TOOLS_PREFIX ?= $(BUILD_TOOLS)/prefix

# A Canadian cross needs a compiler which runs on BUILD and emits TARGET
# objects.  Using the newly built MinGW compiler through Wine for every target
# library source eventually exhausts Wine's process launcher.  Build the
# build-to-target tools privately instead; GCC and binutils for HOST are still
# built once and only the private bootstrap compiler is duplicated.
ifneq (,$(findstring mingw,$(HOST)))
ifeq (,$(strip $(TARGET_TOOL_PREFIX)))
TARGET_BUILD_TOOLS_PREFIX := $(BUILD_TOOLS)/target-cross/prefix
TARGET_BUILD_TOOLS_BUILD := $(BUILD_TOOLS)/target-cross/build
TARGET_BUILD_TOOLS_PREREQ := $(TARGET_BUILD_TOOLS_BUILD)/_done
TARGET_TOOL_PREFIX := $(TARGET_BUILD_TOOLS_PREFIX)/bin/$(TARGET)-
endif
endif

# GitHub container jobs may provide a HOME owned by a different uid.  Keep
# Wine's prefix in the writable build tree and initialize it once before a
# Windows-hosted compiler can be executed.  XDG_RUNTIME_DIR must stay short:
# Wine appends socket names to it, and Unix domain socket paths are limited to
# 108 bytes even when the build itself lives below a much longer CI workspace.
ifneq (,$(findstring mingw,$(HOST)))
WINEPREFIX ?= $(BUILD)/wine-prefix
WINEDEBUG ?= -all
WINEBOOT ?= wineboot
WINEPATH ?= Z:$(abspath $(PREFIX)/bin)
WINE_RUNTIME_DIR ?= /tmp/m68k-amigaos-gcc-wine-$(shell id -u)
WINE_RUNNER_LOCK ?= $(BUILD_TOOLS)/wine-runner.lock
# Wine becomes unreliable when several Windows-hosted GCC drivers launch
# cc1/as at once.  Bound only those Wine invocations; the rest of the build
# keeps the parallelism requested from make.  Two slots avoid the runtime
# failures without reducing a Canadian cross build to fully serial execution.
WINE_RUNNER_SLOTS ?= 2
XDG_RUNTIME_DIR := $(WINE_RUNTIME_DIR)
MINGW_HOST_RUNTIME_SOURCE ?= $(shell $(CC) -print-file-name=libwinpthread-1.dll)
MINGW_HOST_RUNTIME := $(PREFIX)/bin/libwinpthread-1.dll
export WINEPREFIX WINEDEBUG WINEPATH XDG_RUNTIME_DIR
HOST_RUNNER_SETUP_PREREQ := $(WINEPREFIX)/.initialized $(MINGW_HOST_RUNTIME)
endif

# Prefer a build-machine TARGET compiler when the environment already
# provides one (as it does for an AmigaOS host build).  Otherwise create
# wrappers that run the newly built HOST tools through HOST_RUNNER.  GCC and
# binutils themselves are still built only once, for HOST.
ifneq (,$(HOST))
  ifeq (,$(strip $(HOST_TOOL_PREFIX)))
    ifeq ($(HOST),$(TARGET))
      HOST_TOOL_PREFIX := $(patsubst %gcc,%,$(shell command -v $(HOST)-gcc 2>/dev/null))
    endif
  endif
  ifneq (,$(strip $(TARGET_TOOL_PREFIX)))
    TARGET_CC_FOR_BUILD := $(TARGET_TOOL_PREFIX)gcc
    TARGET_CXX_FOR_BUILD := $(TARGET_TOOL_PREFIX)g++
    TARGET_AR_FOR_BUILD := $(TARGET_TOOL_PREFIX)ar
    TARGET_RANLIB_FOR_BUILD := $(TARGET_TOOL_PREFIX)ranlib
    TARGET_EXEC_PREFIX_FOR_BUILD := $(TARGET_TOOL_PREFIX)
  else ifneq (,$(strip $(HOST_TOOL_PREFIX)))
    TARGET_CC_FOR_BUILD := $(HOST_TOOL_PREFIX)gcc
    TARGET_CXX_FOR_BUILD := $(HOST_TOOL_PREFIX)g++
    TARGET_AR_FOR_BUILD := $(HOST_TOOL_PREFIX)ar
    TARGET_RANLIB_FOR_BUILD := $(HOST_TOOL_PREFIX)ranlib
    TARGET_EXEC_PREFIX_FOR_BUILD := $(HOST_TOOL_PREFIX)
  else
    TARGET_RUNNER_WRAPPER_DIR := $(BUILD_TOOLS)/target-runner
    TARGET_RUNNER_TOOL_NAMES := gcc g++ c++ cpp gcc-ar gcc-nm gcc-ranlib \
        addr2line ar as c++filt elfedit ld ld.bfd nm objcopy objdump ranlib \
        readelf size strings strip
    TARGET_RUNNER_COMPILER_TOOL_NAMES := gcc g++ c++ cpp
    ifneq (,$(findstring mingw,$(HOST)))
      # The hosted driver relocates its internal include directory to Z:/... under
      # Wine.  Use its Unix spelling while target libraries are built so dependency
      # files remain readable by the build machine's make.
      TARGET_RUNNER_COMPILER_FLAGS = -fno-canonical-system-headers \
          -isystem "$(PREFIX)/lib/gcc/$(TARGET)/$(GCC_DIR_VERSION)/include"
    endif
    TARGET_RUNNER_FLAGS = $(if $(filter $*,$(TARGET_RUNNER_COMPILER_TOOL_NAMES)),$(TARGET_RUNNER_COMPILER_FLAGS))
    TARGET_RUNNER_WRAPPERS := $(patsubst %,$(TARGET_RUNNER_WRAPPER_DIR)/$(TARGET)-%,$(TARGET_RUNNER_TOOL_NAMES))
    TARGET_CC_FOR_BUILD := $(TARGET_RUNNER_WRAPPER_DIR)/$(TARGET)-gcc
    TARGET_AR_FOR_BUILD := $(TARGET_RUNNER_WRAPPER_DIR)/$(TARGET)-ar
    TARGET_RANLIB_FOR_BUILD := $(TARGET_RUNNER_WRAPPER_DIR)/$(TARGET)-ranlib
    TARGET_CXX_FOR_BUILD := $(TARGET_RUNNER_WRAPPER_DIR)/$(TARGET)-c++
    export PATH := $(TARGET_RUNNER_WRAPPER_DIR):$(PATH)
  endif
  ifneq (,$(strip $(TARGET_EXEC_PREFIX_FOR_BUILD)))
    TARGET_EXEC_WRAPPER_DIR := $(BUILD_TOOLS)/target-exec
    TARGET_EXEC_TOOL_NAMES := ar as ld ld.bfd nm objcopy objdump ranlib size strip
    TARGET_EXEC_WRAPPERS := $(patsubst %,$(TARGET_EXEC_WRAPPER_DIR)/%,$(TARGET_EXEC_TOOL_NAMES))
    TARGET_GCC_INCLUDE_FOR_BUILD = $(shell $(TARGET_CC_FOR_BUILD) -print-file-name=include 2>/dev/null)
    TARGET_COMPILER_WRAPPER_DIR := $(BUILD_TOOLS)/target-compiler
    TARGET_COMPILER_TOOL_NAMES := gcc g++ c++ cpp
    TARGET_COMPILER_WRAPPERS := $(patsubst %,$(TARGET_COMPILER_WRAPPER_DIR)/$(TARGET)-%,$(TARGET_COMPILER_TOOL_NAMES))
    TARGET_PREFIXED_EXEC_WRAPPERS := $(patsubst %,$(TARGET_COMPILER_WRAPPER_DIR)/$(TARGET)-%,$(TARGET_EXEC_TOOL_NAMES))
    TARGET_CC_COMMAND_FOR_BUILD := $(TARGET_COMPILER_WRAPPER_DIR)/$(TARGET)-gcc
    TARGET_CXX_COMMAND_FOR_BUILD := $(TARGET_COMPILER_WRAPPER_DIR)/$(TARGET)-g++
    export PATH := $(TARGET_COMPILER_WRAPPER_DIR):$(PATH)
  else
    TARGET_CC_COMMAND_FOR_BUILD := $(TARGET_CC_FOR_BUILD)
    TARGET_CXX_COMMAND_FOR_BUILD := $(TARGET_CXX_FOR_BUILD)
  endif
else
  TARGET_CC_FOR_BUILD ?= $(shell command -v $(TARGET)-gcc 2>/dev/null)
  TARGET_AR_FOR_BUILD := $(PREFIX)/bin/$(TARGET)-ar
  TARGET_RANLIB_FOR_BUILD := $(PREFIX)/bin/$(TARGET)-ranlib
endif

ifneq (,$(strip $(HOST_RUNNER_SETUP_PREREQ)))
$(WINEPREFIX)/.initialized:
	@mkdir -p $(@D) $(WINE_RUNTIME_DIR)
	@chmod 700 $(WINE_RUNTIME_DIR)
	@$(WINEBOOT) --init
	@touch $@

$(MINGW_HOST_RUNTIME): $(MINGW_HOST_RUNTIME_SOURCE)
	@mkdir -p $(@D)
	@install -m 755 "$<" "$@"
endif

ifneq (,$(strip $(TARGET_RUNNER_WRAPPER_DIR)))
$(TARGET_RUNNER_WRAPPER_DIR)/$(TARGET)-%: Makefile
	@mkdir -p $(@D)
	@test -n "$(HOST_RUNNER)" || { echo "HOST_RUNNER is required to execute HOST=$(HOST) tools while building TARGET=$(TARGET) libraries"; exit 1; }
ifneq (,$(findstring wine,$(HOST_RUNNER)))
	@printf '%s\n' '#!/bin/sh' \
		'response_file=' \
		'case "$*" in' \
		'  ar|gcc-ar)' \
		'    arg_bytes=0' \
		'    for arg do arg_bytes=$$((arg_bytes + $${#arg} + 1)); done' \
		'    if [ "$$arg_bytes" -gt 16000 ]; then' \
		'      response_file=.m68k-amigaos-tool-$$$$.rsp' \
		'      cr=$$(printf '\''\r'\'')' \
		'      for arg do arg=$${arg%"$$cr"}; printf '\''"%s"\n'\'' "$$arg"; done >"$$response_file"' \
		'      set -- "@$$response_file"' \
		'    fi' \
		'    ;;' \
		'esac' \
		'trap '\''[ -z "$$response_file" ] || rm -f "$$response_file"'\'' EXIT HUP INT TERM' \
		'slot=1' \
		'while :; do' \
		'  exec 9>"$(WINE_RUNNER_LOCK).$$slot"' \
		'  if /usr/bin/flock -n 9; then break; fi' \
		'  exec 9>&-' \
		'  slot=$$((slot + 1))' \
		'  if [ "$$slot" -gt "$(WINE_RUNNER_SLOTS)" ]; then slot=1; sleep 0.05; fi' \
		'done' \
		'attempt=1' \
		'while :; do' \
		'  stdout_file=$$(mktemp)' \
		'  stderr_file=$$(mktemp)' \
		'  $(HOST_RUNNER) "$(PREFIX)/bin/$(TARGET)-$*$(EXEEXT)" $(TARGET_RUNNER_FLAGS) "$$@" >"$$stdout_file" 2>"$$stderr_file"' \
		'  status=$$?' \
		'  if [ "$$status" -ne 0 ] && [ "$$attempt" -lt 3 ] && grep -Eq "wine client error:.*(Connection reset by peer|Broken pipe)|wineserver.*(crash|terminated)|fatal error: cannot execute .*: CreateProcess: No such file or directory" "$$stderr_file"; then' \
		'    cat "$$stderr_file" >&2' \
		'    rm -f "$$stdout_file" "$$stderr_file"' \
		'    attempt=$$((attempt + 1))' \
		'    sleep 1' \
		'    continue' \
		'  fi' \
		'  cat "$$stdout_file"' \
		'  cat "$$stderr_file" >&2' \
		'  rm -f "$$stdout_file" "$$stderr_file"' \
		'  exit "$$status"' \
		'done' >$@
else
	@printf '%s\n' '#!/bin/sh' 'exec $(HOST_RUNNER) "$(PREFIX)/bin/$(TARGET)-$*$(EXEEXT)" $(TARGET_RUNNER_FLAGS) "$$@"' >$@
endif
	@chmod +x $@
endif

ifneq (,$(strip $(TARGET_EXEC_WRAPPER_DIR)))
$(TARGET_EXEC_WRAPPERS): $(TARGET_BUILD_TOOLS_PREREQ)

$(TARGET_EXEC_WRAPPER_DIR)/%:
	mkdir -p $(@D)
	test -x "$(TARGET_EXEC_PREFIX_FOR_BUILD)$*"
	ln -sf "$(TARGET_EXEC_PREFIX_FOR_BUILD)$*" $@

$(TARGET_COMPILER_WRAPPERS): $(TARGET_COMPILER_WRAPPER_DIR)/$(TARGET)-%: $(TARGET_EXEC_WRAPPERS) Makefile
	mkdir -p $(@D)
	test -x "$(TARGET_EXEC_PREFIX_FOR_BUILD)$*"
	test -n "$(TARGET_GCC_INCLUDE_FOR_BUILD)"
	printf '%s\n' '#!/bin/sh' 'exec "$(TARGET_EXEC_PREFIX_FOR_BUILD)$*" -B"$(TARGET_EXEC_WRAPPER_DIR)/" -B"$(PREFIX)/lib/gcc/$(TARGET)/$(GCC_DIR_VERSION)/" -B"$(PREFIX)/$(TARGET)/lib/" -isystem "$(TARGET_GCC_INCLUDE_FOR_BUILD)" "$$@"' >$@
	chmod +x $@

$(TARGET_PREFIXED_EXEC_WRAPPERS): $(TARGET_COMPILER_WRAPPER_DIR)/$(TARGET)-%: $(TARGET_EXEC_WRAPPER_DIR)/%
	mkdir -p $(@D)
	ln -sf "$<" $@
endif
PROJECTS := $(CURDIR)/projects
DOWNLOAD := $(CURDIR)/download
__BUILDDIR := $(if $(TARGET),$(shell mkdir -p $(BUILD)))

# Don't build and install the texinfo documentation, which isn't very
# useful for a cross toolchain, particularly one that lives in a container.
export MAKEINFO = true
# Modules such as vasm and FlexCat use TARGET for their output filename.
# Keep it in the environment for recursive builds of this Makefile.
MAKEOVERRIDES := $(filter-out TARGET=%,$(MAKEOVERRIDES)) MAKEINFO=$(MAKEINFO)

# binutils, gcc and newlib record the prefix in their configured build
# trees: building the same tree for another PREFIX installs into both
ifeq ($(filter $(NO_PREFIX_GOALS),$(GOALS)),)
ifneq ($(wildcard $(PREFIX_STAMP)),)
ifneq ($(shell cat $(PREFIX_STAMP)),$(abspath $(PREFIX)))
$(error $(BUILD) was configured for PREFIX=$(shell cat $(PREFIX_STAMP)); use that PREFIX, another BUILD, or make clean)
endif
# the _done stamps describe what was installed there
ifeq ($(wildcard $(PREFIX)),)
$(error $(BUILD) was configured for PREFIX=$(PREFIX), which no longer exists; run make clean first)
endif
endif
endif

$(PREFIX_STAMP):
	@echo "$(abspath $(PREFIX))" >$@
__PROJECTDIR := $(shell mkdir -p $(PROJECTS))
__DOWNLOADDIR := $(shell mkdir -p $(DOWNLOAD))

GCC_VERSION ?= $(shell cat 2>/dev/null $(PROJECTS)/gcc/gcc/BASE-VER)
# gcc is configured with --with-gcc-major-version-only, so lib/gcc/<target>/
# and the versioned driver are named after the major version (16, not
# 16.2.1b) and stay put across point releases.
GCC_DIR_VERSION = $(firstword $(subst ., ,$(GCC_VERSION)))

# The release a build is part of, after the gcc it was built from: projects/gcc's release tag without its m68k-amigaos-gcc-v prefix, plus commit count and hash past it.
# A gcc branch without release tags gives its name and hash instead.
PACKAGE_VERSION ?= $(shell cd $(PROJECTS)/gcc 2>/dev/null && \
	{ v=$$(git describe --tags --match 'm68k-amigaos-gcc-v*' --dirty 2>/dev/null) && \
	  echo "$${v#m68k-amigaos-gcc-v}" || \
	  echo "$$(git rev-parse --abbrev-ref HEAD)-g$$(git rev-parse --short HEAD)"; })
PACKAGE_VERSION := $(strip $(PACKAGE_VERSION))

# Stamp gcc and binutils with the release, so bug reports carry it: "m68k-amigaos-gcc (AmigaDev 16.2-rc19) 16.2.1b 2026...".
# It is captured when the build tree is configured, not tracked afterwards:
# use a fresh BUILD to refresh it, or reconfigure and remove $(BUILD)/gcc/gcc/build/genversion.o so gcc regenerates version.h.
PKGVERSION ?= AmigaDev $(PACKAGE_VERSION)
BUGURL ?= https://github.com/AmigaPorts/m68k-amigaos-gcc/issues
CONFIG_VERSION := --with-pkgversion="$(PKGVERSION)" --with-bugurl="$(BUGURL)"

# The modules' URLs and branches are read from .repos when a module is cloned or switched.
# .repos exists from the first make on, for the scripts and CI steps that read it.
# See scripts/repos.
$(if $(wildcard .repos),,$(shell cp default-repos .repos))

# The archives of default-archives, read in one shell (see scripts/archives):
# <name>_ARCHIVE, <name>_SHA256 and <name>_URLS, and <name>_DIR, the file
# without its extension, the directory most of them unpack into.
archive_table := $(shell scripts/archives)
archives := $(foreach a,$(archive_table),$(firstword $(subst |, ,$(a))))
define archive_vars
$(word 1,$(1))_ARCHIVE := $(word 2,$(1))
$(word 1,$(1))_SHA256 := $(word 3,$(1))
$(word 1,$(1))_URLS := $(wordlist 4,$(words $(1)),$(1))
$(word 1,$(1))_DIR := $(patsubst %.tar,%,$(basename $(word 2,$(1))))
endef
$(foreach a,$(archive_table),$(eval $(call archive_vars,$(subst |, ,$(a)))))

# The archives depend on the table, so a changed sha256 fetches the new
# file; for an unchanged one scripts/sdk-download finds its hash in the
# archive's .sha256 note and returns at once, and nothing downstream is remade.
define archive_rules
$(DOWNLOAD)/$($(1)_ARCHIVE): default-archives
	$(CURDIR)/scripts/sdk-download --sha256 $($(1)_SHA256) $$@ $(foreach url,$($(1)_URLS),'$(url)')
endef
$(foreach arch,$(archives),$(eval $(call archive_rules,$(arch))))

NDK_ARC_NAME         := $(if $(PPC_TARGET),$($(TARGET)_DIR),$(ndk_DIR))
NDK_FOLDER_NAME      := NDK3.2
NDK_FOLDER_NAME_H    := NDK3.2/Include_H
NDK_FOLDER_NAME_I    := NDK3.2/Include_I
NDK_FOLDER_NAME_FD   := NDK3.2/FD
NDK_FOLDER_NAME_SFD  := NDK3.2/SFD
NDK_FOLDER_NAME_LIBS := NDK3.2/lib

# libstdc++ and libsupc++ are built at -Os, as libnix: libstdc++'s t-amigaos
# brings the multilibs with an FPU back to -O2, through the MULTI_CXXFLAGS_
# hook of gcc's config-ml.in.  They get the C flags with -Os in place of -O,
# so flags like -mshort still reach C++, and a different -O for C++ goes in
# CXXFLAGS_FOR_TARGET.
CXXFLAGS_FOR_TARGET ?= $(strip $(filter-out -O%,$(CFLAGS_FOR_TARGET)) -Os)

# $(E) is the environment of gcc's configure: the original one, exactly, in a
# native build, and the flags for the host the toolchain runs on in a hosted
# one (HOST=...).
ifeq (,$(HOST))
  CFLAGS ?= -O2
  CXXFLAGS ?= $(CFLAGS)
  BUILD_CFLAGS ?= $(CFLAGS)
  BUILD_CXXFLAGS ?= $(CXXFLAGS)
  CFLAGS_FOR_TARGET ?= -O2
  E := CFLAGS="$(CFLAGS)" CXXFLAGS="$(CXXFLAGS)" CFLAGS_FOR_BUILD="$(CFLAGS)" CXXFLAGS_FOR_BUILD="$(CXXFLAGS)"  CFLAGS_FOR_TARGET="$(CFLAGS_FOR_TARGET)" CXXFLAGS_FOR_TARGET="$(CXXFLAGS_FOR_TARGET)"
else
  CFLAGS ?= -Os $(HOST_CPU_FLAGS) $(HOST_CRT_FLAGS)
  CXXFLAGS ?= $(CFLAGS) $(HOST_CXX_ABI_FLAGS) $(HOST_CXX_FLAGS)
  LDFLAGS ?= $(HOST_LINK_FLAGS)
  BUILD_CFLAGS ?= -O2
  BUILD_CXXFLAGS ?= $(BUILD_CFLAGS)
  BUILD_LDFLAGS ?=
  CFLAGS_FOR_TARGET ?= -O2
  E := CFLAGS="$(CFLAGS)" CXXFLAGS="$(CXXFLAGS)" LDFLAGS="$(LDFLAGS)" CFLAGS_FOR_BUILD="$(BUILD_CFLAGS)" CXXFLAGS_FOR_BUILD="$(BUILD_CXXFLAGS)" LDFLAGS_FOR_BUILD="$(BUILD_LDFLAGS)" CFLAGS_FOR_TARGET="$(CFLAGS_FOR_TARGET)" CXXFLAGS_FOR_TARGET="$(CXXFLAGS_FOR_TARGET)"
endif

# gcc's thread model for C++ thread_local, std::thread, the static-local guards and libgcc's emutls:
# - amigaos (default): lightweight threading model using AmigaDOS processes and the inline benaphore locks;
# - no: the old single-task model, no longer tested.
THREAD_MODEL := $(if $(PPC_TARGET),$(patsubst ppc-%,%,$(TARGET)),amigaos)
THREADS ?= $(THREAD_MODEL)

# A configured gcc tree keeps its thread model: reconfiguring it doesn't
# reach the target libraries already configured in it, so another THREADS
# needs a fresh one.  gcc's config.status records the model it was given.
GCC_THREADS := $(shell sed -n 's/.*--enable-threads=\([a-z]*\).*/\1/p' \
	$(BUILD)/gcc/config.status 2>/dev/null | head -1)

# newlib locks its stdio and malloc() only with a thread model: without one,
# a program pays nothing for them.  A configured tree's newlib.h says
# whether it locks.
ifneq ($(THREADS),no)
  NEWLIB_FLAGS += --enable-newlib-retargetable-locking
endif
NEWLIB_H := $(wildcard $(BUILD)/newlib/newlib/newlib.h)
ifneq ($(NEWLIB_H),)
  NEWLIB_LOCKS := $(if $(shell grep -l '_RETARGETABLE_LOCKING 1' $(NEWLIB_H)),yes)
endif

ifeq ($(filter $(NO_PREFIX_GOALS),$(GOALS)),)
  ifeq ($(filter no $(THREAD_MODEL),$(THREADS)),)
    $(error THREADS=$(THREADS): use $(THREAD_MODEL) or no)
  endif

  ifneq ($(GCC_THREADS),)
    ifneq ($(GCC_THREADS),$(THREADS))
      $(error $(BUILD)/gcc was configured for THREADS=$(GCC_THREADS); use that THREADS, another BUILD, or make clean-gcc)
    endif
  endif

  ifneq ($(NEWLIB_H),)
    ifneq ($(NEWLIB_LOCKS),$(if $(filter-out no,$(THREADS)),yes))
      $(error $(BUILD)/newlib was configured for another THREADS; use that THREADS, another BUILD, or make clean-newlib)
    endif
  endif
endif

# =================================================
# determine exe extension for cygwin
$(eval MYMAKE = $(shell which $(MAKE) 2>/dev/null) )
$(eval MYMAKEEXE = $(shell which "$(MYMAKE:%=%.exe)" 2>/dev/null) )
ifeq (,$(EXEEXT))
  EXEEXT:=$(MYMAKEEXE:%=.exe)
endif

# Files for GMP, MPC and MPFR

GMP := $(gmp_DIR)
GMPFILE := $(gmp_ARCHIVE)
MPC := $(mpc_DIR)
MPCFILE := $(mpc_ARCHIVE)
MPFR := $(mpfr_DIR)
MPFRFILE := $(mpfr_ARCHIVE)

# =================================================
# pretty output ^^
# =================================================
TEEEE := >&

$(eval has_flock = $(shell which flock 2>/dev/null))
ifeq ($(has_flock),)
FLOCK := echo >/dev/null
else
FLOCK := $(has_flock)
endif

L0 = @__p=
L00 = __p=
ifneq ($(VERBOSE),)
verbose = $(VERBOSE)
endif
ifeq ($(verbose),)
L1 = ; echo -e \\033[33m$$__p...\\033[0m; mkdir -p log; __l="log/$${__p// /-}.log" ; (
L2 = )$(TEEEE) "$$__l"; __r=$$?; ($(FLOCK) 200; if (( $$__r > 0 )); then \
  echo -e \\033[31m$$__p...failed\\033[0m; \
   sed -n -E '1,/^make(\[[0-9]*\])?: \*\*\*/p' "$$__l" | tail -n 100; \
  echo -e \\033[31m$$__p...failed\\033[0m; \
  echo -e use \\033[1mless \"$$__l\"\\033[0m to view the full log; \
  else echo -e \\033[32m$$__p...done\\033[0m; fi \
  ) 200>.lock; [[ $$__r -gt 0 ]] && exit $$__r; echo -n ""
else
L1 = ;(
L2 = )
endif

# Recipes do not echo their commands, as if every line started with @. The
# modules' own makefiles are not affected: their commands still reach log/.
.SILENT:

# =================================================
# help
# =================================================
.PHONY: help
help:
	echo "make help                display this help"
	echo "make info                print prefix and other flags"
	echo "make print-<var>         prints a make var (e.g. print-TARGET)"
	echo
	echo "make all                 build and install all"
	echo "make all-dist            all, plus what the release packages add: sdks, vbcc, vlink, zlib, libpng, flexcat"
	echo "make check-package       check installed tools, SDK headers and runtimes after all-dist"
	echo "make min                 build only the compiler and its runtimes (no gdb, gprof, libnix4.library)"
	echo "make m68k-amigaos-native build all and the sdks to run on AmigaOS, with this toolchain, into NATIVE_PREFIX"
	echo "make m68k-amigaos-native-lha  package them as an .lha archive"
	echo "make <target>            builds a target: binutils, gcc, gprof, fd2pragma, ira, flexcat, sfdc, vasm, vbcc, vlink, libgcc, libpthread, ndk, ndk13, zlib, libpng, libfreetype2"
	echo "make <runtime>           newlib, libnix, ixemul, ixemul-full, clib2 or clib4, depending on TARGET (see doc/build.md)"
	echo "make clean               remove the build folder"
	echo "make clean-<target>      remove the target's build folder"
	echo "make package             package the prefix folder for the destination host"
	echo "make package-lha         package the prefix folder as an .lha archive"
	echo "make volamos             install the volamos simulator used by the testsuite, as all does"
	echo "make check               run the pre-release tests (doc/testing.md)"
	echo "make check-fast          run the quick tests; with check-gcc-fast, what CI runs on every build"
	echo "make check-gcc-fast      run gcc's quick testsuites, amigaos.exp and m68k.exp"
	echo "make check-gcc           run make check's gcc testsuites, check-gcc-fast too"
	echo "make check-libc          run make check's C runtime tests and libc-test"
	echo "make check-<suite>       run one testsuite: gcc-amigaos, gcc-m68k, gcc-c, gcc-c++, newlib, libnix, libc-test, examples, ..."
	echo "make update              perform git pull for all targets"
	echo "make update-<target>     perform git pull for the given target"
	echo "make sdk-<sdk>           install the sdk <sdk> (sdk/<sdk>.sdk)"
	echo "make all-sdk             install all sdks"
	echo "make b                   print each module's remote, commit and branch or tag"
	echo "make v [ref=<ref>|date=<date>]  checkout all modules at a tag, branch or commit, or as of a date; or at their branches"
	echo "make branch branch=<branch> mod=<module>  switch the module to the given branch"
	echo ""
	echo "Parameters:"
	echo "PREFIX=<path>            install directory; required once, the build tree remembers it"
	echo "NATIVE_PREFIX=<path>     install directory of m68k-amigaos-native (default: output/amigaos/<PREFIX's name>)"
	echo "TARGET=<target>          $(TARGETS) (default: m68k-amigaos)"
	echo "THREADS=no|$(THREAD_MODEL)       gcc's thread model (default: $(THREAD_MODEL))"
	echo "ADDLANG=lang,lang...     configure additional language frontends"
	echo "board=volamos/<flags>    the board of the gcc testsuites, e.g. board=volamos/-mcrt=newlib"
	echo "SIM=<path>               the simulator of every check (default: the volamos in the prefix)"

# =================================================
# all
# =================================================
# gdb is built for the native and the MinGW hosts, not for AmigaOS.
ifneq (,$(findstring amigaos,$(HOST)))
  ALL_GDB :=
else
  ALL_GDB := gdb
endif

.PHONY: all
ifneq (,$(PPC_TARGET))
all: min fd2pragma sfdc $(if $(filter ppc-warpos,$(TARGET)),libpthread)
else
all: gcc binutils $(ALL_GDB) gprof fd2pragma ira sfdc vasm libnix ixemul libgcc clib2 libpthread ndk ndk13 libnix4.library
endif
	@echo "Creating .manifest..."
	@$(MAKE) --no-print-directory manifest

# Everything the release packages have; flexcat only for the native hosts.
.PHONY: all-dist
ifneq (,$(PPC_TARGET))
all-dist: all all-sdk zlib $(if $(HOST),,flexcat)
else
all-dist: all all-sdk vbcc vlink zlib libpng $(if $(HOST),,flexcat)
endif

# The toolchain that runs on AmigaOS, built with this one in a build
# directory of its own, and installed in NATIVE_PREFIX: by default the one
# that build directory remembers, as PREFIX.  CI builds its release this way.
NATIVE_PREFIX ?= $(or $(shell cat $(BUILD)-$(TARGET)/.prefix 2>/dev/null),$(CURDIR)/output/amigaos/$(notdir $(PREFIX)))
NATIVE_MAKE = env PATH='$(START_PATH)' $(MAKE) HOST=$(TARGET) PREFIX=$(NATIVE_PREFIX) BOOTSTRAP_PREFIX=$(PREFIX)

# Removed from NATIVE_PREFIX, which has the short names only, as the AmigaOS
# toolchains always had: the target-prefixed names; c++ and ld.bfd, the same
# programs as g++ and ld; elfedit, readelf and lto-dump, tools for toolchain
# developers; and share: the man and info pages, and gdb's pretty printers.
NATIVE_PRUNED := \
	bin/$(TARGET)-* \
	bin/c++ \
	bin/elfedit \
	bin/ld.bfd \
	bin/lto-dump \
	bin/readelf \
	$(TARGET)/bin/ld.bfd \
	$(TARGET)/bin/readelf \
	share

# + shares the jobserver, as $(MAKE) in the recipe itself would
.PHONY: m68k-amigaos-native m68k-amigaos-native-lha
m68k-amigaos-native:
	+$(NATIVE_MAKE) all all-sdk
	rm -rf $(addprefix $(NATIVE_PREFIX)/,$(NATIVE_PRUNED))

m68k-amigaos-native-lha:
	+$(NATIVE_MAKE) package-lha

# Record what was built in .manifest, in the format of .repos with the
# commit of each checkout; see scripts/manifest.  Installed to $(PREFIX), so
# that the release packages carry it.  A build from checkouts without git
# history, like the Nix package, passes the one it recorded in MANIFEST.
MANIFEST ?=
.PHONY: manifest
manifest:
ifneq (,$(strip $(MANIFEST)))
	cp $(MANIFEST) .manifest
else
	scripts/manifest > .manifest
endif
	mkdir -p $(PREFIX)
	install -m 644 .manifest $(PREFIX)/.manifest

# the compiler and the runtimes it links by default: what the testsuites need
.PHONY: min
ifneq (,$(PPC_TARGET))
min: binutils gcc ndk libgcc
else
min: binutils gcc libnix libgcc ixemul
endif

.PHONY: build-target-tools
build-target-tools: $(TARGET_BUILD_TOOLS_PREREQ)

# =================================================
# clean
# =================================================
.PHONY: clean
clean: clean-gcc clean-binutils clean-lha clean-fd2pragma clean-ira clean-flexcat clean-sfdc clean-vasm clean-vbcc clean-vlink clean-libnix clean-ixemul clean-clib2 clean-libpthread clean-newlib clean-ndk clean-gmp clean-mpc clean-mpfr
	rm -rf $(BUILD)
	rm -rf *.log
	mkdir -p $(BUILD)

.PHONY: clean-gcc
clean-gcc:
	rm -rf $(BUILD)/gcc

.PHONY: clean-gmp
clean-gmp:
	rm -rf $(PROJECTS)/gcc/gmp $(PROJECTS)/binutils/gmp

.PHONY: clean-mpc
clean-mpc:
	rm -rf $(PROJECTS)/gcc/mpc

.PHONY: clean-mpfr
clean-mpfr:
	rm -rf $(PROJECTS)/gcc/mpfr $(PROJECTS)/binutils/mpfr

.PHONY: clean-libgcc
clean-libgcc:
	rm -rf $(BUILD)/gcc/$(TARGET)
	rm -rf $(BUILD)/gcc/_libgcc_done $(BUILD)/gcc/_libstdcxx_headers

.PHONY: clean-binutils
clean-binutils:
	rm -rf $(BUILD)/binutils $(BUILD_TOOLS)/m68k-gas

.PHONY: clean-gprof
clean-gprof:
	rm -rf $(BUILD)/binutils/gprof

.PHONY: clean-fd2pragma
clean-fd2pragma:
	rm -rf $(BUILD)/fd2pragma

.PHONY: clean-ira
clean-ira:
	rm -rf $(BUILD)/ira

.PHONY: clean-flexcat
clean-flexcat:
	rm -rf $(BUILD)/flexcat

.PHONY: clean-sfdc
clean-sfdc:
	rm -rf $(BUILD)/sfdc

.PHONY: clean-lha
clean-lha:
	rm -rf $(BUILD)/lha

.PHONY: clean-vasm
clean-vasm:
	rm -rf $(BUILD)/vasm

.PHONY: clean-vbcc
clean-vbcc:
	rm -rf $(BUILD)/vbcc

.PHONY: clean-vlink
clean-vlink:
	rm -rf $(BUILD)/vlink

.PHONY: clean-ndk
clean-ndk:
	rm -rf $(BUILD)/ndk*

.PHONY: clean-libnix
clean-libnix:
	rm -rf $(BUILD)/libnix

.PHONY: clean-ixemul
clean-ixemul:
	rm -rf $(BUILD)/ixemul

.PHONY: clean-clib2
clean-clib2:
	rm -rf $(BUILD)/clib2

ifeq ($(TARGET),ppc-amigaos)
clean: clean-clib4
.PHONY: clean-clib4
clean-clib4:
	rm -rf $(BUILD)/clib4
endif

.PHONY: clean-libpthread
clean-libpthread:
	rm -rf $(BUILD)/libpthread

.PHONY: clean-newlib
clean-newlib:
	rm -rf $(BUILD)/newlib

# Package native builds for the build machine and cross builds for the machine
# on which the produced tools run.  PACKAGE_PLATFORM may be overridden for a
# more user-facing platform label without changing the configured HOST.
ifeq (,$(HOST))
  # short CPU-first cpu-os pair (x86_64-linux, arm64-darwin), stable across
  # distros unlike a full config triple; cross/hosted builds use $(HOST) below
  PACKAGE_PLATFORM ?= $(shell uname -m)-$(shell uname -s | tr '[:upper:]' '[:lower:]')
else
  PACKAGE_PLATFORM ?= $(HOST)
endif
PACKAGE_FORMAT ?= tar.xz
PACKAGE_BASENAME ?= $(TARGET)-gcc-$(PACKAGE_VERSION)-$(PACKAGE_PLATFORM)
PACKAGE_FILENAME ?= $(PACKAGE_BASENAME).$(PACKAGE_FORMAT)
PACKAGE_LHA ?= lha
PACKAGE_ROOT := $(dir $(abspath $(PREFIX)))
PACKAGE_DIR := $(notdir $(abspath $(PREFIX)))
WITH_SDK ?= 0
ifneq (,$(PPC_TARGET))
  SDK_INSTALLER := $(BUILD)/ndk-include/install-sdk.sh
  ifneq ($(WITH_SDK),1)
    PACKAGE_ROOT := $(BUILD)/package
    PACKAGE_STAGE := $(PACKAGE_ROOT)/$(PACKAGE_DIR)
  endif
endif

.PHONY: package package-lha
package-lha: PACKAGE_FORMAT=lha
package-lha: package

ifeq ($(TARGET),ppc-warpos)
# A prefix from an earlier build may still contain the GCC 9 SDK libraries.
.PHONY: check-warpos-libs
package check-package: check-warpos-libs
check-warpos-libs:
	cmp "$$($(CHECK_CC) -print-libgcc-file-name)" "$(CHECK_PREFIX)/$(TARGET)/lib/libgccwos.a"
	@for file in $(BUILD)/ndk-include/gg/$(TARGET)/{lib,newlib/lib}/*.a; do \
	  test -f "$$file" || continue; \
	  dest="$(CHECK_PREFIX)/$(TARGET)/$${file#*/gg/$(TARGET)/}"; \
	  if test -f "$$dest" && cmp -s "$$file" "$$dest"; then \
	    echo "Prebuilt SDK file $$dest. Rebuild WarpOS with a fresh prefix." >&2; exit 1; \
	  fi; \
	done
endif

package:
	test -n "$(GCC_VERSION)" || { echo "GCC_VERSION is empty - run make update first"; exit 1; }
ifdef PACKAGE_STAGE
	# Omit files matching the base SDK, keeping the compiler, runtimes and
	# separately installed add-ons even where they share an include directory.
	test -x "$(SDK_INSTALLER)" && test -f "$(BUILD)/ndk-include_ndk" && test -d "$(BUILD)/ndk-include/$(TARGET)" || { echo "Run make ndk first"; exit 1; }
	test -n "$(PACKAGE_DIR)" && test "$(abspath $(PREFIX))" != "$(abspath $(PACKAGE_STAGE))" || exit 1
	rm -rf "$(PACKAGE_STAGE)"
	mkdir -p "$(PACKAGE_STAGE)"
	rsync -rcl --compare-dest="$(BUILD)/ndk-include/" "$(PREFIX)/" "$(PACKAGE_STAGE)/"
	install -m 755 "$(SDK_INSTALLER)" "$(PACKAGE_STAGE)/install-sdk.sh"
endif
	$(L0)"package $(notdir $(PACKAGE_FILENAME))"$(L1) case "$(PACKAGE_FORMAT)" in \
	  tar.xz) \
	    XZ_OPT=-T0 tar -C "$(PACKAGE_ROOT)" -cJf "$(abspath $(PACKAGE_FILENAME))" "$(PACKAGE_DIR)"; \
	    ;; \
	  lha) \
	    command -v "$(PACKAGE_LHA)" >/dev/null || { echo "$(PACKAGE_LHA) is required for PACKAGE_FORMAT=lha"; exit 1; }; \
	    rm -f "$(abspath $(PACKAGE_FILENAME))"; \
	    cd "$(PACKAGE_ROOT)" && "$(PACKAGE_LHA)" aq "$(abspath $(PACKAGE_FILENAME))" "$(PACKAGE_DIR)"; \
	    ;; \
	  *) \
	    echo "unsupported PACKAGE_FORMAT=$(PACKAGE_FORMAT); use tar.xz or lha"; \
	    exit 2; \
	    ;; \
	esac $(L2)

# Run against the installed compiler, or the tree unpacked by CI.
CHECK_PREFIX ?= $(PREFIX)
CHECK_DIR := $(BUILD)/check-package
CHECK_CC = "$(CHECK_PREFIX)/bin/$(TARGET)-gcc"
CHECK_CXX = "$(CHECK_PREFIX)/bin/$(TARGET)-g++"

.PHONY: check-link check-package
check-link check-package: export PATH := $(CHECK_PREFIX)/bin:$(PATH)
check-link:
	mkdir -p "$(CHECK_DIR)"
ifneq (,$(PPC_TARGET))
	sysroot=$$($(CHECK_CC) -print-sysroot) && test -n "$$sysroot" && \
	  [[ "$$(realpath "$$sysroot")/" == "$$(realpath "$(CHECK_PREFIX)")/"* ]]
endif
	@printf '%s\n' '#include <stdio.h>' \
	  'int main(void) { return puts("Hello") < 0; }' | $(CHECK_CC) -O2 -x c -o "$(CHECK_DIR)/hello-c" -
	@printf '%s\n' '#include <iostream>' \
	  '#include <string>' \
	  'static_assert(_GLIBCXX_RELEASE == __GNUC__, "C++ headers and compiler must match");' \
	  '#if defined(__WARPOS__) && defined(__GTHREADS)' \
	  '#include <mutex>' \
	  'static_assert(alignof(__gthread_mutex_t) >= alignof(void *));' \
	  '#endif' \
	  'int main() { std::cout << std::string("Hello") << std::endl; }' | $(CHECK_CXX) -std=c++17 -O2 -x c++ -Wl,-Map,"$(CHECK_DIR)/cxx.map" -o "$(CHECK_DIR)/hello-cxx" -
	# Check that the SDK did not shadow this compiler's libstdc++.
	grep -Fq "/lib/gcc/$(TARGET)/$$($(CHECK_CXX) -dumpversion)/libstdc++.a(" "$(CHECK_DIR)/cxx.map"
	@printf '%s\n' '#include <expected>' \
	  '#include <span>' \
	  '#ifdef __WARPOS__' \
	  '#include <filesystem>' \
	  '#include <format>' \
	  '#endif' \
	  'int main() {' \
	  '  int data[] = {1, 2, 3};' \
	  '  std::expected<int, int> value{std::span(data).back()};' \
	  '#ifdef __WARPOS__' \
	  '  return !std::filesystem::exists(std::format("RAM:{}", value.value()));' \
	  '#else' \
	  '  return value.value() != 3;' \
	  '#endif' \
	  '}' | $(CHECK_CXX) -std=c++23 -O2 -x c++ -o "$(CHECK_DIR)/hello-cxx23" -
	@printf '%s\n' '#include <objc/Object.h>' \
	  '#include <objc/runtime.h>' \
	  '@interface Hello : Object @end' \
	  '@implementation Hello @end' \
	  'int main(void) { return objc_getClass("Hello") == Nil; }' > "$(CHECK_DIR)/hello.m"
	$(CHECK_CC) -O2 "$(CHECK_DIR)/hello.m" -lobjc -o "$(CHECK_DIR)/hello-objc"
ifeq ($(TARGET),ppc-morphos)
	$(CHECK_CC) -mclib=newlib -O2 "$(CHECK_DIR)/hello.m" -lobjc -o "$(CHECK_DIR)/hello-objc-newlib"
	@printf '%s\n' '#include <cstdlib>' \
	  '#include <iostream>' \
	  '#include <newlib.h>' \
	  '#include <string>' \
	  'static thread_local std::string number("42");' \
	  'int main() { std::cout << std::atoi(number.c_str()) << std::endl; }' > "$(CHECK_DIR)/newlib.cc"
	set -e; for model in '' -mbaserel32 -mresident32; do \
	  dir=$$($(CHECK_CC) -mclib=newlib $$model -print-multi-directory); \
	  case "$$model" in '') test "$$dir" = newlib ;; *) test "$$dir" = libb32/newlib ;; esac; \
	  $(CHECK_CXX) -mclib=newlib $$model -std=c++17 -O2 -Wl,-Map,"$(CHECK_DIR)/newlib.map" \
	    "$(CHECK_DIR)/newlib.cc" -o "$(CHECK_DIR)/hello-newlib$$model"; \
	  grep -Fq "/lib/$$dir/libc.a(" "$(CHECK_DIR)/newlib.map"; \
	  grep -Fq "/lib/gcc/$(TARGET)/$$($(CHECK_CXX) -dumpversion)/$$dir/libstdc++.a(" "$(CHECK_DIR)/newlib.map"; \
	done
	@printf '%s\n' '#include <string>' \
	  'int main() { try { throw std::string("Hello"); } catch (const std::string &s) { return s.empty(); } }' | $(CHECK_CXX) -noixemul -mbaserel32 -O2 -x c++ -o "$(CHECK_DIR)/hello-libnix" -
endif
	file "$(CHECK_DIR)"/hello-{c,cxx,objc}

PACKAGE_CRT_m68k-amigaos := -mcrt=newlib -mcrt=nix20 -mcrt=nix13 -mcrt=library -mcrt=ixemul -mcrt=clib2
PACKAGE_CRT_ppc-amigaos := -mcrt=newlib -mcrt=clib2 -mcrt=clib2-ts -mcrt=clib4
PACKAGE_CRT_ppc-morphos := -mclib=ixemul -mclib=libnix -mclib=newlib
PACKAGE_CRT_ppc-warpos := -mclib=newlib

check-package: check-link
	set -e; for tool in fd2pragma fd2sfd flexcat sfdc; do test -x "$(CHECK_PREFIX)/bin/$$tool"; done
	@printf '%s\n' '#include <exec/types.h>' \
	  '#include <SDI_compiler.h>' \
	  '#include <libraries/mui.h>' \
	  '#include <mui/NList_mcc.h>' \
	  '#if defined(__amigaos4__) || defined(__MORPHOS__)' \
	  '#include <proto/codesets.h>' \
	  '#endif' \
	  '#ifdef __amigaos4__' \
	  '#include <stddef.h>' \
	  '#include <proto/amissl.h>' \
	  '#include <proto/amisslmaster.h>' \
	  '#include <proto/guigfx.h>' \
	  '#include <proto/render.h>' \
	  '_Static_assert(offsetof(struct CodesetsIFace, CodesetsConvertUTF32toUTF16)' \
	  '               == sizeof(struct InterfaceData) + 5 * sizeof(void *),' \
	  '               "Missing reserved Codesets interface slot");' \
	  '#endif' | $(CHECK_CC) -x c -fsyntax-only -
	@printf '%s\n' '#include <math.h>' \
	  '#include <stdio.h>' \
	  '#include <stdlib.h>' \
	  'int main(int argc, char **argv) {' \
	  '  double value = strtod(argc > 1 ? argv[1] : "4", NULL);' \
	  '  return printf("%g\n", sqrt(value)) < 0;' \
	  '}' > "$(CHECK_DIR)/runtime.c"
	set -e; for crt in $(PACKAGE_CRT_$(TARGET)); do \
	  $(CHECK_CC) $$crt $(if $(filter ppc-amigaos,$(TARGET)),-athread=native) -O2 -fno-builtin \
	    "$(CHECK_DIR)/runtime.c" -lm -o "$(CHECK_DIR)/hello$$crt"; \
	done
	@printf '%s\n' '#include <zlib.h>' 'int main(void) { return !zlibVersion(); }' | \
	  $(CHECK_CC) -x c - -lz -o "$(CHECK_DIR)/hello-zlib"
ifneq ($(TARGET),ppc-warpos)
	@printf '%s\n' '#include <SDL/SDL.h>' 'int main(int argc, char **argv) { return SDL_Init(0); }' | \
	  $(CHECK_CC) $(if $(filter m68k-amigaos,$(TARGET)),-m68040 -mhard-float -mcrt=nix20 -I"$(CHECK_PREFIX)/usr/include" -L"$(CHECK_PREFIX)/usr/lib") \
	    -x c - -lSDL -o "$(CHECK_DIR)/hello-sdl"
endif
ifeq ($(TARGET),ppc-morphos)
	# Force one stub from each add-on into the link. A resident link can
	# succeed with the flat archive, so check the selected multilib too.
	@set -e; for crt in ixemul libnix newlib; do for model in '' -mresident32; do \
	  dir=$$($(CHECK_CC) -mclib=$$crt $$model -print-multi-directory); \
	  printf '%s\n' '#include <SDL/SDL.h>' 'int main(int argc, char **argv) { return SDL_Init(0); }' | \
	    $(CHECK_CC) -mclib=$$crt $$model -x c - -Wl,-Map,"$(CHECK_DIR)/sdl.map" \
	      -Wl,-u,pixelColor,-u,IMG_Load,-u,Mix_OpenAudio,-u,SDLNet_Init,-u,Sound_Init,-u,TTF_Init,-u,SMPEG_play \
	      $(addprefix -l,$(POWERSDL_ADDONS)) -lSDL -o "$(CHECK_DIR)/hello-sdl-$$crt$$model"; \
	  if test -n "$$model"; then for name in SDL $(POWERSDL_ADDONS); do \
	    grep -Fq "/lib/$$dir/lib$$name.a(" "$(CHECK_DIR)/sdl.map"; \
	  done; fi; \
	done; done
endif
ifeq ($(TARGET),ppc-amigaos)
	@printf '%s\n' '#include <SDL2/SDL.h>' 'int main(int argc, char **argv) { return SDL_Init(0); }' | \
	  $(CHECK_CC) -x c - -lSDL2 -o "$(CHECK_DIR)/hello-sdl2"
	@printf '%s\n' '#include <GL/gl.h>' 'int main(void) { glClear(GL_COLOR_BUFFER_BIT); return 0; }' | \
	  $(CHECK_CC) -x c - -lGL -o "$(CHECK_DIR)/hello-minigl"
endif
ifeq ($(TARGET),ppc-warpos)
	# The SDK and Newlib must agree on timeval in either include order.
	@set -e; for first in devices/timer.h sys/time.h; do \
	  printf '%s\n' '#include <devices/timer.h>' '#include <sys/time.h>' \
	    'static_assert(sizeof(struct timeval) == 8);' \
	    'struct timeval t = { -1, 0 };' \
	    'time_t *seconds = &t.tv_secs;' 'suseconds_t *micros = &t.tv_micro;' | \
	    $(CHECK_CXX) -std=c++17 -include "$$first" -fsyntax-only -x c++ -; \
	done
	# WarpOS has a private tag between TASKATTR_BAT and TASKATTR_NICE.
	@printf '%s\n' '#include <powerpc/powerpc.h>' '#include <powerpc/tasksPPC.h>' \
	  '_Static_assert(TASKATTR_NICE == TASKATTR_BAT + 2, "TASKATTR_NICE");' \
	  '_Static_assert(TASKATTR_INHERITR2 == TASKATTR_TAGS + 19, "TASKATTR_INHERITR2");' \
	  '_Static_assert(TASKATTR_ATOMIC == TASKATTR_TAGS + 20, "TASKATTR_ATOMIC");' \
	  '_Static_assert(TASKATTR_NOTIFYMSG == TASKATTR_NICE + 3, "TASKATTR_NOTIFYMSG");' \
	  '_Static_assert(FPF_DISABLEALL == 0x3e0, "FPF_DISABLEALL");' \
	  '_Static_assert(FPF_ENABLEALL == 0x1f, "FPF_ENABLEALL");' | \
	  $(CHECK_CC) -fsyntax-only -x c -
	# Both explicit and CPU-implied soft float would call the wrong runtime ABI.
	@set -e; for flag in -msoft-float -mcpu=405; do \
	  if LC_ALL=C $(CHECK_CC) $$flag -fsyntax-only "$(CHECK_DIR)/runtime.c" 2>"$(CHECK_DIR)/float.log"; then \
	    echo "WarpOS unexpectedly accepted $$flag" >&2; exit 1; \
	  fi; \
	  grep -F 'WarpOS requires the hardware floating-point ABI' "$(CHECK_DIR)/float.log" || \
	    { cat "$(CHECK_DIR)/float.log" >&2; exit 1; }; \
	done
	$(CHECK_CC) -mhard-float -O2 -fno-builtin "$(CHECK_DIR)/runtime.c" -lm -o "$(CHECK_DIR)/hello-hard-float"
	# Hunk load-time relocations cannot represent half an address.
	set -e; for archive in "$(CHECK_PREFIX)/$(TARGET)/lib/"{startupwos.o,libgccwos.a} \
	  "$(CHECK_PREFIX)/$(TARGET)/newlib/lib/"{libcwos.a,libglosswos.a,libm.a,libpthread.a,libamigawos.a} \
	  "$$($(CHECK_CXX) -print-file-name=libstdc++.a)" "$$($(CHECK_CXX) -print-file-name=libsupc++.a)"; do \
	  relocs="$(CHECK_DIR)/$${archive##*/}.relocs"; \
	  $(TARGET)-readelf -r "$$archive" > "$$relocs"; \
	  grep -q R_PPC_ADDR32 "$$relocs"; \
	  if grep -E 'R_PPC_(ADDR|REL)16_(HA|LO)' "$$relocs"; then \
	    echo "Non-relocatable objects in $$archive" >&2; exit 1; \
	  fi; \
	done
	$(TARGET)-nm "$(CHECK_PREFIX)/$(TARGET)/lib/wosstart68k.o" | awk '\
	  $$1 == "U" && $$2 == "_LinkerDB" { db++ } \
	  $$1 == "U" && $$2 == "_start" { start++ } \
	  END { exit !(NR == 2 && db && start) }'
	@printf '%s\n' '#include <semaphore.h>' \
	  '#include <threads.h>' \
	  '#include <newlib.h>' \
	  '#include <regex.h>' \
	  '#include <time.h>' \
	  '#include <clib/alib_protos.h>' \
	  '_Static_assert(__NEWLIB__ >= 4, "Old WarpOS SDK headers");' \
	  'int main(void) {' \
	  '  sem_t s;' \
	  '  regex_t re;' \
	  '  if (regcomp(&re, "[a-z]+", REG_EXTENDED)) return 1;' \
	  '  regfree(&re);' \
	  '  tzset();' \
	  '  thrd_yield();' \
	  '  return sem_init(&s, 0, 1) || sem_wait(&s) || sem_post(&s)' \
	  '    || sem_destroy(&s) || !FastRand(1);' \
	  '}' | $(CHECK_CC) -O2 -D_POSIX_THREADS -x c -o "$(CHECK_DIR)/hello-warpos" - -lpthread -lamigawos
	# A broken constructor list can link successfully and crash before main.
	@if test -n "$(VOLAMOS_HOST)$(SIM)"; then \
	  set -e; for prog in hello-c hello-cxx hello-warpos; do \
	    echo "Running $$prog under Volamos"; \
	    "$(SIM_BIN)" --cpu 68040 --ppc=warpos --timeout 30 "$(CHECK_DIR)/$$prog"; \
	  done; \
	fi
endif

# =================================================
# update all projects
# =================================================

# .repos is copied once and then is the user's to edit, so a later change to default-repos
# never reaches it: name the modules whose line differs. Touching .repos keeps it as it is.
.PHONY: repos-current
repos-current:
	scripts/repos current

.PHONY: update
update: repos-current update-gcc update-binutils update-lha update-fd2pragma update-flexcat update-sfdc update-ndk
ifeq ($(TARGET),ppc-amigaos)
update: update-clib2 update-clib4
else ifeq ($(TARGET),ppc-warpos)
update: update-libpthread update-newlib
else ifeq ($(TARGET),ppc-morphos)
update: update-newlib
else ifeq ($(TARGET),m68k-amigaos)
update: update-ira update-vasm update-vbcc update-vlink update-libnix update-ixemul update-clib2 update-libc-test update-libpthread update-newlib update-netinclude
endif

# Each pulls a module checkout forward; see scripts/update-module.
.PHONY: update-gcc
update-gcc: $(PROJECTS)/gcc/configure
	@scripts/update-module $(PROJECTS)/gcc

.PHONY: update-binutils
update-binutils: $(PROJECTS)/binutils/configure
	@scripts/update-module $(PROJECTS)/binutils

.PHONY: update-lha
update-lha: $(PROJECTS)/lha/configure
	@scripts/update-module $(PROJECTS)/lha

.PHONY: update-fd2pragma
update-fd2pragma: $(PROJECTS)/fd2pragma/makefile
	@scripts/update-module $(PROJECTS)/fd2pragma

.PHONY: update-ira
update-ira: $(PROJECTS)/ira/Makefile
	@scripts/update-module $(PROJECTS)/ira

.PHONY: update-flexcat
update-flexcat: $(PROJECTS)/flexcat/src/Makefile
	@scripts/update-module $(PROJECTS)/flexcat

.PHONY: update-sfdc
update-sfdc: $(PROJECTS)/sfdc/configure
	@scripts/update-module $(PROJECTS)/sfdc

.PHONY: update-vasm
update-vasm: $(PROJECTS)/vasm/Makefile
	@scripts/update-module $(PROJECTS)/vasm

.PHONY: update-vbcc
update-vbcc: $(PROJECTS)/vbcc/Makefile
	@scripts/update-module $(PROJECTS)/vbcc

.PHONY: update-vlink
update-vlink: $(PROJECTS)/vlink/Makefile
	@scripts/update-module $(PROJECTS)/vlink

ifeq ($(TARGET),m68k-amigaos)
.PHONY: update-libnix
update-libnix: $(PROJECTS)/libnix/Makefile.m68k-amigaos
	@scripts/update-module $(PROJECTS)/libnix

.PHONY: update-ixemul
update-ixemul: $(PROJECTS)/ixemul/configure
	scripts/update-module $(PROJECTS)/ixemul
endif

ifneq (,$(filter m68k-amigaos ppc-morphos ppc-warpos,$(TARGET)))
.PHONY: update-newlib
update-newlib: $(PROJECTS)/newlib-cygwin/newlib/configure
	@scripts/update-module $(PROJECTS)/newlib-cygwin
endif

ifneq (,$(filter m68k-amigaos ppc-amigaos,$(TARGET)))
.PHONY: update-clib2
update-clib2: $(PROJECTS)/clib2/LICENSE
	@scripts/update-module $(PROJECTS)/clib2
endif

ifeq ($(TARGET),ppc-amigaos)
.PHONY: update-clib4
update-clib4: $(DOWNLOAD)/$(os4-clib4_ARCHIVE)
endif

.PHONY: update-libc-test
update-libc-test: $(PROJECTS)/libc-test/Makefile
	scripts/update-module $(PROJECTS)/libc-test

ifeq ($(TARGET),ppc-warpos)
.PHONY: update-libpthread
update-libpthread: $(DOWNLOAD)/$(warpos-ports_ARCHIVE)
else ifeq ($(TARGET),m68k-amigaos)
.PHONY: update-libpthread
update-libpthread: $(PROJECTS)/aros-stuff/pthreads/Makefile
	@scripts/update-module $(PROJECTS)/aros-stuff
endif

.PHONY: update-ndk
update-ndk: $(DOWNLOAD)/$(NDK_ARC_NAME).lha

.PHONY: update-netinclude
update-netinclude: $(PROJECTS)/amiga-netinclude/README.md
	@scripts/update-module $(PROJECTS)/amiga-netinclude

.PHONY: gcc-prerequisites
gcc-prerequisites: $(PROJECTS)/$(GMP)/configure $(PROJECTS)/$(MPFR)/configure $(PROJECTS)/$(MPC)/configure

define extract-gcc-prerequisite
	@tmp=$$(mktemp -d "$(PROJECTS)/.$(1).XXXXXX"); \
	trap 'rm -rf "$$tmp"' EXIT; \
	tar -C "$$tmp" -xf $<; \
	if ! mv "$$tmp/$(1)" "$(PROJECTS)/$(1)" 2>/dev/null; then \
		test -x "$(PROJECTS)/$(1)/configure"; \
	fi
endef

$(PROJECTS)/$(GMP)/configure: $(DOWNLOAD)/$(GMPFILE)
	$(call extract-gcc-prerequisite,$(GMP))

$(PROJECTS)/$(MPFR)/configure: $(DOWNLOAD)/$(MPFRFILE)
	$(call extract-gcc-prerequisite,$(MPFR))

$(PROJECTS)/$(MPC)/configure: $(DOWNLOAD)/$(MPCFILE)
	$(call extract-gcc-prerequisite,$(MPC))

# gmp, mpfr and mpc are always built in-tree, so the binaries do not
# depend on the distribution's versions of those libraries: gcc and
# binutils (for gdb) each get a copy in their source tree.  The copies
# are real targets so that every configure sharing a source tree, such
# as the two binutils builds of a Canadian cross, waits for the same
# single copy instead of racing it under make -j.
GCC_PREREQUISITE_SOURCES := $(PROJECTS)/gcc/gmp/configure $(PROJECTS)/gcc/mpfr/configure $(PROJECTS)/gcc/mpc/configure
BINUTILS_PREREQUISITE_SOURCES := $(PROJECTS)/binutils/gmp/configure $(PROJECTS)/binutils/mpfr/configure

$(PROJECTS)/gcc/gmp/configure $(PROJECTS)/binutils/gmp/configure: $(PROJECTS)/$(GMP)/configure
	@mkdir -p $(@D) && rsync -a --no-group --delete $(<D)/ $(@D)

$(PROJECTS)/gcc/mpfr/configure $(PROJECTS)/binutils/mpfr/configure: $(PROJECTS)/$(MPFR)/configure
	@mkdir -p $(@D) && rsync -a --no-group --delete $(<D)/ $(@D)

$(PROJECTS)/gcc/mpc/configure: $(PROJECTS)/$(MPC)/configure
	@mkdir -p $(@D) && rsync -a --no-group --delete $(<D)/ $(@D)

.PHONY: update-gmp
update-gmp:
	@rm -rf $(PROJECTS)/$(GMP) $(PROJECTS)/gcc/gmp $(PROJECTS)/binutils/gmp
	@$(MAKE) --no-print-directory $(PROJECTS)/$(GMP)/configure

.PHONY: update-mpfr
update-mpfr:
	@rm -rf $(PROJECTS)/$(MPFR) $(PROJECTS)/gcc/mpfr $(PROJECTS)/binutils/mpfr
	@$(MAKE) --no-print-directory $(PROJECTS)/$(MPFR)/configure

.PHONY: update-mpc
update-mpc:
	@rm -rf $(PROJECTS)/$(MPC) $(PROJECTS)/gcc/mpc
	@$(MAKE) --no-print-directory $(PROJECTS)/$(MPC)/configure

# =================================================
# binutils
# =================================================
CONFIG_BINUTILS = --prefix=$(PREFIX) --target=$(TARGET) $(HOST_CONFIGURE) $(CONFIG_VERSION) --disable-werror --disable-nls --without-msgpack

# Also read, convert and link m68k ELF objects.  Not on the AmigaOS host,
# where bfd's ELF code does not build: elf-sframe.c assumes uint32_t is
# unsigned int, but there it is unsigned long.
ifneq (,$(PPC_TARGET))
  CONFIG_BINUTILS += --disable-gdb --disable-sim --disable-plugins
  ifeq ($(TARGET),ppc-morphos)
    CONFIG_BINUTILS += --disable-initfini-array
  endif
else ifeq (,$(findstring amigaos,$(HOST)))
  CONFIG_BINUTILS += --enable-targets=m68k-elf
endif

# Portable release binaries: no libpython or libsource-highlight, and a static libstdc++ and libgcc
# (the MinGW package ships neither DLL).  gdb's configure rejects a host's source-highlight with a
# static libstdc++, so it must be turned off explicitly.
CONFIG_BINUTILS += --without-python --without-guile --with-static-standard-libraries --disable-source-highlight

ifeq (,$(PPC_TARGET))
  ifneq (,$(findstring mingw,$(HOST)))
    CONFIG_BINUTILS += --enable-plugins
  else ifeq ($(HOST),m68k-amigaos)
    CONFIG_BINUTILS += --disable-gdb --disable-plugins
  endif
endif

ifneq (,$(HOST))
  LD_CROSS_MAKE_ENV := bfdplugin_LTLIBRARIES= noinst_LTLIBRARIES=
  LD_CROSS_MAKE_FLAGS := -e
endif

BINUTILS_CMD := $(TARGET)-addr2line $(TARGET)-ar $(TARGET)-as $(TARGET)-c++filt \
	$(TARGET)-ld $(TARGET)-nm $(TARGET)-objcopy $(TARGET)-objdump $(TARGET)-ranlib \
	$(TARGET)-readelf $(TARGET)-size $(TARGET)-strings $(TARGET)-strip
BINUTILS := $(patsubst %,$(PREFIX)/bin/%$(EXEEXT), $(BINUTILS_CMD))

.PHONY: binutils
binutils: $(BUILD)/binutils/_done

$(BUILD)/binutils/_done: $(BUILD)/binutils/Makefile $(shell find 2>/dev/null $(PROJECTS)/binutils -not \( -path $(PROJECTS)/binutils/.git -prune \) -not \( -path $(PROJECTS)/binutils/gprof -prune \) -not \( -path $(PROJECTS)/binutils/gmp -prune \) -not \( -path $(PROJECTS)/binutils/mpfr -prune \) -type f)
	$(L0)"make binutils bfd"$(L1)$(MAKE) -C $(BUILD)/binutils all-bfd $(L2)
	$(L0)"make binutils gas"$(L1)$(MAKE) -C $(BUILD)/binutils all-gas $(L2)
	$(L0)"make binutils binutils"$(L1)$(MAKE) -C $(BUILD)/binutils all-binutils $(L2)
	$(L0)"make binutils ld"$(L1)$(LD_CROSS_MAKE_ENV) $(MAKE) $(LD_CROSS_MAKE_FLAGS) -C $(BUILD)/binutils all-ld $(L2)
	$(L0)"install binutils"$(L1)$(MAKE) -C $(BUILD)/binutils install-strip-gas install-strip-binutils $(L2)
	$(L0)"install binutils ld"$(L1)$(LD_CROSS_MAKE_ENV) $(MAKE) $(LD_CROSS_MAKE_FLAGS) -C $(BUILD)/binutils install-strip-ld $(L2)
	echo "done" >$@

# A hosted build finds the bootstrap's ar and ranlib by their prefixed names,
# in the wrapper directory on PATH.
$(BUILD)/binutils/Makefile: $(PROJECTS)/binutils/configure $(BINUTILS_PREREQUISITE_SOURCES) | $(PREFIX_STAMP) $(TARGET_PREFIXED_EXEC_WRAPPERS)
	mkdir -p $(BUILD)/binutils
	$(L0)"configure binutils"$(L1) cd $(BUILD)/binutils && $(E) $(PROJECTS)/binutils/configure $(CONFIG_BINUTILS) $(L2)

$(PROJECTS)/binutils/configure:
	scripts/repos clone binutils 16

# gdb

.PHONY: gdb
gdb: $(BUILD)/binutils/_gdb

$(BUILD)/binutils/_gdb: $(BUILD)/binutils/_done
	$(L0)"make binutils configure gdb"$(L1)$(MAKE) -C $(BUILD)/binutils configure-gdb $(L2)
	$(L0)"make binutils gdb libs"$(L1)$(MAKE) -C $(BUILD)/binutils/gdb all-lib $(L2)
	$(L0)"make binutils gdb"$(L1)$(MAKE) -C $(BUILD)/binutils all-gdb $(L2)
	$(L0)"install binutils gdb"$(L1)$(MAKE) -C $(BUILD)/binutils install-strip-gas install-strip-binutils install-strip-gdb $(L2)
	$(L0)"install binutils ld"$(L1)$(LD_CROSS_MAKE_ENV) $(MAKE) $(LD_CROSS_MAKE_FLAGS) -C $(BUILD)/binutils install-strip-ld $(L2)
	echo "done" >$@

# gprof

CONFIG_GPROF := --prefix=$(PREFIX) --target=$(TARGET) $(HOST_CONFIGURE) $(CONFIG_VERSION) --disable-werror

.PHONY: gprof
gprof: $(BUILD)/binutils/_gprof

$(BUILD)/binutils/_gprof: $(BUILD)/binutils/gprof/Makefile $(shell find 2>/dev/null $(PROJECTS)/binutils/gprof -type f)
	$(L0)"make gprof"$(L1)$(MAKE) -C $(BUILD)/binutils/gprof all $(L2)
	$(L0)"install gprof"$(L1)$(MAKE) -C $(BUILD)/binutils/gprof install $(L2)
	echo "done" >$@

$(BUILD)/binutils/gprof/Makefile: $(PROJECTS)/binutils/configure $(BUILD)/binutils/_done
	mkdir -p $(BUILD)/binutils/gprof
	$(L0)"configure gprof"$(L1) cd $(BUILD)/binutils/gprof && $(E) $(PROJECTS)/binutils/gprof/configure $(CONFIG_GPROF) $(L2)

# gcc

GCC_LANGUAGES := c,c++
# The classic AmigaOS hosted toolchain omits the 30 MB cc1obj.
ifneq ($(HOST),m68k-amigaos)
  GCC_LANGUAGES := $(GCC_LANGUAGES),objc
endif
ifneq (,$(ADDLANG))
  GCC_LANGUAGES := $(GCC_LANGUAGES),$(ADDLANG)
endif
# The OS4 driver links libgcc_eh.a, built alongside libgcc.so.
CONFIG_GCC = --prefix=$(PREFIX) --target=$(TARGET) $(HOST_CONFIGURE) $(CONFIG_VERSION) --enable-languages=$(GCC_LANGUAGES) --enable-version-specific-runtime-libs --disable-libssp --disable-nls --without-zstd  \
	$(if $(filter ppc-amigaos,$(TARGET)),,--disable-shared) --enable-threads=$(THREADS)
ifneq (,$(PPC_TARGET))
  PPC_GCC_CONFIG := --disable-bootstrap --disable-fixincludes --disable-libstdcxx-pch \
	--disable-libquadmath --disable-libgomp --disable-libsanitizer --with-plugin-ld=no
  # GCC needs a path below the prefix to relocate its sysroot with the driver.
  ifneq (,$(filter ppc-amigaos ppc-warpos,$(TARGET)))
    PPC_GCC_CONFIG += --with-sysroot=$(PREFIX)/. --with-build-sysroot=$(PREFIX)
  endif
  ifeq ($(TARGET),ppc-amigaos)
    PPC_GCC_CONFIG += --with-dwarf2 --disable-tls --enable-lto --disable-c++tools
    # Native AmigaOS thread objects cannot be passed to clib4's pthread functions.
    export glibcxx_cv_PTHREAD_COND_CLOCKWAIT := no
    GCC_TARGET_PREREQ += $(BUILD)/clib2/_done $(BUILD)/clib4/_done
  else ifeq ($(TARGET),ppc-morphos)
    GCC_TARGET_PREREQ += $(BUILD)/newlib/_done
    PPC_GCC_CONFIG += --with-sysroot=$(PREFIX)/$(TARGET) --with-build-sysroot=$(PREFIX)/$(TARGET) \
      --disable-sjlj-exceptions --enable-multilib
  else ifeq ($(TARGET),ppc-warpos)
    PPC_GCC_CONFIG += --disable-multilib --disable-initfini-array
  endif
  CONFIG_GCC += $(PPC_GCC_CONFIG)
  GCC_PREREQUISITE_SOURCES += $(BUILD)/ndk-include_ndk
else
# m68k has no __float128, so libquadmath's configure decides to build
# nothing; skip its 14 multilib configure runs.
CONFIG_GCC += --disable-libquadmath
# libstdc++: no wide streams and locale facets, which every program with
# iostreams would link.
CONFIG_GCC += --disable-wchar_t
# libstdc++: no experimental filesystem TS, and only the "C" locale.
CONFIG_GCC += --disable-libstdcxx-filesystem-ts --enable-clocale=newlib
endif
CONFIG_GCC += --with-gcc-major-version-only
# How much gcc checks itself for bugs, which it reports as internal compiler
# errors.  More checks make it slower, but don't change the code it generates.
#GCC_CHECKING ?= no         # no checks: a bug in gcc can generate wrong code unnoticed
#GCC_CHECKING ?= yes        # for testing changes to gcc: also checks its data structures
#GCC_CHECKING ?= yes,rtl    # slow: also every RTL access, for changes to the m68k backend
#GCC_CHECKING ?= yes,rtl,df # very slow: also data-flow information, such as register liveness
#GCC_CHECKING ?= release    # gcc's default for releases: only assertions and other cheap checks
# The last value used in this build tree, or else release.
GCC_CHECKING ?= $(or $(patsubst --enable-checking=%,%,$(filter --enable-checking=%,$(file <$(BUILD)/gcc.configure))),release)
CONFIG_GCC += --enable-checking=$(GCC_CHECKING)

ifeq (,$(PPC_TARGET))
ifneq ($(HOST),$(TARGET))
  CONFIG_GCC += --with-headers=$(PROJECTS)/newlib-cygwin/newlib/libc/sys/amigaos/include/
endif
endif

ifneq (,$(findstring mingw,$(HOST)))
# A MinGW-hosted compiler run through Wine canonicalizes Unix system-header
# paths to Z:/... in dependency files.  Those drive-letter paths are not valid
# prerequisites for the Unix make process building the target libraries.
# Also omit libstdc++'s prebuilt standard-header files: their output paths
# exceed the Windows path limit in deep CI workspaces.  This does not disable
# PCH support in the compiler itself.
CONFIG_GCC += --disable-canonical-system-headers --disable-libstdcxx-pch
endif

ifeq (,$(HOST))
  CONFIG_GCC += --with-stage1-ldflags="-dynamic-libgcc -dynamic-libstdc++" --with-boot-ldflags="-dynamic-libgcc -dynamic-libstdc++"
else
  CONFIG_GCC += --disable-werror
endif
ifeq ($(HOST),m68k-amigaos)
# AmigaOS cannot load shared objects: skip libcc1 (gdb's compile plugin).
# GCC leaves out lto-plugin by itself and keeps lto1/lto-wrapper, so -flto
# still works.  Host programs are static anyway; don't add
# -static-libstdc++ -static-libgcc to their links.
CONFIG_GCC += --disable-libcc1 --without-static-standard-libraries
# The bootstrap toolchain may predate C++ linkage fixes in the AmigaOS
# headers, and older libnix versions (including the bootstrap image's)
# declare popen/pclose without a usable pair; GCC uses them only in a
# debugging helper.  Keep GCC's optional host probes from enabling those
# paths; this affects only the compiler executables that run on HOST.
GCC_HOST_CONFIGURE_ENV := host_configargs="ac_cv_func_clock_gettime=no ac_cv_func_getrlimit=no ac_cv_func_pclose=no ac_cv_func_popen=no ac_cv_func_setrlimit=no"
endif

GCC_CMD := $(TARGET)-c++ $(TARGET)-g++ $(TARGET)-gcc-$(GCC_DIR_VERSION) $(TARGET)-gcc-nm \
	$(TARGET)-gcov $(TARGET)-gcov-tool $(TARGET)-cpp $(TARGET)-gcc $(TARGET)-gcc-ar \
	$(TARGET)-gcc-ranlib $(TARGET)-gcov-dump
GCC := $(patsubst %,$(PREFIX)/bin/%$(EXEEXT), $(GCC_CMD))

ifneq (,$(strip $(HOST_TOOL_PREFIX)))
GCC_HOST_TOOLS := AR="$(HOST_TOOL_PREFIX)ar" AS="$(HOST_TOOL_PREFIX)as" \
	LD="$(HOST_TOOL_PREFIX)ld" NM="$(HOST_TOOL_PREFIX)nm" \
	OBJCOPY="$(HOST_TOOL_PREFIX)objcopy" OBJDUMP="$(HOST_TOOL_PREFIX)objdump" \
	RANLIB="$(HOST_TOOL_PREFIX)ranlib" READELF="$(HOST_TOOL_PREFIX)readelf" \
	STRIP="$(HOST_TOOL_PREFIX)strip"
endif
ifneq (,$(HOST))
  GCC_BUILD_MAKE_FLAGS := CFLAGS_FOR_BUILD="$(BUILD_CFLAGS)" CXXFLAGS_FOR_BUILD="$(BUILD_CXXFLAGS)" LDFLAGS_FOR_BUILD="$(BUILD_LDFLAGS)"
  # GCC's EXTRA_BUILD_FLAGS overrides the host flags propagated through
  # BASE_FLAGS_TO_PASS when recursing into build-machine C++ libraries.  GCC 16
  # otherwise compiles build-libcpp with HOST CXXFLAGS (for example -mcrt=nix20)
  # even though it correctly selects CXX_FOR_BUILD as the compiler.
  GCC_BUILD_MAKE_FLAGS += EXTRA_BUILD_FLAGS='CFLAGS="$(BUILD_CFLAGS)" CXXFLAGS="$(BUILD_CXXFLAGS)" LDFLAGS="$(BUILD_LDFLAGS)"'
  GCC_FOR_TARGET_BUILD := $(TARGET_CC_COMMAND_FOR_BUILD)
  ifneq (,$(strip $(TARGET_RUNNER_WRAPPER_DIR)))
    # GCC's Canadian-cross top-level make defaults GCC_FOR_TARGET to the installed
    # target compiler.  It is not installed until install-gcc, so run the hosted
    # driver from GCC's build directory while all-gcc creates its specs instead.
    GCC_FOR_TARGET_BUILD := $(HOST_RUNNER) ./xgcc$(EXEEXT) -B./ \
        -B$(PREFIX)/$(TARGET)/bin/ -isystem $(PREFIX)/$(TARGET)/include \
        -isystem $(PREFIX)/$(TARGET)/sys-include -L$(BUILD)/gcc/ld
  endif
  ifneq (,$(strip $(GCC_FOR_TARGET_BUILD)))
    GCC_BUILD_MAKE_FLAGS += GCC_FOR_TARGET="$(GCC_FOR_TARGET_BUILD)"
  endif
  GCC_TARGET_PREREQ += $(TARGET_EXEC_WRAPPERS) $(TARGET_COMPILER_WRAPPERS) $(TARGET_PREFIXED_EXEC_WRAPPERS)
  ifneq (,$(strip $(GCC_FOR_TARGET_BUILD)))
    GCC_TARGET_MAKE_FLAGS += GCC_FOR_TARGET="$(GCC_FOR_TARGET_BUILD)" \
        CC_FOR_TARGET="$(TARGET_CC_COMMAND_FOR_BUILD)" \
        CXX_FOR_TARGET="$(TARGET_CXX_COMMAND_FOR_BUILD)" \
        AR_FOR_TARGET="$(TARGET_AR_FOR_BUILD)" \
        RANLIB_FOR_TARGET="$(TARGET_RANLIB_FOR_BUILD)"
    ifneq (,$(strip $(TARGET_RUNNER_WRAPPER_DIR)))
      # GCC discovers the remaining target tools by running the hosted compiler.
      # A Windows compiler prints CRLF-terminated Z:/ paths, which the Unix parent
      # make cannot execute.  Keep every directly invoked target tool behind the
      # HOST_RUNNER wrappers; use GCC's archive wrappers so LTO plugin handling is
      # retained.
      GCC_TARGET_CONFIGURE_ENV := \
          AR_FOR_TARGET="$(TARGET_RUNNER_WRAPPER_DIR)/$(TARGET)-ar" \
          AS_FOR_TARGET="$(TARGET_RUNNER_WRAPPER_DIR)/$(TARGET)-as" \
          LD_FOR_TARGET="$(TARGET_RUNNER_WRAPPER_DIR)/$(TARGET)-ld" \
          NM_FOR_TARGET="$(TARGET_RUNNER_WRAPPER_DIR)/$(TARGET)-nm" \
          OBJCOPY_FOR_TARGET="$(TARGET_RUNNER_WRAPPER_DIR)/$(TARGET)-objcopy" \
          OBJDUMP_FOR_TARGET="$(TARGET_RUNNER_WRAPPER_DIR)/$(TARGET)-objdump" \
          RANLIB_FOR_TARGET="$(TARGET_RUNNER_WRAPPER_DIR)/$(TARGET)-ranlib" \
          READELF_FOR_TARGET="$(TARGET_RUNNER_WRAPPER_DIR)/$(TARGET)-readelf" \
          STRIP_FOR_TARGET="$(TARGET_RUNNER_WRAPPER_DIR)/$(TARGET)-strip"
      GCC_TARGET_TOOL_ENV := \
          AR_FOR_TARGET="$(TARGET_RUNNER_WRAPPER_DIR)/$(TARGET)-gcc-ar" \
          AS_FOR_TARGET="$(TARGET_RUNNER_WRAPPER_DIR)/$(TARGET)-as" \
          LD_FOR_TARGET="$(TARGET_RUNNER_WRAPPER_DIR)/$(TARGET)-ld" \
          NM_FOR_TARGET="$(TARGET_RUNNER_WRAPPER_DIR)/$(TARGET)-gcc-nm" \
          OBJCOPY_FOR_TARGET="$(TARGET_RUNNER_WRAPPER_DIR)/$(TARGET)-objcopy" \
          OBJDUMP_FOR_TARGET="$(TARGET_RUNNER_WRAPPER_DIR)/$(TARGET)-objdump" \
          RANLIB_FOR_TARGET="$(TARGET_RUNNER_WRAPPER_DIR)/$(TARGET)-gcc-ranlib" \
          READELF_FOR_TARGET="$(TARGET_RUNNER_WRAPPER_DIR)/$(TARGET)-readelf" \
          STRIP_FOR_TARGET="$(TARGET_RUNNER_WRAPPER_DIR)/$(TARGET)-strip"
      GCC_TARGET_MAKE_FLAGS += $(GCC_TARGET_TOOL_ENV)
    endif
  endif
endif

ifeq ($(TARGET),ppc-amigaos)
  # The default is newlib. These clib2 and clib4 builds have no SPE startup files.
  GCC_BUILD_MAKE_FLAGS += MULTILIB_REQUIRED="mcrt=clib2 mcrt=clib4 mcrt=clib2/msoft-float"
endif

# The directories with the compiler's sources and headers.  gcc/ginclude has
# <stddef.h> and the other headers that gcc installs.
GCC_SUBDIRS := \
	. \
	gcc \
	gcc/analyzer \
	gcc/c \
	gcc/c-family \
	gcc/common \
	gcc/common/config/m68k \
	gcc/config \
	gcc/config/m68k \
	gcc/cp \
	gcc/diagnostics \
	gcc/ginclude \
	gcc/lto \
	gcc/objc \
	gcc/rtl-ssa \
	gcc/sym-exec \
	gcc/text-art \
	include \
	libbacktrace \
	libcody \
	libcpp \
	libcpp/include \
	libdecnumber \
	libiberty \
	lto-plugin
ifneq (,$(PPC_TARGET))
  GCC_SUBDIRS += gcc/common/config/rs6000 gcc/config/rs6000
endif
GCC_SOURCES := $(shell find 2>/dev/null $(addprefix $(PROJECTS)/gcc/,$(GCC_SUBDIRS)) -maxdepth 1 -type f)

.PHONY: gcc
gcc: $(BUILD)/gcc/_done

$(BUILD)/gcc/_done: $(BUILD)/gcc/Makefile $(GCC_SOURCES) $(HOST_RUNNER_SETUP_PREREQ) $(TARGET_RUNNER_WRAPPERS)
	$(L0)"make gcc"$(L1) $(MAKE) -C $(BUILD)/gcc $(GCC_HOST_TOOLS) $(GCC_BUILD_MAKE_FLAGS) all-gcc $(L2)
	$(L0)"install gcc"$(L1) $(MAKE) -C $(BUILD)/gcc $(GCC_HOST_TOOLS) $(GCC_BUILD_MAKE_FLAGS) install-strip-gcc $(L2)
	echo "done" >$@

$(BUILD)/gcc/Makefile: $(BUILD)/gcc.configure $(PROJECTS)/gcc/configure $(BUILD)/binutils/_done $(GCC_PREREQUISITE_SOURCES) $(TARGET_RUNNER_WRAPPERS) $(TARGET_BUILD_TOOLS_PREREQ) $(TARGET_EXEC_WRAPPERS) $(TARGET_COMPILER_WRAPPERS) $(TARGET_PREFIXED_EXEC_WRAPPERS) | $(PREFIX_STAMP)
	mkdir -p $(BUILD)/gcc
	$(L0)"configure gcc"$(L1) cd $(BUILD)/gcc && $(GCC_CONFIGURE) $(L2)

$(PROJECTS)/gcc/configure:
	scripts/repos clone gcc 16

ifneq (,$(strip $(TARGET_BUILD_TOOLS_PREREQ)))
  TARGET_BUILD_MACHINE := $(if $(strip $(BUILD_TRIPLET)),$(BUILD_TRIPLET),$(shell $(BUILD_CC) -dumpmachine 2>/dev/null))
  TARGET_BUILD_TOOL_PREFIX := $(TARGET_BUILD_MACHINE)-
  TARGET_BUILD_TOOLS_ENV := CC="$(BUILD_CC)" CXX="$(BUILD_CXX)" \
      CC_FOR_BUILD="$(BUILD_CC)" CXX_FOR_BUILD="$(BUILD_CXX)" \
      AR="$(TARGET_BUILD_TOOL_PREFIX)ar" AS="$(TARGET_BUILD_TOOL_PREFIX)as" \
      LD="$(TARGET_BUILD_TOOL_PREFIX)ld" NM="$(TARGET_BUILD_TOOL_PREFIX)nm" \
      OBJCOPY="$(TARGET_BUILD_TOOL_PREFIX)objcopy" OBJDUMP="$(TARGET_BUILD_TOOL_PREFIX)objdump" \
      RANLIB="$(TARGET_BUILD_TOOL_PREFIX)ranlib" READELF="$(TARGET_BUILD_TOOL_PREFIX)readelf" \
      STRIP="$(TARGET_BUILD_TOOL_PREFIX)strip" \
      PATH="$(TARGET_BUILD_TOOLS_PREFIX)/bin:$(PATH)"
  TARGET_BUILD_BINUTILS_CONFIG := --prefix=$(TARGET_BUILD_TOOLS_PREFIX) \
      --build=$(TARGET_BUILD_MACHINE) --host=$(TARGET_BUILD_MACHINE) \
      --target=$(TARGET) --disable-werror --disable-nls --without-msgpack \
      --disable-gdb --disable-gdbserver $(if $(PPC_TARGET),--disable-plugins,--enable-plugins)
  # This gcc builds no target libraries, so it must not link libatomic:
  # the target libraries' configure link tests use it before there is one
  TARGET_BUILD_GCC_CONFIG := --prefix=$(TARGET_BUILD_TOOLS_PREFIX) \
      --build=$(TARGET_BUILD_MACHINE) --host=$(TARGET_BUILD_MACHINE) \
      --target=$(TARGET) --enable-languages=$(GCC_LANGUAGES) \
      --enable-version-specific-runtime-libs --enable-lto \
      --disable-bootstrap --disable-libssp --disable-nls --without-zstd \
      --disable-shared --disable-werror --enable-threads=$(THREADS) \
      --disable-libatomic \
      --with-build-time-tools=$(TARGET_BUILD_TOOLS_PREFIX)/$(TARGET)/bin \
      --with-gmp=/usr --with-mpfr=/usr --with-mpc=/usr
  ifneq (,$(PPC_TARGET))
    TARGET_BUILD_GCC_CONFIG += $(filter-out --disable-bootstrap --enable-lto,$(PPC_GCC_CONFIG))
    TARGET_BUILD_HEADERS := $(BUILD)/ndk-include_ndk
  else
    TARGET_BUILD_GCC_CONFIG += --with-headers=$(PROJECTS)/newlib-cygwin/newlib/libc/sys/amigaos/include/
    TARGET_BUILD_HEADERS := $(PROJECTS)/newlib-cygwin/newlib/configure
  endif

  $(TARGET_BUILD_TOOLS_PREREQ): $(TARGET_BUILD_TOOLS_BUILD)/gcc/_done
	touch $@

  $(TARGET_BUILD_TOOLS_BUILD)/binutils/_done: $(TARGET_BUILD_TOOLS_BUILD)/binutils/Makefile
	$(L0)"make build-to-target binutils"$(L1) $(TARGET_BUILD_TOOLS_ENV) $(MAKE) -C $(TARGET_BUILD_TOOLS_BUILD)/binutils all-gas all-binutils all-ld $(L2)
	$(L0)"install build-to-target binutils"$(L1) $(TARGET_BUILD_TOOLS_ENV) $(MAKE) -C $(TARGET_BUILD_TOOLS_BUILD)/binutils install-gas install-binutils install-ld $(L2)
	touch $@

  $(TARGET_BUILD_TOOLS_BUILD)/binutils/Makefile: $(BUILD)/build-tools-binutils.configure $(PROJECTS)/binutils/configure $(BINUTILS_PREREQUISITE_SOURCES)
	mkdir -p $(@D)
	$(L0)"configure build-to-target binutils"$(L1) cd $(@D) && $(TARGET_BUILD_BINUTILS_CONFIGURE) $(L2)

  $(TARGET_BUILD_TOOLS_BUILD)/gcc/_done: $(TARGET_BUILD_TOOLS_BUILD)/gcc/Makefile $(TARGET_BUILD_TOOLS_BUILD)/binutils/_done
	$(L0)"make build-to-target gcc"$(L1) $(TARGET_BUILD_TOOLS_ENV) $(MAKE) -C $(TARGET_BUILD_TOOLS_BUILD)/gcc all-gcc $(L2)
	$(L0)"install build-to-target gcc"$(L1) $(TARGET_BUILD_TOOLS_ENV) $(MAKE) -C $(TARGET_BUILD_TOOLS_BUILD)/gcc install-gcc $(L2)
ifeq (,$(PPC_TARGET))
	if [ -d "$(TARGET_BUILD_TOOLS_PREFIX)/$(TARGET)/sys-include" ] && [ ! -L "$(TARGET_BUILD_TOOLS_PREFIX)/$(TARGET)/sys-include" ]; then \
		mv "$(TARGET_BUILD_TOOLS_PREFIX)/$(TARGET)/sys-include" "$(TARGET_BUILD_TOOLS_PREFIX)/$(TARGET)/bootstrap-sys-include"; \
	fi
	for dir in include sys-include ndk-include ndk13-include libnix ixemul clib2; do \
		ln -sfn "$(PREFIX)/$(TARGET)/$$dir" "$(TARGET_BUILD_TOOLS_PREFIX)/$(TARGET)/$$dir"; \
	done
endif
	touch $@

  $(TARGET_BUILD_TOOLS_BUILD)/gcc/Makefile: $(BUILD)/build-tools-gcc.configure $(PROJECTS)/gcc/configure $(TARGET_BUILD_HEADERS) $(TARGET_BUILD_TOOLS_BUILD)/binutils/_done
	mkdir -p $(@D)
	$(L0)"configure build-to-target gcc"$(L1) cd $(@D) && $(TARGET_BUILD_GCC_CONFIGURE) $(L2)
endif

# The configure commands above, but for gcc's version stamp (see PKGVERSION), are also kept in
# files in $(BUILD), each rewritten only when its arguments change. The configure rules depend on
# these files rather than on this Makefile, so that editing the rest of the Makefile does not
# configure and build gcc and every library again.
ifneq (,$(TARGET))
GCC_CONFIGURE = $(E) $(GCC_HOST_TOOLS) $(GCC_HOST_CONFIGURE_ENV) $(GCC_TARGET_CONFIGURE_ENV) $(PROJECTS)/gcc/configure $(CONFIG_GCC)
GCC_CONFIGURE_RECORD = $(subst $(CONFIG_VERSION),,$(GCC_CONFIGURE))
ifneq ($(file <$(BUILD)/gcc.configure),$(GCC_CONFIGURE_RECORD))
  $(file >$(BUILD)/gcc.configure,$(GCC_CONFIGURE_RECORD))
endif
endif

ifneq (,$(strip $(TARGET_BUILD_TOOLS_PREREQ)))
  TARGET_BUILD_BINUTILS_CONFIGURE = $(E) $(TARGET_BUILD_TOOLS_ENV) $(PROJECTS)/binutils/configure $(TARGET_BUILD_BINUTILS_CONFIG)
  ifneq ($(file <$(BUILD)/build-tools-binutils.configure),$(TARGET_BUILD_BINUTILS_CONFIGURE))
    $(file >$(BUILD)/build-tools-binutils.configure,$(TARGET_BUILD_BINUTILS_CONFIGURE))
  endif

  TARGET_BUILD_GCC_CONFIGURE = $(E) $(TARGET_BUILD_TOOLS_ENV) $(PROJECTS)/gcc/configure $(TARGET_BUILD_GCC_CONFIG)
  ifneq ($(file <$(BUILD)/build-tools-gcc.configure),$(TARGET_BUILD_GCC_CONFIGURE))
    $(file >$(BUILD)/build-tools-gcc.configure,$(TARGET_BUILD_GCC_CONFIGURE))
  endif
endif

# =================================================
# fd2pragma
# =================================================
ifneq (,$(findstring amigaos,$(HOST)))
FD2PRAGMA_TARGET_CFLAGS := -DFD2PRAGMA_READARGS
endif

ifneq (,$(HOST))
  FD2PRAGMA_BUILD_PREREQ := $(BUILD_TOOLS)/fd2pragma/_done
endif

.PHONY: fd2pragma
fd2pragma: $(BUILD)/fd2pragma/_done $(FD2PRAGMA_BUILD_PREREQ)

$(BUILD)/fd2pragma/_done: $(PREFIX)/bin/fd2pragma$(EXEEXT)
	@echo "done" >$@

$(PREFIX)/bin/fd2pragma$(EXEEXT): $(BUILD)/fd2pragma/fd2pragma$(EXEEXT)
	@mkdir -p $(PREFIX)/bin/
	$(L0)"install fd2pragma"$(L1) install $(BUILD)/fd2pragma/fd2pragma$(EXEEXT) $(PREFIX)/bin/ $(L2)

$(BUILD)/fd2pragma/fd2pragma$(EXEEXT): $(PROJECTS)/fd2pragma/makefile $(shell find 2>/dev/null $(PROJECTS)/fd2pragma -not \( -path $(PROJECTS)/fd2pragma/.git -prune \) -type f)
	@mkdir -p $(BUILD)/fd2pragma
	$(L0)"make fd2pragma for $(if $(HOST),$(HOST),the build host)"$(L1) cd $(PROJECTS)/fd2pragma && $(CC) -o $@ $(CFLAGS) $(FD2PRAGMA_TARGET_CFLAGS) fd2pragma.c $(LDFLAGS) $(L2)

$(BUILD_TOOLS)/fd2pragma/_done: $(BUILD_TOOLS)/fd2pragma/fd2pragma
	@mkdir -p $(BUILD_TOOLS_PREFIX)/bin
	$(L0)"install build-machine fd2pragma"$(L1) install $< $(BUILD_TOOLS_PREFIX)/bin/ $(L2)
	@echo "done" >$@

$(BUILD_TOOLS)/fd2pragma/fd2pragma: $(PROJECTS)/fd2pragma/makefile $(shell find 2>/dev/null $(PROJECTS)/fd2pragma -not \( -path $(PROJECTS)/fd2pragma/.git -prune \) -type f)
	@mkdir -p $(@D)
	$(L0)"make fd2pragma for the build machine"$(L1) cd $(PROJECTS)/fd2pragma && $(BUILD_CC) -o $@ $(BUILD_CFLAGS) fd2pragma.c $(L2)

$(PROJECTS)/fd2pragma/makefile:
	scripts/repos clone fd2pragma 4

# =================================================
# ira
# =================================================
.PHONY: ira
ira: $(BUILD)/ira/_done

$(BUILD)/ira/_done: $(PREFIX)/bin/ira$(EXEEXT)
	@echo "done" >$@

$(PREFIX)/bin/ira$(EXEEXT): $(BUILD)/ira/ira$(EXEEXT)
	@mkdir -p $(PREFIX)/bin/
	$(L0)"install ira"$(L1) install $(BUILD)/ira/ira$(EXEEXT) $(PREFIX)/bin/ $(L2)

$(BUILD)/ira/ira$(EXEEXT): $(PROJECTS)/ira/Makefile $(shell find 2>/dev/null $(PROJECTS)/ira -not \( -path $(PROJECTS)/ira/.git -prune \) -type f)
	@mkdir -p $(BUILD)/ira
	$(L0)"make ira"$(L1) cd $(PROJECTS)/ira && $(CC) -o $@ $(CFLAGS) *.c -std=c99 $(LDFLAGS) $(L2)

$(PROJECTS)/ira/Makefile:
	scripts/repos clone ira 4

# =================================================
# flexcat, for the native hosts: on Windows it needs a libiconv that the
# MinGW cross compilers don't have.  Its makefile picks the host by HOST,
# which here is the toolchain's host instead, and builds in its source tree.
# =================================================
FLEXCAT_MAKE_ARGS := OS=unix HOST=$$(uname) CC="$(CC)" DEBUG= DEBUGSYM=

.PHONY: flexcat
flexcat: $(BUILD)/flexcat/_done

$(BUILD)/flexcat/_done: $(BUILD)/flexcat/src/Makefile | $(PREFIX_STAMP)
	$(L0)"make flexcat"$(L1) $(MAKE) -C $(BUILD)/flexcat/src $(FLEXCAT_MAKE_ARGS) bootstrap all $(L2)
	@mkdir -p $(PREFIX)/bin/ $(PREFIX)/share/flexcat/
	$(L0)"install flexcat"$(L1) install $(BUILD)/flexcat/src/bin_unix/flexcat $(PREFIX)/bin/ && \
	rsync -a --no-group $(BUILD)/flexcat/src/sd/ $(PREFIX)/share/flexcat/ $(L2)
	@echo "done" >$@

$(BUILD)/flexcat/src/Makefile: $(PROJECTS)/flexcat/src/Makefile $(wildcard $(PROJECTS)/flexcat/src/*.[ch] $(PROJECTS)/flexcat/src/sd/*)
	@rsync -a --no-group $(PROJECTS)/flexcat $(BUILD)/ --exclude .git
	@touch $@

$(PROJECTS)/flexcat/src/Makefile:
	scripts/repos clone flexcat 4

# =================================================
# sfdc, with its fd2sfd script.  sfdc's fd2pragma script stays out until
# the C fd2pragma goes.
# =================================================
CONFIG_SFDC := --prefix=$(PREFIX) --target=$(TARGET)
SFDC_SCRIPTS := $(PREFIX)/bin/sfdc $(PREFIX)/bin/fd2sfd

.PHONY: sfdc
sfdc: $(BUILD)/sfdc/_done

$(BUILD)/sfdc/_done: $(SFDC_SCRIPTS)
	echo "done" >$@

$(SFDC_SCRIPTS): $(BUILD)/sfdc/Makefile
	$(L0)"make $(@F)"$(L1) $(MAKE) -C $(BUILD)/sfdc $(@F) $(L2)
	mkdir -p $(PREFIX)/bin/
	$(L0)"install $(@F)"$(L1) install $(BUILD)/sfdc/$(@F) $(PREFIX)/bin $(L2)

$(BUILD)/sfdc/Makefile: $(PROJECTS)/sfdc/configure $(shell find 2>/dev/null $(PROJECTS)/sfdc -not \( -path $(PROJECTS)/sfdc/.git -prune \)  -type f)
	@rsync -a --no-group $(PROJECTS)/sfdc $(BUILD)/ --exclude .git
	$(L0)"configure sfdc"$(L1) cd $(BUILD)/sfdc && $(E) $(BUILD)/sfdc/configure $(CONFIG_SFDC) $(L2)

$(PROJECTS)/sfdc/configure:
	scripts/repos clone sfdc 4

# =================================================
# vasm
# =================================================
VASM_CMD := vasmm68k_mot
VASM := $(patsubst %,$(PREFIX)/bin/%$(EXEEXT), $(VASM_CMD))
VASM_OUTFMTS := -DOUTAOUT -DOUTBIN -DOUTELF -DOUTGST -DOUTHANS -DOUTHUNK -DOUTIHEX -DOUTO65 -DOUTPAP -DOUTSREC -DOUTTOS -DOUTVOBJ -DOUTWOZ -DOUTXFIL

ifneq (,$(findstring amigaos,$(HOST)))
  VASM_TARGET_MAKEFILE := Makefile.68k
  VASM_TARGET_MAKE_ARGS := CC="$(CC)" LD="$(CC)" CCOUT="-o " CFLAGS="-c -O2 $(HOST_CPU_FLAGS) $(HOST_CRT_FLAGS) -DAMIGA $(VASM_OUTFMTS)" LDFLAGS="-lm $(LDFLAGS)" TARGET= TARGETEXTENSION=$(EXEEXT)
else ifneq (,$(HOST))
  VASM_TARGET_MAKEFILE := Makefile
  VASM_TARGET_MAKE_ARGS := CC="$(CC)" LD="$(CC)"
else
  VASM_TARGET_MAKEFILE := Makefile
  VASM_TARGET_MAKE_ARGS :=
endif

ifneq (,$(HOST))
  VASM_BUILD_PREREQ := $(BUILD_TOOLS)/vasm/_done
endif

.PHONY: vasm
vasm: $(BUILD)/vasm/_done $(VASM_BUILD_PREREQ)

$(BUILD)/vasm/_done: $(BUILD)/vasm/Makefile
	$(L0)"make vasm for $(if $(HOST),$(HOST),the build host)"$(L1) $(MAKE) -C $(BUILD)/vasm -f $(VASM_TARGET_MAKEFILE) CPU=m68k SYNTAX=mot $(VASM_TARGET_MAKE_ARGS) $(L2)
	@mkdir -p $(PREFIX)/bin/
	$(L0)"install vasm"$(L1) install $(BUILD)/vasm/vasmm68k_mot$(EXEEXT) $(PREFIX)/bin/ ;\
	install $(BUILD)/vasm/vobjdump$(EXEEXT) $(PREFIX)/bin/ $(L2)
	@echo "done" >$@

$(BUILD)/vasm/Makefile: $(PROJECTS)/vasm/Makefile $(shell find 2>/dev/null $(PROJECTS)/vasm -not \( -path $(PROJECTS)/vasm/.git -prune \) -type f)
	@rsync -a --no-group $(PROJECTS)/vasm $(BUILD)/ --exclude .git
	@touch $(BUILD)/vasm/Makefile

$(BUILD_TOOLS)/vasm/_done: $(BUILD_TOOLS)/vasm/Makefile
	$(L0)"make vasm for the build machine"$(L1) $(MAKE) -C $(BUILD_TOOLS)/vasm CPU=m68k SYNTAX=mot CC="$(BUILD_CC)" LD="$(BUILD_CC)" $(L2)
	@mkdir -p $(BUILD_TOOLS_PREFIX)/bin
	$(L0)"install build-machine vasm"$(L1) install $(BUILD_TOOLS)/vasm/vasmm68k_mot $(BUILD_TOOLS_PREFIX)/bin/ ;\
	install $(BUILD_TOOLS)/vasm/vobjdump $(BUILD_TOOLS_PREFIX)/bin/ $(L2)
	@echo "done" >$@

$(BUILD_TOOLS)/vasm/Makefile: $(PROJECTS)/vasm/Makefile $(shell find 2>/dev/null $(PROJECTS)/vasm -not \( -path $(PROJECTS)/vasm/.git -prune \) -type f)
	@mkdir -p $(BUILD_TOOLS)
	@rsync -a --no-group $(PROJECTS)/vasm $(BUILD_TOOLS)/ --exclude .git
	@touch $(BUILD_TOOLS)/vasm/Makefile

$(PROJECTS)/vasm/Makefile:
	scripts/repos clone vasm 4

# =================================================
# vbcc
# =================================================
VBCC_CMD := vbccm68k vprof vc
VBCC := $(patsubst %,$(PREFIX)/bin/%$(EXEEXT), $(VBCC_CMD))

vbcc: $(BUILD)/vbcc/_done

$(BUILD)/vbcc/_done: $(BUILD)/vbcc/Makefile
	$(L0)"make vbcc dtgen"$(L1) TARGET=m68k $(MAKE) -C $(BUILD)/vbcc bin/dtgen $(L2)
	@cd $(BUILD)/vbcc && echo -e "y\\ny\\nsigned char\\ny\\nunsigned char\\nn\\ny\\nsigned short\\nn\\ny\\nunsigned short\\nn\\ny\\nsigned int\\nn\\ny\\nunsigned int\\nn\\ny\\nsigned long long\\nn\\ny\\nunsigned long long\\nn\\ny\\nfloat\\nn\\ny\\ndouble\\n" >c.txt
	$(L0)"run vbcc dtgen"$(L1) cd $(BUILD)/vbcc && mkdir -p objects/m68k && bin/dtgen machines/m68k/machine.dt objects/m68k/dt.h objects/m68k/dt.c <c.txt $(L2)
	$(L0)"make vbcc"$(L1) TARGET=m68k $(MAKE) -C $(BUILD)/vbcc $(L2)
	@mkdir -p $(PREFIX)/bin/
	@rm -rf $(BUILD)/vbcc/bin/*.dSYM
	$(L0)"install vbcc"$(L1) install $(BUILD)/vbcc/bin/v* $(PREFIX)/bin/ $(L2)
	@echo "done" >$@

$(BUILD)/vbcc/Makefile: $(PROJECTS)/vbcc/Makefile $(shell find 2>/dev/null $(PROJECTS)/vbcc -not \( -path $(PROJECTS)/vbcc/.git -prune \) -type f)
	@rsync -a --no-group $(PROJECTS)/vbcc $(BUILD)/ --exclude .git
	@mkdir -p $(BUILD)/vbcc/bin
	@touch $(BUILD)/vbcc/Makefile

$(PROJECTS)/vbcc/Makefile:
	scripts/repos clone vbcc 4

# =================================================
# vlink
# =================================================
VLINK_CMD := vlink
VLINK := $(patsubst %,$(PREFIX)/bin/%$(EXEEXT), $(VLINK_CMD))

vlink: $(BUILD)/vlink/_done vbcc-target

$(BUILD)/vlink/_done: $(BUILD)/vlink/Makefile $(shell find 2>/dev/null $(PROJECTS)/vlink -not \( -path $(PROJECTS)/vlink/.git -prune \) -type f)
	$(L0)"make vlink"$(L1) cd $(BUILD)/vlink && TARGET=m68k $(MAKE) $(L2)
	@mkdir -p $(PREFIX)/bin/
	$(L0)"install vlink"$(L1) install $(BUILD)/vlink/vlink $(PREFIX)/bin/ $(L2)
	@echo "done" >$@

$(BUILD)/vlink/Makefile: $(PROJECTS)/vlink/Makefile
	@rsync -a --no-group $(PROJECTS)/vlink $(BUILD)/ --exclude .git

$(PROJECTS)/vlink/Makefile:
	scripts/repos clone vlink 4

# Always built, so the toolchain ships its own lha instead of relying
# on the host: brew only has lhasa, which cannot create archives and
# parses some options differently
LHA := $(PREFIX)/bin/lha$(EXEEXT)
ifeq (,$(HOST))
  LHA_PREREQ := $(LHA)
  LHA_FOR_BUILD ?= $(LHA)
else
  LHA_PREREQ :=
  LHA_FOR_BUILD ?= $(shell command -v lha 2>/dev/null)
endif
FD2SFD_FOR_BUILD ?= $(PREFIX)/bin/fd2sfd
SFDC_FOR_BUILD ?= $(PREFIX)/bin/sfdc

.PHONY: lha
lha: $(LHA)

$(LHA): $(BUILD)/lha/Makefile
	$(L0)"make lha"$(L1) $(MAKE) -C $(BUILD)/lha all $(L2)
	$(L0)"install lha"$(L1) mkdir -p $(PREFIX)/bin && install $(BUILD)/lha/src/lha$(EXEEXT) $(LHA) $(L2)

$(BUILD)/lha/Makefile: $(PROJECTS)/lha/configure $(shell find 2>/dev/null $(PROJECTS)/lha -not \( -path $(PROJECTS)/lha/.git -prune \) -type f)
	@rm -rf $(BUILD)/lha && mkdir -p $(BUILD)/lha
	$(L0)"configure lha"$(L1) cd $(BUILD)/lha && $(PROJECTS)/lha/configure $(HOST_CONFIGURE) $(L2)

$(PROJECTS)/lha/configure:
	scripts/repos clone lha 4


.PHONY: vbcc-target
vbcc-target: $(BUILD)/vbcc_target_$(TARGET)/_done $(BUILD)/vbcc_target_m68k-kick13/_done

$(BUILD)/vbcc_target_m68k-kick13/_done: $(BUILD)/vbcc_target_m68k-kick13/_unpacked patches/vbcc/kick13.config $(BUILD)/vasm/_done
	@mkdir -p $(PREFIX)/m68k-kick13/vbcc/include
	$(L0)"copy vbcc kick13 headers"$(L1) rsync --no-group $(BUILD)/vbcc_target_m68k-kick13/targets/m68k-kick13/include/* $(PREFIX)/m68k-kick13/vbcc/include $(L2)
	@mkdir -p $(PREFIX)/m68k-kick13/vbcc/lib
	$(L0)"copy vbcc kick13 libs"$(L1) rsync --no-group $(BUILD)/vbcc_target_m68k-kick13/targets/m68k-kick13/lib/* $(PREFIX)/m68k-kick13/vbcc/lib $(L2)
	@mkdir -p $(PREFIX)/bin
	$(L0)"create vbcc kick13 config"$(L1) sed -e "s|PREFIX|$(PREFIX)|g" patches/vbcc/kick13.config >$(BUILD)/vasm/kick13.config ;\
	install $(BUILD)/vasm/kick13.config $(PREFIX)/bin/ $(L2)
	@echo "done" >$@

$(BUILD)/vbcc_target_m68k-amigaos/_done: $(BUILD)/vbcc_target_m68k-amigaos/_unpacked $(wildcard patches/vbcc/*.config) $(BUILD)/vasm/_done
	@mkdir -p $(PREFIX)/m68k-amigaos/vbcc/include
	$(L0)"copy vbcc headers"$(L1) rsync --no-group $(BUILD)/vbcc_target_m68k-amigaos/targets/m68k-amigaos/include/* $(PREFIX)/m68k-amigaos/vbcc/include $(L2)
	@mkdir -p $(PREFIX)/m68k-amigaos/vbcc/lib
	$(L0)"copy vbcc libs"$(L1) rsync --no-group $(BUILD)/vbcc_target_m68k-amigaos/targets/m68k-amigaos/lib/* $(PREFIX)/m68k-amigaos/vbcc/lib $(L2)
	@mkdir -p $(PREFIX)/bin
	$(L0)"create vbcc config"$(L1) sed -e "s|PREFIX|$(PREFIX)|g" patches/vbcc/vc.config >$(BUILD)/vasm/vc.config ;\
	install $(BUILD)/vasm/vc.config $(PREFIX)/bin/ $(L2)
	$(L0)"create vbcc aos68k configs"$(L1) for c in aos68k aos68km aos68kr; do \
		sed -e "s|PREFIX|$(PREFIX)|g" patches/vbcc/$$c.config >$(BUILD)/vasm/$$c && \
		install $(BUILD)/vasm/$$c $(PREFIX)/bin/ || exit 1; \
	done $(L2)
	@echo "done" >$@


$(BUILD)/vbcc_target_m68k-kick13/_unpacked: $(DOWNLOAD)/vbcc_target_m68k-kick13.lha | $(LHA_PREREQ)
	$(L0)"unpack vbcc_target_m68k-kick13"$(L1) cd $(BUILD) && $(LHA_FOR_BUILD) xf $(DOWNLOAD)/vbcc_target_m68k-kick13.lha $(L2)
	@echo "done" >$@

$(BUILD)/vbcc_target_m68k-amigaos/_unpacked: $(DOWNLOAD)/vbcc_target_m68k-amigaos.lha | $(LHA_PREREQ)
	$(L0)"unpack vbcc_target_m68k-amigaos"$(L1) cd $(BUILD) && $(LHA_FOR_BUILD) xf $(DOWNLOAD)/vbcc_target_m68k-amigaos.lha $(L2)
	@echo "done" >$@

# =================================================
# NDK - no git
# =================================================

ifneq (,$(PPC_TARGET))
# Each PPC SDK supplies its own system headers and C libraries.
# Only install the target files, leaving the tools in bin/ to our builds.
ifeq ($(TARGET),ppc-morphos)
  SDK_RUNTIMES := ixemul libnix
else ifeq ($(TARGET),ppc-amigaos)
  SDK_RUNTIMES := newlib
endif
ifneq (,$(SDK_RUNTIMES))
.PHONY: $(SDK_RUNTIMES) $(addprefix update-,$(SDK_RUNTIMES))
$(SDK_RUNTIMES): ndk
$(addprefix update-,$(SDK_RUNTIMES)): update-ndk
endif

.PHONY: ndk
ndk: $(BUILD)/ndk-include_ndk

ifeq ($(TARGET),ppc-warpos)
  SDK_PATCHES := $(sort $(shell find patches/ppc-warpos -type f -name '*.diff'))
$(BUILD)/ndk-include_ndk: $(SDK_PATCHES) scripts/sdk-patch
endif

$(BUILD)/ndk-include_ndk: $(DOWNLOAD)/$(NDK_ARC_NAME).lha scripts/install-sdk.sh default-archives | $(PREFIX_STAMP) $(LHA_PREREQ)
	mkdir -p $(BUILD)/ndk-include $(PREFIX)/$(TARGET)
	# Keep a clean copy of the publisher's files for packaging. Use the same
	# extraction rules in the build and in the standalone installer.
	awk -v patches="$(SDK_PATCHES)" '\
	  /^@SDK@$$/ {print "$(TARGET) $($(TARGET)_ARCHIVE) $($(TARGET)_SHA256) $(firstword $($(TARGET)_URLS))"; next} \
	  /^@SDK_PATCHES@$$/ {n = split(patches, file, " "); \
	    for (i = 1; i <= n; i++) while ((getline line < file[i]) > 0) print line; next} \
	  {print}' scripts/install-sdk.sh > $(SDK_INSTALLER)
	chmod +x $(SDK_INSTALLER)
	rm -rf $(BUILD)/ndk-include/$(TARGET)
	$(L0)"unpack $(TARGET) sdk"$(L1) LHA_FOR_BUILD="$(LHA_FOR_BUILD)" \
	  SDK_PATCH_TOOL="$(CURDIR)/scripts/sdk-patch" $(SDK_INSTALLER) --accept-license "$<" && \
	  rsync -a --no-group $(BUILD)/ndk-include/$(TARGET)/ $(PREFIX)/$(TARGET)/ $(L2)
	echo "done" >$@
else
NDK_INCLUDE = $(shell find 2>/dev/null $(PROJECTS)/$(NDK_FOLDER_NAME_H) -type f)
NDK_INCLUDE_SFD = $(shell find 2>/dev/null $(PROJECTS)/$(NDK_FOLDER_NAME_SFD) -type f -name '*.sfd')
NDK_INCLUDE_INLINE = $(patsubst $(PROJECTS)/$(NDK_FOLDER_NAME_SFD)/%_lib.sfd,$(PREFIX)/$(TARGET)/ndk-include/inline/%.h,$(NDK_INCLUDE_SFD))
NDK_INCLUDE_INLINE_VBCC = $(patsubst $(PROJECTS)/$(NDK_FOLDER_NAME_SFD)/%_lib.sfd,$(PREFIX)/$(TARGET)/ndk-include/inline/%_protos.h,$(NDK_INCLUDE_SFD))
NDK_INCLUDE_LVO    = $(patsubst $(PROJECTS)/$(NDK_FOLDER_NAME_SFD)/%_lib.sfd,$(PREFIX)/$(TARGET)/ndk-include/lvo/%_lib.i,$(NDK_INCLUDE_SFD))
NDK_INCLUDE_PROTO  = $(patsubst $(PROJECTS)/$(NDK_FOLDER_NAME_SFD)/%_lib.sfd,$(PREFIX)/$(TARGET)/ndk-include/proto/%.h,$(NDK_INCLUDE_SFD))

# The NDK's copy of the Roadshow SDK has the SFD files of bsdsocket.library
# and usergroup.library.  They get inline headers and LVO symbols with the
# NDK's own libraries, but no proto header: amiga-netinclude has that, and its
# clib prototypes, which sfdc's proto header would include, are disabled
# because they clash with those of the C libraries.  They stay out of
# NDK_INCLUDE_SFD, and so out of libamiga.a.
NET_SFD_DIR := $(PROJECTS)/$(NDK_FOLDER_NAME)/SANA+RoadshowTCP-IP/sfd
NET_INCLUDE_SFD = $(shell find 2>/dev/null $(NET_SFD_DIR) -type f -name '*_lib.sfd')
NDK_INCLUDE_INLINE += $(patsubst $(NET_SFD_DIR)/%_lib.sfd,$(PREFIX)/$(TARGET)/ndk-include/inline/%.h,$(NET_INCLUDE_SFD))
NDK_INCLUDE_INLINE_VBCC += $(patsubst $(NET_SFD_DIR)/%_lib.sfd,$(PREFIX)/$(TARGET)/ndk-include/inline/%_protos.h,$(NET_INCLUDE_SFD))
NDK_INCLUDE_LVO    += $(patsubst $(NET_SFD_DIR)/%_lib.sfd,$(PREFIX)/$(TARGET)/ndk-include/lvo/%_lib.i,$(NET_INCLUDE_SFD))
# the SFD file of library $(1), in either directory
sfd_of = $(firstword $(wildcard $(PROJECTS)/$(NDK_FOLDER_NAME_SFD)/$(1)_lib.sfd $(NET_SFD_DIR)/$(1)_lib.sfd))
SYS_INCLUDE2 = $(filter-out $(NDK_INCLUDE_PROTO),$(patsubst $(PROJECTS)/$(NDK_FOLDER_NAME_H)/%,$(PREFIX)/$(TARGET)/ndk-include/%, $(NDK_INCLUDE)))


.PHONY: ndk
ndk: $(BUILD)/ndk-include_ndk

$(BUILD)/ndk-include_ndk: $(BUILD)/ndk-include_ndk0 $(NDK_INCLUDE_INLINE) $(NDK_INCLUDE_INLINE_VBCC) $(NDK_INCLUDE_LVO) $(NDK_INCLUDE_PROTO)
	$(MAKE) --no-print-directory ndk_inc=1 ndk-proto ndk-lvo ndk-inline ndk-inline-vbcc
	@echo "sfdc: inline, vbcc inline, lvo and proto headers for $(words $(NDK_INCLUDE_SFD)) libraries; details in $(SFDC_LOG)"
	@mkdir -p $(BUILD)/ndk-include/
	@echo "done" >$@

# inline/alib.h is fd2sfd's, and inline/macros.h and inline/stubs.h are
# fd2pragma's, kept in patches/: older inline headers and third-party SDKs
# use their LPn() macros.
$(BUILD)/ndk-include_ndk0: $(PROJECTS)/$(NDK_FOLDER_NAME)/_unpacked $(NDK_INCLUDE)
	@mkdir -p $(PREFIX)/$(TARGET)/ndk-include
	@rsync -a --no-group $(PROJECTS)/$(NDK_FOLDER_NAME_H)/* $(PREFIX)/$(TARGET)/ndk-include --exclude proto --exclude inline
	$(L0)"add __stdargs to ndk"$(L1) for i in $$(find $(PREFIX)/$(TARGET)/ndk-include/clib/*protos.h -type f); do \
		echo $$i; \
		LC_CTYPE=C sed -i.bak -E 's/([a-zA-Z0-9 _]*)([[:blank:]]+|\*)([a-zA-Z0-9_]+)\(/\1\2 __stdargs \3(/g' $$i; \
		rm $$i.bak; done $(L2)
	@rsync -a --no-group $(PROJECTS)/$(NDK_FOLDER_NAME_I)/* $(PREFIX)/$(TARGET)/ndk-include
	@mkdir -p $(PREFIX)/$(TARGET)/ndk/lib/fd
	@mkdir -p $(PREFIX)/$(TARGET)/ndk/lib/sfd
	@mkdir -p $(PREFIX)/$(TARGET)/ndk/lib/libs
	@rsync -a --no-group --delete $(PROJECTS)/$(NDK_FOLDER_NAME_FD)/ $(PREFIX)/$(TARGET)/ndk/lib/fd/
	@rsync -a --no-group --delete $(PROJECTS)/$(NDK_FOLDER_NAME_SFD)/ $(PREFIX)/$(TARGET)/ndk/lib/sfd/
	@rsync -a --no-group --delete $(PROJECTS)/$(NDK_FOLDER_NAME_LIBS)/ $(PREFIX)/$(TARGET)/ndk/lib/libs/
	@mkdir -p $(PREFIX)/$(TARGET)/ndk-include/proto
	@install -p -m 644 $(PROJECTS)/$(NDK_FOLDER_NAME_H)/proto/alib.h $(PREFIX)/$(TARGET)/ndk-include/proto
	@install -p -m 644 $(PROJECTS)/$(NDK_FOLDER_NAME_H)/proto/cardres.h $(PREFIX)/$(TARGET)/ndk-include/proto
	@mkdir -p $(PREFIX)/$(TARGET)/ndk-include/inline
	install -p -m 644 $(PROJECTS)/$(NDK_FOLDER_NAME_H)/inline/alib.h $(PREFIX)/$(TARGET)/ndk-include/inline
	install -p -m 644 $(PROJECTS)/$(NDK_FOLDER_NAME_H)/inline/stubs.h $(PREFIX)/$(TARGET)/ndk-include/inline
	install -p -m 644 $(PROJECTS)/$(NDK_FOLDER_NAME_H)/inline/macros.h $(PREFIX)/$(TARGET)/ndk-include/inline
	@mkdir -p $(BUILD)/ndk-include/
	@echo "done" >$@

# sfdc writes four headers per library, hundreds of quick jobs: they log to
# one file instead of a progress line each, and ndk-include_ndk reports them
# all in one line.  A failure names its header.
SFDC_LOG = log/sfdc.log
SFDC_L1 = @mkdir -p log; echo "$@" >>$(SFDC_LOG); (
SFDC_L2 = ) >>$(SFDC_LOG) 2>&1 || { echo "sfdc $(@F) failed: see $(SFDC_LOG)"; exit 1; }

.PHONY: ndk-inline
ndk-inline: $(NDK_INCLUDE_INLINE) sfdc $(BUILD)/ndk-include_inline
$(NDK_INCLUDE_INLINE): $(PREFIX)/bin/sfdc $(NDK_INCLUDE_SFD) $(NET_INCLUDE_SFD) $(BUILD)/ndk-include_inline $(BUILD)/ndk-include_lvo $(BUILD)/ndk-include_proto $(BUILD)/ndk-include_ndk0
	$(SFDC_L1) $(SFDC_FOR_BUILD) --target=m68k-gcc-amigaos --mode=macros --output=$@ $(call sfd_of,$(patsubst $(PREFIX)/$(TARGET)/ndk-include/inline/%.h,%,$@)) $(SFDC_L2)

.PHONY: ndk-inline-vbcc
ndk-inline-vbcc: $(NDK_INCLUDE_INLINE_VBCC) sfdc $(BUILD)/ndk-include_inline
$(NDK_INCLUDE_INLINE_VBCC): $(PREFIX)/bin/sfdc $(NDK_INCLUDE_SFD) $(NET_INCLUDE_SFD) $(BUILD)/ndk-include_inline $(BUILD)/ndk-include_lvo $(BUILD)/ndk-include_proto $(BUILD)/ndk-include_ndk0
	$(SFDC_L1) $(SFDC_FOR_BUILD) --target=m68kvbcc-amigaos --mode=macros --output=$@ $(call sfd_of,$(patsubst $(PREFIX)/$(TARGET)/ndk-include/inline/%_protos.h,%,$@)) $(SFDC_L2)

.PHONY: ndk-lvo
ndk-lvo: $(NDK_INCLUDE_LVO) sfdc
$(NDK_INCLUDE_LVO): $(PREFIX)/bin/sfdc $(NDK_INCLUDE_SFD) $(NET_INCLUDE_SFD) $(BUILD)/ndk-include_lvo $(BUILD)/ndk-include_ndk0
	$(SFDC_L1) $(SFDC_FOR_BUILD) --target=m68k-amigaos --mode=lvo --output=$@ $(call sfd_of,$(patsubst $(PREFIX)/$(TARGET)/ndk-include/lvo/%_lib.i,%,$@)) $(SFDC_L2)

.PHONY: ndk-proto
ndk-proto: $(NDK_INCLUDE_PROTO) sfdc
$(NDK_INCLUDE_PROTO): $(PREFIX)/bin/sfdc $(NDK_INCLUDE_SFD) $(BUILD)/ndk-include_proto $(BUILD)/ndk-include_ndk0
	$(SFDC_L1) $(SFDC_FOR_BUILD) --target=m68k-amigaos --mode=proto --output=$@ $(patsubst $(PREFIX)/$(TARGET)/ndk-include/proto/%.h,$(PROJECTS)/$(NDK_FOLDER_NAME_SFD)/%_lib.sfd,$@) $(SFDC_L2)

$(BUILD)/ndk-include_inline: $(PROJECTS)/$(NDK_FOLDER_NAME)/_unpacked
	@mkdir -p $(PREFIX)/$(TARGET)/ndk-include/inline
	@mkdir -p $(BUILD)/ndk-include/
	@echo "done" >$@

$(BUILD)/ndk-include_lvo: $(PROJECTS)/$(NDK_FOLDER_NAME)/_unpacked
	@mkdir -p $(PREFIX)/$(TARGET)/ndk-include/lvo
	@mkdir -p $(PREFIX)/$(TARGET)/ndk13-include/lvo
	@mkdir -p $(BUILD)/ndk-include/
	@echo "done" >$@

$(BUILD)/ndk-include_proto: $(PROJECTS)/$(NDK_FOLDER_NAME)/_unpacked
	@mkdir -p $(PREFIX)/$(TARGET)/ndk-include/proto
	@mkdir -p $(PREFIX)/$(TARGET)/ndk13-include/proto
	@mkdir -p $(BUILD)/ndk-include/
	@echo "done" >$@

# The SANA-II headers come from the NDK's copy of the Roadshow SDK, and go with
# the rest of the NDK's: sana2.h, and sana2specialstats.h, which includes it.
$(PROJECTS)/$(NDK_FOLDER_NAME)/_unpacked: $(DOWNLOAD)/$(NDK_ARC_NAME).lha $(shell find 2>/dev/null patches/$(NDK_FOLDER_NAME)/ -type f) scripts/sdk-patch | $(LHA_PREREQ)
	$(L0)"unpack ndk"$(L1) mkdir -p $(PROJECTS)/NDK3.2 && cd $(PROJECTS)/NDK3.2 && \
	   $(LHA_FOR_BUILD) xf $(DOWNLOAD)/$(NDK_ARC_NAME).lha $(L2)
	$(L0)"patch ndk"$(L1) scripts/sdk-patch $(PROJECTS)/$(NDK_FOLDER_NAME) \
	   $(shell find 2>/dev/null patches/$(NDK_FOLDER_NAME)/ -name '*.diff') && \
	   rsync -a --no-group --exclude='*.diff' patches/$(NDK_FOLDER_NAME)/ $(PROJECTS)/$(NDK_FOLDER_NAME)/ && \
	   cp -p $(PROJECTS)/$(NDK_FOLDER_NAME)/SANA+RoadshowTCP-IP/include/devices/sana2.h \
	   $(PROJECTS)/$(NDK_FOLDER_NAME)/SANA+RoadshowTCP-IP/include/devices/sana2specialstats.h \
	   $(PROJECTS)/$(NDK_FOLDER_NAME_H)/devices/ $(L2)
	echo "done" >$@


# =================================================
# NDK1.3 - emulated from NDK
# =================================================
.PHONY: ndk13
ndk13: $(BUILD)/ndk-include_ndk13

$(BUILD)/ndk-include_ndk13: $(BUILD)/ndk-include_ndk $(BUILD)/sfdc/_done
	@while read p; do p=$$(echo $$p|tr -d '\n'); mkdir -p $(PREFIX)/$(TARGET)/ndk13-include/$$(dirname $$p); install -m 644 $(PREFIX)/$(TARGET)/ndk-include/$$p $(PREFIX)/$(TARGET)/ndk13-include/$$p; done < patches/ndk13/hfiles
	$(L0)"extract ndk13"$(L1) while read p; do p=$$(echo $$p|tr -d '\n'); \
	  mkdir -p $(PREFIX)/$(TARGET)/ndk13-include/$$(dirname $$p); \
	  if grep V36 $(PREFIX)/$(TARGET)/ndk-include/$$p; then \
	  LC_CTYPE=C sed -n -e '/#ifndef[[:space:]]*CLIB/,/V36/p' $(PREFIX)/$(TARGET)/ndk-include/$$p | sed -e 's/__stdargs//g' >$(PREFIX)/$(TARGET)/ndk13-include/$$p; \
	  echo -e "#ifdef __cplusplus\n}\n#endif /* __cplusplus */\n#endif" >>$(PREFIX)/$(TARGET)/ndk13-include/$$p; \
	  else LC_CTYPE=C sed -e 's/__stdargs//g' $(PREFIX)/$(TARGET)/ndk-include/$$p >$(PREFIX)/$(TARGET)/ndk13-include/$$p; fi \
	done < patches/ndk13/chfiles $(L2)
	@while read p; do p=$$(echo $$p|tr -d '\n'); mkdir -p $(PREFIX)/$(TARGET)/ndk13-include/$$(dirname $$p); echo "" >$(PREFIX)/$(TARGET)/ndk13-include/$$p; done < patches/ndk13/ehfiles
	@echo '#undef	EXECNAME' > $(PREFIX)/$(TARGET)/ndk13-include/exec/execname.h
	@echo '#define	EXECNAME	"exec.library"' >> $(PREFIX)/$(TARGET)/ndk13-include/exec/execname.h
	@mkdir -p $(PREFIX)/$(TARGET)/ndk/lib/fd13
	while read p; do p=$$(echo $$p|tr -d '\n'); LC_CTYPE=C sed -n -e '/##base/,/V36/P'  $(PREFIX)/$(TARGET)/ndk/lib/fd/$$p >$(PREFIX)/$(TARGET)/ndk/lib/fd13/$$p; done < patches/ndk13/fdfiles
	@mkdir -p $(PREFIX)/$(TARGET)/ndk/lib/sfd13
	@for i in $(PREFIX)/$(TARGET)/ndk/lib/fd13/*; do $(FD2SFD_FOR_BUILD) $$i $(PREFIX)/$(TARGET)/ndk13-include/clib/$$(basename $$i _lib.fd)_protos.h -o $(PREFIX)/$(TARGET)/ndk/lib/sfd13/$$(basename $$i .fd).sfd || exit 1; done
	$(L0)"macros+protos ndk13"$(L1) for i in $(PREFIX)/$(TARGET)/ndk/lib/sfd13/*; do \
	  $(SFDC_FOR_BUILD) --target=m68k-gcc-amigaos --mode=macros --output=$(PREFIX)/$(TARGET)/ndk13-include/inline/$$(basename $$i _lib.sfd).h $$i; \
	  $(SFDC_FOR_BUILD) --target=m68kvbcc-amigaos --mode=macros --output=$(PREFIX)/$(TARGET)/ndk13-include/inline/$$(basename $$i _lib.sfd)_protos.h $$i; \
	  $(SFDC_FOR_BUILD) --target=m68k-amigaos --mode=proto --output=$(PREFIX)/$(TARGET)/ndk13-include/proto/$$(basename $$i _lib.sfd).h $$i; \
	done $(L2)
	$(L0)"add __stdargs to ndk13"$(L1) for i in $$(find $(PREFIX)/$(TARGET)/ndk13-include/clib/*protos.h -type f); do \
	echo $$i; \
	LC_CTYPE=C sed -i.bak -E 's/([a-zA-Z0-9 _]*)([[:blank:]]+|\*)([a-zA-Z0-9_]+)\(/\1\2 __stdargs \3(/g' $$i; \
	rm $$i.bak; done $(L2)
	@echo "done" >$@
endif

# =================================================
# netinclude
# =================================================
.PHONY: netinclude
netinclude: $(BUILD)/_netinclude

# amiga-netinclude has the headers of the Roadshow SDK.  The inline headers of
# its two libraries are sfdc's, written with the NDK's: a copy that
# amiga-netinclude may still have does not replace them.
$(BUILD)/_netinclude: $(PROJECTS)/amiga-netinclude/README.md $(BUILD)/ndk-include_ndk $(shell find 2>/dev/null $(PROJECTS)/amiga-netinclude/include -type f)
	@mkdir -p $(PREFIX)/$(TARGET)/ndk-include
	@rsync -a --no-group $(patsubst $(NET_SFD_DIR)/%_lib.sfd,--exclude=/inline/%.h,$(NET_INCLUDE_SFD)) $(PROJECTS)/amiga-netinclude/include/ $(PREFIX)/$(TARGET)/ndk-include
	@echo "done" >$@

$(PROJECTS)/amiga-netinclude/README.md:
	scripts/repos clone amiga-netinclude 4

# =================================================
# libnix
# =================================================

ifeq ($(TARGET),m68k-amigaos)
# IXPATHS: libnix's file functions (open, stat, chdir, mkdir, rename, ...) translate Unix paths,
# such as /Work/src or ../include, into AmigaDOS ones only when it is defined.
# The AmigaOS-hosted gcc and binutils pass POSIX paths around and DON'T WORK WITHOUT IT.
LIBNIX_CFLAGS = -DIXPATHS

LIBNIX_SRC = $(shell find 2>/dev/null $(PROJECTS)/libnix -not \( -path $(PROJECTS)/libnix/.git -prune \) -type f)

# libnix's Makefile has sfdc write the library bases of libstubs.a, and the
# stubs and LVO symbols of libamiga.a, from the NDK's SFD files.  Those
# include patches/NDK3.2/SFD/dtclass_lib.sfd: the NDK only has an FD file for
# ObtainEngine().
LIBNIX_SFDC = SFDC=$(SFDC_FOR_BUILD) SFD_DIR=$(PROJECTS)/$(NDK_FOLDER_NAME_SFD)

.PHONY: libnix
libnix: $(BUILD)/libnix/_done

$(BUILD)/libnix/_done: $(BUILD)/newlib/_done $(BUILD)/ndk-include_ndk $(BUILD)/ndk-include_ndk13 $(BUILD)/_netinclude $(BUILD)/binutils/_done $(BUILD)/gcc/_done $(BUILD)/sfdc/_done $(NDK_INCLUDE_SFD) $(PROJECTS)/libnix/Makefile.m68k-amigaos $(LIBNIX_SRC)
	$(if $(filter %/gcc/_done,$?),rm -rf $(BUILD)/libnix)
	@mkdir -p $(PREFIX)/$(TARGET)/libnix/lib/libnix
	@mkdir -p $(BUILD)/libnix
	@mkdir -p $(PREFIX)/lib/gcc/$(TARGET)/$(GCC_DIR_VERSION)
	@if [ ! -e $(PREFIX)/lib/gcc/$(TARGET)/$(GCC_DIR_VERSION)/libgcc.a ]; then $(TARGET_AR_FOR_BUILD) rcs $(PREFIX)/lib/gcc/$(TARGET)/$(GCC_DIR_VERSION)/libgcc.a; fi
	$(L0)"make libnix"$(L1) CFLAGS="$(CFLAGS_FOR_TARGET) $(LIBNIX_CFLAGS)" $(MAKE) -C $(BUILD)/libnix -f $(PROJECTS)/libnix/Makefile.m68k-amigaos root=$(PROJECTS)/libnix $(LIBNIX_SFDC) all $(L2)
	$(L0)"install libnix"$(L1) $(MAKE) -C $(BUILD)/libnix -f $(PROJECTS)/libnix/Makefile.m68k-amigaos root=$(PROJECTS)/libnix $(LIBNIX_SFDC) install $(L2)
	@rsync --delete -a --no-group $(PROJECTS)/libnix/sources/headers/* $(PREFIX)/$(TARGET)/libnix/include/
	@echo "done" >$@

$(PROJECTS)/libnix/Makefile.m68k-amigaos:
	scripts/repos clone libnix 4
endif

# =================================================
# gcc libs
# =================================================
LIBGCCS_NAMES := libgcov.a libstdc++.a libsupc++.a
LIBGCCS := $(patsubst %,$(PREFIX)/lib/gcc/$(TARGET)/$(GCC_DIR_VERSION)/%,$(LIBGCCS_NAMES))

.PHONY: libgcc
libgcc: $(BUILD)/gcc/_libgcc_done

ifneq (,$(PPC_TARGET))
ifeq ($(TARGET),ppc-warpos)
  GCC_TARGET_LIBS := libstdc++-v3 libobjc
  # Both install targets otherwise reinstall and reindex the bootstrap archive.
  GCC_TARGET_INSTALL_FLAGS := -o install-target-libgcc
  # GCC does not configure libatomic for WarpOS.
  GCC_TARGET_PREREQ += $(BUILD)/newlib/_done
  GCC_TARGET_PREREQ += $(wildcard $(PROJECTS)/gcc/libgcc/config/rs6000/gthr-warpos.[ch] $(PROJECTS)/gcc/libgcc/config/rs6000/tramp.S)
else
  GCC_TARGET_LIBS := libgcc libatomic libstdc++-v3 libobjc
endif
$(BUILD)/gcc/_libgcc_done: $(BUILD)/gcc/_done $(BUILD)/ndk-include_ndk $(GCC_TARGET_PREREQ)
ifeq ($(TARGET),ppc-warpos)
	# libstdc++ does not track changes to the runtime headers.
	$(if $(filter %/newlib/_done %/gthr-warpos.h,$?),rm -rf $(BUILD)/gcc/$(TARGET)/libstdc++-v3)
	# Old SDK archives in an existing prefix shadow the compiler's libraries.
	rm -f $(PREFIX)/$(TARGET)/lib/{libstdc++,libsupc++}.a
	# The driver needs libgccwos.a for the libobjc and libstdc++ configure link tests.
	$(L0)"make target libgcc"$(L1) $(MAKE) -C $(BUILD)/gcc $(GCC_TARGET_MAKE_FLAGS) all-target-libgcc $(L2)
	$(L0)"install target libgcc"$(L1) $(MAKE) -C $(BUILD)/gcc $(GCC_TARGET_MAKE_FLAGS) install-target-libgcc $(L2)
	install -m 644 $(PREFIX)/lib/gcc/$(TARGET)/$(GCC_DIR_VERSION)/libgcc.a $(PREFIX)/$(TARGET)/lib/libgccwos.a
endif
ifeq ($(THREADS),warpos)
	test "$$($(TARGET_AR_FOR_BUILD) t $(PREFIX)/$(TARGET)/lib/libgccwos.a | grep -Fxc gthr-warpos.o)" = 1
endif
	$(L0)"make target libraries"$(L1) $(MAKE) -C $(BUILD)/gcc $(GCC_TARGET_MAKE_FLAGS) $(addprefix all-target-,$(GCC_TARGET_LIBS)) $(L2)
	$(L0)"install target libraries"$(L1) $(MAKE) -C $(BUILD)/gcc $(GCC_TARGET_MAKE_FLAGS) $(GCC_TARGET_INSTALL_FLAGS) $(addprefix install-target-,$(GCC_TARGET_LIBS)) $(L2)
	echo "done" >$@
else
# libstdc++ is built without dependency tracking (no-dependencies in its
# configure.ac), so its objects don't follow the headers they were compiled
# against, nor the compiler that compiled them: a changed gthread header leaves
# calls to functions that libgcc no longer has, and a new compiler leaves code
# it would no longer generate.  Its Makefile doesn't follow configure.host
# either, which sets configure's results for AmigaOS.  When one of these
# changes, drop libstdc++'s build, the default multilib's and every other
# multilib's under it, and all-target configures and builds them again.  A new
# compiler drops all target libraries: libgcc, libatomic and libobjc don't
# follow it either.
LIBSTDCXX_HEADERS := $(wildcard \
	$(PROJECTS)/gcc/libstdc++-v3/configure.host \
	$(PROJECTS)/gcc/libgcc/gthr-amigaos.h \
	$(PROJECTS)/gcc/gcc/config/m68k/benaphore.h \
	$(PROJECTS)/aros-stuff/pthreads/pthread.h) \
	$(BUILD)/newlib/_done

$(BUILD)/gcc/_libstdcxx_headers: $(LIBSTDCXX_HEADERS) $(BUILD)/gcc/_done
	$(if $(filter %/gcc/_done,$?),rm -rf $(BUILD)/gcc/$(TARGET))
	if [ -d $(BUILD)/gcc/$(TARGET) ]; then \
	  find $(BUILD)/gcc/$(TARGET) -maxdepth 4 -type d -name libstdc++-v3 -prune -exec rm -rf {} +; \
	fi
	@mkdir -p $(dir $@)
	@touch $@

$(BUILD)/gcc/_libgcc_done: $(BUILD)/libnix/_done $(BUILD)/libpthread/_done $(GCC_TARGET_PREREQ) $(BUILD)/gcc/_libstdcxx_headers $(shell find 2>/dev/null $(PROJECTS)/gcc/libgcc -type f)
ifneq (,$(HOST))
	# Hosted target compilers do not search GCC's build-tree include directory.
	# Install libgcc first so libstdc++ can find generated headers such as
	# unwind.h through the installed compiler include directory.
	$(L0)"make target libgcc"$(L1) $(MAKE) -C $(BUILD)/gcc $(GCC_TARGET_MAKE_FLAGS) all-target-libgcc $(L2)
	$(L0)"install target libgcc"$(L1) $(MAKE) -C $(BUILD)/gcc $(GCC_TARGET_MAKE_FLAGS) install-target-libgcc $(L2)
endif
	$(L0)"make libgcc"$(L1) $(MAKE) -C $(BUILD)/gcc $(GCC_TARGET_MAKE_FLAGS) all-target $(L2)
	$(L0)"install libgcc"$(L1) $(MAKE) -C $(BUILD)/gcc $(GCC_TARGET_MAKE_FLAGS) install-target $(L2)
	@echo "done" >$@
endif

# =================================================
# libnix4.library
# =================================================
ifeq ($(TARGET),m68k-amigaos)
.PHONY: libnix4.library
libnix4.library: $(BUILD)/libnix/libb/libnix4.library
$(BUILD)/libnix/libb/libnix4.library: $(BUILD)/gcc/_libgcc_done $(BUILD)/libnix/_done
	$(L0)"make libnix4.library"$(L1) CFLAGS="$(CFLAGS_FOR_TARGET) $(LIBNIX_CFLAGS)" \
	$(MAKE) -C $(BUILD)/libnix -f $(PROJECTS)/libnix/Makefile.m68k-amigaos root=$(PROJECTS)/libnix libb/libnix4.library $(L2)
	# libnix's make leaves an up-to-date library alone, older than the stamps above
	touch $@
endif

# =================================================
# clib2
# =================================================

ifneq (,$(filter m68k-amigaos ppc-amigaos,$(TARGET)))
.PHONY: clib2
clib2: $(BUILD)/clib2/_done

$(PROJECTS)/clib2/LICENSE:
	scripts/repos clone clib2 4

$(BUILD)/clib2/_done: $(PROJECTS)/clib2/LICENSE $(shell find 2>/dev/null $(PROJECTS)/clib2 -not \( -path $(PROJECTS)/clib2/.git -prune \) -type f) $(BUILD)/gcc/_done

ifeq ($(TARGET),ppc-amigaos)
# Build the C libraries before configuring the corresponding GCC multilibs.
OS4_SDK := $(PREFIX)/$(TARGET)/SDK
OS4_CLIB_FLAGS := AR="$(TARGET)-ar -q" RANLIB="$(TARGET)-ranlib"
# The library makefiles set their own target CFLAGS and use VERBOSE as a command prefix.
$(BUILD)/clib2/_done $(BUILD)/clib4/_done: private MAKEOVERRIDES :=

$(BUILD)/clib2/_done:
	mkdir -p $(@D) $(OS4_SDK)/clib2
	rsync -a --no-group --delete $(PROJECTS)/clib2/library/ $(@D)/
	$(L0)"make clib2"$(L1) $(MAKE) -C $(@D) -f GNUmakefile.os4 $(OS4_CLIB_FLAGS) \
	  CC="$(TARGET)-gcc -mcrt=clib2" SDK_INCLUDE=$(OS4_SDK)/include/include_h NET_INCLUDE=$(OS4_SDK)/include/netinclude $(L2)
	rsync -a --no-group $(@D)/{include,lib,lib.threadsafe} $(PROJECTS)/clib2/LICENSE $(OS4_SDK)/clib2/
	echo "done" >$@

# clib4's crtbegin defines its own .eh_frame marker.
.PHONY: clib4
clib4: $(BUILD)/clib4/_done
$(BUILD)/clib4/_done: $(DOWNLOAD)/$(os4-clib4_ARCHIVE) $(BUILD)/gcc/_done
	mkdir -p $(@D) $(OS4_SDK)/clib4/{lib,include}
	tar xzf $< --strip-components=1 -C $(@D)
	$(L0)"make clib4"$(L1) $(MAKE) -C $(@D) -f GNUmakefile.os4 VERBOSE= $(OS4_CLIB_FLAGS) \
	  CC="$(TARGET)-gcc -fno-asynchronous-unwind-tables" STRIP="$(TARGET)-strip" SDK_INCLUDE=$(OS4_SDK)/include INSTALL_PREFIX=$(OS4_SDK)/clib4 $(L2)
	$(L0)"install clib4"$(L1) $(MAKE) -C $(@D) -f GNUmakefile.os4 VERBOSE= install MAKELINK="ln -sr" INSTALL_PREFIX=$(OS4_SDK)/clib4 $(L2)
	cp $(@D)/LICENSE* $(OS4_SDK)/clib4/
	echo "done" >$@
else
$(BUILD)/clib2/_done: $(BUILD)/libnix/_done
	$(if $(filter %/gcc/_done,$?),rm -rf $(BUILD)/clib2)
	@mkdir -p $(BUILD)/clib2/
	@rsync -a --no-group $(PROJECTS)/clib2/library/* $(BUILD)/clib2
	@rsync -a --no-group --delete $(PROJECTS)/clib2/library/include/ $(BUILD)/clib2/include/
	@cd $(BUILD)/clib2 && find * -name lib\*.a -delete
	$(L0)"make clib2"$(L1) $(MAKE) -C $(BUILD)/clib2 -f GNUmakefile.68k$(L2)
	@mkdir -p $(PREFIX)/$(TARGET)/clib2
	@rsync -a --no-group --delete $(BUILD)/clib2/include $(PREFIX)/$(TARGET)/clib2
	@rsync -a --no-group --delete $(BUILD)/clib2/lib $(PREFIX)/$(TARGET)/clib2
	# libdebug.a works with every C runtime: also install it where they all find it
	rsync -a --no-group --include='*/' --include=libdebug.a --exclude='*' $(BUILD)/clib2/lib $(PREFIX)/$(TARGET)
	@echo "done" >$@
endif
endif

# =================================================
# libpthread
# =================================================

ifneq (,$(filter m68k-amigaos ppc-warpos,$(TARGET)))
.PHONY: libpthread
libpthread: $(BUILD)/libpthread/_done

ifeq ($(TARGET),ppc-warpos)
# WarpOS_Ports provides both libraries. Keep Newlib's sched.h and threads.h.
$(BUILD)/libpthread/_done: private MAKEOVERRIDES :=
$(BUILD)/libpthread/_done: $(DOWNLOAD)/$(warpos-ports_ARCHIVE) $(BUILD)/newlib/_done
	rm -rf $(@D)
	mkdir -p $(@D)
	tar xzf $< --strip-components=1 -C $(@D)
	$(L0)"make libpthread"$(L1) $(MAKE) -C $(@D)/pthreads CC="$(TARGET)-gcc" AR="$(TARGET_AR_FOR_BUILD)" $(L2)
	# RangeSeed can also be supplied by the program.
	$(L0)"make libamigawos"$(L1) $(MAKE) -C $(@D)/libamigawos CC="$(TARGET)-gcc" AR="$(TARGET_AR_FOR_BUILD)" CPPFLAGS=-fcommon $(L2)
	install -m 644 $(@D)/pthreads/{pthread,semaphore}.h $(PREFIX)/$(TARGET)/newlib/include/
	install -m 644 $(@D)/pthreads/libpthread.a $(@D)/libamigawos/libamigawos.a $(PREFIX)/$(TARGET)/newlib/lib/
	echo "done" >$@
else
$(BUILD)/libpthread/_done: $(BUILD)/libpthread/Makefile
	@rsync -a --no-group --exclude=debug.h $(BUILD)/libpthread/*.h $(PREFIX)/$(TARGET)/include/
	$(L0)"make libpthread"$(L1) cd $(BUILD)/libpthread && $(MAKE) -f Makefile.m68k-amigaos $(L2)
	$(L0)"install libpthread"$(L1) cd $(BUILD)/libpthread && $(MAKE) -f Makefile.m68k-amigaos install PREFIX=$(PREFIX) $(L2)
	@echo "done" >$@

# --delete: Makefile.m68k-amigaos builds every pthread_*.c it finds, so a
# source removed from the tree, or left by another branch's build, must go.
# It takes the objects with it: a changed source rebuilds the library.
$(BUILD)/libpthread/Makefile: $(BUILD)/libnix/_done $(PROJECTS)/aros-stuff/pthreads/Makefile $(shell find 2>/dev/null $(PROJECTS)/aros-stuff/pthreads -type f)
	mkdir -p $(BUILD)/libpthread
	rsync -a --no-group --delete $(PROJECTS)/aros-stuff/pthreads/ $(BUILD)/libpthread/
	touch $(BUILD)/libpthread/Makefile

$(PROJECTS)/aros-stuff/pthreads/Makefile:
	scripts/repos clone aros-stuff 4
endif
endif

# =================================================
# newlib
# =================================================
ifeq ($(TARGET),ppc-warpos)
# AmigaDOS enters a 68k Hunk before RunPPC transfers control to Newlib.
# Only the assembler needs a 68k target. Keep it private to the build.
$(BUILD_TOOLS)/m68k-gas/_done: private MAKEOVERRIDES :=
$(BUILD_TOOLS)/m68k-gas/_done: $(BUILD)/binutils/_done
	mkdir -p $(@D)
	$(L0)"configure m68k gas"$(L1) cd $(@D) && CC="$(BUILD_CC)" CXX="$(BUILD_CXX)" \
	  CFLAGS="$(BUILD_CFLAGS)" CXXFLAGS="$(BUILD_CXXFLAGS)" LDFLAGS="$(BUILD_LDFLAGS)" \
	  $(PROJECTS)/binutils/configure --target=m68k-amigaos --disable-werror --disable-nls \
	  --disable-gdb --disable-sim --disable-plugins --without-msgpack $(L2)
	$(L0)"make m68k gas"$(L1) $(MAKE) -C $(@D) all-gas MAKEINFO=$(MAKEINFO) $(L2)
	touch $@

WARP_STARTUP := $(PROJECTS)/newlib-cygwin/newlib/libc/sys/warpos/startup
endif

ifneq (,$(filter m68k-amigaos ppc-morphos ppc-warpos,$(TARGET)))
# The only C++ in newlib, its AmigaOS malloc, must not need the C++ runtime,
# in hosted builds too.
NEWLIB_CFLAGS ?= $(CFLAGS_FOR_TARGET)
NEWLIB_CXXFLAGS ?= $(NEWLIB_CFLAGS) -fno-exceptions -fno-rtti

NEWLIB_CONFIG := CC=$(TARGET)-gcc CXX=$(TARGET)-g++
ifneq (,$(HOST))
  # A Canadian-cross build inherits HOST binutils from the environment.  Newlib
  # contains TARGET objects, so its archives must instead be created and indexed
  # by the newly built TARGET tools running through the appropriate runner.
  NEWLIB_CONFIG += AR=$(TARGET_AR_FOR_BUILD) RANLIB=$(TARGET_RANLIB_FOR_BUILD)
endif
NEWLIB_FILES = $(shell find 2>/dev/null $(PROJECTS)/newlib-cygwin/newlib -type f)

.PHONY: newlib
newlib: $(BUILD)/newlib/_done

ifneq (,$(PPC_TARGET))
newlib: ndk
  NEWLIB_FLAGS += --enable-newlib-mb --disable-shared
  ifeq ($(TARGET),ppc-warpos)
    NEWLIB_FLAGS += --disable-multilib
    NEWLIB_BINUTILS_PREREQ := $(BUILD_TOOLS)/m68k-gas/_done
  endif
else
# --disable-newlib-reent-check-verify: with reent-small, newlib otherwise
# asserts on every lazily allocated reent field, so rand(), strtok() or
# gmtime() alone link assert(), fiprintf() and all of stdio.
# --disable-newlib-mb: AmigaOS is ISO-8859-1 throughout, and the multibyte
# support made scanf() and the isw*() functions link 29 KB of Unicode and
# Japanese tables.
  NEWLIB_FLAGS += --enable-newlib-reent-small --disable-newlib-mb --disable-newlib-reent-check-verify
  NEWLIB_HEADERS_PREREQ := $(BUILD)/newlib/_headers
  NEWLIB_BINUTILS_PREREQ := $(BUILD)/binutils/$(if $(HOST),_done,_gdb)
endif

$(BUILD)/newlib/_done: $(BUILD)/newlib/newlib/Makefile $(NEWLIB_HEADERS_PREREQ) $(NEWLIB_BINUTILS_PREREQ) $(NEWLIB_FILES)
	$(L0)"make newlib"$(L1) $(MAKE) -C $(BUILD)/newlib/newlib $(L2)
ifeq ($(TARGET),ppc-warpos)
	# Install the target headers and archives under the names used by the WarpOS driver.
	$(L0)"install newlib"$(L1) $(MAKE) -C $(@D)/newlib install tooldir=$(@D)/install $(L2)
	rsync -a --no-group $(@D)/install/sys-include/ $(PREFIX)/$(TARGET)/newlib/include/
	install -m 644 $(@D)/install/lib/libc.a $(PREFIX)/$(TARGET)/newlib/lib/libcwos.a
	install -m 644 $(@D)/install/lib/{libglosswos,libm}.a $(PREFIX)/$(TARGET)/newlib/lib/
	$(TARGET)-gcc -E -P $(WARP_STARTUP)/wosstart68k.S -o $(@D)/wosstart68k.s
	cd $(@D) && $(BUILD_TOOLS)/m68k-gas/gas/as-new -m68000 -o loader.o wosstart68k.s
	# ld places the section named startup first. GAS marks it as data by default.
	cd $(@D) && $(TARGET)-objcopy --set-section-flags startup=contents,alloc,load,readonly,code \
	  --remove-section=.text --strip-symbol=start loader.o wosstart68k.o
	$(TARGET)-objdump -h $(@D)/wosstart68k.o | awk '$$2 == "startup" { getline; ok = /RELOC.*CODE/ } END { exit !ok }'
	$(TARGET)-gcc -O2 -mrelocatable -c $(WARP_STARTUP)/startupwos.c -o $(@D)/startupwos.o
	$(TARGET)-gcc -O2 -mrelocatable -c $(WARP_STARTUP)/end.S -o $(@D)/end.o
	install -m 644 $(@D)/{wosstart68k,startupwos,end}.o $(PREFIX)/$(TARGET)/lib/
else
	$(L0)"install newlib"$(L1) $(MAKE) -C $(BUILD)/newlib/newlib install $(L2)
endif
	@echo "done" >$@

ifeq ($(TARGET),m68k-amigaos)
# newlib's headers in sys-include, after gcc's build put the amigaos copies
# there.  Before configure as well as before the build: configure checks the
# preprocessor by including <limits.h> with the installed cross compiler,
# and the amigaos limits.h and assert.h include newlib.h and _ansi.h from
# libc/include (on Linux a host /lib/cpp masked the failure; macOS has none).
# libc/include's newlib.h and _newlib_version.h are placeholders for the ones
# newlib's install generates: they only go where there are none yet.
# newlib builds against copies of the amigaos headers in each multilib's targ-include, made once,
# so they get the changed ones too; with their sources' times, only the objects that include them
# are rebuilt.
NEWLIB_HEADERS = $(shell find 2>/dev/null $(PROJECTS)/newlib-cygwin/newlib/libc/include $(PROJECTS)/newlib-cygwin/newlib/libc/sys/amigaos/include -type f)
$(BUILD)/newlib/_headers: $(NEWLIB_HEADERS) $(BUILD)/gcc/_done | $(PREFIX_STAMP)
	mkdir -p $(BUILD)/newlib
	rsync -a --no-group --exclude=/newlib.h --exclude=/_newlib_version.h $(PROJECTS)/newlib-cygwin/newlib/libc/include/ $(PREFIX)/$(TARGET)/sys-include
	rsync -a --no-group --ignore-existing $(PROJECTS)/newlib-cygwin/newlib/libc/include/newlib.h $(PROJECTS)/newlib-cygwin/newlib/libc/include/_newlib_version.h $(PREFIX)/$(TARGET)/sys-include/
	rsync -a --no-group $(PROJECTS)/newlib-cygwin/newlib/libc/sys/amigaos/include/ $(PREFIX)/$(TARGET)/sys-include
	find $(BUILD)/newlib -name targ-include -type d -prune -exec rsync -a --no-group $(PROJECTS)/newlib-cygwin/newlib/libc/sys/amigaos/include/ {} \;
	touch $@

endif

# A newer configure or Makefile.in starts over: newlib regenerating its own
# Makefiles loses config-ml, and the multilib install fails.  So does a newer
# gcc, as with the other runtimes: their makes recompile only changed sources,
# and would keep code that calls functions which libgcc no longer has.
$(BUILD)/newlib/newlib/Makefile: $(PROJECTS)/newlib-cygwin/newlib/configure $(wildcard $(PROJECTS)/newlib-cygwin/newlib/Makefile.in) $(BUILD)/ndk-include_ndk $(BUILD)/gcc/_done $(NEWLIB_HEADERS_PREREQ) | $(PREFIX_STAMP)
	$(if $(filter %/configure %/Makefile.in %/gcc/_done,$?),rm -rf $(BUILD)/newlib/*/)
	mkdir -p $(BUILD)/newlib/newlib
	if [ ! -f "$(BUILD)/newlib/newlib/Makefile" ]; then \
	$(L00)"configure newlib"$(L1) cd $(BUILD)/newlib/newlib && $(NEWLIB_CONFIG) CFLAGS="$(NEWLIB_CFLAGS)" CC_FOR_BUILD="$(CC)" CXXFLAGS="$(NEWLIB_CXXFLAGS)" $(PROJECTS)/newlib-cygwin/newlib/configure --host=$(TARGET) --prefix=$(PREFIX) --enable-newlib-io-long-long --enable-newlib-io-c99-formats --enable-newlib-long-time_t $(NEWLIB_FLAGS) $(L2) \
	; else touch "$(BUILD)/newlib/newlib/Makefile"; fi

$(PROJECTS)/newlib-cygwin/newlib/configure:
	scripts/repos clone newlib-cygwin 4
endif

ifeq ($(TARGET),m68k-amigaos)
# =================================================
# ixemul
# =================================================
.PHONY: ixemul
ixemul:	$(BUILD)/ixemul/_done

# The headers, the startup files, the libc.a stubs, and ixemul.library and ixnet.library for
# the 68000 and for a 68020 with FPU, which the testsuite's -mcrt=ixemul boards use.  Installed
# where ixemul's own make install puts them.
#
# - ixemul only builds in its source tree, hence the copy, in which ixemul's own
#   scripts/split-string-literals rewrites the multi-line string literals of the inline
#   assembly, which GCC 3.3 and later reject.
# - toolchain.mk has a target for what we install: ixemul's all also builds the utilities,
#   which link with the installed libc.a.
# - -mcrt=nix20: configure checks that the compiler can link a program, which takes a C
#   library that is installed already.  Nothing of it ends up in ixemul.
# - -mfp-ret-also-in-d0: the libraries for an FPU also serve programs without FPU code.
#   In CC, as ixemul compiles programs for the build machine with CFLAGS too.
IXEMUL_FILES = $(wildcard $(addprefix $(PROJECTS)/ixemul/,* */* */*/*))
IXEMUL_PREFIX = $(PREFIX)/$(TARGET)/ixemul
IXEMUL_LIBRARIES = 68000.soft-float 68020.68881
# -O2 makes ixemul.library 52 KB larger, and its C library functions at most 12% faster.
IXEMUL_CFLAGS ?= -Os
IXEMUL_CRT0 = $(addsuffix .o,crt0 bcrt0 gcrt0 lcrt0 mcrt0 rcrt0 scrt0)

$(BUILD)/ixemul/_done: $(PROJECTS)/ixemul/configure $(IXEMUL_FILES) $(BUILD)/gcc/_libgcc_done $(BUILD)/ndk-include_ndk
	rm -rf $(BUILD)/ixemul
	mkdir -p $(BUILD)/ixemul
	rsync -a --no-group --exclude=.git $(PROJECTS)/ixemul/ $(BUILD)/ixemul/
	$(L0)"split ixemul string literals"$(L1) find $(BUILD)/ixemul -name '*.[ch]' -exec $(BUILD)/ixemul/scripts/split-string-literals {} + $(L2)
	printf '%s\n' 'include Makefile' 'toolchain: gcc-ok $$(base-targets) $$(cpu-os-targets) $$(cpu-fpu-os-targets)' >$(BUILD)/ixemul/toolchain.mk
	$(L0)"configure ixemul"$(L1) cd $(BUILD)/ixemul && CC="$(TARGET)-gcc -mfp-ret-also-in-d0" CFLAGS="$(IXEMUL_CFLAGS)" AR="$(TARGET_AR_FOR_BUILD)" RANLIB="$(TARGET_RANLIB_FOR_BUILD)" LDFLAGS=-mcrt=nix20 ./configure --host=$(TARGET) --prefix=$(IXEMUL_PREFIX) $(L2)
	$(L0)"make ixemul"$(L1) $(MAKE) -C $(BUILD)/ixemul -f toolchain.mk toolchain CPU-FPU-TYPES="$(IXEMUL_LIBRARIES)" && $(MAKE) -C $(BUILD)/ixemul/libsrc $(L2)
	rm -rf $(IXEMUL_PREFIX)
	mkdir -p $(addprefix $(IXEMUL_PREFIX)/,lib/libb lib/libb32/libm020 Sys/libs)
	rsync -a --no-group $(BUILD)/ixemul/include/ $(IXEMUL_PREFIX)/include/
	cp $(addprefix $(BUILD)/ixemul/libsrc/,$(IXEMUL_CRT0) libc.a libc_p.a) $(IXEMUL_PREFIX)/lib/
	cp $(BUILD)/ixemul/libsrc/libbc.a $(IXEMUL_PREFIX)/lib/libb/libc.a
	cp $(BUILD)/ixemul/libsrc/libb32c.a $(IXEMUL_PREFIX)/lib/libb32/libm020/libc.a
	cp $(BUILD)/ixemul/library/68000/soft-float/amigaos/ixemul.library $(IXEMUL_PREFIX)/Sys/libs/ixemul.library
	cp $(BUILD)/ixemul/library/68020/68881/amigaos/ixemul.library $(IXEMUL_PREFIX)/Sys/libs/ixemul-020-fpu.library
	cp $(BUILD)/ixemul/ixnet/68000/amigaos/ixnet.library $(IXEMUL_PREFIX)/Sys/libs/ixnet.library
	cp $(BUILD)/ixemul/ixnet/68020/amigaos/ixnet.library $(IXEMUL_PREFIX)/Sys/libs/ixnet-020.library
	# ixemul's libc.a has the math functions.  An empty libm.a, in the first directory that
	# -mcrt=ixemul searches, keeps -lm from finding newlib's.
	printf '!<arch>\n' >$(IXEMUL_PREFIX)/lib/libm.a
	echo "done" >$@

# All of ixemul: also the libraries for the other CPUs, the utilities and the man pages.
# ZONEINFO=: the timezone database is compiled by a zic built for the target.
.PHONY: ixemul-full
ixemul-full: $(BUILD)/ixemul/_done
	$(L0)"make ixemul-full"$(L1) $(MAKE) -C $(BUILD)/ixemul LDFLAGS=-mcrt=ixemul ZONEINFO= $(L2)
	$(L0)"install ixemul-full"$(L1) $(MAKE) -C $(BUILD)/ixemul install $(L2)

# repos-current: a .repos from before ixemul was a module has no line for it
$(PROJECTS)/ixemul/configure: | repos-current
	scripts/repos clone ixemul 4
endif

# =================================================
# sdk installation
# =================================================
# sdk-<name> installs sdk/<name>.sdk
# Some SDKs are supplied by the platform kit itself.
ifeq ($(TARGET),ppc-amigaos)
  BUNDLED_SDKS := ahi camd cgx filesysbox mui mcc_betterstring mcc_guigfx mcc_nlist mcc_texteditor mcc_thebar p96 warp3d xad
else ifeq ($(TARGET),ppc-morphos)
  BUNDLED_SDKS := ahi camd cgx guigfx mui openpci poseidon render reqtools xad
else ifeq ($(TARGET),ppc-warpos)
  BUNDLED_SDKS := ahi camd cgx reqtools warp3d xad
endif

SDK_FILES := $(shell grep -l '^Targets: .*$(TARGET)' sdk/*.sdk)
ifneq (,$(PPC_TARGET))
  SDK_PREREQ := ndk sfdc
  $(addprefix sdk-,$(BUNDLED_SDKS)): ndk
else
  # Descriptors without a Targets line predate the PowerPC ports.
  SDK_FILES += $(shell grep -L '^Targets:' sdk/*.sdk)
  SDK_PREREQ := libnix
endif
SDKS := $(patsubst sdk/%.sdk,sdk-%,$(SDK_FILES))
ifeq ($(TARGET),ppc-amigaos)
sdk-guigfx: sdk-render
else ifneq (,$(PPC_TARGET))
$(filter sdk-mcc_%,$(SDKS)): sdk-mui
endif
.PHONY: all-sdk $(SDKS) $(addprefix sdk-,$(BUNDLED_SDKS))
all-sdk: $(SDKS) $(addprefix sdk-,$(BUNDLED_SDKS))

define install-sdk
	$(L0)"sdk $(1)"$(L1) BUILD="$(BUILD)" HOST_RUNNER="$(HOST_RUNNER)" EXEEXT="$(EXEEXT)" TARGET_CC_FOR_BUILD="$(TARGET_CC_FOR_BUILD)" TARGET_AR_FOR_BUILD="$(TARGET_AR_FOR_BUILD)" FD2SFD_FOR_BUILD="$(FD2SFD_FOR_BUILD)" SFDC_FOR_BUILD="$(SFDC_FOR_BUILD)" LHA_FOR_BUILD="$(LHA_FOR_BUILD)" $(CURDIR)/scripts/sdk-install $(1) $(PREFIX) $(L2)
endef

# a static pattern rule: make skips the implicit rule search for phony targets
$(filter-out sdk-powersdl,$(SDKS)): sdk-%: sdk/%.sdk $(SDK_PREREQ) | $(LHA_PREREQ)
	$(call install-sdk,$*)

ifeq ($(TARGET),ppc-morphos)
POWERSDL_SRC := $(BUILD)/sdk/powersdl_src/source
POWERSDL_ADDONS := SDL_gfx SDL_image SDL_mixer SDL_net SDL_sound SDL_ttf smpeg
POWERSDL_LIBS := $(addsuffix .a,$(addprefix lib,SDL $(POWERSDL_ADDONS)))
sdk-powersdl: sdk/powersdl.sdk $(SDK_PREREQ) libgcc $(POWERSDL_SRC)/SDL/MorphOS/Makefile
	$(call install-sdk,powersdl)
	$(L0)"make PowerSDL"$(L1) $(MAKE) -C $(POWERSDL_SRC)/SDL/MorphOS \
	  CC="$(TARGET)-gcc -std=gnu11 -fcommon" AR=$(TARGET)-ar \
	  lib/libSDL.a lib/libb32/libSDL.a lib/libb32/libSDL-nc.a $(L2)
	# The add-on FDs use sysv,r12base. Use the same glue generator as upstream.
	$(L0)"make PowerSDL add-ons"$(L1) set -e; cd $(POWERSDL_SRC); \
	  inc=$(PREFIX)/$(TARGET)/os-include; export AS=$(TARGET)-as AR=$(TARGET)-ar; \
	  for name in $(POWERSDL_ADDONS); do \
	    base=powersdl_$${name#SDL_}; clib=$$inc/clib/$${base}_protos.h; \
	    case $$name in \
	      SDL_sound) src=SDL_sound/MorphOS/libSDL_sound.c ;; \
	      smpeg) src=smpeg/MorphOS/libsmpeg.c; base=smpeg; clib=smpeg/MorphOS/include/clib/smpeg_protos_real.h ;; \
	      *) src=$$name/morphos/lib$${name}shared.c ;; \
	    esac; \
	    for mode in gluelib brelgluelib; do \
	      dir=SDL/MorphOS/lib; flags=; \
	      if test "$$mode" = brelgluelib; then dir=$$dir/libb32; flags=-mresident32; fi; \
	      perl ../Development/gg/bin/cvinclude.pl --fd="$$inc/fd/$${base}_lib.fd" \
	        --clib="$$clib" --$$mode="$$dir/lib$$name.a"; \
	      test -s "$$dir/lib$$name.a"; \
	      $(TARGET)-gcc -std=gnu11 -noixemul -mcpu=750 -Os -fcommon $$flags -I"$$inc/SDL" -c "$$src" -o "$$dir/$$name.o"; \
	      $(TARGET)-ar rs "$$dir/lib$$name.a" "$$dir/$$name.o"; \
	    done; \
	  done $(L2)
	cd $(POWERSDL_SRC)/SDL/MorphOS/lib && install -m 644 $(POWERSDL_LIBS) $(PREFIX)/$(TARGET)/lib/
	install -m 644 $(POWERSDL_SRC)/SDL/MorphOS/lib/libsmpeg.a $(PREFIX)/$(TARGET)/lib/libnix/
	set -e; cd $(POWERSDL_SRC)/SDL/MorphOS/lib/libb32; \
	  for dir in $(PREFIX)/$(TARGET)/lib/libb32{,/libnix,/newlib}; do \
	    mkdir -p "$$dir"; install -m 644 $(POWERSDL_LIBS) libSDL-nc.a "$$dir/"; \
	  done

$(POWERSDL_SRC)/SDL/MorphOS/Makefile: $(DOWNLOAD)/$(powersdl_ARCHIVE) $(DOWNLOAD)/$(ppc-morphos_ARCHIVE) $(wildcard patches/powersdl/*.diff) scripts/sdk-patch | $(LHA_PREREQ)
	rm -rf $(BUILD)/sdk/powersdl_src
	mkdir -p $(BUILD)/sdk
	$(L0)"unpack PowerSDL"$(L1) cd $(BUILD)/sdk && $(LHA_FOR_BUILD) xf $(abspath $<) \
	  'powersdl_src/source/SDL/MorphOS/*' 'powersdl_src/source/SDL/include/*' \
	  'powersdl_src/source/SDL_*/morphos/libSDL_*shared.c' 'powersdl_src/source/SDL_sound/MorphOS/libSDL_sound.c' \
	  'powersdl_src/source/smpeg/MorphOS/libsmpeg.c' 'powersdl_src/source/smpeg/MorphOS/include/clib/smpeg_protos_real.h' $(L2)
	# Keep the publisher's generator and its Perl dependency in the build tree.
	cd $(BUILD)/sdk/powersdl_src && $(LHA_FOR_BUILD) pq $(word 2,$^) morphossdk/sdk.pack | \
	  tar -xJf - Development/gg/bin/cvinclude.pl Development/gg/bin/Tie/IxHash.pm
	scripts/sdk-patch $(POWERSDL_SRC) $(wildcard patches/powersdl/*.diff)
	touch $@
endif

ifeq ($(TARGET),m68k-amigaos)
# The classic SDL SDK is built from source with the upstream AmigaOS 3 makefile.
.PHONY: sdk-sdl
all-sdk: sdk-sdl
sdk-sdl: $(BUILD)/sdk/sdl/Makefile.amigaos3 sdk-ahi sdk-cgx libgcc vasm
	$(L0)"make SDL"$(L1) $(MAKE) -C $(BUILD)/sdk/sdl -f Makefile.amigaos3 PREFX=$(PREFIX) CPU=68040 GCCDEFINES=-std=gnu89 \
	  CC=$(TARGET)-gcc AS=$(TARGET)-as AR=$(TARGET)-ar RL=$(TARGET)-ranlib \
	  VASM=$(if $(HOST),$(BUILD_TOOLS_PREFIX),$(PREFIX))/bin/vasmm68k_mot $(L2)
	mkdir -p $(PREFIX)/usr/{include/SDL,lib,share/doc/SDL}
	install -m 644 $(BUILD)/sdk/sdl/{include,amiga/makefile-support}/*.h $(PREFIX)/usr/include/SDL/
	install -m 644 $(BUILD)/sdk/sdl/libSDL.a $(PREFIX)/usr/lib/
	install -m 644 $(BUILD)/sdk/sdl/{README,README-SDL.txt,README.AmigaOS,CREDITS,COPYING,BUGS} $(PREFIX)/usr/share/doc/SDL/

$(BUILD)/sdk/sdl/Makefile.amigaos3: $(DOWNLOAD)/$(sdl_ARCHIVE) $(wildcard patches/sdl/*.diff) scripts/sdk-patch
	rm -rf $(@D)
	mkdir -p $(@D)
	tar -xzf $< --strip-components=1 -C $(@D)
	scripts/sdk-patch $(@D) $(wildcard patches/sdl/*.diff)
	touch $@
endif

# =================================================
# tag a release
# =================================================
# Tag TAG in every module of default-repos and in this repository; see
# scripts/release-tag.  A dry run unless CONFIRM=yes:
#   make release-tag TAG=v16.2-rc18 NOTES=notes.md [CONFIRM=yes]
.PHONY: release-tag
release-tag:
	scripts/release-tag "$(TAG)" "$(NOTES)" $(if $(filter yes,$(CONFIRM)),--confirm)

# The reviewers of the pull requests merged since the release SINCE, and how
# many each approved, as a Markdown table for the release notes:
#   make -s release-reviewers SINCE=v16.2-rc24 [UNTIL=<tag or date>]
.PHONY: release-reviewers
release-reviewers:
	scripts/release-reviewers "$(SINCE)" $(UNTIL)

# =================================================
# volamos
# =================================================
# The simulator the volamos board runs the target testsuite under.  A
# published release binary is used rather than a source build, so neither CI
# nor a contributor needs a Rust toolchain; hosts without a release build it
# themselves and put it on PATH.
VOLAMOS_UNAME_S := $(shell uname -s)
VOLAMOS_UNAME_M := $(shell uname -m)

ifeq ($(VOLAMOS_UNAME_S),Linux)
  ifeq ($(VOLAMOS_UNAME_M),x86_64)
    VOLAMOS_HOST := x86_64-unknown-linux-musl
  endif
  ifneq (,$(filter $(VOLAMOS_UNAME_M),aarch64 arm64))
    VOLAMOS_HOST := aarch64-unknown-linux-musl
  endif
endif
ifeq ($(VOLAMOS_UNAME_S),Darwin)
  ifneq (,$(filter $(VOLAMOS_UNAME_M),aarch64 arm64))
    VOLAMOS_HOST := aarch64-apple-darwin
  endif
endif

# the volamos the tests run, which comes with the toolchain
VOLAMOS = $(PREFIX)/bin/volamos

.PHONY: volamos
volamos: $(VOLAMOS)

ifeq (,$(VOLAMOS_HOST))
$(VOLAMOS):
	@echo "volamos has no release for $(VOLAMOS_UNAME_S) $(VOLAMOS_UNAME_M)." >&2
	@echo "Build it from https://github.com/sidick/volamos and copy it to $(PREFIX)/bin." >&2
	@exit 1
else
VOLAMOS_DIR := $(volamos-$(VOLAMOS_HOST)_DIR)
VOLAMOS_ARC := $(volamos-$(VOLAMOS_HOST)_ARCHIVE)

# Written under another name first, so that a failure leaves nothing that looks done, and
# to stdout, as tar run by root would keep the owner in the archive.
$(VOLAMOS): $(DOWNLOAD)/$(VOLAMOS_ARC)
	@mkdir -p $(PREFIX)/bin
	$(L0)"unpack volamos"$(L1) tar xzOf $(DOWNLOAD)/$(VOLAMOS_ARC) $(VOLAMOS_DIR)/volamos >$@.new && \
	  chmod 755 $@.new && mv -f $@.new $@$(L2)

# all installs it too, so that the toolchain can run what it builds. Not in a
# toolchain for another host, as it is a program for this one.
ifeq (,$(HOST)$(PPC_TARGET))
all: $(VOLAMOS)
endif
endif

# =================================================
# run gcc torture check
# =================================================
# volamos is the default board; the vamos one runs the same tests under vamos, for comparison.
ifeq (,$(board))
board = volamos
endif

# A check-* target builds what it tests (min, or just binutils or gcc) when
# its stamps are missing, so it also works in a fresh tree, as a /ci make
# comment runs it; an existing build is left alone, even an old one.
# $(call if-missing,FILES,TARGET) is TARGET if any of FILES is missing.
if-missing = $(if $(filter-out $(wildcard $(1)),$(1)),$(2))

BINUTILS_IF_MISSING = $(call if-missing,$(BUILD)/binutils/_done,binutils)
GDB_IF_MISSING = $(call if-missing,$(BUILD)/binutils/_gdb,gdb)
GCC_IF_MISSING = $(call if-missing,$(BUILD)/gcc/_done,gcc)
# Only m68k builds ixemul separately. PPC uses the target SDK.
MIN_IF_MISSING = $(call if-missing,$(BUILD)/gcc/_libgcc_done $(if $(PPC_TARGET),,$(BUILD)/ixemul/_done),min)
# min includes none of these
CLIB2_IF_MISSING = $(call if-missing,$(BUILD)/clib2/_done,clib2)
LIBNIX4_IF_MISSING = $(call if-missing,$(BUILD)/libnix/libb/libnix4.library,libnix4.library)

# SIM= runs every check under another simulator, such as a local volamos
# build: `make check SIM=/path/to/volamos`.  Without it, the checks run the
# volamos in $(PREFIX)/bin, installing it first, and a board's
# baseboards/*.exp picks its own simulator (vamos/volamos).
RUNTEST_SIM = $(if $(SIM), SIM=$(SIM))
SIM_BIN = $(or $(SIM),$(VOLAMOS))
SIM_PREREQ = $(if $(SIM),,$(VOLAMOS))

ifeq ($(TARGET),ppc-warpos)
ifneq (,$(VOLAMOS_HOST)$(SIM))
check-package: $(SIM_PREREQ)
endif
endif

BOARD_PREREQ = $(if $(filter volamos%,$(board)),$(SIM_PREREQ))
BOARD_PREREQ += $(if $(findstring -mcrt=clib2,$(board)),$(CLIB2_IF_MISSING))

# Point dejagnu at the in-repo board descriptions in baseboards/ which wire up
# vamos/volamos as the simulator.
export DEJAGNU ?= $(CURDIR)/dejagnu-site.exp

# The directories of the ixemul.library volamos runs -mcrt=ixemul tests with, without and with
# -m68881, whose code expects doubles back in fp0: only the FPU libraries return them there.
export IXEMUL_LIBS ?= $(BUILD)/ixemul/library/68000/soft-float/amigaos
export IXEMUL_FPU_LIBS ?= $(BUILD)/ixemul/library/68020/68881/amigaos

# Where the results of the C and C++ testsuites go.
TESTSUITE = $(BUILD)/gcc/gcc/testsuite/gcc
CXXTESTSUITE = $(BUILD)/gcc/gcc/testsuite/g++

# Each gcc testsuite run has its own directory, gcc's TESTSUITEDIR, for runtest's files and the
# test programs, so make -j can run several side by side; its .sum and .log are then copied to
# $(TESTSUITE) or $(CXXTESTSUITE).  $(call gcc-testsuite,NAME,TOOL) is where runtest writes.
# The runs start in gcc's gcc/ directory: the top-level Makefile passes no TESTSUITEDIR down.
gcc-testsuite-dir = testsuite.$(1)
gcc-testsuite = $(BUILD)/gcc/gcc/$(call gcc-testsuite-dir,$(1))/$(2)
RUSTTESTSUITE = $(BUILD)/gcc/gcc/testsuite/rust
# libstdc++'s tests link with the libstdc++ of the directory they run in: the multilib that the
# board's options select, as libm020/libm881 for board=volamos/-mcrt=newlib/-m68020-60/-m68881.
board-flags = $(wordlist 2,$(words $(subst /, ,$(board))),$(subst /, ,$(board)))
LIBSTDCXXTESTSUITE = $(BUILD)/gcc/$(TARGET)/$(shell $(PREFIX)/bin/$(TARGET)-gcc $(board-flags) -print-multi-directory)/libstdc++-v3/testsuite

# The gcc testsuites need the target libraries of the compiler they test, so they refuse to run
# when the libraries are older than gcc.
.PHONY: check-gcc-libs
check-gcc-libs:
	if [ -e $(BUILD)/gcc/_libgcc_done ] && [ $(BUILD)/gcc/_libgcc_done -ot $(BUILD)/gcc/_done ]; then \
		echo "The target libraries are older than gcc: run make libgcc first" >&2; exit 1; \
	fi

# What the gcc testsuite runs share in gcc's build tree, made before they start, as several may
# start at once: the libnix link through which the uninstalled driver's sdk_root finds libnix,
# and the site.exp that each run copies into its TESTSUITEDIR.  A run that another make starts
# finds them in place and leaves them alone.
.PHONY: gcc-testsuite-setup
gcc-testsuite-setup: $(MIN_IF_MISSING)
	[ "$$(readlink $(BUILD)/gcc/$(TARGET)/libnix)" = $(PREFIX)/$(TARGET)/libnix ] || \
	  ln -sfn $(PREFIX)/$(TARGET)/libnix $(BUILD)/gcc/$(TARGET)/libnix
	$(MAKE) --no-print-directory -C $(BUILD)/gcc/gcc site.exp

# The quick tests, which CI runs on every build, along with check-gcc-fast.
.PHONY: check-fast
check-fast: check-shell check-multilib check-binutils check-sfdc check-libpthread check-examples

# gcc's quick testsuites.  Each gcc testsuite run has its own TESTSUITEDIR, so these and those of
# check-gcc run side by side with make -j.
.PHONY: check-gcc-fast
check-gcc-fast: check-gcc-amigaos check-gcc-m68k

# check-gcc-c on more boards. nix20-fbaserel32 covers 68020 code with FPU instructions on
# a4-relative data, and newlib-68060 covers newlib, the soft-float 68020 multilib and code for
# the 68060, which lacks some 68020 instructions.
CHECK_GCC_C_BOARD_TARGETS = check-gcc-c-ixemul check-gcc-c-nix20-fbaserel32 check-gcc-c-newlib-68060
.PHONY: $(CHECK_GCC_C_BOARD_TARGETS)
$(CHECK_GCC_C_BOARD_TARGETS): $(MIN_IF_MISSING) $(SIM_PREREQ) gcc-testsuite-setup
check-gcc-c-ixemul:
	$(MAKE) --no-print-directory check-gcc-c board=volamos/-mcrt=ixemul/-m68020-60/-m68881
check-gcc-c-nix20-fbaserel32:
	$(MAKE) --no-print-directory check-gcc-c board=volamos/-mcrt=nix20/-m68020-60/-m68881/-fbaserel32
check-gcc-c-newlib-68060:
	$(MAKE) --no-print-directory check-gcc-c board=volamos/-mcrt=newlib/-m68060

.PHONY: check-gcc
check-gcc: check-gcc-fast check-gcc-c $(CHECK_GCC_C_BOARD_TARGETS) check-gcc-c++

# The C runtimes' own tests, and libc-test's of make check.  libc-test passes on clib2: both
# groups, and the math one with an FPU too.  Its functional group passes on newlib and libnix
# too, with the expected failures scripts/libc-test lists; with the FPU, -ffloat-store rounds a
# double to its precision on assignment, as C99 wants and gcc doesn't on m68k.
.PHONY: check-libc
check-libc:
	$(MAKE) --no-print-directory check-newlib
	$(MAKE) --no-print-directory check-libnix
	$(MAKE) --no-print-directory check-libc-test libc-test-crt=clib2 libc-test-cflags="-O2"
	$(MAKE) --no-print-directory check-libc-test libc-test-crt=clib2 libc-test-group=math libc-test-cflags="-O2 -m68020-60 -m68881"
	$(MAKE) --no-print-directory check-libc-test libc-test-crt=newlib libc-test-group=functional libc-test-cflags="-O2"
	$(MAKE) --no-print-directory check-libc-test libc-test-crt=newlib libc-test-group=functional libc-test-cflags="-O2 -m68020-60 -m68881 -ffloat-store"
	$(MAKE) --no-print-directory check-libc-test libc-test-crt=nix20 libc-test-group=functional libc-test-cflags="-O2"

# What a release must pass; the release workflow runs it.  With make -j the three groups run side
# by side.  check-libc and check-gcc run their tests in sub-makes, so what those share is built
# here first, once.
.PHONY: check
check: check-fast check-libc check-gcc
check-libc check-gcc: $(MIN_IF_MISSING) $(SIM_PREREQ)

# The gas and ld dump tests run on the build machine under DejaGnu.
# The gas m68k tests written for ELF expect % register syntax and fail on this target,
# so gas's own exit status is ignored and only the Amiga tests decide.
.PHONY: check-binutils
check-binutils: check-binutils-gas check-binutils-ld

.PHONY: check-binutils-gas
ifneq (,$(PPC_TARGET))
check-binutils-gas: gas-tests = ppc.exp
else
check-binutils-gas: gas-tests = all.exp
check-binutils-gas: gas-filter = .*[Aa]miga
endif
check-binutils-gas: $(BINUTILS_IF_MISSING)
	@rm -f $(BUILD)/binutils/gas/testsuite/gas.sum
	$(L0)"$@"$(L1)$(MAKE) -C $(BUILD)/binutils/gas check "RUNTESTFLAGS=$(gas-tests)" $(if $(gas-filter),|| true)$(L2)
	@{ echo '----- gas -----'; grep -E '^(PASS|FAIL|ERROR|XPASS|UNRESOLVED)$(gas-filter)' $(BUILD)/binutils/gas/testsuite/gas.sum 2>/dev/null || echo '(no tests run)'; } | tee $@.summary.txt
	@echo "results: $(BUILD)/binutils/gas/testsuite/gas.{sum,log}"
	@grep -qE '^PASS$(gas-filter)' $(BUILD)/binutils/gas/testsuite/gas.sum
	@! grep -qE '^(FAIL|ERROR|XPASS|UNRESOLVED)$(gas-filter)' $(BUILD)/binutils/gas/testsuite/gas.sum

.PHONY: check-binutils-ld
ifeq ($(TARGET),ppc-morphos)
# The MorphOS tests link two C files with the installed compiler.
check-binutils-ld: $(MIN_IF_MISSING)
check-binutils-ld: ld-tests = powerpc.exp CC_FOR_TARGET=$(PREFIX)/bin/$(TARGET)-gcc
else ifeq ($(TARGET),ppc-amigaos)
check-binutils-ld: ld-tests = powerpc.exp=amigaos-brel*
else
check-binutils-ld: ld-tests = amiga.exp
endif
check-binutils-ld: $(BINUTILS_IF_MISSING)
	@rm -f $(BUILD)/binutils/ld/ld.sum
	$(L0)"$@"$(L1)$(MAKE) -C $(BUILD)/binutils/ld check "RUNTESTFLAGS=$(ld-tests)"$(L2)
	@{ echo '----- ld -----'; grep -E '^(PASS|FAIL|ERROR|XPASS|UNRESOLVED)' $(BUILD)/binutils/ld/ld.sum 2>/dev/null || echo '(no tests run)'; } | tee $@.summary.txt
	@echo "results: $(BUILD)/binutils/ld/ld.{sum,log}"
	@grep -qE '^PASS' $(BUILD)/binutils/ld/ld.sum
	@! grep -qE '^(FAIL|ERROR|XPASS|UNRESOLVED)' $(BUILD)/binutils/ld/ld.sum

# gcc's tests for AmigaOS, and those for any m68k target.
check-gcc-amigaos: gcc-target-exp = gcc.target/m68k/amigaos/amigaos.exp
check-gcc-m68k: gcc-target-exp = gcc.target/m68k/m68k.exp
.PHONY: check-gcc-amigaos check-gcc-m68k
check-gcc-amigaos check-gcc-m68k: check-gcc-%: $(MIN_IF_MISSING) check-gcc-libs $(BOARD_PREREQ) gcc-testsuite-setup
	$(L0)"$@$(check-gcc-c-board)"$(L1)$(MAKE) -C $(BUILD)/gcc/gcc check-gcc TESTSUITEDIR=$(call gcc-testsuite-dir,$*$(check-gcc-c-board)) "RUNTESTFLAGS=--target_board=$(board) $(gcc-target-exp)$(RUNTEST_SIM)"$(L2)
	mkdir -p $(TESTSUITE)
	cp -f $(call gcc-testsuite,$*$(check-gcc-c-board),gcc)/gcc.sum $(TESTSUITE)/gcc-$*$(check-gcc-c-board).sum; cp -f $(call gcc-testsuite,$*$(check-gcc-c-board),gcc)/gcc.log $(TESTSUITE)/gcc-$*$(check-gcc-c-board).log
	{ echo '----- $*.exp $(board) -----'; grep '^# of' $(TESTSUITE)/gcc-$*$(check-gcc-c-board).sum || echo '(no tests run)'; grep -E '^(FAIL|ERROR|XPASS)' $(TESTSUITE)/gcc-$*$(check-gcc-c-board).sum || true; } | tee $@$(check-gcc-c-board).summary.txt
	echo "results: $(TESTSUITE)/gcc-$*$(check-gcc-c-board).{sum,log}"
	test ! -f $(PROJECTS)/gcc/gcc/testsuite/$(gcc-target-exp) || grep -q '^# of expected passes' $(TESTSUITE)/gcc-$*$(check-gcc-c-board).sum
	! grep -qE '^(FAIL|ERROR|XPASS)' $(TESTSUITE)/gcc-$*$(check-gcc-c-board).sum

# check-gcc-c runs all of execute.exp, and the gcc.dg tests that need the C library's C99
# math functions (c99_runtime, or HAVE_C99_RUNTIME from builtins-config.h), which only
# some of the C libraries have. constructor-1.c checks that the startup code runs
# constructors, which no test of execute.exp needs. Override check-gcc-c-exp to run other
# tests, as runtest arguments: check-gcc-c check-gcc-c-exp="'dg.exp=pr12*.c'"
c99-runtime-tests = $(notdir $(shell grep -l -e c99_runtime -e builtins-config.h $(PROJECTS)/gcc/gcc/testsuite/gcc.dg/$2*.c 2>/dev/null))
c99-runtime-exp = $(if $(call c99-runtime-tests,$1,$2),'$1=$(call c99-runtime-tests,$1,$2)')
ifdef check-c-exp
  check-gcc-c-exp = $(check-c-exp)
endif
check-gcc-c-exp ?= 'execute.exp=*' \
  'dg.exp=constructor-1.c $(call c99-runtime-tests,dg.exp,)' \
  $(call c99-runtime-exp,dg-torture.exp,torture/) \
  $(call c99-runtime-exp,tree-ssa.exp,tree-ssa/) \
  $(call c99-runtime-exp,ipa.exp,ipa/)

# The C suites are expected to be clean, so any FAIL, ERROR or XPASS fails the target.
# UNRESOLVED is tolerated: DejaGnu cannot tell whether the "amiga" object format
# supports weak symbols, so dg-require-weak tests (20030125-1.c) come out unresolved.
# On a board other than volamos, the gcc testsuite targets name their test directory and results
# after it, with the slashes dropped, so runs on different boards can run side by side:
# board=volamos/-mcrt=ixemul gives gcc-execute-volamos-mcrt=ixemul.sum and
# check-gcc-c-volamos-mcrt=ixemul.summary.txt.
check-gcc-c-board = $(if $(filter volamos,$(board)),,-$(subst /,,$(board)))
.PHONY: check-gcc-c
check-gcc-c: $(MIN_IF_MISSING) check-gcc-libs $(BOARD_PREREQ) gcc-testsuite-setup
	$(L0)"$@$(check-gcc-c-board)"$(L1)$(MAKE) -C $(BUILD)/gcc/gcc check-gcc TESTSUITEDIR=$(call gcc-testsuite-dir,execute$(check-gcc-c-board)) "RUNTESTFLAGS=--target_board=$(board) $(strip $(check-gcc-c-exp))$(RUNTEST_SIM)"$(L2)
	mkdir -p $(TESTSUITE)
	cp -f $(call gcc-testsuite,execute$(check-gcc-c-board),gcc)/gcc.sum $(TESTSUITE)/gcc-execute$(check-gcc-c-board).sum; cp -f $(call gcc-testsuite,execute$(check-gcc-c-board),gcc)/gcc.log $(TESTSUITE)/gcc-execute$(check-gcc-c-board).log
	{ echo '----- execute.exp $(board) -----'; grep '^# of' $(TESTSUITE)/gcc-execute$(check-gcc-c-board).sum || echo '(no tests run)'; grep -E '^(FAIL|ERROR|XPASS)' $(TESTSUITE)/gcc-execute$(check-gcc-c-board).sum || true; } | tee $@$(check-gcc-c-board).summary.txt
	echo "results: $(TESTSUITE)/gcc-execute$(check-gcc-c-board).{sum,log}"
	grep -q '^# of expected passes' $(TESTSUITE)/gcc-execute$(check-gcc-c-board).sum
	! grep -qE '^(FAIL|ERROR|XPASS)' $(TESTSUITE)/gcc-execute$(check-gcc-c-board).sum

# libnix's own target tests (test/Makefile check-target): built from the
# libnix sources with the installed cross compiler and run under volamos
# with its memory sanitizer and a dirty heap, as the volamos board.  The objects
# are left in projects/libnix/test and rebuilt on every run (-B), since they do
# not depend on the compiler.  The tests run with their build directory as the
# current one, where they may create files and popen starts itself: volamos's
# own default, SYS:, is shared by all its runs.  The libnix4 test runs on the
# installed libnix4.library, which min doesn't build.
.PHONY: check-libnix
check-libnix: $(MIN_IF_MISSING) $(LIBNIX4_IF_MISSING) $(SIM_PREREQ)
	set -o pipefail; $(MAKE) --no-print-directory -B -C $(PROJECTS)/libnix/test check-target \
	  CROSS_CC=$(PREFIX)/bin/$(TARGET)-gcc SIM=$(SIM_BIN) \
	  SIMFLAGS="--stack 4K --sanitize --dirty-heap -V TESTS:$(PROJECTS)/libnix/test/build --cwd TESTS:" \
	  2>&1 | tee $@.summary.txt

# sfdc's own tests (test/Makefile): check looks at what the installed sfdc
# writes, and check-compile compiles the stubs, the library base and the LVO
# symbols with the installed cross compiler, which sfdc's own CI lacks.  sfdc's
# fd2pragma script is tested from the build tree: the C fd2pragma is installed.
.PHONY: check-sfdc
check-sfdc: $(MIN_IF_MISSING) $(BUILD)/sfdc/_done
ifeq ($(TARGET),ppc-amigaos)
	$(L0)"$@"$(L1)$(MAKE) --no-print-directory -B -C $(PROJECTS)/sfdc/test check-os4-compile \
	  SFDC=$(SFDC_FOR_BUILD) OS4_CC=$(PREFIX)/bin/$(TARGET)-gcc OUT=$(BUILD)/sfdc/test-out$(L2)
else
	$(MAKE) --no-print-directory -C $(BUILD)/sfdc fd2pragma
	$(L0)"$@"$(L1)$(MAKE) --no-print-directory -B -C $(PROJECTS)/sfdc/test \
	  SFDC=$(SFDC_FOR_BUILD) FD2PRAGMA=$(BUILD)/sfdc/fd2pragma \
	  CC=$(PREFIX)/bin/$(TARGET)-gcc OUT=$(BUILD)/sfdc/test-out$(L2)
endif

# Build libpthread's regression programs for each multilib, check what they
# link, and run under volamos the ones that pass there.  They link with the
# target libraries of min, libatomic among them.
.PHONY: check-libpthread
check-libpthread: $(MIN_IF_MISSING) $(BUILD)/libpthread/_done $(SIM_PREREQ)
	set -o pipefail; if grep -q '^check:' $(BUILD)/libpthread/Makefile.m68k-amigaos; then \
	  $(MAKE) --no-print-directory -C $(BUILD)/libpthread -f Makefile.m68k-amigaos check \
	    CC=$(PREFIX)/bin/$(TARGET)-gcc CXX=$(PREFIX)/bin/$(TARGET)-g++ \
	    AR=$(PREFIX)/bin/$(TARGET)-ar SIM=$(SIM_BIN); \
	  else echo 'SKIP: aros-stuff does not yet have the pthread check target'; fi \
	  2>&1 | tee $@.summary.txt

# newlib's own testsuite, linked against the installed newlib: the base
# multilib without an FPU and the 68020/68881 one with an FPU.
# newlib's check-DEJAGNU runs a single runtest in one directory, where every
# test program is written to a fixed name, so it uses one core.  Instead, one
# runtest per board and .exp file runs in its own directory, with a site.exp
# whose tmpdir points there, and make -j runs them side by side; the results
# are merged per board with gcc's dg-extract-results.sh.  site.exp is
# regenerated with build_alias as its host_alias, which the automake rule
# otherwise leaves empty, and CC_FOR_TARGET spares the PATH lookup.  All the
# runs go to the end, then any FAIL, or a board without results, fails the
# target.
NEWLIBTESTSUITE = $(BUILD)/newlib/newlib/testsuite
NEWLIB_BOARDS = volamos/-mcrt=newlib volamos/-mcrt=newlib/-m68020-60/-m68881
# a board's results directory: no slashes, and _ for =, which make doesn't allow in targets
newlib-board-dir = $(subst =,_,$(subst /,,$(1)))
NEWLIB_BOARD_DIRS = $(call newlib-board-dir,$(NEWLIB_BOARDS))
NEWLIB_TESTSRC = $(PROJECTS)/newlib-cygwin/newlib/testsuite
NEWLIB_EXPS = $(patsubst $(NEWLIB_TESTSRC)/%,%,$(sort $(wildcard $(NEWLIB_TESTSRC)/newlib.*/*.exp)))
# the results directory of board $(1) and .exp file $(2)
newlib-check-dir = $(NEWLIBTESTSUITE)/$(call newlib-board-dir,$(1))/$(subst /,_,$(2:.exp=))
NEWLIB_CHECKS = $(foreach b,$(NEWLIB_BOARDS),$(foreach e,$(NEWLIB_EXPS),$(call newlib-check-dir,$(b),$(e))/newlib.sum))

.PHONY: newlib-site-exp $(NEWLIB_CHECKS)
newlib-site-exp: $(MIN_IF_MISSING) $(SIM_PREREQ)
	@rm -f $(BUILD)/newlib/newlib/site.exp
	@$(MAKE) --no-print-directory -C $(BUILD)/newlib/newlib site.exp build_alias=`$(BUILD_CC) -dumpmachine` >/dev/null

# Each board and .exp file runs in its own directory, in parallel: runtest reads
# newlib's site.exp from there, and DEJAGNU_TMPDIR (see dejagnu-site.exp) keeps
# the test executables apart, or the 68000 board would run the FPU board's.
define newlib-check-rule
$(call newlib-check-dir,$(1),$(2))/newlib.sum: newlib-site-exp
	mkdir -p $$(@D)
	cp $(BUILD)/newlib/newlib/site.exp $$(@D)/site.exp
	cd $$(@D) && DEJAGNU_TMPDIR=$$(@D) runtest --tool newlib --srcdir $(NEWLIB_TESTSRC) --target_board=$(1) \
	  --outdir $$(@D) CC_FOR_TARGET=$(PREFIX)/bin/$(TARGET)-gcc$(RUNTEST_SIM) $(2) >runtest.out 2>&1 || true
endef
$(foreach b,$(NEWLIB_BOARDS),$(foreach e,$(NEWLIB_EXPS),$(eval $(call newlib-check-rule,$(b),$(e)))))

.PHONY: check-newlib
check-newlib: $(NEWLIB_CHECKS)
	@for b in $(NEWLIB_BOARD_DIRS); do \
	  sums=; for e in $(NEWLIB_EXPS); do sums="$$sums $(NEWLIBTESTSUITE)/$$b/`echo $${e%.exp} | tr / _`/newlib.sum"; done; \
	  $(PROJECTS)/gcc/contrib/dg-extract-results.sh $$sums >$(NEWLIBTESTSUITE)/$$b/newlib.sum; \
	  $(PROJECTS)/gcc/contrib/dg-extract-results.sh -L `echo $$sums | sed 's/newlib\.sum/newlib.log/g'` >$(NEWLIBTESTSUITE)/$$b/newlib.log; \
	done
	@for b in $(NEWLIB_BOARD_DIRS); do echo "----- newlib $$b -----"; grep -E '^(# of|FAIL|ERROR|XPASS)' $(NEWLIBTESTSUITE)/$$b/newlib.sum || echo '(no tests run)'; done | tee $@.summary.txt
	@echo "results: $(NEWLIBTESTSUITE)/<board>/newlib.{sum,log}"
	@for b in $(NEWLIB_BOARD_DIRS); do grep -q '^# of expected passes' $(NEWLIBTESTSUITE)/$$b/newlib.sum || exit 1; done
	@! grep -qE '^(FAIL|ERROR|XPASS)' $(foreach b,$(NEWLIB_BOARD_DIRS),$(NEWLIBTESTSUITE)/$(b)/newlib.sum)

# The full C++ testsuite, slow: about as long as the rest of `check` together.
.PHONY: check-gcc-c++
check-gcc-c++: $(MIN_IF_MISSING) check-gcc-libs $(BOARD_PREREQ) gcc-testsuite-setup
	$(L0)"$@$(check-gcc-c-board)"$(L1)$(MAKE) -C $(BUILD)/gcc/gcc check-g++ TESTSUITEDIR=$(call gcc-testsuite-dir,c++$(check-gcc-c-board)) "RUNTESTFLAGS=--target_board=$(board)$(RUNTEST_SIM)"$(L2)
	mkdir -p $(CXXTESTSUITE)
	cp -f $(call gcc-testsuite,c++$(check-gcc-c-board),g++)/g++.sum $(CXXTESTSUITE)/g++$(check-gcc-c-board).sum; cp -f $(call gcc-testsuite,c++$(check-gcc-c-board),g++)/g++.log $(CXXTESTSUITE)/g++$(check-gcc-c-board).log
	{ echo '----- c++ $(board) -----'; grep '^# of' $(CXXTESTSUITE)/g++$(check-gcc-c-board).sum || echo '(no tests run)'; grep -E '^(FAIL|ERROR|XPASS)' $(CXXTESTSUITE)/g++$(check-gcc-c-board).sum || true; } | tee $@$(check-gcc-c-board).summary.txt
	echo "results: $(CXXTESTSUITE)/g++$(check-gcc-c-board).{sum,log}"
	grep -q '^# of expected passes' $(CXXTESTSUITE)/g++$(check-gcc-c-board).sum
	! grep -qE '^(FAIL|ERROR|XPASS)' $(CXXTESTSUITE)/g++$(check-gcc-c-board).sum

# libstdc++'s testsuite runs on a 68020 with an FPU, unless board= names another: its thread
# tests need more memory than a 68000 addresses.
check-libstdc++: board = volamos/-mcrt=newlib/-m68020-60/-m68881

# libstdc++'s testsuite. Override check-libstdc++-exp to run other tests, as runtest arguments:
# check-libstdc++ check-libstdc++-exp="'conformance.exp=22_locale/*'"
check-libstdc++-exp ?= conformance.exp
.PHONY: check-libstdc++
check-libstdc++: $(MIN_IF_MISSING) check-gcc-libs $(BOARD_PREREQ) gcc-testsuite-setup
	rm -rf $(LIBSTDCXXTESTSUITE)/libstdc++.sum $(LIBSTDCXXTESTSUITE)/normal*
	$(L0)"$@"$(L1)$(MAKE) -C $(LIBSTDCXXTESTSUITE) check-DEJAGNU "RUNTESTFLAGS=--target_board=$(board) $(check-libstdc++-exp)$(RUNTEST_SIM)" || true$(L2)
	{ echo '----- libstdc++ $(board) -----'; grep '^# of' $(LIBSTDCXXTESTSUITE)/libstdc++.sum || echo '(no tests run)'; grep -E '^(FAIL|ERROR|XPASS)' $(LIBSTDCXXTESTSUITE)/libstdc++.sum || true; } | tee $@.summary.txt
	echo "results: $(LIBSTDCXXTESTSUITE)/libstdc++.{sum,log}"
	grep -q '^# of expected passes' $(LIBSTDCXXTESTSUITE)/libstdc++.sum
	! grep -qE '^(FAIL|ERROR|XPASS)' $(LIBSTDCXXTESTSUITE)/libstdc++.sum

# The old names of check-gcc-c, check-gcc-c++ and check-gcc-rust, and of
# check-gcc-c-exp above.
.PHONY: check-c check-c++ check-rust
check-c: check-gcc-c
check-c++: check-gcc-c++
check-rust: check-gcc-rust

# The build's own scripts, listed rather than globbed: a glob would also
# check a file that isn't committed, and with the wrong tool.
SHELL_SCRIPTS = \
	scripts/archives \
	scripts/checkout \
	scripts/install-sdk.sh \
	scripts/libc-test \
	scripts/manifest \
	scripts/release-reviewers \
	scripts/release-tag \
	scripts/repos \
	scripts/sdk-clean \
	scripts/sdk-download \
	scripts/sdk-install \
	scripts/sdk-patch \
	scripts/update-module \
	.github/scripts/override-repos.sh \
	.github/scripts/pr-status.sh
PYTHON_SCRIPTS = \
	.github/scripts/ci-command.py

.PHONY: check-shell
check-shell:
	shellcheck $(SHELL_SCRIPTS)

# Kept out of check, so that the release tests don't require ruff.
.PHONY: check-python
check-python:
	ruff check $(PYTHON_SCRIPTS)

# A libpython dependency would tie the gdb in a release to the build machine's distro
.PHONY: check-gdb-libpython
check-gdb-libpython:
	@! { command -v ldd >/dev/null && test -e $(PREFIX)/bin/$(TARGET)-gdb && ldd $(PREFIX)/bin/$(TARGET)-gdb | grep libpython; }

# The gccrs testsuite, for a toolchain built with ADDLANG=rust. It only
# reports: its standing failures are test bugs on a big-endian ILP32 target
# and CR+LF output through the simulator's pty.
.PHONY: check-gcc-rust
check-gcc-rust: $(BOARD_PREREQ) gcc-testsuite-setup
	$(L0)"$@$(check-gcc-c-board)"$(L1)$(MAKE) -C $(BUILD)/gcc/gcc check-rust TESTSUITEDIR=$(call gcc-testsuite-dir,rust$(check-gcc-c-board)) "RUNTESTFLAGS=--target_board=$(board)$(RUNTEST_SIM)"$(L2)
	mkdir -p $(RUSTTESTSUITE)
	cp -f $(call gcc-testsuite,rust$(check-gcc-c-board),rust)/rust.sum $(RUSTTESTSUITE)/rust$(check-gcc-c-board).sum; cp -f $(call gcc-testsuite,rust$(check-gcc-c-board),rust)/rust.log $(RUSTTESTSUITE)/rust$(check-gcc-c-board).log
	{ echo '----- rust $(board) -----'; grep '^# of' $(RUSTTESTSUITE)/rust$(check-gcc-c-board).sum || echo '(no tests run)'; grep -E '^(FAIL|ERROR|XPASS)' $(RUSTTESTSUITE)/rust$(check-gcc-c-board).sum || true; } | tee $@$(check-gcc-c-board).summary.txt
	echo "results: $(RUSTTESTSUITE)/rust$(check-gcc-c-board).{sum,log}"

# make check in each example, with the installed toolchain.
# With -j they run in parallel, each logged to its own file in log/.
CHECK_EXAMPLES := \
	check-examples-debugging \
	check-examples-library \
	check-examples-networking \
	check-examples-pthreads \
	check-examples-wbstartup
ifeq ($(THREADS),amigaos)
CHECK_EXAMPLES += check-examples-cxx_thread
endif

.PHONY: check-examples $(CHECK_EXAMPLES)
check-examples: $(CHECK_EXAMPLES)

$(CHECK_EXAMPLES): $(MIN_IF_MISSING) $(SIM_PREREQ)
	$(L0)"$@"$(L1)$(MAKE) -C examples/$(@:check-examples-%=%) check \
	  CC=$(PREFIX)/bin/$(TARGET)-gcc CXX=$(PREFIX)/bin/$(TARGET)-g++ \
	  GDB=$(PREFIX)/bin/$(TARGET)-gdb SFDC=$(SFDC_FOR_BUILD) VOLAMOS=$(SIM_BIN)$(L2)

check-examples-debugging: $(GDB_IF_MISSING) $(CLIB2_IF_MISSING)
check-examples-networking: $(CLIB2_IF_MISSING)

# libc-test, musl's testsuite: its groups of tests (math, and functional for
# printf, scanf, strto*, fnmatch, qsort and the string functions) on one C
# runtime, built with libc-test-cflags and run under volamos, see
# scripts/libc-test.  make check runs both groups on clib2, and the functional
# one on newlib and libnix; the math group still fails on those two (#239).
#   make check-libc-test libc-test-crt=newlib libc-test-cflags="-m68020-60 -m68881"
#   make check-libc-test libc-test-group=functional
libc-test-group ?= math functional
libc-test-crt ?= nix20
libc-test-cflags ?=
# seconds a test may run before it is killed and counted as failed
libc-test-timeout ?= 120
LIBC_TEST_PREREQ = $(if $(filter clib2,$(libc-test-crt)),$(CLIB2_IF_MISSING))

# repos-current: a .repos from before libc-test was a module has no line for it
$(PROJECTS)/libc-test/Makefile: | repos-current
	scripts/repos clone libc-test 4

# + for the jobserver: libc-test's make, which the script runs, shares this one's -j
.PHONY: check-libc-test
check-libc-test: $(PROJECTS)/libc-test/Makefile $(MIN_IF_MISSING) $(LIBC_TEST_PREREQ) $(SIM_PREREQ)
	+set -o pipefail; rm -f $@.summary.txt; rc=0; for group in $(libc-test-group); do \
	  LIBC_TEST_TIMEOUT=$(libc-test-timeout) SIM=$(SIM_BIN) scripts/libc-test --group $$group $(PROJECTS)/libc-test \
	    $(BUILD)/libc-test/$(libc-test-crt)$(subst $() ,,$(libc-test-cflags)) \
	    $(PREFIX) $(libc-test-crt) $(libc-test-cflags) | tee -a $@.summary.txt || rc=1; \
	done; exit $$rc

# =================================================
# info
# =================================================
.PHONY: info
info:
	echo $@ $(UNAME_S)
	echo TARGET=$(TARGET)
	echo PREFIX=$(PREFIX)
	echo GCC_VERSION=$(GCC_VERSION)
	echo CFLAGS=$(CFLAGS)
	echo CFLAGS_FOR_TARGET=$(CFLAGS_FOR_TARGET)
	echo CXXFLAGS_FOR_TARGET=$(CXXFLAGS_FOR_TARGET)
	$(CC) -v -E - </dev/null |& grep " version "
	$(CXX) -v -E - </dev/null |& grep " version "
	echo $(BUILD)
	echo $(PROJECTS)
	echo MODULES = $$(scripts/repos list | cut -d' ' -f1)

# make -s print-PACKAGE_VERSION prints one variable, for scripts
print-%:
	@echo '$($*)'

# Each module's remote, commit and branch or tag, as scripts/manifest
# writes .manifest.
.PHONY: b
b:
	scripts/manifest

# Check out every module at one point, see scripts/checkout: the tag,
# branch or commit ref in all of them, or each module's branch as it was at
# date.  With neither, each module's .repos branch.
#   make v ref=m68k-amigaos-gcc-v16.2-rc18
#   make v date=2026-09-01
.PHONY: v
v:
	@scripts/checkout $(if $(ref),ref $(ref),$(if $(date),date "$(date)"))

# Switch a module to another branch, in .repos and in its checkout
.PHONY: branch
branch:
	scripts/repos branch "$(mod)" "$(branch)"


# =================================================
# multilib support
# =================================================
ifeq ($(TARGET),ppc-amigaos)
MULTI = MODNAME/.: MODNAME/clib2:-mcrt=clib2 MODNAME/clib4:-mcrt=clib4 MODNAME/clib2/soft-float:-mcrt=clib2_-msoft-float
else ifeq ($(TARGET),ppc-morphos)
MULTI = MODNAME/.: MODNAME/libb32:-mbaserel32 MODNAME/libnix:-mclib=libnix MODNAME/newlib:-mclib=newlib \
		MODNAME/libb32/libnix:-mbaserel32_-mclib=libnix MODNAME/libb32/newlib:-mbaserel32_-mclib=newlib
else ifeq ($(TARGET),ppc-warpos)
MULTI = MODNAME/.:
else
MULTI_CRT = -mcrt=nix20
# The libm020 directories serve every CPU from the 68020 up, so they are
# built with -m68020-60, the instructions all of them implement.
MULTI = MODNAME/.: \
		MODNAME/libm020:-m68020-60 \
		MODNAME/libm020/libm881:-m68020-60_-m68881 \
		MODNAME/libb:-fbaserel \
		MODNAME/libb/libm020:-fbaserel_-m68020-60 \
		MODNAME/libb/libm020/libm881:-fbaserel_-m68020-60_-m68881 \
		MODNAME/libb32/libm020:-fbaserel32_-m68020-60 \
		MODNAME/libb32/libm020/libm881:-fbaserel32_-m68020-60_-m68881

endif

# MULTI and GCC's target configuration describe the same multilibs.
# GCC tells the driver which directory a set of flags selects,
# MULTI tells this Makefile which directories to build the libraries for.
# If they drift, a library is built for a directory the driver never selects,
# or the driver selects a directory with nothing in it. check-multilib
# compares MULTI's directories with the built driver's -print-multi-lib.
# A MinGW or AmigaOS hosted driver is run through HOST_RUNNER.
MULTI_DIRS := $(sort $(foreach T,$(MULTI),$(patsubst MODNAME/%,%,$(word 1,$(subst :, ,$(T))))))

.PHONY: check-multilib
check-multilib: $(GCC_IF_MISSING)
	@driver="$(PREFIX)/bin/$(TARGET)-gcc$(EXEEXT)"; \
	test -f "$$driver" || { echo "check-multilib: $$driver is not built"; exit 1; }; \
	want="$(BUILD)/check-multilib.want"; have="$(BUILD)/check-multilib.have"; mkdir -p "$(BUILD)"; \
	printf '%s\n' $(MULTI_DIRS) | sort > "$$want"; \
	$(HOST_RUNNER) "$$driver" -print-multi-lib | cut -d';' -f1 | sort > "$$have"; \
	if cmp -s "$$want" "$$have"; then \
		echo "check-multilib: MULTI and $$driver agree on $$(wc -l < "$$have" | tr -d ' ') multilib directories"; \
	else \
		echo "check-multilib: MULTI (this Makefile) and t-amigaos (the driver) disagree:"; \
		echo "  only in MULTI:   $$(comm -23 "$$want" "$$have" | tr '\n' ' ')"; \
		echo "  only in driver:  $$(comm -13 "$$want" "$$have" | tr '\n' ' ')"; \
		exit 1; \
	fi

# 1=module name, 2=from name, 3 = to name
COPY_MULTILIBS = $(foreach T, $(subst MODNAME,$1,$(MULTI)),cp $(BUILD)/$(word 1,$(subst :, ,${T}))/$2 $(BUILD)/$(word 1,$(subst :, ,${T}))/$3;)

# 1=module name, 2=lib name
INSTALL_MULTILIBS = $(L0)"install $1"$(L1) $(foreach T, $(subst MODNAME,$1,$(MULTI)),rsync -av --no-group $(BUILD)/$(word 1,$(subst :, ,${T}))/$2 $(PREFIX)/$(TARGET)/lib/$(word 1,$(subst :, ,$(subst $1/,,${T})))/;) $(L2)

# Stop at the first multilib that fails: a plain "cmd; cmd; ..." list
# reported only the status of the last one.
MULTI_STEP_END = || exit 1;

# 1=module name 2,3... = params for make
MULTIMAKE = $(L0)"make $1"$(L1) $(foreach T,$(subst MODNAME,$1,$(MULTI)), $(MAKE) -C $(BUILD)/$(word 1,$(subst :, ,${T})) $2 $3 $4 $5 $6 $7 $8 $(MULTI_STEP_END)) $(L2)

# 1=module name 2=multilib path 3=cflags; a module's own flags go in
# MULTI_CFLAGS, set on its configure target.
MULTICONFIGURE1 = mkdir -p $(BUILD)/$2 && cd $(BUILD)/$2 && \
	PKG_CONFIG=/bin/false CC=$(TARGET)-gcc CXX=$(TARGET)-g++ AR=$(TARGET)-ar LD=$(TARGET)-ld CFLAGS="$(subst _, ,$3) $(MULTI_CRT) $(MULTI_CFLAGS) $(CFLAGS_FOR_TARGET)" $(PROJECTS)/$1/configure

# 1=module name 3,4...= params for configure
MULTICONFIGURE = $(L0)"configure $1"$(L1) $(foreach T,$(subst MODNAME,$1,$(MULTI)),( $(call MULTICONFIGURE1,$1,$(word 1,$(subst :, ,${T})),$(word 2,$(subst :, ,${T}))) $3 $4 $5 $6 $7 $8 ) $(MULTI_STEP_END))$(L2)

# =================================================
# zlib
# =================================================
.PHONY: zlib clean-zlib

clean-zlib:
	rm -rf $(BUILD)/$(zlib_DIR)

zlib: $(BUILD)/$(zlib_DIR)/_done

$(BUILD)/$(zlib_DIR)/_done: $(PREFIX)/$(TARGET)/lib/libz.a
	@echo "done" >$@

ZLIB_INCLUDE := $(PREFIX)/$(TARGET)/include
ifeq ($(TARGET),ppc-amigaos)
  ZLIB_INCLUDE := $(OS4_SDK)/local/common/include
else ifeq ($(TARGET),ppc-warpos)
  ZLIB_INCLUDE := $(PREFIX)/$(TARGET)/newlib/include
endif
$(PREFIX)/$(TARGET)/lib/libz.a: $(BUILD)/$(zlib_DIR)/libz.a
	mkdir -p $(ZLIB_INCLUDE)
	install -m 644 $(PROJECTS)/$(zlib_DIR)/zlib.h $(BUILD)/$(zlib_DIR)/zconf.h $(ZLIB_INCLUDE)/
ifeq ($(TARGET),ppc-morphos)
	install -m 644 $(PROJECTS)/$(zlib_DIR)/zlib.h $(BUILD)/$(zlib_DIR)/zconf.h $(PREFIX)/$(TARGET)/include-newlib/
endif
	$(call INSTALL_MULTILIBS,$(zlib_DIR),libz.a)
	@touch $@

$(BUILD)/$(zlib_DIR)/libz.a: $(BUILD)/$(zlib_DIR)/Makefile
	+$(call MULTIMAKE,$(zlib_DIR),libz.a,AR=$(TARGET)-ar,ARFLAGS=rc,RANLIB=$(TARGET)-ranlib)
	@touch $@

# On m68k zlib and libpng are built against libnix, but every C runtime links
# them, so they must not depend on anything only libnix has.
# libnix's string.h inlines memmove(), which calls __bcopz(): __NO_INLINE__
# turns those inlines off.
$(BUILD)/$(zlib_DIR)/Makefile: MULTI_CFLAGS = $(if $(PPC_TARGET),,-D__NO_INLINE__)
$(BUILD)/$(zlib_DIR)/Makefile: $(PROJECTS)/$(zlib_DIR)/configure $(BUILD)/gcc/_libgcc_done
	$(call MULTICONFIGURE,$(zlib_DIR),libz.a,--static)
	@touch $@

$(PROJECTS)/$(zlib_DIR)/configure: $(DOWNLOAD)/$(zlib_DIR).tar.gz $(wildcard patches/zlib/*.diff) \
		scripts/sdk-patch
	tar -C $(PROJECTS) -xf $(DOWNLOAD)/$(zlib_DIR).tar.gz
	scripts/sdk-patch $(PROJECTS)/$(zlib_DIR) $(wildcard patches/zlib/*.diff)
	touch $@

# =================================================
# libpng
# =================================================
.PHONY: libpng clean-libpng

clean-libpng:
	rm -rf $(BUILD)/$(libpng_DIR)

libpng: $(BUILD)/$(libpng_DIR)/_done

$(BUILD)/$(libpng_DIR)/_done: $(PREFIX)/$(TARGET)/lib/libpng.a
	@echo "done" >$@

$(PREFIX)/$(TARGET)/lib/libpng.a: $(BUILD)/$(libpng_DIR)/libpng.a
	@rsync -a --no-group $(PROJECTS)/$(libpng_DIR)/png.h $(PREFIX)/$(TARGET)/include/
	@rsync -a --no-group $(PROJECTS)/$(libpng_DIR)/pngconf.h $(PREFIX)/$(TARGET)/include/
	@rsync -a --no-group $(BUILD)/$(libpng_DIR)/pnglibconf.h $(PREFIX)/$(TARGET)/include/
	@$(call COPY_MULTILIBS,$(libpng_DIR),.libs/libpng16.a,libpng.a)
	$(call INSTALL_MULTILIBS,$(libpng_DIR),libpng.a)
	@touch $@

# Without console I/O, libpng's default handlers print nothing: their
# fprintf(stderr) refers to libnix's __sF, which newlib does not have. From
# Workbench they would pop up a console window anyway. Programs that want the
# messages install their own handlers with png_set_error_fn().
LIBPNG_DFA = $(BUILD)/$(libpng_DIR)/amigaos.dfa

$(BUILD)/$(libpng_DIR)/libpng.a: $(BUILD)/$(libpng_DIR)/Makefile
	printf 'option CONSOLE_IO off\n' >$(LIBPNG_DFA)
	+$(call MULTIMAKE,$(libpng_DIR),DFA_XTRA=$(LIBPNG_DFA))
	@touch $@

$(BUILD)/$(libpng_DIR)/Makefile: $(PROJECTS)/$(libpng_DIR)/configure
	$(call MULTICONFIGURE,$(libpng_DIR),libpng.a,--host=$(TARGET))
	@touch $@

$(PROJECTS)/$(libpng_DIR)/configure: $(DOWNLOAD)/$(libpng_DIR).tar.xz $(wildcard patches/libpng/*.diff) \
		scripts/sdk-patch $(BUILD)/$(zlib_DIR)/_done $(BUILD)/libnix/_done
	tar -C $(PROJECTS) -xf $(DOWNLOAD)/$(libpng_DIR).tar.xz
	scripts/sdk-patch $(PROJECTS)/$(libpng_DIR) $(wildcard patches/libpng/*.diff)
	touch $@

# =================================================
# libfreetype
# =================================================
.PHONY: libfreetype2 clean-libfreetype2

clean-libfreetype2:
	rm -rf $(BUILD)/$(freetype_DIR)

libfreetype2: $(BUILD)/$(freetype_DIR)/_done

$(BUILD)/$(freetype_DIR)/_done: $(PREFIX)/$(TARGET)/lib/libfreetype.a
	@echo "done" >$@

$(PREFIX)/$(TARGET)/lib/libfreetype.a: $(BUILD)/$(freetype_DIR)/libfreetype.a
	@rsync -a --no-group $(PROJECTS)/$(freetype_DIR)/include/ft2build.h $(PREFIX)/$(TARGET)/include/
	@rsync -a --no-group --delete $(PROJECTS)/$(freetype_DIR)/include/freetype $(PREFIX)/$(TARGET)/include/
	@$(call COPY_MULTILIBS,$(freetype_DIR),.libs/libfreetype.a,libfreetype.a)
	$(call INSTALL_MULTILIBS,$(freetype_DIR),libfreetype.a)
	@touch $@

$(BUILD)/$(freetype_DIR)/libfreetype.a: $(BUILD)/$(freetype_DIR)/Makefile
	+$(call MULTIMAKE,$(freetype_DIR))
	@touch $@

$(BUILD)/$(freetype_DIR)/Makefile: $(PROJECTS)/$(freetype_DIR)/configure
	$(call MULTICONFIGURE,$(freetype_DIR),libfreetype.a,--host=$(TARGET),--disable-shared)
	@touch $@

$(PROJECTS)/$(freetype_DIR)/configure: $(DOWNLOAD)/$(freetype_DIR).tar.xz $(wildcard patches/freetype/*.diff) \
		scripts/sdk-patch $(BUILD)/libnix/_done
	tar -C $(PROJECTS) -xf $(DOWNLOAD)/$(freetype_DIR).tar.xz
	scripts/sdk-patch $(PROJECTS)/$(freetype_DIR) $(wildcard patches/freetype/*.diff)
	touch $@
