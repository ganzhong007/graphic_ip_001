cmake_minimum_required(VERSION 3.20.0)
find_package(Zephyr REQUIRED HINTS $ENV{ZEPHYR_BASE})
project(font_vec_probe)
target_sources(app PRIVATE src/main.c src/roboto_regular_ttf.c)
