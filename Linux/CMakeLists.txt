cmake_minimum_required(VERSION 3.29)
project(Vela VERSION 0.2 LANGUAGES C CXX Swift)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_Swift_LANGUAGE_VERSION 6)
find_package(Qt6 6.8 REQUIRED COMPONENTS Network Quick ShaderTools)
qt_policy(SET QTP0001 NEW)
set(CMAKE_CXX_SCAN_FOR_MODULES OFF)

# Vela's rules, the same files the iPhone app is built from. Never changed for Linux.
set(SHARED ${CMAKE_CURRENT_SOURCE_DIR}/../Sources)
file(GLOB RULES CONFIGURE_DEPENDS ${SHARED}/BrowseLogic/*.swift ${SHARED}/StreamLogic/*.swift ${SHARED}/QueueLogic/*.swift ${SHARED}/LyricsLogic/*.swift)
file(GLOB CORE CONFIGURE_DEPENDS Core/*.swift)
add_library(VelaCore SHARED
    ${RULES} ${CORE}
    ${SHARED}/PlaylistLogic/HighlightColour.swift ${SHARED}/PlaylistLogic/PageMenuLogic.swift
    ${SHARED}/Search/SongSearch.swift ${SHARED}/Search/YTMusicSearch.swift
    ${SHARED}/Search/YTMusicRadio.swift ${SHARED}/Search/YTMusicBrowse.swift
    ${SHARED}/Search/LyricsService.swift ${SHARED}/Search/LyricsSources.swift ${SHARED}/Search/LoadAgain.swift)
target_include_directories(VelaCore PUBLIC Bridge)
# Swift's own library goes into ours, so the app runs without the Swift folder.
target_compile_options(VelaCore PRIVATE $<$<COMPILE_LANGUAGE:Swift>:-static-stdlib>)
target_link_options(VelaCore PRIVATE -static-stdlib)
target_link_libraries(VelaCore PRIVATE mpv)

# The window.
set(CMAKE_AUTOMOC ON)
qt_add_executable(vela App/main.cpp App/Window.h)
file(GLOB PAGES RELATIVE ${CMAKE_CURRENT_SOURCE_DIR} CONFIGURE_DEPENDS App/qml/*.qml)
file(GLOB ICONS RELATIVE ${CMAKE_CURRENT_SOURCE_DIR} CONFIGURE_DEPENDS App/icons/*.svg App/icons/pages/*.svg)
file(GLOB SHADERS RELATIVE ${CMAKE_CURRENT_SOURCE_DIR} CONFIGURE_DEPENDS App/shaders/*.frag)
set_source_files_properties(App/qml/Now.qml App/qml/Pop.qml App/qml/Chosen.qml PROPERTIES QT_QML_SINGLETON_TYPE TRUE)
qt_add_qml_module(vela URI VelaWindow QML_FILES ${PAGES} RESOURCES ${ICONS})
qt_add_shaders(vela "shaders" PREFIX "/qt/qml/VelaWindow" FILES ${SHADERS})
# Apple's font and icons lie on the laptop only (decision 9).
set(VELA_APPLE "" CACHE PATH "Folder with Apple's font and icons")
target_compile_definitions(vela PRIVATE VELA_APPLE="${VELA_APPLE}" VELA_VERSION="${PROJECT_VERSION}")
target_link_libraries(vela PRIVATE Qt6::Network Qt6::Quick VelaCore)
