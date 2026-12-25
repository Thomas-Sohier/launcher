cmake_minimum_required(VERSION 3.16)
project(switch_launcher_daemon LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

set(CMAKE_EXPORT_COMPILE_COMMANDS ON)

if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
  set(CMAKE_BUILD_TYPE "Release" CACHE STRING "Build type" FORCE)
  set_property(CACHE CMAKE_BUILD_TYPE PROPERTY STRINGS "Debug" "Profile" "Release")
endif()

# Release bundles set it: without it, missing libraries silently build a
# daemon that draws nothing.
option(SWITCH_DAEMON_REQUIRE_OSD "Fail when the Wayland OSD cannot be built" OFF)

find_package(PkgConfig QUIET)

add_library(switch_launcher_legion_battery STATIC src/legion_go_battery.cc)
target_compile_options(switch_launcher_legion_battery PRIVATE -Wall -Wextra -Werror)
target_include_directories(switch_launcher_legion_battery PUBLIC
  "${CMAKE_CURRENT_SOURCE_DIR}/src"
)

set(DAEMON_OPTIONAL_LIBS "")
set(DAEMON_OPTIONAL_DEFS "")

if(PkgConfig_FOUND)
  pkg_check_modules(DAEMON_WL QUIET IMPORTED_TARGET wayland-client cairo)
  pkg_check_modules(DAEMON_WL_PROTOCOLS QUIET wayland-protocols)
  find_program(WAYLAND_SCANNER wayland-scanner)
  set(WLR_LAYER_SHELL_XML
      "${CMAKE_CURRENT_SOURCE_DIR}/../embedder/protocols/wlr-layer-shell-unstable-v1.xml")
  if(DAEMON_WL_FOUND AND DAEMON_WL_PROTOCOLS_FOUND AND WAYLAND_SCANNER AND EXISTS "${WLR_LAYER_SHELL_XML}")
    execute_process(
      COMMAND ${PKG_CONFIG_EXECUTABLE} --variable=pkgdatadir wayland-protocols
      OUTPUT_VARIABLE WAYLAND_PROTOCOLS_DATADIR
      OUTPUT_STRIP_TRAILING_WHITESPACE
      COMMAND_ERROR_IS_FATAL ANY
    )
    string(REGEX REPLACE "^/+" "/" WAYLAND_PROTOCOLS_DATADIR "${WAYLAND_PROTOCOLS_DATADIR}")
    set(XDG_SHELL_XML "${WAYLAND_PROTOCOLS_DATADIR}/stable/xdg-shell/xdg-shell.xml")

    set(GENERATED_PROTOCOLS_DIR "${CMAKE_CURRENT_BINARY_DIR}/generated")
    file(MAKE_DIRECTORY "${GENERATED_PROTOCOLS_DIR}")

    set(XDG_SHELL_HEADER "${GENERATED_PROTOCOLS_DIR}/xdg-shell-client-protocol.h")
    set(XDG_SHELL_SOURCE "${GENERATED_PROTOCOLS_DIR}/xdg-shell-client-protocol.c")
    set(WLR_LAYER_SHELL_HEADER
        "${GENERATED_PROTOCOLS_DIR}/wlr-layer-shell-unstable-v1-client-protocol.h")
    set(WLR_LAYER_SHELL_SOURCE
        "${GENERATED_PROTOCOLS_DIR}/wlr-layer-shell-unstable-v1-client-protocol.c")

    add_custom_command(
      OUTPUT "${XDG_SHELL_HEADER}"
      COMMAND "${WAYLAND_SCANNER}" client-header
              "${XDG_SHELL_XML}" "${XDG_SHELL_HEADER}"
      DEPENDS "${XDG_SHELL_XML}"
      COMMENT "Generating xdg-shell-client-protocol.h"
      VERBATIM
    )
    add_custom_command(
      OUTPUT "${XDG_SHELL_SOURCE}"
      COMMAND "${WAYLAND_SCANNER}" private-code
              "${XDG_SHELL_XML}" "${XDG_SHELL_SOURCE}"
      DEPENDS "${XDG_SHELL_XML}"
      COMMENT "Generating xdg-shell-client-protocol.c"
      VERBATIM
    )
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

    add_library(switch_launcher_daemon_protocols STATIC
      "${XDG_SHELL_SOURCE}"
      "${XDG_SHELL_HEADER}"
      "${WLR_LAYER_SHELL_SOURCE}"
      "${WLR_LAYER_SHELL_HEADER}"
    )
    target_include_directories(switch_launcher_daemon_protocols PUBLIC
      "${GENERATED_PROTOCOLS_DIR}"
    )
    target_link_libraries(switch_launcher_daemon_protocols PUBLIC
      PkgConfig::DAEMON_WL
    )

    list(APPEND DAEMON_OPTIONAL_LIBS switch_launcher_daemon_protocols PkgConfig::DAEMON_WL)
    list(APPEND DAEMON_OPTIONAL_DEFS SWITCH_DAEMON_HAVE_OSD_WAYLAND=1)
  endif()
endif()
if(SWITCH_DAEMON_REQUIRE_OSD AND NOT DAEMON_OPTIONAL_DEFS)
  message(FATAL_ERROR
    "The Wayland OSD needs wayland-client, cairo, wayland-protocols and wayland-scanner")
endif()

add_library(switch_launcher_daemon_core STATIC
  src/protocol.cc
  src/ipc_server.cc
  src/osd_wayland.cc
)
target_compile_options(switch_launcher_daemon_core PRIVATE -Wall -Wextra -Werror)
target_include_directories(switch_launcher_daemon_core PUBLIC
  "${CMAKE_CURRENT_SOURCE_DIR}/src"
)
target_link_libraries(switch_launcher_daemon_core PUBLIC ${DAEMON_OPTIONAL_LIBS})
if(DAEMON_OPTIONAL_DEFS)
  target_compile_definitions(switch_launcher_daemon_core PUBLIC ${DAEMON_OPTIONAL_DEFS})
endif()

add_executable(switch-launcherd src/main.cc)
target_compile_options(switch-launcherd PRIVATE -Wall -Wextra -Werror)
target_link_libraries(switch-launcherd PRIVATE switch_launcher_daemon_core)
install(TARGETS switch-launcherd RUNTIME DESTINATION bin)

add_executable(switch-launcher-legion-battery src/legion_go_battery_main.cc)
target_compile_options(switch-launcher-legion-battery PRIVATE -Wall -Wextra -Werror)
target_link_libraries(switch-launcher-legion-battery PRIVATE switch_launcher_legion_battery)
install(TARGETS switch-launcher-legion-battery RUNTIME DESTINATION libexec)

enable_testing()
add_subdirectory(tests)
