when ODIN_OS == .Windows {
    foreign import lib "../../out/zstd.lib"
}
when ODIN_OS == .Linux || ODIN_OS == .Darwin {
    foreign import lib "../../out/zstd.a"
}
