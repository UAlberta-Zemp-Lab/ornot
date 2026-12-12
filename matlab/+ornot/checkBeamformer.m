function connected = checkBeamformer()
% Returns true if the beamformer shared memory region can be connected to.
% If the first attempt fails the libraries are reloaded and the check is retried.
ornot.LoadLibraries();
connected = logical(calllib('ogl_beamformer_lib', 'beamformer_check_shared_memory_region'));
if connected
    return
end

ornot.LoadLibraries(true, false);
connected = logical(calllib('ogl_beamformer_lib', 'beamformer_check_shared_memory_region'));
end
