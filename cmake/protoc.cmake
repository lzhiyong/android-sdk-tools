# Generate *.pb.cc and *.pb.h at configure time, but only overwrite the files
# whose content changed, so their timestamps don't force a rebuild.
#
#   sdk_protoc(<proto_dir> <proto file>...)
#
# the outputs are written to <proto_dir>
function(sdk_protoc proto_dir)
    if(NOT DEFINED PROTOC_PATH)
        return()
    endif()

    string(MD5 _id "${proto_dir}")
    set(_tmp ${CMAKE_BINARY_DIR}/protoc-gen/${_id})
    file(REMOVE_RECURSE ${_tmp})
    file(MAKE_DIRECTORY ${_tmp})

    execute_process(
        COMMAND ${PROTOC_COMPILER} --proto_path=${proto_dir} --cpp_out=${_tmp} ${ARGN}
        WORKING_DIRECTORY ${proto_dir}
        RESULT_VARIABLE _result)
    if(NOT _result EQUAL 0)
        message(FATAL_ERROR "protoc failed in ${proto_dir}")
    endif()

    file(GLOB_RECURSE _outputs RELATIVE ${_tmp} ${_tmp}/*.pb.cc ${_tmp}/*.pb.h)
    foreach(_output ${_outputs})
        execute_process(COMMAND ${CMAKE_COMMAND} -E copy_if_different
                        ${_tmp}/${_output} ${proto_dir}/${_output})
    endforeach()
endfunction()
