include(FetchContent)

find_package(GTest CONFIG QUIET)

if(NOT GTest_FOUND)
  FetchContent_Declare(
    googletest
    URL https://github.com/google/googletest/archive/refs/tags/v1.14.0.zip
    DOWNLOAD_EXTRACT_TIMESTAMP TRUE
  )
  FetchContent_MakeAvailable(googletest)
endif()

# the tests assemble their programs with the assembler library
add_subdirectory(
  ${CMAKE_CURRENT_SOURCE_DIR}/../../zenith-assembler/lib/zenith-assembler
  ${CMAKE_CURRENT_BINARY_DIR}/zenith-assembler
)

add_executable(zenith-emulator-tests
  tensor_tests.cpp
)

target_link_libraries(zenith-emulator-tests
  PRIVATE
    zenith-emulator::zenith-emulator
    zenith-assembler::zenith-assembler
    GTest::gtest_main
)

target_compile_definitions(zenith-emulator-tests
  PRIVATE
    ZENITH_HARDWARE_PROGRAMS="${CMAKE_CURRENT_SOURCE_DIR}/../../zenith-hardware/tests/programs"
)

include(GoogleTest)
gtest_discover_tests(zenith-emulator-tests)
