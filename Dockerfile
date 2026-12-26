FROM amigadev/docker-base:latest
ARG TARGET
RUN : "${TARGET:?Pass --build-arg TARGET=<target>}"
WORKDIR /root/amiga-gcc
COPY ./ ./
ARG PATHPREFIX="${TARGET}"
ARG BINUTILS_BRANCH="amiga-2.47"
ARG GCC_BRANCH="amiga16.2"
# a release tag such as v16.2-rc21: every module is built at the tag release-tag made in it, and the branches are ignored
ARG RELEASE_TAG=""

RUN export DEBIAN_FRONTEND=noninteractive && \
    export HOST_ARCH=$(gcc -dumpmachine 2>/dev/null || dpkg-architecture -qDEB_HOST_GNU_TYPE) && \
    export PREFIX=/opt/${PATHPREFIX} && \
    command -v lha && \
    echo "HOST_ARCH:       ${HOST_ARCH}" && \
    echo "TARGET:          ${TARGET}" && \
    echo "PREFIX:          ${PREFIX}" && \
    echo "BINUTILS_BRANCH: ${BINUTILS_BRANCH}" && \
    echo "GCC_BRANCH:      ${GCC_BRANCH}" && \
    echo "RELEASE_TAG:     ${RELEASE_TAG}" && \
    if [ -n "${RELEASE_TAG}" ]; then \
        make v ref=m68k-amigaos-gcc-${RELEASE_TAG}; \
    else \
        make branch mod=binutils branch=${BINUTILS_BRANCH} && \
        make branch mod=gcc branch=${GCC_BRANCH}; \
    fi && \
    make update && \
    make -j $(nproc) all flexcat && \
    make -j 4 all-sdk && \
    if [ "${TARGET}" = m68k-amigaos ]; then \
        make -j $(nproc) zlib libpng; \
    fi && \
    cd / && \
    rm -rf /root/amiga-gcc && \
    apt-get purge -y \
    bison \
    flex \
    g++ \
    gcc \
    gettext \
    git \
    libncurses-dev \
    rsync \
    texinfo \
    wget \
    && apt-get -y autoremove

ENV PATH=/opt/${PATHPREFIX}/bin:$PATH
