cmake_minimum_required(VERSION 3.20)
project(CoolCat LANGUAGES CXX RC)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

add_executable(CoolCat WIN32
    src/main.cpp
    app.manifest
)

target_include_directories(CoolCat PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}")

target_compile_definitions(CoolCat PRIVATE UNICODE _UNICODE NOMINMAX _WIN32_WINNT=0x0A00 WINVER=0x0A00)
if(MSVC)
    target_sources(CoolCat PRIVATE characters.rc)
    target_compile_options(CoolCat PRIVATE /O2 /utf-8 /EHsc /W3 /MT /bigobj)
    target_link_options(CoolCat PRIVATE /SUBSYSTEM:WINDOWS,10.0)
else()
    enable_language(RC)
    target_sources(CoolCat PRIVATE app.rc)
    target_compile_options(CoolCat PRIVATE -O2)
    target_link_options(CoolCat PRIVATE -municode -static)
endif()

target_link_libraries(CoolCat PRIVATE user32 gdi32 gdiplus shell32 advapi32 winhttp wtsapi32 dwmapi
    ws2_32 dnsapi iphlpapi ole32 oleaut32 windowscodecs shlwapi comdlg32 imm32 uuid)
