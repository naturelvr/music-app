cmake_minimum_required(VERSION 3.29)
project(Vela VERSION 0.2 LANGUAGES C CXX Swift)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_Swift_LANGUAGE_VERSION 6)
find_package(PkgConfig REQUIRED)
pkg_check_modules(SECRET REQUIRED libsecret-1 zlib)
find_package(Qt6 6.8 REQUIRED COMPONENTS DBus Network Quick ShaderTools)
qt_policy(SET QTP0001 NEW)
set(CMAKE_CXX_SCAN_FOR_MODULES OFF)

# Vela's rules, the same files the iPhone app is built from. Never changed for Linux.
set(SHARED ${CMAKE_CURRENT_SOURCE_DIR}/../Sources)
file(GLOB RULES CONFIGURE_DEPENDS ${SHARED}/BrowseLogic/*.swift ${SHARED}/StreamLogic/*.swift ${SHARED}/QueueLogic/*.swift ${SHARED}/LyricsLogic/*.swift
    ${SHARED}/PlaylistLogic/*.swift ${SHARED}/AccountLogic/*.swift ${SHARED}/SyncLogic/*.swift ${SHARED}/ImportLogic/*.swift)
file(GLOB CORE CONFIGURE_DEPENDS Core/*.swift)
add_library(VelaCore SHARED
    ${RULES} ${CORE}
    ${SHARED}/Account/AccountServer.swift ${SHARED}/Account/AccountForms.swift
    ${SHARED}/Playback/Mix.swift ${SHARED}/Playback/MixMaker.swift ${SHARED}/Playback/Listening.swift ${SHARED}/Search/HomeFeedStore.swift
    ${SHARED}/Import/ImportRequests.swift ${SHARED}/Search/SongSearch.swift ${SHARED}/Search/YTMusicSearch.swift
    ${SHARED}/Search/YTMusicRadio.swift ${SHARED}/Search/YTMusicBrowse.swift
    ${SHARED}/Search/LyricsService.swift ${SHARED}/Search/LyricsSources.swift ${SHARED}/Search/LoadAgain.swift)
# Apple's systems bring along what these few lines of C do.
add_library(VelaLaptop OBJECT Bridge/Laptop.c)
set_target_properties(VelaLaptop PROPERTIES POSITION_INDEPENDENT_CODE ON)
target_include_directories(VelaLaptop PRIVATE ${SECRET_INCLUDE_DIRS})
target_include_directories(VelaCore PUBLIC Bridge)
# Swift's own library goes into ours, so the app runs without the Swift folder.
target_compile_options(VelaCore PRIVATE $<$<COMPILE_LANGUAGE:Swift>:-static-stdlib>)
target_link_options(VelaCore PRIVATE -static-stdlib)
target_link_libraries(VelaCore PRIVATE mpv VelaLaptop ${SECRET_LIBRARIES})

# What signing in needs lies on the laptop only (decision 26).
set(VELA_SERVER "" CACHE FILEPATH "File with the server's address, written by server.sh")
# The window.
set(CMAKE_AUTOMOC ON)
qt_add_executable(vela App/main.cpp App/Window.h App/Desktop.cpp App/Desktop.h)
file(GLOB PAGES RELATIVE ${CMAKE_CURRENT_SOURCE_DIR} CONFIGURE_DEPENDS App/qml/*.qml)
file(GLOB ICONS RELATIVE ${CMAKE_CURRENT_SOURCE_DIR} CONFIGURE_DEPENDS App/icons/*.svg App/icons/pages/*.svg)
file(GLOB SHADERS RELATIVE ${CMAKE_CURRENT_SOURCE_DIR} CONFIGURE_DEPENDS App/shaders/*.frag)
set_source_files_properties(App/qml/Now.qml App/qml/Pop.qml App/qml/Chosen.qml App/qml/Mine.qml PROPERTIES QT_QML_SINGLETON_TYPE TRUE)
qt_add_qml_module(vela URI VelaWindow QML_FILES ${PAGES} RESOURCES ${ICONS})
qt_add_shaders(vela "shaders" PREFIX "/qt/qml/VelaWindow" FILES ${SHADERS})
# Apple's font and icons lie on Nikola's laptop only (decision 9); without them Vela has a free font and its own icons.
set(VELA_APPLE "" CACHE PATH "Folder with Apple's font and icons")
target_compile_definitions(vela PRIVATE VELA_APPLE="${VELA_APPLE}" VELA_VERSION="${PROJECT_VERSION}" VELA_SERVER="${VELA_SERVER}")
target_link_libraries(vela PRIVATE Qt6::DBus Qt6::Network Qt6::Quick VelaCore)

# For the install package (package/make.sh).
include(GNUInstallDirs)
set_target_properties(vela PROPERTIES INSTALL_RPATH "${CMAKE_INSTALL_FULL_LIBDIR}")
install(TARGETS vela VelaCore)
