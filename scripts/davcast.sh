#!/bin/bash

##################################################################
# DavCast standalone build (CI use).                             #
# Same patches and gcc-tune flags as flycastsa27, DavCast main.  #
# Run it through: ./builds.sh davcast                            #
##################################################################

cur_wd="$PWD"
bitness="$(getconf LONG_BIT)"
BRANCH="${DAVCAST_BRANCH:-main}"
# trixie (default), or a4c: old glibc build for Arkos4Clone, needs DAVCAST_SYSROOT
# (made by scripts/davpsp-a4c-sysroot.sh)
TARGET="${DAVCAST_TARGET:-trixie}"
SDL2_VERSION="2.30.10"

	# davcast build
	if [[ "$var" == "davcast" ]] && [[ "$bitness" == "64" ]]; then
	  FLY_CC="gcc"; FLY_CXX="g++"
	  FLY_FLAGS="-Ofast -march=armv8-a+crc -mtune=cortex-a35 -ftree-vectorize -funsafe-math-optimizations -DNDEBUG"
	  FLY_LINK=""
	  FLY_AR="/usr/bin/ar"; FLY_RANLIB="/usr/bin/ranlib"; FLY_BREAKPAD="ON"; FLY_OPENMP="ON"

	  TARGET_CMAKE=()
	  if [[ "$TARGET" == "a4c" ]]; then
		S="${DAVCAST_SYSROOT:?DAVCAST_SYSROOT is not set}"
		TC="$cur_wd/davcast-a4c-tools"
		LIBS="$S/usr/lib/aarch64-linux-gnu"
		mkdir -p "$TC"
		# GCC's own headers, then the sysroot's: nothing from this container's glibc
		SYS_INC="-isystem $(gcc -print-file-name=include) -isystem $S/usr/include/aarch64-linux-gnu -isystem $S/usr/include"
		# GCC 14's C++ headers expect thread functions from glibc 2.30, the sysroot has 2.27
		mkdir -p "$TC/include/bits" "$TC/include/sys"
		printf '%s\n' \
		  "#pragma GCC system_header" \
		  "#include_next <bits/c++config.h>" \
		  "#undef _GLIBCXX_USE_PTHREAD_COND_CLOCKWAIT" \
		  "#undef _GLIBCXX_USE_PTHREAD_MUTEX_CLOCKLOCK" \
		  "#undef _GLIBCXX_USE_PTHREAD_RWLOCK_CLOCKLOCK" \
		  "#define _GLIBCXX_GTHREAD_USE_WEAK 0" > "$TC/include/bits/c++config.h"
		# same locking and shared_ptr code as the PGO profile was made with (davcast-a4c-compat.c has the variable)
		echo 'extern "C" char __libc_single_threaded;' > "$TC/include/sys/single_threaded.h"
		CXX_INC="-isystem $TC/include $(g++ -xc++ -E -v /dev/null 2>&1 | grep '^ /.*/c++/' | xargs -n1 realpath | sed 's/^/-isystem /' | tr '\n' ' ')"
		SYS_LIB="-B$LIBS/ -L$LIBS -L$S/lib/aarch64-linux-gnu"
		printf '#!/bin/sh\nexec gcc --sysroot=%s -nostdinc %s %s "$@"\n' "$S" "$SYS_INC" "$SYS_LIB" > "$TC/gcc-a4c"
		printf '#!/bin/sh\nexec g++ --sysroot=%s -nostdinc %s %s %s "$@"\n' "$S" "$CXX_INC" "$SYS_INC" "$SYS_LIB" > "$TC/g++-a4c"
		chmod +x "$TC/gcc-a4c" "$TC/g++-a4c"
		FLY_CC="$TC/gcc-a4c"; FLY_CXX="$TC/g++-a4c"

		# OpenMP: link the sysroot library, the device has a newer one of the same kind
		ln -sfn libgomp.so.1 "$LIBS/libgomp.so"

		# GCC 14's libstdc++ is linked in: the device's is too old
		"$FLY_CC" -O2 -fPIC -c "$cur_wd/scripts/davcast-a4c-compat.c" -o "$TC/compat.o" || exit 1
		FLY_LINK="$TC/compat.o -static-libstdc++"

		printf '%s\n' \
		  "set(CMAKE_SYSTEM_NAME Linux)" \
		  "set(CMAKE_SYSTEM_PROCESSOR aarch64)" \
		  "set(CMAKE_SYSROOT $S)" \
		  "set(CMAKE_FIND_ROOT_PATH $S)" \
		  "set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)" \
		  "set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)" \
		  "set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)" \
		  "set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)" > "$TC/a4c.cmake"
		# libzip from the DavCast source: Arkos4Clone and dArkOS4Clone have different versions
		# (compat.o makes libzip think glibc has arc4random)
		TARGET_CMAKE=(-DCMAKE_TOOLCHAIN_FILE="$TC/a4c.cmake" -DUSE_HOST_LIBZIP=OFF -DHAVE_ARC4RANDOM=OFF)
		export PKG_CONFIG_SYSROOT_DIR="$S"
		export PKG_CONFIG_LIBDIR="$LIBS/pkgconfig:$S/usr/lib/pkgconfig:$S/usr/share/pkgconfig"

		# SDL2 for headers and linking only; the device's own SDL2 runs it
		if [[ ! -f "$LIBS/libSDL2.so" ]]; then
		  git clone --depth 1 --branch release-${SDL2_VERSION} https://github.com/libsdl-org/SDL.git sdl2-src &&
		  cmake -S sdl2-src -B sdl2-build "${TARGET_CMAKE[@]}" \
			-DCMAKE_C_COMPILER="$FLY_CC" -DCMAKE_CXX_COMPILER="$FLY_CXX" \
			-DCMAKE_BUILD_TYPE=Release \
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
	  fi

	  # PGO: DAVCAST_PGO=generate builds an instrumented binary that writes profiles to /opt/davcast/pgo,
	  # DAVCAST_PGO=use builds with the profiles in pgo/davcast-pgo.tar.gz of the Davcast repo
	  PGO="${DAVCAST_PGO:-off}"
	  if [[ "$PGO" != "off" ]]; then
		export CCACHE_DISABLE=1
		FLY_FLAGS="$FLY_FLAGS -fprofile-prefix-path=$cur_wd/davcast-build"
	  fi
	  if [[ "$PGO" == "generate" ]]; then
		FLY_FLAGS="$FLY_FLAGS -fprofile-generate=/opt/davcast/pgo -fprofile-update=prefer-atomic -DDAVCAST_PGO_GEN"
		FLY_LINK="$FLY_LINK -fprofile-generate"
	  elif [[ "$PGO" == "use" ]]; then
		FLY_FLAGS="$FLY_FLAGS -fprofile-use=$cur_wd/davcast-pgo -fprofile-partial-training -fprofile-correction -Wno-error=coverage-mismatch"
	  fi

	  echo "Building davcast $BRANCH ($FLY_CC, $FLY_FLAGS)"

	  cd $cur_wd
	  if [ ! -d "davcast-src/" ]; then
		git clone --depth 1 --branch ${BRANCH} "https://${DAVCAST_TOKEN:+x-access-token:${DAVCAST_TOKEN}@}github.com/djparentx/Davcast.git" davcast-src
		if [[ $? != "0" ]]; then
		  echo " "
		  echo "There was an error while cloning the davcast git.  Stopping here."
		  exit 1
		fi
		if [[ "$BRANCH" == "speed-fix" ]]; then
		  cp patches/davcast-patch* davcast-src/.
		fi
		cp mali/shims/gbm_shim.c davcast-src/.
		cp mali/shims/wayland_egl_shim.c davcast-src/.
	  fi

	  if [[ "$PGO" == "use" ]]; then
		rm -rf "$cur_wd/davcast-pgo" && mkdir "$cur_wd/davcast-pgo"
		tar -xzf "$cur_wd/davcast-src/pgo/davcast-pgo.tar.gz" -C "$cur_wd/davcast-pgo"
		if [[ $? != "0" ]]; then
		  echo "PGO profiles missing or unreadable: davcast-src/pgo/davcast-pgo.tar.gz.  Stopping here."
		  exit 1
		fi
		echo "PGO profile files: $(find "$cur_wd/davcast-pgo" -name '*.gcda' | wc -l)"
	  fi

	  cd davcast-src/
	  echo "davcast commit: $(git rev-parse HEAD)"
	  git submodule update --init --recursive --depth 1
	  if [ ! -d "core/deps/soundtouch" ]; then
		git clone https://github.com/stenzek/soundtouch.git core/deps/soundtouch && git -C core/deps/soundtouch checkout b281fda49645c158c2085e1f2e0c3b82c84379ac
		if [[ $? != "0" ]]; then
		  echo " "
		  echo "There was an error while cloning soundtouch.  Stopping here."
		  exit 1
		fi
	  fi

	  for patching in davcast-patch*
	  do
		[[ -f "$patching" ]] || continue
		patch -Np1 < "$patching"
		if [[ $? != "0" ]]; then
		  echo " "
		  echo "There was an error while applying $patching.  Stopping here."
		  exit 1
		fi
		rm "$patching"
	  done

	  printf '%s\n' '' 'if(FLYCAST_LINK_MALI_SHIMS)' '  target_sources(${PROJECT_NAME} PRIVATE gbm_shim.c wayland_egl_shim.c)' '  target_link_libraries(${PROJECT_NAME} PRIVATE gbm)' 'endif()' >> CMakeLists.txt

	  # stripped unless the workflow passes DAVCAST_STRIP=0 (symbols for perf)
	  if [[ "${DAVCAST_STRIP:-1}" == "0" ]]; then
		sed -i 's/LINK_FLAGS_RELEASE -s)/LINK_FLAGS_RELEASE "")/' CMakeLists.txt
	  fi

	  cd $cur_wd
	  rm -rf davcast-build
	  mkdir davcast-build
	  cd davcast-build

	  export CXXFLAGS="${CXXFLAGS} -Wno-error=array-bounds"

	  cmake -S ../davcast-src "${TARGET_CMAKE[@]}" \
	    -DCMAKE_RULE_MESSAGES=OFF \
	    -DCMAKE_VERBOSE_MAKEFILE:BOOL=ON \
	    -DCMAKE_BUILD_TYPE="Release" \
	    -DCMAKE_C_COMPILER="$FLY_CC" \
	    -DCMAKE_CXX_COMPILER="$FLY_CXX" \
	    -DCMAKE_C_FLAGS="$FLY_FLAGS" \
	    -DCMAKE_CXX_FLAGS="$FLY_FLAGS" \
	    -DCMAKE_EXE_LINKER_FLAGS="$FLY_LINK" \
	    -DCMAKE_AR="$FLY_AR" \
	    -DCMAKE_RANLIB="$FLY_RANLIB" \
	    -DUSE_BREAKPAD="$FLY_BREAKPAD" \
	    -DCMAKE_C_COMPILER_LAUNCHER=ccache \
	    -DCMAKE_CXX_COMPILER_LAUNCHER=ccache \
	    -DWITH_SYSTEM_ZLIB=ON \
	    -DUSE_PULSEAUDIO=OFF \
	    -DUSE_OPENMP="$FLY_OPENMP" \
	    -DUSE_VULKAN=ON \
	    -DUSE_GLES=ON -DUSE_HOST_SDL=ON -DUSE_ALSA=ON -DFLYCAST_LINK_MALI_SHIMS=ON -B .

	  make -j$(nproc) 2>&1 | tee make.log
	  if [[ ${PIPESTATUS[0]} != "0" ]]; then
		echo " "
		echo "=== FIRST ERRORS ==="
		grep -n -m10 -B3 -A8 "error:\|undefined\|\*\*\*" make.log
		echo "There was an error while building davcast.  Stopping here."
		exit 1
	  fi

	  if [[ "$TARGET" == "a4c" ]]; then
		glibc_max=$(readelf -V flycast | grep -o 'GLIBC_[0-9.]*' | cut -d_ -f2 | sort -uV | tail -1)
		echo "Highest symbol version: GLIBC_$glibc_max (limit 2.30)"
		readelf -d flycast | grep NEEDED
		if [[ -z "$glibc_max" ]] ||
		   [[ "$(printf '%s\n' "$glibc_max" 2.30 | sort -V | tail -1)" != "2.30" ]] ||
		   readelf -d flycast | grep -q 'libstdc++'; then
		  echo "davcast needs a newer glibc than Arkos4Clone has, or libstdc++.  Stopping here."
		  exit 1
		fi
	  fi

	  cp flycast ../davcast
	  readelf -p .comment flycast | head -5

	  echo " "
	  echo "davcast has been created and placed in the root of the repo"
	fi
