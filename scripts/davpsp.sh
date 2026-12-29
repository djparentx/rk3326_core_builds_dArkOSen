#!/bin/bash

##################################################################
# DavPSP standalone build (CI use).                              #
# Same cmake options and clang flags as ppsspp.sh, DavPSP repo.  #
# Run it through: ./builds.sh davpsp                             #
##################################################################

cur_wd="$PWD"
bitness="$(getconf LONG_BIT)"
BRANCH="${DAVPSP_BRANCH:-main}"
BASE_VERSION="v1.20.4"
# trixie (default), or a4c: old glibc build for Arkos4Clone, needs DAVPSP_SYSROOT
# (made by scripts/davpsp-a4c-sysroot.sh)
TARGET="${DAVPSP_TARGET:-trixie}"
SDL2_VERSION="2.30.10"

	# DavPSP standalone build
	if [[ "$var" == "davpsp" ]] && [[ "$bitness" == "64" ]]; then
	 cd $cur_wd

	  echo "Building davpsp $BRANCH"

	  if [ ! -d "davpsp-src/" ]; then
		git clone --recursive --depth 1 --shallow-submodules --branch ${BRANCH} "https://${DAVPSP_TOKEN:+x-access-token:${DAVPSP_TOKEN}@}github.com/djparentx/DavPSP.git" davpsp-src
		if [[ $? != "0" ]]; then
		  echo " "
		  echo "There was an error while cloning the davpsp git.  Stopping here."
		  exit 1
		fi
	  else
		echo " "
		echo "A davpsp-src subfolder already exists.  Stopping here to not impact anything in the folder that may be needed.  If not needed, please remove the davpsp-src folder and rerun this script."
		echo " "
		exit 1
	  fi

	  SDL2_LIB="/usr/lib/aarch64-linux-gnu/libSDL2.so"
	  SDL2_INC="/usr/include/SDL2"
	  TARGET_CMAKE=()
	  LINK_FLAGS="-Wl,--allow-shlib-undefined"

	  if [[ "$TARGET" == "a4c" ]]; then
		S="${DAVPSP_SYSROOT:?DAVPSP_SYSROOT is not set}"
		TC="$S/davpsp-a4c.cmake"
		printf '%s\n' \
		  "set(CMAKE_SYSTEM_NAME Linux)" \
		  "set(CMAKE_SYSTEM_PROCESSOR aarch64)" \
		  "set(CMAKE_SYSROOT $S)" \
		  "set(CMAKE_C_COMPILER_TARGET aarch64-linux-gnu)" \
		  "set(CMAKE_CXX_COMPILER_TARGET aarch64-linux-gnu)" \
		  "set(CMAKE_FIND_ROOT_PATH $S)" \
		  "set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)" \
		  "set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)" \
		  "set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)" \
		  "set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)" > "$TC"
		export PKG_CONFIG_SYSROOT_DIR="$S"
		export PKG_CONFIG_LIBDIR="$S/usr/lib/aarch64-linux-gnu/pkgconfig:$S/usr/lib/pkgconfig:$S/usr/share/pkgconfig"
		TARGET_CMAKE=(-DCMAKE_TOOLCHAIN_FILE="$TC")
		LINK_FLAGS="$LINK_FLAGS -fuse-ld=lld"
		SDL2_LIB="$S/usr/lib/aarch64-linux-gnu/libSDL2.so"
		SDL2_INC="$S/usr/include/SDL2"

		# SDL2 for headers and linking only; the device's own SDL2 runs it
		if [[ ! -f "$SDL2_LIB" ]]; then
		  git clone --depth 1 --branch release-${SDL2_VERSION} https://github.com/libsdl-org/SDL.git sdl2-src &&
		  cmake -S sdl2-src -B sdl2-build "${TARGET_CMAKE[@]}" \
			-DCMAKE_C_COMPILER=/usr/bin/clang -DCMAKE_CXX_COMPILER=/usr/bin/clang++ \
			-DCMAKE_C_COMPILER_LAUNCHER=ccache -DCMAKE_SHARED_LINKER_FLAGS="-fuse-ld=lld" \
			-DCMAKE_EXE_LINKER_FLAGS="-fuse-ld=lld" -DCMAKE_BUILD_TYPE=Release \
			-DCMAKE_INSTALL_PREFIX=/usr -DCMAKE_INSTALL_LIBDIR=lib/aarch64-linux-gnu \
			-DSDL_STATIC=OFF -DSDL_TEST=OFF &&
		  cmake --build sdl2-build -j$(nproc) &&
		  DESTDIR="$S" cmake --install sdl2-build
		  if [[ $? != "0" ]]; then
			echo "There was an error while building SDL2.  Stopping here."
			exit 1
		  fi
		  rm -rf sdl2-src sdl2-build
		fi

		# FFmpeg: the prebuilt libraries in DavPSP need a newer glibc and GCC than
		# this sysroot has, so build its source with the options of linux_arm64.sh
		FF="$S/opt/ffmpeg"
		ff_hash=$(git -C davpsp-src/ffmpeg rev-parse HEAD) || exit 1
		if [[ "$(cat "$FF/.source" 2>/dev/null)" != "$ff_hash" ]]; then
		  rm -rf "$FF" ffmpeg-build
		  mkdir ffmpeg-build
		  cd ffmpeg-build
		  clang_a4c="/usr/bin/clang --target=aarch64-linux-gnu --sysroot=$S"
		  ../davpsp-src/ffmpeg/configure --target-os=linux --arch=aarch64 --enable-cross-compile \
			--prefix="$FF" --cc="ccache $clang_a4c" --ld="$clang_a4c -fuse-ld=lld" \
			--extra-cflags="-O3 -fasm -Wno-psabi -fno-short-enums -fno-strict-aliasing -finline-limit=300 -mno-outline-atomics" \
			--disable-stripping --disable-shared --enable-static --enable-zlib --enable-pic \
			--disable-everything --disable-avdevice --disable-filters --disable-programs \
			--disable-network --disable-avfilter --disable-postproc --disable-encoders \
			--disable-protocols --disable-hwaccels --disable-doc \
			--enable-decoder=h264,mpeg4,mpeg2video,mjpeg,mjpegb \
			--enable-decoder=aac,aac_latm,atrac3,atrac3p,mp3,pcm_s16le,pcm_s8 \
			--enable-encoder=huffyuv,ffv1,mjpeg,pcm_s16le \
			--enable-demuxer=h264,m4v,mpegvideo,mpegps,mp3,avi,aac,pmp,oma,pcm_s16le,pcm_s8,wav \
			--enable-muxer=avi \
			--enable-parser=h264,mpeg4video,mpegaudio,mpegvideo,aac,aac_latm &&
		  make -j$(nproc) &&
		  make install
		  if [[ $? != "0" ]]; then
			tail -40 config.log ffbuild/config.log 2>/dev/null
			echo "There was an error while building FFmpeg.  Stopping here."
			exit 1
		  fi
		  cd ..
		  rm -rf ffmpeg-build
		  echo "$ff_hash" > "$FF/.source"
		fi
		TARGET_CMAKE+=(-DFFMPEG_DIR="$FF")
	  fi

	  cd davpsp-src
	  davpsp_hash=$(git rev-parse HEAD | cut -c -7)

	  mkdir build
	  cd build

	  # The shallow clone has no tags, so git describe would give a bare hash.
	  # Pin a parseable version (savestate/version checks parse it); NO_UPDATE stops cmake overwriting it.
	  printf '%s\n' '// This is a generated file.' '' "const char *PPSSPP_GIT_VERSION = \"${BASE_VERSION}-davpsp-${davpsp_hash}\";" '' '#define PPSSPP_GIT_VERSION_NO_UPDATE 1' > git-version.cpp

	  cmake "${TARGET_CMAKE[@]}" -DUSING_EGL=OFF \
		-DCMAKE_BUILD_TYPE=Release \
		-DUSING_GLES2=ON \
		-DUSE_FFMPEG=YES \
		-DUSE_SYSTEM_FFMPEG=NO \
		-DUSE_SYSTEM_LIBPNG=OFF \
		-DVULKAN=ON \
		-DSDL2_LIBRARY="$SDL2_LIB" \
		-DSDL2_INCLUDE_DIR="$SDL2_INC" \
		-DUSE_VULKAN_DISPLAY_KHR=ON \
		-DUSING_X11_VULKAN=OFF \
		-DUSE_WAYLAND_WSI=OFF \
		-DUSING_FBDEV=ON \
		-DCMAKE_C_COMPILER=/usr/bin/clang \
		-DCMAKE_CXX_COMPILER=/usr/bin/clang++ \
		-DCMAKE_C_COMPILER_LAUNCHER=ccache \
		-DCMAKE_CXX_COMPILER_LAUNCHER=ccache \
		-DCMAKE_C_FLAGS="-Ofast -D_NDEBUG -march=armv8-a+crc -mtune=cortex-a35 -ftree-vectorize -funsafe-math-optimizations ${DAVPSP_EXTRA_FLAGS:-}" \
		-DCMAKE_CXX_FLAGS="-Ofast -D_NDEBUG -march=armv8-a+crc -mtune=cortex-a35 -ftree-vectorize -funsafe-math-optimizations -fpermissive ${DAVPSP_EXTRA_FLAGS:-}" \
		-DUSE_MINIUPNPC=OFF \
		-DUSING_QT_UI=OFF \
		-DUSE_DISCORD=OFF \
		-DCMAKE_EXE_LINKER_FLAGS="$LINK_FLAGS" \
		../.
	  make -j$(nproc) 2>&1 | tee make.log

	  if [[ ${PIPESTATUS[0]} != "0" ]]; then
		echo " "
		echo "=== FIRST ERRORS ==="
		grep -n -m10 -B3 -A8 "error:\|undefined\|\*\*\*" make.log
		echo "There was an error while building davpsp.  Stopping here."
		exit 1
	  fi

	  if [[ "$TARGET" == "a4c" ]]; then
		glibc_max=$(readelf -V davpsp | grep -o 'GLIBC_[0-9.]*' | cut -d_ -f2 | sort -uV | tail -1)
		cxx_max=$(readelf -V davpsp | grep -o 'GLIBCXX_[0-9.]*' | cut -d_ -f2 | sort -uV | tail -1)
		echo "Highest symbol versions: GLIBC_$glibc_max (limit 2.30), GLIBCXX_$cxx_max (limit 3.4.28)"
		readelf -d davpsp | grep NEEDED
		if [[ -z "$glibc_max" ]] ||
		   [[ "$(printf '%s\n' "$glibc_max" 2.30 | sort -V | tail -1)" != "2.30" ]] ||
		   [[ "$(printf '%s\n' "$cxx_max" 3.4.28 | sort -V | tail -1)" != "3.4.28" ]]; then
		  echo "davpsp needs a newer glibc or libstdc++ than Arkos4Clone has.  Stopping here."
		  exit 1
		fi
	  fi

	  # stripped unless the workflow passes DAVPSP_STRIP=0 (symbols for perf)
	  if [[ "${DAVPSP_STRIP:-1}" != "0" ]]; then
		strip davpsp
	  fi

	  if [ ! -d "../../davpsp$bitness/" ]; then
		mkdir -v ../../davpsp$bitness
	  fi

	  cp davpsp ../../davpsp$bitness/.
	  tar -zchvf ../../davpsp$bitness/davpsp_pkg_${davpsp_hash}.tar.gz assets/ davpsp

	  echo " "
	  echo "davpsp executable and davpsp_pkg_${davpsp_hash}.tar.gz package have been created and placed in the davpsp$bitness subfolder"

	fi
