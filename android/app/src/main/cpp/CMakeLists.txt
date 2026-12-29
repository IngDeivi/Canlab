cmake_minimum_required(VERSION 3.22.1)
project(mp3enc C)

file(GLOB SHINE_SOURCES "${CMAKE_CURRENT_SOURCE_DIR}/shine/*.c")

add_library(mp3enc SHARED
    mp3_jni.c
    ${SHINE_SOURCES}
)

target_include_directories(mp3enc PRIVATE
    ${CMAKE_CURRENT_SOURCE_DIR}/shine
)

target_compile_options(mp3enc PRIVATE -O3)

target_link_libraries(mp3enc m)
