add_executable(protocol_fsm_test
  protocol_fsm_test.cc
)
target_compile_options(protocol_fsm_test PRIVATE -Wall -Wextra -Werror)
target_link_libraries(protocol_fsm_test PRIVATE switch_launcher_daemon_core)
add_test(NAME protocol_fsm_test COMMAND protocol_fsm_test)

if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/compositor_input_test.cc")
  add_executable(compositor_input_test
    compositor_input_test.cc
  )
  target_compile_options(compositor_input_test PRIVATE -Wall -Wextra -Werror)
  target_link_libraries(compositor_input_test PRIVATE switch_launcher_daemon_core)
  add_test(NAME compositor_input_test COMMAND compositor_input_test)
endif()

if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/osd_test.cc")
  add_executable(osd_test
    osd_test.cc
  )
  target_compile_options(osd_test PRIVATE -Wall -Wextra -Werror)
  target_link_libraries(osd_test PRIVATE switch_launcher_daemon_core)
  add_test(NAME osd_test COMMAND osd_test)
endif()

if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/legion_go_battery_test.cc")
  add_executable(legion_go_battery_test
    legion_go_battery_test.cc
  )
  target_compile_options(legion_go_battery_test PRIVATE -Wall -Wextra -Werror)
  target_link_libraries(legion_go_battery_test PRIVATE switch_launcher_daemon_core)
  add_test(NAME legion_go_battery_test COMMAND legion_go_battery_test)
endif()
