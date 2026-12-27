################################################
# Copyright (c) 2026 James Maes (KofTwentyTwo) #
# SPDX-License-Identifier: MIT                 #
################################################
cmake_minimum_required(VERSION 3.25)
project(gclo LANGUAGES CXX)
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
find_package(Qt6 6.4 REQUIRED COMPONENTS Widgets)
find_package(Threads REQUIRED)
add_library(gclo-window SHARED window.cpp)
qt_add_resources(gclo-window "brand" PREFIX "/" BASE "../gclo/Assets/Brand" FILES "../gclo/Assets/Brand/gclo.ico")
target_link_libraries(gclo-window PRIVATE Qt6::Widgets Threads::Threads)
target_compile_options(gclo-window PRIVATE -Wall -Wextra -Werror)
include(CTest)
if(BUILD_TESTING)
  add_executable(window-tests window_tests.cpp)
  target_link_libraries(window-tests PRIVATE gclo-window Qt6::Widgets)
  target_compile_options(window-tests PRIVATE -Wall -Wextra -Werror)
  add_test(NAME quick-sync COMMAND window-tests)
  set_tests_properties(quick-sync PROPERTIES ENVIRONMENT "QT_QPA_PLATFORM=offscreen" TIMEOUT 15)
endif()
install(TARGETS gclo-window LIBRARY DESTINATION lib/gclo/app)
