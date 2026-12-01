# Rust code of adb/fastboot: adbmdns and (Android only) libtermuxadb.
# Include it at the end of the top level CMakeLists.txt.
# Replaces adbmdns.cmake. Override the Rust target with -DRUST_TARGET=<triple>.

find_program(CARGO_EXECUTABLE cargo REQUIRED)
find_program(RUSTC_EXECUTABLE rustc REQUIRED)

if(NOT RUST_TARGET)
  if(ANDROID)
    set(_triple_arm64-v8a   aarch64-linux-android)
    set(_triple_armeabi-v7a armv7-linux-androideabi)
    set(_triple_x86_64      x86_64-linux-android)
    set(_triple_x86         i686-linux-android)
    set(_triple "${_triple_${ANDROID_ABI}}")
  else()
    set(_libc gnu)
    if("${ZIG_TARGET}" MATCHES "musl" OR "${CMAKE_C_COMPILER_TARGET}" MATCHES "musl")
      set(_libc musl)
    endif()
    string(TOLOWER "${CMAKE_SYSTEM_PROCESSOR}" _cpu)
    if(_cpu MATCHES "^(aarch64|arm64)$")
      set(_triple aarch64-unknown-linux-${_libc})
    elseif(_cpu MATCHES "^(x86_64|amd64)$")
      set(_triple x86_64-unknown-linux-${_libc})
    elseif(_cpu MATCHES "^(i.86|x86)$")
      set(_triple i686-unknown-linux-${_libc})
    elseif(_cpu MATCHES "^arm")
      set(_triple armv7-unknown-linux-${_libc}eabihf)
    endif()
  endif()
  if(NOT _triple)
    message(FATAL_ERROR "rust: unknown target, set -DRUST_TARGET=<triple>")
  endif()
  set(RUST_TARGET "${_triple}")
endif()

# libtermuxadb is only useful in Termux: on for Android, otherwise opt in with
# -DSDK_TERMUX_USB=ON (e.g. a musl build that runs in Termux)
if(ANDROID)
  set(_termux_default ON)
else()
  set(_termux_default OFF)
endif()
option(SDK_TERMUX_USB "USB access through termux-usb (libtermuxadb)" ${_termux_default})

# For targets without a usable prebuilt std: build it from the rust-src sources
option(RUST_BUILD_STD "build the Rust std from source (-Zbuild-std)" OFF)

if(RUST_BUILD_STD)
  execute_process(COMMAND ${RUSTC_EXECUTABLE} --print sysroot
    OUTPUT_VARIABLE _sysroot OUTPUT_STRIP_TRAILING_WHITESPACE)
  if(NOT EXISTS "${_sysroot}/lib/rustlib/src/rust/library/std/Cargo.toml")
    message(FATAL_ERROR "rust: RUST_BUILD_STD needs the rust-src component")
  endif()
else()
  execute_process(
    COMMAND ${RUSTC_EXECUTABLE} --print target-libdir --target ${RUST_TARGET}
    OUTPUT_VARIABLE _libdir OUTPUT_STRIP_TRAILING_WHITESPACE
    RESULT_VARIABLE _result)
  file(GLOB _std "${_libdir}/libstd-*.rlib")
  if(NOT _result EQUAL 0 OR NOT _std)
    message(FATAL_ERROR "rust: no std library for ${RUST_TARGET}")
  endif()
endif()

set(ADB_RUST_TARGET_DIR ${CMAKE_BINARY_DIR}/rust)
# cargo may copy its output again on every run (e.g. Termux does not allow hard
# links), so link against a copy which only changes when the content does
set(_cargo_lib ${ADB_RUST_TARGET_DIR}/${RUST_TARGET}/release/libadb_rust.a)
set(ADB_RUST_LIB ${ADB_RUST_TARGET_DIR}/libadb_rust.a)

set(_cargo_args "")
set(_cargo_env "")
if(RUST_BUILD_STD)
  list(APPEND _cargo_args -Zbuild-std=std,panic_unwind)
  set(_cargo_env RUSTC_BOOTSTRAP=1)
endif()
if(SDK_TERMUX_USB)
  # libusb1-sys: skip its build script, libusb comes from this project
  list(APPEND _cargo_args --features termux
       --config "target.${RUST_TARGET}.\"usb-1.0\".rustc-link-lib=[]")
endif()

string(REPLACE "-" "_" _env_triple "${RUST_TARGET}")
set(_cflags "")
if(CMAKE_C_COMPILER_TARGET)
  set(_cflags "--target=${CMAKE_C_COMPILER_TARGET}")
endif()

# The static libc.a of bionic (NDK r30) contains a Rust std of its own, which
# also defines rust_eh_personality: make ours weak, so the two can be linked
set(_post_lib ${_cargo_lib})
set(_post_command "")
if(ANDROID)
  set(_post_lib ${_cargo_lib}.weak)
  set(_post_command COMMAND ${CMAKE_OBJCOPY}
      --weaken-symbol=rust_eh_personality ${_cargo_lib} ${_post_lib})
endif()

# cargo does its own change detection, so always run it
add_custom_target(adb_rust_build
  COMMAND ${CMAKE_COMMAND} -E env
          CARGO_TARGET_DIR=${ADB_RUST_TARGET_DIR}
          ${_cargo_env}
          CC_${_env_triple}=${CMAKE_C_COMPILER}
          CFLAGS_${_env_triple}=${_cflags}
          AR_${_env_triple}=${CMAKE_AR}
          ${CARGO_EXECUTABLE} rustc --release --lib
          --target ${RUST_TARGET}
          --manifest-path ${CMAKE_SOURCE_DIR}/patches/rust/adb_rust/Cargo.toml
          ${_cargo_args}
  ${_post_command}
  COMMAND ${CMAKE_COMMAND} -E copy_if_different ${_post_lib} ${ADB_RUST_LIB}
  BYPRODUCTS ${ADB_RUST_LIB}
  COMMENT "Building Rust code of adb (${RUST_TARGET})"
  USES_TERMINAL
  VERBATIM)

add_library(adb_rust STATIC IMPORTED GLOBAL)
set_target_properties(adb_rust PROPERTIES IMPORTED_LOCATION ${ADB_RUST_LIB})
add_dependencies(adb_rust adb_rust_build)

# -llog is not listed: the project builds its own liblog
if(ANDROID)
  set(_libs unwind dl m)
else()
  find_package(Threads REQUIRED)
  set(_libs Threads::Threads ${CMAKE_DL_LIBS} m)
endif()
if(SDK_TERMUX_USB)
  list(APPEND _libs libusb liblog)
endif()
set_property(TARGET adb_rust PROPERTY INTERFACE_LINK_LIBRARIES ${_libs})

set_property(TARGET libadb APPEND PROPERTY INTERFACE_LINK_LIBRARIES adb_rust)
add_dependencies(libadb adb_rust_build)

if(SDK_TERMUX_USB)
  set_property(TARGET fastboot APPEND PROPERTY LINK_LIBRARIES adb_rust)
  add_dependencies(fastboot adb_rust_build)
  foreach(_t libadb adb fastboot)
    set_property(TARGET ${_t} APPEND PROPERTY
      INCLUDE_DIRECTORIES ${CMAKE_SOURCE_DIR}/patches/termux)
    set_property(TARGET ${_t} APPEND PROPERTY COMPILE_DEFINITIONS SDK_TERMUX_USB)
  endforeach()
endif()
