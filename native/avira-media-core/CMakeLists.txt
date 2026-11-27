cmake_minimum_required(VERSION 3.16)
project(avira_media_core LANGUAGES CXX)

add_library(avira_media_core STATIC
  src/avira_media_core.cpp
  src/avira_media_c_api.cpp
)

target_compile_features(avira_media_core PUBLIC cxx_std_17)
target_include_directories(avira_media_core PUBLIC include)

if (MSVC)
  target_compile_options(avira_media_core PRIVATE /W4)
else()
  target_compile_options(avira_media_core PRIVATE -Wall -Wextra -Wpedantic)
endif()
