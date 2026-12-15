cmake_minimum_required(VERSION 3.16)
project(chromeos-tray LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_INSTALL_RPATH "$ORIGIN")

find_package(Qt6 REQUIRED COMPONENTS Core Gui Widgets DBus Qml Quick)
find_package(PkgConfig REQUIRED)
pkg_check_modules(DBUSMENU_QT6 REQUIRED IMPORTED_TARGET dbusmenu-qt6)

qt_add_qml_module(chromeostray
    URI org.chromeos.tray
    VERSION 1.0
    SOURCES
        traymodel.h
        traymodel.cpp
)

target_link_libraries(chromeostray PRIVATE
    Qt6::Core
    Qt6::Gui
    Qt6::Widgets
    Qt6::DBus
    Qt6::Qml
    Qt6::Quick
    PkgConfig::DBUSMENU_QT6
)

install(TARGETS chromeostray chromeostrayplugin
    LIBRARY DESTINATION "${CMAKE_INSTALL_PREFIX}/org/chromeos/tray"
)
install(FILES "${CMAKE_CURRENT_BINARY_DIR}/qmldir"
    DESTINATION "${CMAKE_INSTALL_PREFIX}/org/chromeos/tray"
)
if(EXISTS "${CMAKE_CURRENT_BINARY_DIR}/chromeostray.qmltypes")
    install(FILES "${CMAKE_CURRENT_BINARY_DIR}/chromeostray.qmltypes"
        DESTINATION "${CMAKE_INSTALL_PREFIX}/org/chromeos/tray"
    )
endif()
