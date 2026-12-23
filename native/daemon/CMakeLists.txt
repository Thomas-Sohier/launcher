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

find_package(Threads REQUIRED)
find_package(PkgConfig QUIET)

set(DAEMON_CORE_SOURCES
  src/protocol.cc
  src/ipc_server.cc
  src/process_cgroup.cc
  src/lifecycle_fsm.cc
  src/legion_go_battery.cc
)

set(DAEMON_OPTIONAL_LIBS "")
set(DAEMON_OPTIONAL_DEFS "")

# Optionally include D2.2 / D3.1 backend translation units when present.
if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/src/compositor_gamescope.cc")
  list(APPEND DAEMON_CORE_SOURCES src/compositor_gamescope.cc)
  if(PkgConfig_FOUND)
    pkg_check_modules(DAEMON_X11 QUIET IMPORTED_TARGET x11)
    if(DAEMON_X11_FOUND)
      list(APPEND DAEMON_OPTIONAL_LIBS PkgConfig::DAEMON_X11)
      list(APPEND DAEMON_OPTIONAL_DEFS SWITCH_DAEMON_HAVE_X11=1)
    endif()
  endif()
endif()

if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/src/compositor_sway.cc")
  list(APPEND DAEMON_CORE_SOURCES src/compositor_sway.cc)
endif()

if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/src/input_global.cc")
  list(APPEND DAEMON_CORE_SOURCES src/input_global.cc)
  if(PkgConfig_FOUND)
    pkg_check_modules(DAEMON_DBUS QUIET IMPORTED_TARGET dbus-1)
    if(DAEMON_DBUS_FOUND)
      list(APPEND DAEMON_OPTIONAL_LIBS PkgConfig::DAEMON_DBUS)
      list(APPEND DAEMON_OPTIONAL_DEFS SWITCH_DAEMON_HAVE_DBUS=1)
    endif()
  endif()
endif()

if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/src/osd_wayland.cc")
  list(APPEND DAEMON_CORE_SOURCES src/osd_wayland.cc)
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
endif()

add_library(switch_launcher_daemon_core STATIC ${DAEMON_CORE_SOURCES})
target_compile_options(switch_launcher_daemon_core PRIVATE -Wall -Wextra -Werror)
target_include_directories(switch_launcher_daemon_core PUBLIC
  "${CMAKE_CURRENT_SOURCE_DIR}/src"
)
target_link_libraries(switch_launcher_daemon_core PUBLIC
  Threads::Threads
  ${DAEMON_OPTIONAL_LIBS}
)
if(DAEMON_OPTIONAL_DEFS)
  target_compile_definitions(switch_launcher_daemon_core PUBLIC ${DAEMON_OPTIONAL_DEFS})
endif()

if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/src/main.cc")
  add_executable(switch-launcherd src/main.cc)
  target_compile_options(switch-launcherd PRIVATE -Wall -Wextra -Werror)
  target_link_libraries(switch-launcherd PRIVATE switch_launcher_daemon_core)
  install(TARGETS switch-launcherd RUNTIME DESTINATION bin)
endif()

if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/src/legion_go_battery_main.cc")
  add_executable(switch-launcher-legion-battery src/legion_go_battery_main.cc)
  target_compile_options(switch-launcher-legion-battery PRIVATE -Wall -Wextra -Werror)
  target_link_libraries(switch-launcher-legion-battery PRIVATE switch_launcher_daemon_core)
  install(TARGETS switch-launcher-legion-battery RUNTIME DESTINATION libexec)
endif()

enable_testing()
if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/tests/CMakeLists.txt")
  add_subdirectory(tests)
endif()
