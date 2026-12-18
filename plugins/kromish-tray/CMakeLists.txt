cmake_minimum_required(VERSION 3.16)
project(kromish-tray VERSION 0.1.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_INSTALL_RPATH "$ORIGIN")

find_package(Qt6 REQUIRED COMPONENTS Core Gui Widgets DBus Qml Quick)
find_package(PkgConfig REQUIRED)
pkg_check_modules(DBUSMENU_QT6 REQUIRED IMPORTED_TARGET dbusmenu-qt6)

set_source_files_properties(Theme.qml PROPERTIES QT_QML_SINGLETON_TYPE TRUE)

qt_add_qml_module(kromishtray
    URI org.kromish.tray
    VERSION 1.0
    SOURCES
        traymodel.h
        traymodel.cpp
        shelfpins.h
        shelfpins.cpp
        screenlockinhibitor.h
        screenlockinhibitor.cpp
        screendimming.h
        screendimming.cpp
        panelclickwatcher.h
        panelclickwatcher.cpp
        thumbnailprovider.h
        thumbnailprovider.cpp
        phonehelper.h
        phonehelper.cpp
        inputhelper.h
        inputhelper.cpp
    QML_FILES
        Theme.qml
)

target_link_libraries(kromishtray PRIVATE
    Qt6::Core
    Qt6::Gui
    Qt6::Widgets
    Qt6::DBus
    Qt6::Qml
    Qt6::Quick
    PkgConfig::DBUSMENU_QT6
)

install(TARGETS kromishtray kromishtrayplugin
    LIBRARY DESTINATION "${CMAKE_INSTALL_PREFIX}/org/kromish/tray"
)
install(FILES "${CMAKE_CURRENT_BINARY_DIR}/qmldir" Theme.qml
    DESTINATION "${CMAKE_INSTALL_PREFIX}/org/kromish/tray"
)
if(EXISTS "${CMAKE_CURRENT_BINARY_DIR}/kromishtray.qmltypes")
    install(FILES "${CMAKE_CURRENT_BINARY_DIR}/kromishtray.qmltypes"
        DESTINATION "${CMAKE_INSTALL_PREFIX}/org/kromish/tray"
    )
endif()
