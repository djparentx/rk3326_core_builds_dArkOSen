#!/bin/bash

##################################################################
# Created by Christian Haitian for use to easily update          #
# various standalone emulators, libretro cores, and other        #
# various programs for the RK3326 platform for various Linux     #
# based distributions.                                           #
# See the LICENSE.md file at the top-level directory of this     #
# repository.                                                    #
##################################################################

cur_wd="$PWD"
bitness="$(getconf LONG_BIT)"
# WizzardSK/openmsx-libretro, branch libretro, 2026-12-23
COMMIT="02184f72dfb1e4ee13a403f95eedd2ee79eb76d0"

	# Libretro openMSX build
	if [[ "$var" == "openmsx-lr" ]] && [[ "$bitness" == "64" ]]; then
	 cd $cur_wd
	  rm -rf openmsx-libretro/
	  git clone https://github.com/WizzardSK/openmsx-libretro.git openmsx-libretro
	  if [[ $? != "0" ]]; then
		echo " "
		echo "There was an error while cloning the openmsx-libretro git.  Is Internet active or did the git location change?  Stopping here."
		exit 1
	  fi
	  cp patches/openmsx-lr-patch* openmsx-libretro/.

	  cd openmsx-libretro/
	  git checkout ${COMMIT}
	  if [[ $? != "0" ]]; then
		echo " "
		echo "Could not check out commit ${COMMIT}.  Stopping here."
		exit 1
	  fi

	  for patching in openmsx-lr-patch*
	  do
		   patch -Np1 < "$patching"
		   if [[ $? != "0" ]]; then
			echo " "
			echo "There was an error while applying $patching.  Stopping here."
			exit 1
		   fi
		   rm "$patching"
	  done

	  # The option texts name the system folder that patch 002 moves
	  sed -i 's#/openmsx/share#/openmsx_libretro/share#g' src/libretro/libretro_core_options.h src/libretro/libretro_core_options_intl.h

	  # Everything in share/ is packed into the core.  These two scripts are
	  # marked "all rights reserved" (_trainer.tcl only loads _trainerdefs.tcl),
	  # and zmbv.dll is a prebuilt Windows file.
	  rm -f share/scripts/_trainer.tcl share/scripts/_trainerdefs.tcl share/scripts/sdcdb.tcl
	  sed -i '/_trainer\.tcl/d' share/scripts/lazy.tcl
	  rm -rf Contrib/codec
	  if grep -rliE 'all rights reserved' share/scripts; then
		echo " "
		echo "A script marked all rights reserved is still in share/scripts.  Stopping here."
		exit 1
	  fi

	  # The FM-PAC and the real MSX2+/turbo R machines ask for the NukeYKT FM
	  # core, about three times the CPU of Okazaki, which C-BIOS MSX2+ uses
	  sed -i 's#<ym2413-core>NukeYKT<#<ym2413-core>Okazaki<#' share/extensions/*.xml share/machines/*.xml
	  
	  # Cortex-A35 build flavour, symbols kept (the workflow strips)
	  printf 'include build/flavour-opt.mk\nCXXFLAGS+=-mcpu=cortex-a35+crc+crypto\nOPENMSX_STRIP:=false\n' > build/flavour-rk3326.mk

	  # Static stand-ins for libOpenGL, libGL and libEGL (gl-stubs.c is added by
	  # patch 001), found before the system's
	  ${STUB_CC:-gcc} -O2 -fPIC -c gl-stubs/gl-stubs.c -o gl-stubs/gl-stubs.o && \
	  ar rcs gl-stubs/libOpenGL.a gl-stubs/gl-stubs.o && \
	  cp gl-stubs/libOpenGL.a gl-stubs/libGL.a && \
	  cp gl-stubs/libOpenGL.a gl-stubs/libEGL.a
	  if [[ $? != "0" ]]; then
		echo " "
		echo "There was an error while building the GL stubs.  Stopping here."
		exit 1
	  fi
	  export LIBRARY_PATH="$PWD/gl-stubs"
	  export LIBRETRO=true
	  openmsx_make="make OPENMSX_TARGET_CPU=aarch64 OPENMSX_TARGET_OS=linux OPENMSX_FLAVOUR=rk3326 PYTHON=python3"

	  # Dependency downloads come from several sites, so try more than once
	  for try in 1 2 3
	  do
		${openmsx_make} -j$(nproc) 3rdparty && break
		if [[ "$try" == "3" ]]; then
		  echo " "
		  echo "There was an error while building the openmsx-lr dependencies.  Stopping here."
		  exit 1
		fi
		sleep 15
	  done

	  ${openmsx_make} 3RDPARTY_FLAG=true -j$(nproc)
	  if [[ $? != "0" ]]; then
		echo " "
		echo "There was an error while building the newest lr-openmsx core.  Stopping here."
		exit 1
	  fi
	  unset LIBRARY_PATH LIBRETRO

	  core="derived/aarch64-linux-rk3326-3rd/lib/openmsx_libretro.so"
	  if readelf -d ${core} | grep NEEDED | grep -iE 'GL|X11|wayland|mali'; then
		echo " "
		echo "The core needs a graphics library it must not need.  Stopping here."
		exit 1
	  fi

	  if [ ! -d "../cores64/" ]; then
		mkdir -v ../cores64
	  fi

	  cp ${core} ../cores64/.
	  sed 's#openmsx/share#openmsx_libretro/share#g' openmsx_libretro.info > ../cores64/openmsx_libretro.info
	  echo ${COMMIT} | cut -c -7 > ../cores64/openmsx_libretro.so.commit

	  # Licences to ship with the core, and the matching source the GPL asks for
	  rm -rf ../cores64/openmsx-licenses
	  mkdir -p ../cores64/openmsx-licenses
	  cp doc/GPL.txt ../cores64/openmsx-licenses/openMSX-GPL.txt
	  cp Contrib/README.cbios ../cores64/openmsx-licenses/C-BIOS.txt
	  for lib in SDL3 SDL3_ttf freetype glew libogg libpng libtheora libvorbis tcl zlib
	  do
		for lic in derived/3rdparty/src/${lib}[-0-9]*/{LICENSE,LICENSE.txt,LICENSE.TXT,COPYING,license.terms,docs/FTL.TXT}
		do
		  if [ -f "$lic" ]; then
			cp "$lic" "../cores64/openmsx-licenses/${lib}-$(basename "$lic")"
		  fi
		done
	  done
	  cp ../scripts/openmsx-lr.sh .
	  tar --exclude=.git --exclude=derived/3rdparty/src --exclude='derived/aarch64*' -C .. -czf ../cores64/openmsx_libretro-source.tar.gz openmsx-libretro
	  if [[ $? != "0" ]]; then
		echo " "
		echo "There was an error while packing the source.  Stopping here."
		exit 1
	  fi

	  echo " "
	  echo "openmsx_libretro.so has been created and has been placed in the rk3326_core_builds/cores64 subfolder"
	fi