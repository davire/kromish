cmake_minimum_required(VERSION 3.16)
project(kromish-input-method VERSION 0.1.0 LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

find_package(Qt6 REQUIRED COMPONENTS Core Network)
find_package(PkgConfig REQUIRED)
pkg_check_modules(WAYLAND REQUIRED IMPORTED_TARGET wayland-client)
pkg_get_variable(WAYLAND_PROTOCOLS_DIR wayland-protocols pkgdatadir)
pkg_get_variable(WAYLAND_SCANNER wayland-scanner wayland_scanner)

# The protocol of KWin's input methods, turned into C
set(PROTOCOL "${WAYLAND_PROTOCOLS_DIR}/unstable/input-method/input-method-unstable-v1.xml")
set(GENERATED "${CMAKE_CURRENT_BINARY_DIR}/input-method-unstable-v1")
add_custom_command(
    OUTPUT "${GENERATED}-client-protocol.h" "${GENERATED}-protocol.c"
    COMMAND "${WAYLAND_SCANNER}" client-header "${PROTOCOL}" "${GENERATED}-client-protocol.h"
    COMMAND "${WAYLAND_SCANNER}" private-code "${PROTOCOL}" "${GENERATED}-protocol.c"
    DEPENDS "${PROTOCOL}")

add_executable(kromish-input-method main.cpp "${GENERATED}-protocol.c" "${GENERATED}-client-protocol.h")
target_include_directories(kromish-input-method PRIVATE "${CMAKE_CURRENT_BINARY_DIR}")
target_link_libraries(kromish-input-method PRIVATE Qt6::Core Qt6::Network PkgConfig::WAYLAND)

install(TARGETS kromish-input-method RUNTIME DESTINATION .)
