when ODIN_OS == .Windows {
    foreign import lib {
        "../../../submodules/ogl_beamforming/out/ogl_beamformer_lib_static.lib",
        "system:Synchronization.lib",
    }
}
when ODIN_OS == .Linux || ODIN_OS == .Darwin {
    foreign import lib "../../../submodules/ogl_beamforming/out/ogl_beamformer_lib_static.a"
}
