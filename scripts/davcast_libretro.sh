#!/bin/bash

##################################################################
# DavCast libretro core build (CI use).                          #
# Same gcc-tune flags as davcast.sh, DavCast main, no PGO.       #
# Run it through: ./builds.sh davcast_libretro                   #
##################################################################

cur_wd="$PWD"
bitness="$(getconf LONG_BIT)"
BRANCH="${DAVCAST_BRANCH:-main}"

	# davcast libretro core build
	if [[ "$var" == "davcast_libretro" ]] && [[ "$bitness" == "64" ]]; then
	  FLY_CC="gcc"; FLY_CXX="g++"
	  FLY_FLAGS="-Ofast -march=armv8-a+crc -mtune=cortex-a35 -ftree-vectorize -funsafe-math-optimizations -DNDEBUG"

	  echo "Building davcast_libretro $BRANCH ($FLY_CC, $FLY_FLAGS)"

	  cd $cur_wd
	  if [ ! -d "davcast-lr-src/" ]; then
		git clone --depth 1 --branch ${BRANCH} "https://${DAVCAST_TOKEN:+x-access-token:${DAVCAST_TOKEN}@}github.com/djparentx/Davcast.git" davcast-lr-src
		if [[ $? != "0" ]]; then
		  echo " "
		  echo "There was an error while cloning the davcast git.  Stopping here."
		  exit 1
		fi
	  fi

	  cd davcast-lr-src/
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

	  cd $cur_wd
	  rm -rf davcast-lr-build
	  mkdir davcast-lr-build
	  cd davcast-lr-build

	  export CXXFLAGS="${CXXFLAGS} -Wno-error=array-bounds"

	  cmake -S ../davcast-lr-src \
	    -DLIBRETRO=ON \
	    -DCMAKE_RULE_MESSAGES=OFF \
	    -DCMAKE_VERBOSE_MAKEFILE:BOOL=ON \
	    -DCMAKE_BUILD_TYPE="Release" \
	    -DCMAKE_C_COMPILER="$FLY_CC" \
	    -DCMAKE_CXX_COMPILER="$FLY_CXX" \
	    -DCMAKE_C_FLAGS="$FLY_FLAGS" \
	    -DCMAKE_CXX_FLAGS="$FLY_FLAGS" \
	    -DCMAKE_C_COMPILER_LAUNCHER=ccache \
	    -DCMAKE_CXX_COMPILER_LAUNCHER=ccache \
	    -DWITH_SYSTEM_ZLIB=ON \
	    -DUSE_OPENMP=ON \
	    -DUSE_VULKAN=ON \
	    -DUSE_GLES=ON -B .

	  make -j$(nproc) 2>&1 | tee make.log
	  if [[ ${PIPESTATUS[0]} != "0" ]]; then
		echo " "
		echo "=== FIRST ERRORS ==="
		grep -n -m10 -B3 -A8 "error:\|undefined\|\*\*\*" make.log
		echo "There was an error while building davcast_libretro.  Stopping here."
		exit 1
	  fi

	  strip flycast_libretro.so
	  cp flycast_libretro.so ../davcast_libretro.so
	  readelf -p .comment flycast_libretro.so | head -5

	  echo " "
	  echo "davcast_libretro.so has been created and placed in the root of the repo"
	fi
