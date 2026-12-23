cmake_minimum_required(VERSION 3.16)
project(switch_launcher_embedder LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

# Export compile commands for tooling and IDE navigation.
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)

# Bundle libraries live in lib/ beside the executable.
set(CMAKE_INSTALL_RPATH "$ORIGIN/lib")
set(CMAKE_BUILD_WITH_INSTALL_RPATH ON)

if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
  set(CMAKE_BUILD_TYPE "Release" CACHE STRING "Build type" FORCE)
  set_property(CACHE CMAKE_BUILD_TYPE PROPERTY STRINGS "Debug" "Profile" "Release")
endif()

# System dependencies.
find_package(PkgConfig REQUIRED)
find_package(Threads REQUIRED)
pkg_check_modules(WAYLAND_CLIENT REQUIRED IMPORTED_TARGET wayland-client)
pkg_check_modules(WAYLAND_EGL REQUIRED IMPORTED_TARGET wayland-egl)
pkg_check_modules(WAYLAND_PROTOCOLS REQUIRED wayland-protocols)
pkg_check_modules(EGL REQUIRED IMPORTED_TARGET egl)
pkg_check_modules(GLESV2 REQUIRED IMPORTED_TARGET glesv2)
pkg_check_modules(X11 REQUIRED IMPORTED_TARGET x11)
pkg_check_modules(XRANDR IMPORTED_TARGET xrandr)
pkg_check_modules(XI IMPORTED_TARGET xi)

find_program(WAYLAND_SCANNER wayland-scanner REQUIRED)

# Resolve wayland-protocols datadir cleanly.
execute_process(
  COMMAND ${PKG_CONFIG_EXECUTABLE} --variable=pkgdatadir wayland-protocols
  OUTPUT_VARIABLE WAYLAND_PROTOCOLS_DATADIR
  OUTPUT_STRIP_TRAILING_WHITESPACE
  COMMAND_ERROR_IS_FATAL ANY
)
string(REGEX REPLACE "^/+" "/" WAYLAND_PROTOCOLS_DATADIR "${WAYLAND_PROTOCOLS_DATADIR}")

# Generated Wayland protocol glue.
set(GENERATED_PROTOCOLS_DIR "${CMAKE_CURRENT_BINARY_DIR}/generated")
file(MAKE_DIRECTORY "${GENERATED_PROTOCOLS_DIR}")

set(XDG_SHELL_XML "${WAYLAND_PROTOCOLS_DATADIR}/stable/xdg-shell/xdg-shell.xml")
if(NOT EXISTS "${XDG_SHELL_XML}")
  message(FATAL_ERROR "xdg-shell.xml not found at ${XDG_SHELL_XML}")
endif()

set(XDG_SHELL_HEADER "${GENERATED_PROTOCOLS_DIR}/xdg-shell-client-protocol.h")
set(XDG_SHELL_SOURCE "${GENERATED_PROTOCOLS_DIR}/xdg-shell-client-protocol.c")

add_custom_command(
  OUTPUT "${XDG_SHELL_HEADER}"
  COMMAND "${WAYLAND_SCANNER}" client-header "${XDG_SHELL_XML}" "${XDG_SHELL_HEADER}"
  DEPENDS "${XDG_SHELL_XML}"
  COMMENT "Generating xdg-shell-client-protocol.h"
  VERBATIM
)
add_custom_command(
  OUTPUT "${XDG_SHELL_SOURCE}"
  COMMAND "${WAYLAND_SCANNER}" private-code "${XDG_SHELL_XML}" "${XDG_SHELL_SOURCE}"
  DEPENDS "${XDG_SHELL_XML}"
  COMMENT "Generating xdg-shell-client-protocol.c"
  VERBATIM
)

set(PROTOCOL_HEADERS "${XDG_SHELL_HEADER}")
set(PROTOCOL_SOURCES "${XDG_SHELL_SOURCE}")
set(HAVE_WLR_LAYER_SHELL 0)

set(WLR_LAYER_SHELL_XML "${CMAKE_CURRENT_SOURCE_DIR}/protocols/wlr-layer-shell-unstable-v1.xml")
if(EXISTS "${WLR_LAYER_SHELL_XML}")
  set(WLR_LAYER_SHELL_HEADER
      "${GENERATED_PROTOCOLS_DIR}/wlr-layer-shell-unstable-v1-client-protocol.h")
  set(WLR_LAYER_SHELL_SOURCE
      "${GENERATED_PROTOCOLS_DIR}/wlr-layer-shell-unstable-v1-client-protocol.c")

  add_custom_command(
    OUTPUT "${WLR_LAYER_SHELL_HEADER}"
    COMMAND "${WAYLAND_SCANNER}" client-header
            "${WLR_LAYER_SHELL_XML}" "${WLR_LAYER_SHELL_HEADER}"
    DEPENDS "${WLR_LAYER_SHELL_XML}"
    COMMENT "Generating wlr-layer-shell-unstable-v1-client-protocol.h"
    VERBATIM
  )
  add_custom_command(
    OUTPUT "${WLR_LAYER_SHELL_SOURCE}"
    COMMAND "${WAYLAND_SCANNER}" private-code
            "${WLR_LAYER_SHELL_XML}" "${WLR_LAYER_SHELL_SOURCE}"
    DEPENDS "${WLR_LAYER_SHELL_XML}"
    COMMENT "Generating wlr-layer-shell-unstable-v1-client-protocol.c"
    VERBATIM
  )

  list(APPEND PROTOCOL_HEADERS "${WLR_LAYER_SHELL_HEADER}")
  list(APPEND PROTOCOL_SOURCES "${WLR_LAYER_SHELL_SOURCE}")
  set(HAVE_WLR_LAYER_SHELL 1)
else()
  message(WARNING
    "protocols/wlr-layer-shell-unstable-v1.xml not found yet; "
    "building without wlr-layer-shell protocol glue.")
endif()

add_library(switch_launcher_embedder_protocols STATIC ${PROTOCOL_SOURCES} ${PROTOCOL_HEADERS})
target_include_directories(switch_launcher_embedder_protocols PUBLIC "${GENERATED_PROTOCOLS_DIR}")
target_link_libraries(switch_launcher_embedder_protocols PUBLIC PkgConfig::WAYLAND_CLIENT)
target_compile_definitions(switch_launcher_embedder_protocols PUBLIC HAVE_WLR_LAYER_SHELL=${HAVE_WLR_LAYER_SHELL})

# Optional Flutter embedder engine directory containing flutter_embedder.h and
# libflutter_engine.so (fetched by `dart run tool/fetch_flutter_engine.dart`).
set(FLUTTER_ENGINE_DIR "" CACHE PATH
    "Directory containing flutter_embedder.h and libflutter_engine.so")

set(FLUTTER_ENGINE_FOUND FALSE)
if(FLUTTER_ENGINE_DIR)
  set(FLUTTER_ENGINE_HEADER "${FLUTTER_ENGINE_DIR}/flutter_embedder.h")
  set(FLUTTER_ENGINE_LIB "${FLUTTER_ENGINE_DIR}/libflutter_engine.so")
  if(EXISTS "${FLUTTER_ENGINE_HEADER}" AND EXISTS "${FLUTTER_ENGINE_LIB}")
    add_library(flutter_engine SHARED IMPORTED)
    set_target_properties(flutter_engine PROPERTIES
      IMPORTED_LOCATION "${FLUTTER_ENGINE_LIB}"
      INTERFACE_INCLUDE_DIRECTORIES "${FLUTTER_ENGINE_DIR}"
    )
    set(FLUTTER_ENGINE_FOUND TRUE)
    message(STATUS "Flutter embedder engine found: ${FLUTTER_ENGINE_DIR}")
  else()
    message(WARNING
      "FLUTTER_ENGINE_DIR='${FLUTTER_ENGINE_DIR}' is missing "
      "flutter_embedder.h or libflutter_engine.so; building in stub mode.")
  endif()
else()
  message(STATUS
    "FLUTTER_ENGINE_DIR not set; building switch_launcher_embedder in stub mode. "
    "Run `dart run tool/fetch_flutter_engine.dart` to fetch the engine.")
endif()

# Internal core library shared by the embedder executable and C++ tests.
set(EMBEDDER_CORE_SOURCES
  src/wayland_backend.cc
  src/x11_egl_backend.cc
  src/hybrid_gamescope_backend.cc
  src/event_loop.cc
  src/engine_host.cc
)
if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/src/channels.cc")
  list(APPEND EMBEDDER_CORE_SOURCES src/channels.cc)
endif()
if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/src/input_router.cc")
  list(APPEND EMBEDDER_CORE_SOURCES src/input_router.cc)
  pkg_check_modules(XKBCOMMON IMPORTED_TARGET xkbcommon)
endif()

add_library(switch_launcher_embedder_core STATIC ${EMBEDDER_CORE_SOURCES})
target_compile_options(switch_launcher_embedder_core PRIVATE -Wall -Wextra -Werror)
target_include_directories(switch_launcher_embedder_core PUBLIC
  "${CMAKE_CURRENT_SOURCE_DIR}/src"
)
target_link_libraries(switch_launcher_embedder_core PUBLIC
  switch_launcher_embedder_protocols
  Threads::Threads
  PkgConfig::WAYLAND_CLIENT
  PkgConfig::WAYLAND_EGL
  PkgConfig::EGL
  PkgConfig::GLESV2
  PkgConfig::X11
)
if(XRANDR_FOUND)
  target_compile_definitions(switch_launcher_embedder_core PRIVATE SWITCH_LAUNCHER_HAVE_XRANDR=1)
  target_link_libraries(switch_launcher_embedder_core PUBLIC PkgConfig::XRANDR)
endif()
if(XI_FOUND)
  target_compile_definitions(switch_launcher_embedder_core PRIVATE SWITCH_LAUNCHER_HAVE_XI=1)
  target_link_libraries(switch_launcher_embedder_core PUBLIC PkgConfig::XI)
endif()
if(XKBCOMMON_FOUND)
  target_compile_definitions(switch_launcher_embedder_core PUBLIC SWITCH_LAUNCHER_HAVE_XKBCOMMON=1)
  target_link_libraries(switch_launcher_embedder_core PUBLIC PkgConfig::XKBCOMMON)
endif()

if(FLUTTER_ENGINE_FOUND)
  target_compile_definitions(switch_launcher_embedder_core PUBLIC HAVE_FLUTTER_ENGINE=1)
  target_link_libraries(switch_launcher_embedder_core PUBLIC flutter_engine)
else()
  target_compile_definitions(switch_launcher_embedder_core PUBLIC HAVE_FLUTTER_ENGINE=0)
endif()

# Main embedder executable.
add_executable(switch_launcher_embedder
  src/main.cc
)
target_compile_options(switch_launcher_embedder PRIVATE -Wall -Wextra -Werror)
target_link_libraries(switch_launcher_embedder PRIVATE
  switch_launcher_embedder_core
)

install(TARGETS switch_launcher_embedder RUNTIME DESTINATION .)

# C++ unit tests (added by E1.2+).
enable_testing()
if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/tests/CMakeLists.txt")
  add_subdirectory(tests)
endif()
