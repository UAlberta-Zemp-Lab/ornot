when ODIN_OS == .Windows {
    foreign import lib "../../../submodules/ogl_beamforming/out/ogl_beamformer_lib.lib"
}
when ODIN_OS == .Linux || ODIN_OS == .Darwin {
    foreign import lib "../../../submodules/ogl_beamforming/out/ogl_beamformer_lib.so"
}
