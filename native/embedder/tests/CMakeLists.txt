cmake_minimum_required(VERSION 3.16)
if(CMAKE_SOURCE_DIR STREQUAL CMAKE_CURRENT_SOURCE_DIR)
  project(switch_launcher_embedder_tests LANGUAGES C CXX)
  set(CMAKE_C_STANDARD 11)
  set(CMAKE_C_STANDARD_REQUIRED ON)
  set(CMAKE_CXX_STANDARD 20)
  set(CMAKE_CXX_STANDARD_REQUIRED ON)
  set(CMAKE_CXX_EXTENSIONS OFF)
  enable_testing()
endif()

if(TARGET switch_launcher_embedder_core)
  set(EMBEDDER_TEST_CORE_TARGET switch_launcher_embedder_core)
else()
  find_package(PkgConfig REQUIRED)
  find_package(Threads REQUIRED)
  pkg_check_modules(WAYLAND_CLIENT REQUIRED IMPORTED_TARGET wayland-client)
  pkg_check_modules(WAYLAND_EGL REQUIRED IMPORTED_TARGET wayland-egl)
  pkg_check_modules(EGL REQUIRED IMPORTED_TARGET egl)
  pkg_check_modules(GLESV2 REQUIRED IMPORTED_TARGET glesv2)
  pkg_check_modules(X11 REQUIRED IMPORTED_TARGET x11)
  pkg_check_modules(XRANDR IMPORTED_TARGET xrandr)
  pkg_get_variable(WAYLAND_PROTOCOLS_DIR wayland-protocols pkgdatadir)
  find_program(WAYLAND_SCANNER wayland-scanner REQUIRED)

  set(EMBEDDER_ROOT "${CMAKE_CURRENT_SOURCE_DIR}/..")
  set(PROTOCOL_GEN_DIR "${CMAKE_CURRENT_BINARY_DIR}/protocols")
  file(MAKE_DIRECTORY "${PROTOCOL_GEN_DIR}")

  set(XDG_SHELL_XML "${WAYLAND_PROTOCOLS_DIR}/stable/xdg-shell/xdg-shell.xml")
  set(LAYER_SHELL_XML "${EMBEDDER_ROOT}/protocols/wlr-layer-shell-unstable-v1.xml")

  function(generate_wayland_protocol XML_FILE BASENAME)
    set(HEADER "${PROTOCOL_GEN_DIR}/${BASENAME}-client-protocol.h")
    set(CODE "${PROTOCOL_GEN_DIR}/${BASENAME}-client-protocol.c")
    add_custom_command(
      OUTPUT "${HEADER}"
      COMMAND "${WAYLAND_SCANNER}" client-header "${XML_FILE}" "${HEADER}"
      DEPENDS "${XML_FILE}"
      VERBATIM
    )
    add_custom_command(
      OUTPUT "${CODE}"
      COMMAND "${WAYLAND_SCANNER}" private-code "${XML_FILE}" "${CODE}"
      DEPENDS "${XML_FILE}"
      VERBATIM
    )
  endfunction()

  generate_wayland_protocol("${XDG_SHELL_XML}" "xdg-shell")
  generate_wayland_protocol("${LAYER_SHELL_XML}" "wlr-layer-shell-unstable-v1")

  add_custom_target(embedder_protocol_headers DEPENDS
    "${PROTOCOL_GEN_DIR}/xdg-shell-client-protocol.h"
    "${PROTOCOL_GEN_DIR}/wlr-layer-shell-unstable-v1-client-protocol.h"
  )

  add_library(embedder_protocols STATIC
    "${PROTOCOL_GEN_DIR}/xdg-shell-client-protocol.c"
    "${PROTOCOL_GEN_DIR}/wlr-layer-shell-unstable-v1-client-protocol.c"
  )
  add_dependencies(embedder_protocols embedder_protocol_headers)
  target_include_directories(embedder_protocols PUBLIC "${PROTOCOL_GEN_DIR}")
  target_link_libraries(embedder_protocols PUBLIC PkgConfig::WAYLAND_CLIENT)

  add_library(surface_backends STATIC
    "${EMBEDDER_ROOT}/src/wayland_backend.cc"
    "${EMBEDDER_ROOT}/src/x11_egl_backend.cc"
    "${EMBEDDER_ROOT}/src/hybrid_gamescope_backend.cc"
    "${EMBEDDER_ROOT}/src/event_loop.cc"
    "${EMBEDDER_ROOT}/src/engine_host.cc"
    "${EMBEDDER_ROOT}/src/channels.cc"
    "${EMBEDDER_ROOT}/src/input_router.cc"
  )
  add_dependencies(surface_backends embedder_protocol_headers)
  target_include_directories(surface_backends
    PUBLIC
      "${EMBEDDER_ROOT}/src"
      "${PROTOCOL_GEN_DIR}"
  )
  target_compile_options(surface_backends PRIVATE -Wall -Wextra -Werror)
  target_compile_definitions(surface_backends PUBLIC HAVE_FLUTTER_ENGINE=0)
  target_link_libraries(surface_backends
    PUBLIC
      embedder_protocols
      Threads::Threads
      PkgConfig::WAYLAND_CLIENT
      PkgConfig::WAYLAND_EGL
      PkgConfig::EGL
      PkgConfig::GLESV2
      PkgConfig::X11
  )
  if(XRANDR_FOUND)
    target_compile_definitions(surface_backends PRIVATE SWITCH_LAUNCHER_HAVE_XRANDR=1)
    target_link_libraries(surface_backends PUBLIC PkgConfig::XRANDR)
  endif()

  set(EMBEDDER_TEST_CORE_TARGET surface_backends)
endif()

add_executable(surface_backend_test
  surface_backend_test.cc
)
target_compile_options(surface_backend_test PRIVATE -Wall -Wextra -Werror)
target_link_libraries(surface_backend_test PRIVATE ${EMBEDDER_TEST_CORE_TARGET})

add_test(NAME surface_backend_test COMMAND surface_backend_test)

add_executable(event_loop_test
  event_loop_test.cc
)
target_compile_options(event_loop_test PRIVATE -Wall -Wextra -Werror)
target_link_libraries(event_loop_test PRIVATE ${EMBEDDER_TEST_CORE_TARGET})

add_test(NAME event_loop_test COMMAND event_loop_test)

add_executable(channels_input_test
  channels_input_test.cc
)
target_compile_options(channels_input_test PRIVATE -Wall -Wextra -Werror)
target_link_libraries(channels_input_test PRIVATE ${EMBEDDER_TEST_CORE_TARGET})

add_test(NAME channels_input_test COMMAND channels_input_test)
