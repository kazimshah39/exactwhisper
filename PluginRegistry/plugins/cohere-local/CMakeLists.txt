cmake_minimum_required(VERSION 3.19)
set(CMAKE_OSX_ARCHITECTURES arm64)
set(CMAKE_OSX_DEPLOYMENT_TARGET 26.0)
project(exactwhisper_cohere_local LANGUAGES C CXX OBJC OBJCXX ASM)

if(NOT CMAKE_SYSTEM_NAME STREQUAL "Darwin" OR NOT CMAKE_HOST_SYSTEM_PROCESSOR STREQUAL "arm64")
    message(FATAL_ERROR "Build this plugin on Apple Silicon with Xcode.")
endif()

set(CRISPASR_SOURCE "" CACHE PATH "Clean CrispASR v0.8.57 checkout with pinned ggml")
find_package(Git REQUIRED)
function(check_pin directory revision)
    execute_process(COMMAND "${GIT_EXECUTABLE}" -C "${directory}" rev-parse HEAD
        RESULT_VARIABLE result OUTPUT_VARIABLE head OUTPUT_STRIP_TRAILING_WHITESPACE)
    execute_process(COMMAND "${GIT_EXECUTABLE}" -C "${directory}" status --porcelain --untracked-files=all
        RESULT_VARIABLE status_result OUTPUT_VARIABLE status OUTPUT_STRIP_TRAILING_WHITESPACE)
    if(NOT result EQUAL 0 OR NOT status_result EQUAL 0 OR NOT head STREQUAL revision OR NOT status STREQUAL "")
        message(FATAL_ERROR "Expected a clean checkout at ${revision}: ${directory}")
    endif()
endfunction()
check_pin("${CRISPASR_SOURCE}" 328e046a018610c4ac0354b1cc0d6fe2a9694f8e)
check_pin("${CRISPASR_SOURCE}/ggml" 1c9bc9943061adb75142f0b1385f779c76379539)

# Use upstream ggml's static Metal build with embedded shaders. Do not build the
# CrispASR CLI, server, download/cache layer, audio stack or other engines.
set(BUILD_SHARED_LIBS OFF)
set(GGML_BACKEND_DL OFF)
set(GGML_NATIVE OFF)
set(GGML_CCACHE OFF)
set(GGML_OPENMP OFF)
set(GGML_OPENMP_FETCH OFF)
set(GGML_CPU_KLEIDIAI OFF)
set(GGML_LLAMAFILE OFF)
set(GGML_METAL ON)
set(GGML_METAL_EMBED_LIBRARY ON)
set(GGML_ACCELERATE ON)
set(GGML_BLAS OFF)
set(GGML_BUILD_TESTS OFF)
set(GGML_BUILD_EXAMPLES OFF)
add_subdirectory("${CRISPASR_SOURCE}/ggml" ggml EXCLUDE_FROM_ALL)

set(src "${CRISPASR_SOURCE}/src")
add_executable(cohere-local
    main.mm
    "${src}/cohere.cpp"
    "${src}/cohere_v2.cpp"
    "${src}/align.cpp"
    "${src}/crispasr_imatrix.cpp"
    "${src}/core/gguf_loader.cpp"
    "${src}/core/mel.cpp")
set_target_properties(cohere-local PROPERTIES OBJCXX_STANDARD 17 OBJCXX_STANDARD_REQUIRED YES)
target_compile_options(cohere-local PRIVATE "$<$<COMPILE_LANGUAGE:OBJCXX>:-fobjc-arc>")
target_compile_features(cohere-local PRIVATE cxx_std_17)
function(allow_model metadata model_id backend)
    set(model_metadata "${CMAKE_CURRENT_SOURCE_DIR}/${metadata}")
    set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${model_metadata}")
    file(READ "${model_metadata}" model_files)
    string(JSON count LENGTH "${model_files}")
    string(JSON model_path GET "${model_files}" 0 path)
    string(JSON model_bytes GET "${model_files}" 0 bytes)
    if(NOT count EQUAL 1 OR NOT model_path STREQUAL "${model_id}.gguf" OR NOT model_bytes MATCHES "^[1-9][0-9]*$")
        message(FATAL_ERROR "Expected one pinned GGUF for ${model_id} in ${metadata}")
    endif()
    if(model_id IN_LIST cohere_model_ids OR model_bytes IN_LIST cohere_model_sizes)
        message(FATAL_ERROR "Model IDs and pinned byte counts must be distinct: ${model_id}")
    endif()
    set(cohere_model_ids "${cohere_model_ids};${model_id}" PARENT_SCOPE)
    set(cohere_model_sizes "${cohere_model_sizes};${model_bytes}" PARENT_SCOPE)
    set(cohere_models "${cohere_models}    {@\"${model_id}\", ${model_bytes}, Backend::${backend}},\n" PARENT_SCOPE)
endfunction()
allow_model(cohere-model-files.json cohere-transcribe-2-nano-q8_0 v2)
allow_model(cohere-transcribe-2-model-files.json cohere-transcribe-2-q5_k v2)
allow_model(cohere-transcribe-2-q8_0-model-files.json cohere-transcribe-2-q8_0 v2)
foreach(variant q4_k q5_0 q6_k q8_0)
    set(id "cohere-transcribe-03-2026-${variant}")
    allow_model("${id}-model-files.json" "${id}" legacy)
endforeach()
file(CONFIGURE OUTPUT cohere_models.inc CONTENT "${cohere_models}" @ONLY)
target_compile_definitions(cohere-local PRIVATE GGML_USE_METAL HAVE_BLAS ACCELERATE_NEW_LAPACK)
target_include_directories(cohere-local PRIVATE "${CMAKE_CURRENT_BINARY_DIR}" "${src}" "${CRISPASR_SOURCE}/ggml/src")
target_link_libraries(cohere-local PRIVATE ggml "-framework Foundation" "-framework Accelerate" "-framework Metal" "-framework CoreGraphics")
target_link_options(cohere-local PRIVATE -Wl,-dead_strip)

# Carry the MIT and upstream third-party notices in the released executable too.
configure_file(notices.s.in notices.s @ONLY)
target_sources(cohere-local PRIVATE "${CMAKE_CURRENT_BINARY_DIR}/notices.s")
set_source_files_properties("${CMAKE_CURRENT_BINARY_DIR}/notices.s" PROPERTIES
    OBJECT_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/LICENSE;${CRISPASR_SOURCE}/LICENSE;${CRISPASR_SOURCE}/ggml/LICENSE;${CRISPASR_SOURCE}/THIRD_PARTY_NOTICES.txt")
