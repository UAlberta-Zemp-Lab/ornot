# Updating the bindings

The bindings to the beamformer were updated using [odin-c-bindgen](https://github.com/karl-zylinski/odin-c-bindgen). 
With a working executable, simply run:

```shell
odin-c-bindgen ./ogl_beamformer.sjson
```

to update the bindings an an ogl_beamformer library interface update