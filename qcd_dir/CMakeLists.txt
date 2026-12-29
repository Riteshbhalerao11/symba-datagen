cmake_minimum_required (VERSION 3.8)
project (mymarty)

set(THREADS_PREFER_PTHREAD_FLAG ON)
find_package(Threads REQUIRED)

function (add_my_marty_executable NAME)
    set (CMAKE_CXX_STANDARD 17)
    add_executable(${NAME} ${NAME}.cpp)
    target_link_libraries(${NAME} marty Threads::Threads)
    target_link_directories(${NAME} PUBLIC /usr/local/lib)
    target_include_directories(${NAME} PUBLIC /usr/local/include)
endfunction()

add_my_marty_executable(qcd_general_diag)
