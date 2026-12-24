# The tests run from the build folder: they find libflutter_engine.so where it
# was linked, not beside them as in the bundle.
set(CMAKE_BUILD_WITH_INSTALL_RPATH OFF)

add_executable(surface_backend_test
  surface_backend_test.cc
)
target_compile_options(surface_backend_test PRIVATE -Wall -Wextra -Werror)
target_link_libraries(surface_backend_test PRIVATE switch_launcher_embedder_core)

add_test(NAME surface_backend_test COMMAND surface_backend_test)

add_executable(event_loop_test
  event_loop_test.cc
)
target_compile_options(event_loop_test PRIVATE -Wall -Wextra -Werror)
target_link_libraries(event_loop_test PRIVATE switch_launcher_embedder_core)

add_test(NAME event_loop_test COMMAND event_loop_test)

add_executable(channels_input_test
  channels_input_test.cc
)
target_compile_options(channels_input_test PRIVATE -Wall -Wextra -Werror)
target_link_libraries(channels_input_test PRIVATE switch_launcher_embedder_core)

add_test(NAME channels_input_test COMMAND channels_input_test)

add_executable(frame_pacer_test
  frame_pacer_test.cc
)
target_compile_options(frame_pacer_test PRIVATE -Wall -Wextra -Werror)
target_link_libraries(frame_pacer_test PRIVATE switch_launcher_embedder_core)

add_test(NAME frame_pacer_test COMMAND frame_pacer_test)

add_executable(termination_test
  termination_test.cc
)
target_compile_options(termination_test PRIVATE -Wall -Wextra -Werror)
target_link_libraries(termination_test PRIVATE switch_launcher_embedder_core)

add_test(NAME termination_test COMMAND termination_test)
set_tests_properties(termination_test PROPERTIES TIMEOUT 10)

add_executable(keyboard_test
  keyboard_test.cc
)
target_compile_options(keyboard_test PRIVATE -Wall -Wextra -Werror)
target_link_libraries(keyboard_test PRIVATE switch_launcher_embedder_core)

add_test(NAME keyboard_test COMMAND keyboard_test)

add_executable(locales_test
  locales_test.cc
)
target_compile_options(locales_test PRIVATE -Wall -Wextra -Werror)
target_link_libraries(locales_test PRIVATE switch_launcher_embedder_core)

add_test(NAME locales_test COMMAND locales_test)
