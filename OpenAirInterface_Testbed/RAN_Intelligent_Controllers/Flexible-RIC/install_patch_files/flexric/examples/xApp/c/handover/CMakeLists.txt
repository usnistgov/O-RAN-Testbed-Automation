add_executable(xapp_handover_trigger
    xapp_handover_trigger.c
    ../../../../src/util/alg_ds/alg/defer.c
)

target_link_libraries(xapp_handover_trigger
    PUBLIC
    e42_xapp
    -pthread
    -lsctp -lm
    -ldl
)
